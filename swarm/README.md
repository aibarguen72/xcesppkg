# xcesp-swarm — swarms of XCESP containers (xNMS lab)

`xcesp-swarm.sh` launches, monitors and stops swarms of N XCESP devices
built from the generic container image (`../container`, `xcesp:<version>`).
Several swarms run side by side on one host and are fully independent. On
XNMS1 there are two: one for preproduction testing, one that replicates the
field network.

```
                         host (xNMS)  ── uplink ── internet
                              │ 10.201.0.1 (NAT)
   swarm "preprod" ─ mgmt  ───┼──────────────┬──────────────┐   xs1m
                          eth0│          eth0│          eth0│
                        preprod-001    preprod-002  ...  preprod-N
                          eth1│ eth2     eth1│ eth2     eth1│ eth2
                 net1 ────────┴──┼───────────┴──┼───────────┘ │       xs1n1 (internal L2)
                 net2 ───────────┴──────────────┴─────────────┘       xs1n2 (internal L2)

   swarm "replica" (id 2): same layout on 10.202.0.0/16, bridges xs2m, xs2n1, xs2n2
```

| Network | Inside | Addressing | Reach |
|---|---|---|---|
| `mgmt` | `eth0` | fixed: device *i* = subnet + 10 + *i*; host = first address | host, other devices, internet (NAT) |
| `net1`, `net2`, … | `eth1`, `eth2`, … | none from podman. The XCESP configuration sets them | devices of the same swarm only (L2) |
| `l001`, `l002`, … (`LINKS`) | the name in `LINKS` | none from podman | the two ends of the link only |

Each device has a fixed hostname (`<swarm>-NNN`), mgmt IP and MAC
(`02:58:<swarm id>:<net>:<device hi>:<device lo>`; `<net>` = `00` mgmt, `01`.. traffic networks, `81`.. link ends), plus its own state directory. Licences
and the xNMS inventory therefore survive container re-creation.

## Setup (once, as root)

```
podman load -i xcesp-1.0.1-x86_64.tar
./xcesp-swarm.sh install                     # /usr/local/sbin/xcesp-swarm + xcesp-swarm@.service
xcesp-swarm preflight                        # sysctls for hundreds of containers
xcesp-swarm init preprod --id 1 --nodes 20
xcesp-swarm init replica --id 2 --nodes 150 --memory 1g
```

`init` writes `/etc/xcesp-swarm/<swarm>.conf`. Edit it there to change the
subnet, the traffic networks, the image or the limits.

## Run

```
xcesp-swarm up preprod                 # networks + devices 1..N (8 in parallel)
xcesp-swarm status preprod             # device, health, mgmt IP, CLI, CPU, mem
xcesp-swarm monitor preprod            # live view, problems only (--all: every device)
xcesp-swarm health preprod             # exit 0 = all up (cron / Nagios / CI)
xcesp-swarm scale preprod 40           # grow or shrink (state of removed devices kept)
xcesp-swarm scale preprod +1 --fresh --wait --json   # one new device at the end, wait until up
xcesp-swarm cli preprod 7              # xcespcli on preprod-007
xcesp-swarm reset preprod 7 [--soft]   # back to the seed, wait until up
xcesp-swarm recreate preprod 7|all     # apply changed networks / LINKS / ports (state kept)
xcesp-swarm upgrade preprod --image xcesp:1.1.1 [--devices 1,5|3-6|all] --json
                                       # devices to another image, one at a time, state kept
xcesp-swarm exec preprod all -- head -1 /var/xcesp/mainsw/VERSION
xcesp-swarm down preprod               # stop everything, keep containers + state
xcesp-swarm destroy preprod [--purge]  # remove containers + networks [+ state]
systemctl enable --now xcesp-swarm@replica   # up at boot, down at shutdown
```

Health per device:

