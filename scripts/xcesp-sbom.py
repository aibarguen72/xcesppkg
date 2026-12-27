#!/usr/bin/env python3
"""xcesp-sbom.py: CycloneDX 1.6 SBOM for an XCESP deliverable.

Reads what is really installed on the target (a container image, a host
reached over ssh, or this host), not what the build files ask for:

  * the OS packages (dpkg: Debian / Ubuntu), with their source package,
    maintainer (= supplier) and licence where the copyright file is
    machine-readable;
  * the Python packages in the XCESP venv (/var/xcesp/venv);
  * XCESP's own components and their versions (from the package
    tarball's VERSION file) plus the SHA-512 of the installed binaries;
  * third-party code compiled into XCESP (fec.c) and the web interface's
    npm dependencies (from the xcespweb package-lock.json, when given).

Output: CycloneDX 1.6 JSON with purls (pkg:deb, pkg:pypi, pkg:npm),
the format agreed with xcybsec (xcybsec docs/contract.md) and accepted by
the EU CRA / BSI TR-03183-2 guidance (CycloneDX >= 1.5).

  xcesp-sbom.py image xcesp:1.0.9-s1 --deliverable xcesp-x86_64 \\
      --version 1.0.9-s1 --tarball xcespkg-debian-1.0.9.tar.gz \\
      --npm-lock ../xcespweb/xcespweb/frontend/package-lock.json \\
      -o sbom-xcesp-x86_64-1.0.9-s1.cdx.json
  xcesp-sbom.py host --ssh xcespadmin@vm ...   (an ISO test install)
  xcesp-sbom.py level xcesp-secpatch-deb13-01-amd64.tgz \\
      --deliverable xcesp-secpatch-deb13-amd64 --version SEC-DEB13-01 \\
      -o sbom-xcesp-secpatch-deb13-amd64-SEC-DEB13-01.cdx.json
                                  (an OS patch level: its .debs + fixed CVEs)

Standard library only.
"""
import argparse
import base64
import datetime
import hashlib
import json
import re
import subprocess
import sys
import tarfile
import uuid

# Runs on the target with /bin/sh; prints tagged sections.
COLLECT = r'''
echo '@@OS'; cat /etc/os-release
echo '@@DPKG'
dpkg-query -W -f='${Package}\t${Version}\t${Architecture}\t${source:Package}\t${source:Version}\t${Maintainer}\n' 2>/dev/null
echo '@@LICENSES'
for f in /usr/share/doc/*/copyright; do
    p=${f#/usr/share/doc/}; p=${p%/copyright}
    head -1 "$f" 2>/dev/null | grep -q 'copyright-format' || continue
    l=$(awk '/^Files: *\*[[:space:]]*$/{f=1;next} f&&/^License:/{sub(/^License: */,"");print;exit}' "$f")
    [ -n "$l" ] && printf '%s\t%s\n' "$p" "$l"
done
echo '@@PIP'
[ -x /var/xcesp/venv/bin/python ] && /var/xcesp/venv/bin/python -m pip list --format json 2>/dev/null
echo
echo '@@REPOS'
for f in /var/lib/apt/lists/*_Packages*; do
    [ -f "$f" ] || continue
    case "$f" in *debian.org_*|*ubuntu.com_*|*debian.net_*) continue ;; esac
    h=${f##*/}; h=${h%%_*}
    /usr/lib/apt/apt-helper cat-file "$f" 2>/dev/null \
        | awk -v h="$h" '/^Package:/{p=$2} /^Version:/{print h "\t" p "\t" $2}'
done
echo '@@VERSION'; cat /var/xcesp/mainsw/VERSION 2>/dev/null
echo '@@HASH'
for b in /usr/bin/xcespserver /usr/bin/xcespproc /usr/bin/xcespwdog /usr/bin/xcespcli \
         /usr/lib/xcesp/xcesp-ip /var/xcesp/mainsw/bin/*; do
    [ -f "$b" ] && sha512sum "$b"
done
echo '@@END'
'''


