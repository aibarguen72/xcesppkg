#!/usr/bin/env python3
"""test-firstboot.py: first boot of an XCESP ISO test install, checked over the
serial console, then the ISO SBOM over ssh.

Run after the unattended install of the --serial-test ISO into <disk>
(see iso/README.md, "Release test").  Boots the disk in QEMU (KVM when
available, else TCG), logs in as xcespadmin with the initial password
(forced change), declines the first setup, installs an ssh key, and checks:

  * the installer upgraded every package from the medium's repository and
    removed that repository (offline install, late.sh), and nothing is left
    to upgrade against the online Debian / FRR sources;
  * XCESP runs (xcespcli show server: MainSW = this version);
  * the package-manager hook is installed and keeps charon setuid across
    `apt-get install --reinstall strongswan-charon` (ikata-agents#101);
  * pip in the XCESP venv is the shipped one (ikata-agents#102);
then writes the ISO SBOM with scripts/xcesp-sbom.py host --ssh, and powers
off.  Exit status 0 = every check passed.

  iso/test-firstboot.py build/vm/disk-1.0.10.qcow2 1.0.10 [--sbom-out FILE]
"""
import argparse
import os
import subprocess
import sys
import time

import pexpect

PKG = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INITIAL = 'xcesp'
NEWPW = 'Xc3sp-Test-2026!'
PROMPT = r'xcespadmin@xcesp:~\$ '


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('disk')
    ap.add_argument('version')
    ap.add_argument('--sbom-out')
    ap.add_argument('--npm-lock')
    ap.add_argument('--tarball')
    ap.add_argument('--port', type=int, default=2222)
    ap.add_argument('--log', default=None)
    a = ap.parse_args()

    # Without KVM: single-threaded TCG (multi-threaded TCG hit a QEMU assertion,
    # iotlb_to_section, while the kernel probed PCI, 2026-12-11).
    kvm = os.path.exists('/dev/kvm')
    accel = ['-enable-kvm', '-cpu', 'host', '-smp', '2'] if kvm \
        else ['-accel', 'tcg,thread=single', '-cpu', 'max', '-smp', '1']
    tmo = 120 if kvm else 900
    cmd = ['qemu-system-x86_64', *accel, '-m', '2048',
           '-drive', f'file={a.disk},if=virtio',
           '-nic', f'user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:{a.port}-:22',
           '-display', 'none', '-serial', 'stdio', '-monitor', 'none']
    log = open(a.log or a.disk.replace('.qcow2', '') + '-firstboot.log', 'w')
    vm = pexpect.spawn(cmd[0], cmd[1:], encoding='utf-8', codec_errors='replace',
                       timeout=tmo, logfile=log)
    results = []

    def check(name, ok, detail=''):
        results.append((name, ok, detail))
        print(f"{'PASS' if ok else 'FAIL'}  {name}  {detail}", flush=True)

    def run(command, t=None):
        """Run a shell command, return its output (between markers)."""
        # The markers are split in the command text ("==B""=="), so only the
        # command's OUTPUT matches them, never the terminal's echo of it.
        vm.sendline(f'echo "==B""=="; {command}; echo "==E""=="')
        vm.expect(r'==B==\r*\n', timeout=t or tmo)
        vm.expect(r'==E==\r*\n', timeout=t or tmo)
        out = vm.before.replace('\r', '')
        vm.expect(PROMPT, timeout=tmo)
        return out

    def sudo(command, t=None):
        return run(f"echo '{NEWPW}' | sudo -S -p '' sh -c \"{command}\"", t)

    # Login with the forced password change.
    vm.expect('xcesp login: ', timeout=tmo * 4)
    vm.sendline('xcespadmin')
    vm.expect('Password: ')
    vm.sendline(INITIAL)
    i = vm.expect(['(?i)current password: ', 'Login incorrect'], timeout=tmo)
    if i == 0:              # first boot: forced change of the initial password
        vm.sendline(INITIAL)
        vm.expect('(?i)new password: ')
        vm.sendline(NEWPW)
        vm.expect('(?i)retype new password: ')
        vm.sendline(NEWPW)
    else:                   # rerun on the same disk: already changed
        vm.expect('xcesp login: ', timeout=tmo)
        vm.sendline('xcespadmin')
        vm.expect('Password: ')
        vm.sendline(NEWPW)
    i = vm.expect([r'Run it now\? \[Y/n\] ', PROMPT])
    if i == 0:
        vm.sendline('n')
        vm.expect(PROMPT)
    run('stty cols 250')

    # ssh key for the SBOM collection.
    key = open(os.path.expanduser('~/.ssh/id_ed25519.pub')).read().strip()
    run(f"mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo '{key}' >> ~/.ssh/authorized_keys"
        " && chmod 600 ~/.ssh/authorized_keys")
    # An offline install (no NIC at install time) leaves the interface unconfigured
    # until the first setup, which the test declines: bring the QEMU user NIC up by
    # hand so the SBOM collection over ssh can reach the VM (1.1.1 GA lesson).
    sudo('n=\\$(ls /sys/class/net | grep -v \'^lo$\' | head -1); '
         'ip -4 addr show dev \\$n | grep -q inet || { ip link set \\$n up; '
         'ip addr add 10.0.2.15/24 dev \\$n; ip route add default via 10.0.2.2; }')

    out = sudo('grep -aE \\"upgrade (done|failed)|install repository|security source|install.sh exit\\" '
               '/var/log/xcesp-install.log; ls /var/lib/xcesp/upgrade-pending /var/lib/xcesp/install-repo 2>&1')
    check('installer upgraded from the medium, repository removed',
          'offline upgrade done' in out and 'install repository removed' in out
          and out.count('No such file') == 2, out.strip().replace('\n', ' | '))
    if 'upgrade failed' in out:     # the apt output before it, into the log
        print(sudo('grep -aB25 \\"upgrade failed\\" /var/log/xcesp-install.log | head -25'))

    out = sudo('apt-get -qq update >/dev/null 2>&1; apt list --upgradable 2>/dev/null'
               ' | grep -v Listing', t=tmo * 2)
    pend = [l.split('/')[0] for l in out.strip().splitlines() if '/' in l]
    check('nothing left to upgrade (right after install)', not pend,
          f'{len(pend)} upgradable {" ".join(pend)[:150]}')

    # #106: only the kernel linux-image-amd64 depends on, and it is running.
    out = run("dpkg-query -W -f='${Package} ${Status}\\n' 'linux-image-[0-9]*'"
              " | awk '$4==\"installed\"{print $1}'; echo RUNNING $(uname -r);"
              " grep -c 'menuentry ' /boot/grub/grub.cfg")
    lines = out.strip().splitlines()
    kernels = [l for l in lines if l.startswith('linux-image-')]
    running = next((l.split()[1] for l in lines if l.startswith('RUNNING ')), '?')
    check('one kernel installed, the one running (#106)',
          len(kernels) == 1 and kernels[0] == 'linux-image-' + running,
          f'{" ".join(kernels)} | running {running}')

    # XCESP up: wait for xcespserver's control port.
    for _ in range(30):
        if 'active' == run('systemctl is-active xcesp').strip():
            break
        time.sleep(5)
    # systemd reports xcesp active before xcespserver listens: the CLI then
    # exits at once ("Connection failed"), so ask again for up to 2 minutes.
    for _ in range(24):
        out = run("printf 'show server\\n' | timeout 60 xcespcli 2>&1 | grep -aE 'MainSW|XCESP Platform'",
                  t=tmo)
        if 'MainSW' in out:
            break
        time.sleep(5)
    check('XCESP runs, MainSW = ' + a.version, f'XCESPKG {a.version}' in out,
          out.strip().replace('\n', ' | '))

    out = run('ls /etc/apt/apt.conf.d/80xcesp-hostperms /usr/lib/xcesp/xcesp-hostperms 2>&1;'
              ' stat -c %A /usr/lib/ipsec/charon')
    check('hook + hostperms installed, charon setuid', 'No such' not in out
          and 'rws' in out, out.strip().replace('\n', ' | '))
    out = sudo('DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --reinstall'
               ' strongswan-charon >/dev/null 2>&1; stat -c %A /usr/lib/ipsec/charon', t=tmo * 2)
    check('charon setuid after strongswan-charon reinstall (#101)',
          'rws' in out, out.strip())

    out = sudo('/var/xcesp/venv/bin/python -m pip --version')
    check('venv pip upgraded from the shipped wheel (#102)',
          out.startswith('pip ') and not out.startswith('pip 25.'), out.strip()[:40])

    if a.sbom_out:
        sb = [sys.executable, os.path.join(PKG, 'scripts', 'xcesp-sbom.py'), 'host',
              '--ssh', 'xcespadmin@127.0.0.1',
              '--ssh-opt', f'Port={a.port}', '--ssh-opt', 'StrictHostKeyChecking=no',
              '--ssh-opt', 'UserKnownHostsFile=/dev/null', '--ssh-opt', 'LogLevel=ERROR',
              '--deliverable', 'xcesp-installer-amd64', '--version', a.version,
              '-o', a.sbom_out]
        if a.tarball:
            sb += ['--tarball', a.tarball]
        if a.npm_lock:
            sb += ['--npm-lock', a.npm_lock]
        # Collect as root (the venv is not readable by xcespadmin): passwordless
        # sudo for the test VM's admin only during the collection.
        sb.append('--ssh-sudo')
        sudo("echo 'xcespadmin ALL=(root) NOPASSWD: ALL' > /etc/sudoers.d/zz-xcesp-sbomtest;"
             " chmod 0440 /etc/sudoers.d/zz-xcesp-sbomtest")
        r = subprocess.run(sb, capture_output=True, text=True)
        sudo('rm -f /etc/sudoers.d/zz-xcesp-sbomtest')
        check('ISO SBOM written', r.returncode == 0, (r.stderr or r.stdout).strip()[-200:])

    vm.sendline(f"echo '{NEWPW}' | sudo -S -p '' poweroff")
    vm.expect(pexpect.EOF, timeout=tmo)
    failed = [r for r in results if not r[1]]
    print(f'{len(results) - len(failed)}/{len(results)} checks passed')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