| Health | Meaning |
|---|---|
| `up` | running, and CLI port 9900 and SSH port 22 accept on the mgmt IP (CLI only for images without sshd, before 1.1.1-dev1) |
| `starting` | running, CLI or SSH not answering yet (normal for a few seconds after start) |
| `stopped` | the container exists but is not running |
| `missing` | the container has not been created |
| `extra` | a device above `NODES` |

`monitor` writes every health change to `<state>/monitor.log`.

## Point-to-point links and port names (`LINKS`, `ports`)

```
xcesp-swarm init replica --id 2 --nodes 3 --nets "net1" \
    --links "001:eth3-002:eth3 002:eth4-003:eth3"
```

Each `LINKS` entry `<dev>:<if>-<dev>:<if>` is a link with its own 2-port
internal bridge (`xs<id>l<n>`): link *n*, in `LINKS` order, is the network
`l001`, `l002`, …. Only append to `LINKS`: removing or reordering entries
renumbers the links.

To give a device the field node's Linux interface names, put a `ports` file
in its seed directory (`<seed>/<swarm>-NNN/ports`, or `<seed>/default/ports`
for all devices):

```
# <network-or-link> <linux-name>
net1 enp3s0
l002 p2p9
```

The key is a traffic network, a link (`l002`) or the default name (`eth3`,
needed when both ends of one link are on the same device). Names are 1–15
characters of `A-Z a-z 0-9 _ . -`, not `eth0` or `lo`. The file is not
copied into the device's configuration, and a device directory holding only
`ports` still takes its configuration from `default/`.

Interfaces are fixed when a device's container is created. After changing
`TRAFFIC_NETS`, `LINKS` or a ports file, `up` names the devices whose
networks differ; `xcesp-swarm recreate <swarm> <dev>|all` re-creates them
(state kept). After editing only a ports file, re-create that device.

## Inventory for xNMS

`up` and `scale` write `/var/lib/xcesp-swarm/<swarm>/inventory.csv`,
`inventory.json` and `hosts` (append the last one to `/etc/hosts` for names).
`xcesp-swarm inventory <swarm> --format json` prints the same data.
`inventory.json` follows `XNMS-INTERFACE.md` §5 (`schema_version` 1):
per device the image and XCESP version it runs, mgmt IP and MAC, SSH and
CLI ports, SSH host key fingerprints (from `<state>/<device>/lib/ssh`, once
the device has started) and its interfaces with their final names; per link
network its two `ends` (device and interface).

## SSH and licences

Images from 1.1.1-dev1 run sshd on all addresses. Each device makes its
host keys on the first start in `<state>/<device>/lib/ssh/` and keeps them
(they change only with `destroy --purge`). Accounts are not swarm magic:
they come from the device configuration (`management aaa` users,
`public-key`, `sshd-integration true`), usually from the seed.

`LICENSE_ENFORCE` (definition, default `false`) is written into
`[SERVER] LICENSE_ENFORCE` of each device's `xcespserver.ini` when the
device is created. With `false` a device accepts any configuration
regardless of licences (xNMS test system).

## Initial configuration per device (`--seed`, `--seed-dir`)

A seed is a directory. `SEED=<name>` (`init --seed <name>`) uses
`/etc/xcesp-swarm/seeds/<name>/` (root-owned, set up once per host);
`SEED_DIR=<dir>` (`--seed-dir`) any directory. On a device's first start,
if `<seed>/<swarm>-NNN/` exists (or else
`<seed>/default/`), its files are copied into the device's cfg directory on
top of the image defaults, with these placeholders replaced:

| Placeholder | Value |
|---|---|
| `@HOST@` | device hostname |
| `@NODE@` | device number, 3 digits |
| `@INDEX@` | device number |
| `@MGMT_IP@`, `@MGMT_PREFIX@`, `@MGMT_GW@` | mgmt addressing |
| `@SWARM@` | swarm name |

For the replica swarm this is how the field configurations, such as an
`xcespserver.conf` per device, are loaded. A device whose cfg directory is
not empty is not seeded again.