def run_collect(args):
    if args.mode == 'image':
        cmd = ['podman', 'run', '--rm', '--network=none', '--entrypoint', '/bin/sh',
               args.target, '-c', COLLECT]
    elif args.ssh:
        cmd = ['ssh'] + [o for opt in (args.ssh_opt or []) for o in ('-o', opt)] \
              + [args.ssh] + (['sudo', '-n'] if args.ssh_sudo else []) + ['sh', '-s']
    else:
        cmd = ['sh', '-s']
    out = subprocess.run(cmd, input=COLLECT if cmd[-1] == '-s' else None,
                         capture_output=True, text=True, check=True).stdout
    sec, cur = {}, None
    for line in out.splitlines():
        if line.startswith('@@'):
            cur = line[2:]
            sec[cur] = []
        elif cur:
            sec[cur].append(line)
    return sec


def image_info(image):
    out = subprocess.run(['podman', 'image', 'inspect', image], capture_output=True,
                         text=True, check=True).stdout
    i = json.loads(out)[0]
    return {'id': i.get('Id', ''), 'digest': i.get('Digest', ''),
            'arch': i.get('Architecture', ''), 'created': i.get('Created', '')}


def tarball_version(path):
    """Component versions from the XCESPKG tarball's VERSION file."""
    with tarfile.open(path) as t:
        for m in t.getmembers():
            if m.name.count('/') == 1 and m.name.endswith('/VERSION'):
                return t.extractfile(m).read().decode()
    return ''


def parse_components(text):
    comps = []
    for line in text.splitlines():
        m = re.match(r'^(xcesp[\w-]*)\s+(\d[\w.\-+~]*)\s*$', line)
        if m:
            comps.append((m.group(1), m.group(2)))
    return comps


def prop(name, value):
    return {'name': name, 'value': value}


def deb_members(path):
    """(name, bytes) of the members of a .deb (an ar archive)."""
    with open(path, 'rb') as f:
        if f.read(8) != b'!<arch>\n':
            raise ValueError(f'{path}: not an ar archive')
        while True:
            hdr = f.read(60)
            if len(hdr) < 60:
                return
            name = hdr[:16].decode().strip().rstrip('/')
            size = int(hdr[48:58].decode().strip())
            data = f.read(size)
            if size % 2:
                f.read(1)
            yield name, data


def deb_license(path, package):
    """License of the 'Files: *' paragraph of the package's machine-readable
    copyright file, as the host mode reads it from /usr/share/doc."""
    import io
    for name, data in deb_members(path):
        if not name.startswith('data.tar'):
            continue
        with tarfile.open(fileobj=io.BytesIO(data)) as t:
            for m in t.getmembers():
                # /usr/share/doc/<pkg> -> <other pkg> (linux-image-amd64): the
                # licence is the other package's, as on an installed system.
                if m.name.lstrip('./') == f'usr/share/doc/{package}' and m.issym():
                    return '@' + m.linkname.rsplit('/', 1)[-1]
                if m.name.lstrip('./') != f'usr/share/doc/{package}/copyright' or not m.isfile():
                    continue
                text = t.extractfile(m).read().decode('utf-8', 'replace')
                if 'copyright-format' not in text.split('\n', 1)[0]:
                    return ''
                files_star = False
                for line in text.splitlines():
                    if re.match(r'^Files:\s*\*\s*$', line):
                        files_star = True
                    elif files_star and line.startswith('License:'):
                        return line.split(':', 1)[1].strip()
                return ''
    return ''