**Twin seed for xNMS** (`/etc/xcesp-swarm/seeds/twin/default/xcespserver.conf`):
the xNMS user with its public key, so every twin is reachable by xNMS from
its first start and after each `reset`:

```
management
  aaa
    sshd-integration
    user xnms
      role 1
      public-key xnms1
        key ssh-ed25519 AAAAC3Nza... xnms@xnms1
      !
    !
  !
!
```

When the xNMS key changes, update the seed and reset the twins.

## Secrets key (`FLEET_KEY`, `secrets-key`)

Devices that share a secrets key read each other's encrypted secrets
(`${enc:v2:<key-id>:…}`; XNMS-INTERFACE §6.5). One key file per fleet,
root-only:

```
install -d -m 0700 /etc/xcesp-swarm/keys
openssl rand -hex 32 > /etc/xcesp-swarm/keys/xnms1.key   # or: echo PASS (lab key)
chmod 600 /etc/xcesp-swarm/keys/xnms1.key
xcesp-swarm init twins --id 2 --fleet-key xnms1 ...      # or FLEET_KEY="xnms1" in the .conf
xcesp-swarm secrets-key twins --json                     # existing devices, state kept
```

A device gets `<seed>/<device>/fleet.key`, else `<seed>/default/fleet.key`,
else the swarm's `FLEET_KEY`. New devices and `reset` install it at start;
`reset --soft` installs it before the seed config; `restart`, `recreate` and
`up` of existing devices keep their key. Sandboxes take `SANDBOX_FLEET_KEY`
from `delegate.conf`. `show` prints the key id, never the key.

## Reset a device (`reset`)

```
xcesp-swarm reset twins 7 --json          # container path, ~17-19 s
xcesp-swarm reset twins 7 --soft --json   # in place, ~1 s
{"device":"twins-007","result":"up","seconds":1.1,"mode":"soft"}
```

`reset` brings a device back to its seed (`XNMS-INTERFACE.md` §3). It
stops the device, wipes `cfg/` and the config-derived state in `lib/`,
restores the image defaults, seeds it (the swarm's seed, or
`--seed <name>` from `/etc/xcesp-swarm/seeds/`), starts it and waits until
CLI and SSH answer and the seed's users and keys are applied
(`--timeout`, default 180 s). Kept: the container, hostname, mgmt IP, MACs,
SSH host keys, `instance-machine-id`, `dsk/` and `log/` (the reset is
logged in `log/xcesp-swarm-reset.log`). Exit status 0 only when the device
is up.