def level_sbom(args):
    """SBOM of an OS patch level bundle (SEC-DEB13-NN): every .deb it ships,
    hashed and checked against the bundle's apt index, plus the CVEs the level
    fixes as CycloneDX vulnerabilities (state resolved, one entry per CVE,
    affecting the fixed package versions)."""
    import os
    import tempfile
    supplier = {'name': args.supplier}
    with tempfile.TemporaryDirectory() as tmp:
        with tarfile.open(args.target) as t:
            t.extractall(tmp, filter='data')
        top = os.path.join(tmp, os.listdir(tmp)[0])
        patches = json.load(open(os.path.join(top, 'PATCHES.json')))
        repo = os.path.join(top, 'repo')
        index = {}
        for stanza in open(os.path.join(repo, 'Packages')).read().split('\n\n'):
            fields = dict(re.findall(r'^([\w-]+): (.*)$', stanza, re.M))
            if 'Package' in fields:
                index[fields['Package']] = fields
        distro = f"debian-{patches['debian']}"
        root_ref = f'{args.deliverable}@{args.version}'
        components, refs, by_pkg = [], [], {}
        for p in patches['packages']:
            name, ver = p['package'], p['version']
            fields = index.get(name)
            if not fields or fields['Version'] != ver:
                sys.exit(f'{name} {ver}: not in the bundle apt index')
            deb = os.path.join(repo, fields['Filename'])
            blob = open(deb, 'rb').read()
            sha256 = hashlib.sha256(blob).hexdigest()
            if sha256 != fields['SHA256']:
                sys.exit(f'{deb}: SHA-256 differs from the apt index')
            arch = fields['Architecture']
            purl = f'pkg:deb/debian/{name}@{ver}?arch={arch}&distro={distro}'
            c = {'type': 'library', 'bom-ref': purl, 'name': name, 'version': ver,
                 'purl': purl, 'supplier': {'name': fields.get('Maintainer', 'debian')},
                 'hashes': [{'alg': 'SHA-256', 'content': sha256},
                            {'alg': 'SHA-512', 'content': hashlib.sha512(blob).hexdigest()}],
                 'properties': [prop('deb:source', p.get('source') or name),
                                prop('deb:source_version', p.get('source_version') or ver),
                                prop('xcesp:origin', 'debian'),
                                prop('xcesp:debian-archive', p.get('origin', '')),
                                prop('xcesp:replaces-baseline-version', p.get('baseline') or ''),
                                prop('xcesp:file', os.path.basename(deb))]}
            if fields.get('Homepage'):
                c['externalReferences'] = [{'type': 'website', 'url': fields['Homepage']}]
            lic = deb_license(deb, name)
            if lic.startswith('@'):
                c['_doclink'], lic = lic[1:], ''
            if lic:
                c['licenses'] = [{'license': {'name': lic}}]
            components.append(c)
            refs.append(purl)
            by_pkg[name] = (purl, p.get('cves') or [])
        lic_of = {c['name']: c['licenses'] for c in components if 'licenses' in c}
        for c in components:
            link = c.pop('_doclink', None)
            if link and link in lic_of:
                c['licenses'] = lic_of[link]
        if len(index) != len(components):
            extra = sorted(set(index) - set(by_pkg))
            sys.exit(f'bundle has packages missing from PATCHES.json: {extra}')

    cves = {}
    for purl, ids in by_pkg.values():
        for cve in ids:
            cves.setdefault(cve, []).append(purl)
    vulns = [{'bom-ref': f'vuln-{cve}', 'id': cve,
              'source': {'name': 'Debian Security Tracker',
                         'url': f'https://security-tracker.debian.org/tracker/{cve}'},
              'analysis': {'state': 'resolved',
                           'detail': f'Fixed by OS patch level {args.version}: the listed '
                                     'package versions contain the Debian fix.'},
              'affects': [{'ref': r} for r in sorted(set(affected))]}
             for cve, affected in sorted(cves.items())]

    bundle = open(args.target, 'rb').read()
    meta_comp = {'type': 'file', 'bom-ref': root_ref, 'name': args.deliverable,
                 'version': args.version, 'supplier': supplier,
                 'hashes': [{'alg': 'SHA-256', 'content': hashlib.sha256(bundle).hexdigest()},
                            {'alg': 'SHA-512', 'content': hashlib.sha512(bundle).hexdigest()}],
                 'properties': [prop('xcesp:distro', distro),
                                prop('xcesp:kind', 'os-patch'),
                                prop('xcesp:file', os.path.basename(args.target)),
                                prop('xcesp:baseline', patches.get('baseline', '')),
                                prop('xcesp:supersedes', patches.get('supersedes') or '')]}
    bom = {
        'bomFormat': 'CycloneDX', 'specVersion': '1.6',
        'serialNumber': f'urn:uuid:{uuid.uuid4()}', 'version': 1,
        'metadata': {
            'timestamp': datetime.datetime.now(datetime.timezone.utc)
                         .strftime('%Y-%m-%dT%H:%M:%SZ'),
            'lifecycles': [{'phase': 'build'}],
            'tools': {'components': [{'type': 'application', 'name': 'xcesp-sbom.py',
                                      'supplier': supplier}]},
            'manufacturer': supplier, 'supplier': supplier,
            'component': meta_comp,
        },
        'components': components,
        'dependencies': [{'ref': root_ref, 'dependsOn': refs}],
        'vulnerabilities': vulns,
    }
    with open(args.output, 'w') as f:
        json.dump(bom, f, indent=1)
    nlic = sum(1 for c in components if 'licenses' in c)
    print(f'{args.output}: {len(components)} packages ({nlic} with a licence), '
          f'{len(vulns)} CVEs resolved', file=sys.stderr)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('mode', choices=['image', 'host', 'level'])
    ap.add_argument('target', nargs='?',
                    help='image reference (image mode) or patch level bundle .tgz (level mode)')
    ap.add_argument('--ssh', help='user@host to collect from (host mode)')
    ap.add_argument('--ssh-sudo', action='store_true',
                    help='collect as root (sudo -n) on the ssh target: the XCESP venv is not\n'
                         'readable by other users')
    ap.add_argument('--ssh-opt', action='append', metavar='OPT',
                    help='ssh -o option, repeatable (e.g. Port=2222)')
    ap.add_argument('--deliverable', required=True,
                    help='e.g. xcesp-x86_64, xcesp-modem-arm64, xcesp-installer-amd64')
    ap.add_argument('--version', required=True, help='deliverable version, e.g. 1.0.9-s1')
    ap.add_argument('--tarball', help='XCESPKG tarball the target was built from')
    ap.add_argument('--npm-lock', help='xcespweb frontend package-lock.json')
    ap.add_argument('--supplier', default='XCESP',
                    help='manufacturer name written as supplier of XCESP components')
    ap.add_argument('--origin', action='append', metavar='LABEL=PKG,PKG',
                    help='packages from a third-party repo, when the target has no apt '
                         'index for it (e.g. frrouting=frr,frr-pythontools,libyang3)')
    ap.add_argument('-o', '--output', required=True)
    args = ap.parse_args()
    if args.mode in ('image', 'level') and not args.target:
        ap.error(f'{args.mode} mode needs a target')
    if args.mode == 'level':
        return level_sbom(args)

    sec = run_collect(args)
    osr = dict(l.split('=', 1) for l in sec.get('OS', []) if '=' in l)
    osr = {k: v.strip('"') for k, v in osr.items()}
    distro_id = osr.get('ID', 'debian')                     # debian | ubuntu
    distro = f"{distro_id}-{osr.get('VERSION_ID', '')}"
    licenses = dict(l.split('\t', 1) for l in sec.get('LICENSES', []) if '\t' in l)
    supplier = {'name': args.supplier}

    root_ref = f'{args.deliverable}@{args.version}'
    components, refs = [], []

    def add(c):
        if c['bom-ref'] in refs:        # bom-ref must be unique (nested npm copies)
            return
        components.append(c)
        refs.append(c['bom-ref'])

    # XCESP's own components (versions from the tarball VERSION file when
    # given, else from the installed copy).
    vtext = tarball_version(args.tarball) if args.tarball else '\n'.join(sec.get('VERSION', []))
    hashes = {}
    for l in sec.get('HASH', []):
        h, _, path = l.partition('  ')
        hashes.setdefault(path.rsplit('/', 1)[-1], (h, path))
    for name, ver in parse_components(vtext):
        c = {'type': 'application' if name in ('xcespserver', 'xcespproc', 'xcespwdog',
                                                  'xcespcli', 'xcespweb', 'xcesp-l2tpv3d')
             else 'library',
             'bom-ref': f'pkg:generic/xcesp/{name}@{ver}', 'name': name, 'version': ver,
             'supplier': supplier, 'purl': f'pkg:generic/xcesp/{name}@{ver}',
             'properties': [prop('xcesp:origin', 'xcesp')]}
        if name in hashes:
            c['hashes'] = [{'alg': 'SHA-512', 'content': hashes[name][0]}]
            c['properties'].append(prop('xcesp:installed-path', hashes[name][1]))
        add(c)
    if 'xcesp-ip' in hashes:
        h, path = hashes['xcesp-ip']
        m = re.search(r'XCESPKG\s+(\S+)', vtext)     # built by xcesppkg itself
        kv = m.group(1) if m else args.version
        add({'type': 'application', 'bom-ref': f'pkg:generic/xcesp/xcesp-ip@{kv}',
             'name': 'xcesp-ip', 'version': kv, 'supplier': supplier,
             'purl': f'pkg:generic/xcesp/xcesp-ip@{kv}',
             'hashes': [{'alg': 'SHA-512', 'content': h}],
             'properties': [prop('xcesp:origin', 'xcesp'), prop('xcesp:installed-path', path)]})
    if any(n == 'xcesp-on-pw' for n, _ in parse_components(vtext)):
        add({'type': 'library', 'bom-ref': 'pkg:generic/fec.c', 'name': 'fec.c',
             'description': 'Reed-Solomon FEC (L. Rizzo, A. Knaff), compiled into xcespproc',
             'licenses': [{'license': {'name': 'BSD-style (see licenses/fec.c-LICENSE)'}}],
             'purl': 'pkg:generic/fec.c',
             'properties': [prop('xcesp:origin', 'vendored-source'),
                            prop('xcesp:linked-into', 'xcespproc')]})

    # Third-party code linked statically into the binaries, from the VERSION
    # file's "Built with" section (scripts/xcesp-buildinfo, 1.0.10+).
    bos = re.search(r'^build OS\s+(\S+)\s+(\S*)', vtext, re.M)
    bos_id, bos_ver = (bos.group(1), bos.group(2)) if bos else ('', '')
    for m in re.finditer(r'^(\S+\.a)\s+(\S+)\s+(\S+)\s+\((rpm|deb), static\)', vtext, re.M):
        archive, pkg, ver, kind = m.groups()
        ns = bos_id or ('fedora' if kind == 'rpm' else 'debian')
        q = f'?distro={bos_id}-{bos_ver}' if bos_id else ''
        purl = f'pkg:{kind}/{ns}/{pkg}@{ver}{q}'
        add({'type': 'library', 'bom-ref': purl, 'name': pkg, 'version': ver, 'purl': purl,
             'description': f'{archive}, statically linked into xcespserver and xcespcli',
             'properties': [prop('xcesp:origin', 'static-build'),
                            prop('xcesp:linked-into', 'xcespserver,xcespcli'),
                            prop('xcesp:build-os', f'{bos_id} {bos_ver}'.strip())]})

    # OS packages.  A package whose installed version comes from a
    # third-party apt repository (FRR from deb.frrouting.org, with libyang)
    # gets that repository as origin and purl namespace, so nobody checks
    # it against the distribution's security tracker.  Source: the repo's
    # apt index when the target kept it, else --origin.
    third = {}
    for l in sec.get('REPOS', []):
        f = l.split('\t')
        if len(f) == 3:
            third[(f[1], f[2])] = 'frrouting' if 'frrouting' in f[0] else f[0]
    omap = {}
    for o in args.origin or []:
        label, _, pkgs = o.partition('=')
        for p in pkgs.split(','):
            omap[p.strip()] = label
    for l in sec.get('DPKG', []):
        f = l.split('\t')
        if len(f) < 6 or not f[0]:
            continue
        name, ver, arch, src, srcver, maint = f[:6]
        origin = third.get((name, ver)) or omap.get(name) or distro_id
        purl = f'pkg:deb/{origin}/{name}@{ver}?arch={arch}&distro={distro}'
        c = {'type': 'library', 'bom-ref': purl, 'name': name, 'version': ver, 'purl': purl,
             'supplier': {'name': maint or distro_id},
             'properties': [prop('deb:source', src or name),
                            prop('deb:source_version', srcver or ver),
                            prop('xcesp:origin', origin)]}
        if name in licenses:
            c['licenses'] = [{'license': {'name': licenses[name]}}]
        add(c)

    # Python venv.
    pip_txt = '\n'.join(sec.get('PIP', [])).strip()
    xcesp_wheels = {'xcesppy', 'xcespweb', 'xcesp-l2tpv3d', 'xcesp_l2tpv3d'}
    for p in (json.loads(pip_txt) if pip_txt else []):
        n = p['name'].lower().replace('_', '-')
        if n in xcesp_wheels:
            continue
        purl = f"pkg:pypi/{n}@{p['version']}"
        add({'type': 'library', 'bom-ref': purl, 'name': n, 'version': p['version'],
             'purl': purl, 'properties': [prop('xcesp:origin', 'pypi'),
                                          prop('xcesp:installed-path', '/var/xcesp/venv')]})

    # Web interface npm dependencies (bundled into web/dist by vite).
    if args.npm_lock:
        lock = json.load(open(args.npm_lock))
        for path, p in sorted(lock.get('packages', {}).items()):
            if not path or p.get('dev') or 'version' not in p:
                continue
            n = path.split('node_modules/')[-1]
            purl = f"pkg:npm/{n.replace('@', '%40')}@{p['version']}"
            c = {'type': 'library', 'bom-ref': purl, 'name': n, 'version': p['version'],
                 'purl': purl, 'properties': [prop('xcesp:origin', 'npm'),
                                              prop('xcesp:bundled-into', 'xcespweb web/dist')]}
            if p.get('license'):
                c['licenses'] = [{'license': {'name': p['license']}}]
            if p.get('integrity', '').startswith('sha512-'):
                c['hashes'] = [{'alg': 'SHA-512', 'content':
                                base64.b64decode(p['integrity'][7:]).hex()}]
            add(c)

    meta_comp = {'type': 'container' if args.mode == 'image' else 'operating-system',
                 'bom-ref': root_ref, 'name': args.deliverable, 'version': args.version,
                 'supplier': supplier,
                 'properties': [prop('xcesp:distro', distro)]}
    if args.mode == 'image':
        ii = image_info(args.target)
        meta_comp['properties'] += [prop('oci:image-id', ii['id']),
                                    prop('oci:arch', ii['arch']),
                                    prop('oci:created', ii['created'])]
        if ii['id']:
            meta_comp['hashes'] = [{'alg': 'SHA-256', 'content': ii['id'].split(':')[-1]}]
    if args.tarball:
        h = hashlib.sha512(open(args.tarball, 'rb').read()).hexdigest()
        meta_comp['properties'].append(prop('xcesp:built-from', args.tarball.rsplit('/', 1)[-1]))
        meta_comp['properties'].append(prop('xcesp:built-from-sha512', h))

    bom = {
        'bomFormat': 'CycloneDX', 'specVersion': '1.6',
        'serialNumber': f'urn:uuid:{uuid.uuid4()}', 'version': 1,
        'metadata': {
            'timestamp': datetime.datetime.now(datetime.timezone.utc)
                         .strftime('%Y-%m-%dT%H:%M:%SZ'),
            'lifecycles': [{'phase': 'build'}],
            'tools': {'components': [{'type': 'application', 'name': 'xcesp-sbom.py',
                                      'supplier': supplier}]},
            'manufacturer': supplier, 'supplier': supplier,
            'component': meta_comp,
        },
        'components': components,
        'dependencies': [{'ref': root_ref, 'dependsOn': refs}],
    }
    with open(args.output, 'w') as f:
        json.dump(bom, f, indent=1)
    kinds = {}
    for c in components:
        o = next((p['value'] for p in c.get('properties', []) if p['name'] == 'xcesp:origin'), '?')
        kinds[o] = kinds.get(o, 0) + 1
    print(f'{args.output}: {len(components)} components {kinds}', file=sys.stderr)


if __name__ == '__main__':
    main()