`--soft` keeps the device running: the seed's `xcespserver.conf` becomes
the running config (`xcespcli --replace-config -`, `save`, then
`system activate`, so the seed's users and keys are in effect). Only
`xcespserver.conf`: seed ini files need the container path. When the soft
path cannot be used (device not up, empty seed config, rejected commit, an
image before `--replace-config`), `reset` warns and uses the container path
(`"mode":"hard"`). A timer-commit left pending by an earlier job is
confirmed first, so it cannot refuse the `save` or fire a light restart
later.

## Delegation to xNMS (`xcesp-swarm-delegate`)

`install` also installs `/usr/local/sbin/xcesp-swarm-delegate`, the sudoers
rule `%xnms ALL=(root) NOPASSWD: /usr/local/sbin/xcesp-swarm-delegate` and
`/etc/xcesp-swarm/delegate.conf` (kept when it exists; a new one delegates
nothing). Name the swarms xNMS may use, never the preprod swarm:

```
groupadd -f xnms && usermod -aG xnms xnms
sed -i 's/^DELEGATE_SWARMS=.*/DELEGATE_SWARMS="twins"/' /etc/xcesp-swarm/delegate.conf
sudo -u xnms sudo xcesp-swarm-delegate reset twins 7 --soft --json
```

Delegated: `status`, `health`, `inventory`, `list` (delegated swarms only),
`show`, `reset`, `restart <swarm> <dev>` and `secrets-key`. Never delegated: `exec`,
`shell`, `log`, `install`, `init`, `up`, `down`, `destroy`, `scale` to an
absolute count (a shell in a privileged device is root on the host). Every
argument is checked; a refused call exits 2.

Relative scaling (`XNMS-INTERFACE.md` §3.3) is delegated only for the swarms
in `SCALE_SWARMS`, and only with `SCALE_MAX_NODES` set:

```
sed -i 's/^SCALE_SWARMS=.*/SCALE_SWARMS="preprod twins"/' /etc/xcesp-swarm/delegate.conf
sudo -u xnms sudo -n xcesp-swarm-delegate scale preprod +1 --json   # fresh device, waits until up
sudo -u xnms sudo -n xcesp-swarm-delegate scale preprod -1 --json   # highest device, state deleted
```

`SCALE_MAX_STEP` (default 1) allows larger steps; they need `--expect <nodes>`.
An existing `delegate.conf` gets no `SCALE_*` keys from `install`: add them.

## Sandboxes for xNMS (`sandbox`)

With `SANDBOX_SEED_ROOT` set in `/etc/xcesp-swarm/delegate.conf`, group
xnms creates and destroys swarms named `sbx-<name>` through the delegate
(`XNMS-INTERFACE.md` §3.2):

```
sudo -n /usr/local/sbin/xcesp-swarm-delegate sandbox create sbx-lab1 \
     --nodes 3 --image xcesp:1.1.1-dev5 --seed-dir /var/lib/xnms/sandboxes/t1/lab1 \
     --nets "net1" --links "001:eth2-002:eth2"
sudo -n /usr/local/sbin/xcesp-swarm-delegate sandbox destroy sbx-lab1
```

Limits come from the same file (`SANDBOX_IDS`, `SANDBOX_MAX_NODES`,
`SANDBOX_MAX_TOTAL`). The seed files are read as the calling user, only
`xcespserver.conf` and `ports` (per device or `default/`), and copied to
`/etc/xcesp-swarm/sandbox-seeds/<name>/`.

## State

`/var/lib/xcesp-swarm/<swarm>/<swarm>-NNN/{cfg,lib,dsk,log}` has the same
layout as `xcesp-ctr.sh`, see `../container/README.md`.

## Limits and notes

* Run as root. Rootless podman works, but the host cannot reach the mgmt
  bridge, so xNMS could not manage the devices.
* At most 999 devices per swarm and swarm IDs 1–55 (default mgmt
  subnet `10.<200+id>.0.0/16`, 10.201–10.255). A `/16` holds them all.
* Linux bridges do not forward link-local multicast (STP, LACP, LLDP) on
  net1/net2 by default. If a test needs them, set
  `/sys/class/net/xs<id>n<k>/bridge/group_fwd_mask`.
* Software upgrade: `podman load -i` the new image, then
  `xcesp-swarm upgrade <swarm> --image xcesp:<tag>` (all devices, one at a
  time, state kept; the image becomes the swarm's `IMAGE`) or
  `--devices <list>` for a rehearsal on some devices (they keep their own
  image, `<state>/image`, across recreate / up / reset). Delegated to group
  `xnms` for the swarms in `UPGRADE_SWARMS` (`delegate.conf`).
  XNMS-INTERFACE.md §3.4.
* Images (1.2.1-dev2): `xcesp-swarm images [--json]` lists the loaded
  `xcesp:<tag>` images with their XCESP version and which swarms/devices use
  them; `xcesp-swarm image load <tar> --sha256 <hex>` loads an image only when
  the hash matches (take it from the signed release `MANIFEST.json`,
  `ctr-x86_64`) and it is one `xcesp:<tag>` image; `image remove <tag>` is
  refused while the image is in use. `images` is always delegated; load and
  remove only with `IMAGE_LOAD_ROOT` set in `delegate.conf` (the tar must lie
  below it). XNMS-INTERFACE.md §3.5.
