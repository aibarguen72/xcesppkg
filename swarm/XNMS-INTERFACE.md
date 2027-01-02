# XCESP ↔ xNMS interface agreement (version 4.11.0, 2027-01-02)

Answers to the xNMS requests of 2026-11-25, and the contract both projects
build against. XCESP owns this file (`xcesppkg/swarm/` on branch `next`).
Changes to it are agreed between the two projects first.

**Changes in version 2** (answers to the xNMS review of draft 1):
public keys move up to step 3 (§1, §8). The SSH change sequence is defined:
merge without committing, `--timer-commit`, `--check`, `confirm`/`save`
through `-c`, all-or-nothing, and error lines with a line number or config
path (§2). Delegating to user `xnms` (§3.1). Timings measured (§3). How
field configs with E1/T1, serial or SFP are handled (§4.1). Per-device
`image` in the inventory (§5). Version fidelity of twins and seeding from a
backup (§6). New delivery order (§8). Decisions taken and still open (§9).

**Changes in version 2.1** (xNMS cleanup): xNMS does not manage 1.0.x
nodes (§0), so 1.0.x twins and `twin-cli` are dropped (§3.1, §6.1). The
`ERROR:` line format falls under a stability rule (§2.1). Answers and
version 3 items for the five open points (§9).

**Changes in version 2.2** (xNMS accepted 2.1): exit status 4 in the §2
table; `show status server <key>` with value-only output and a stability
rule for the status keys xNMS reads (§2.2); the xNMS public key in the twin
seed (§3.1).

**Changes in version 2.3** (xNMS request of 2026-11-26, owner-approved):
stable key `server/sw/main/release`, the bare platform version, so xNMS
can refuse nodes below 1.1.1 without parsing human output (§2.2).

**Changes in version 2.4** (owner-approved 2026-11-29, for xNMS review: delivery steps 6 and 7
built on `next`): `reset` as built, with measured times, `--timeout`
default 180 s and an additive `mode` field in the `--json` line (§3).
`--replace-config` takes the file **exactly** (also nested attributes and
children it leaves out go), role 1 only; `reset --soft` falls back to the
container path when it cannot be used (§3). The delegate as built, with
`delegate.conf` read and not sourced, and `list` showing only delegated
swarms (§3.1).

**Changes in version 2.4.1** (answers to the xNMS review of 2.4, no
interface change except Q3): exit statuses of `--replace-config` refusals
and of `reset` failures, the lock wait, what `--soft` keeps in `lib/` (§3).
`reset --soft` now ends a timer-commit left pending by an earlier job
instead of falling back to the container path (§3, xcesp-swarm on `next`
after 1.1.1-dev3). The exact delegate argv and output, and who can read
`inventory.json` (§3.1). A server-side guard against removing the
caller's own access is a version 3 point (§9). Release references updated.

**Changes in version 2.5** (owner-approved 2026-11-30, for xNMS review: delivery step
8 built on `next`): ports files and point-to-point `LINKS` as built (§4).
The inventory gains `ends` on link networks (additive, `schema_version`
stays 1) (§5). New `xcesp-swarm recreate` to apply changed networks,
links or ports files to existing devices; not delegated (§3.1, §4).

**Changes in version 2.5.1** (xNMS review of 2.5, text only): the exact
6-octet MAC layout (§4), the §5 example lists every interface of
replica-001, and `license-auth mac-device` is the one config item that
reads a Linux device (§4.1).

**Changes in version 2.6** (owner-approved 2026-11-30, for xNMS review): the list of
config items that can cut management reachability (§9 point 4), published
as `swarm/mgmt-impact.json`, generated from the schema (§4.2). Additive;
planned for "version 3", delivered as 2.6.

**Changes in version 2.6.1** (xNMS review of 2.6, text only): the §2.1
`<config-path>` example had no `vrf` level; the real paths have one, and
an error path may end with an attribute name (§2.1). §4.2: creating or
deleting a matching node counts as touching an entry; entries are matched
as a union, one path can carry several reasons.

**Changes in version 2.7** (owner-approved 2026-11-30, for xNMS review): how changes
of users, SSH keys and AAA take effect, `system activate`, and the fix of
the timer-commit rollback that left the unconfirmed keys in sshd (§2.3,
xcespserver 1.1.1-dev3, xcesppkg 1.1.1-dev5).

**Changes in version 2.7.1** (xNMS question, fix): `reset --soft` also
runs `system activate`, so the seed's users and keys are in effect when it
returns, as with the container path (§3). Before (xcesppkg 1.1.1-dev5 and
earlier checkouts), sshd stayed on the keys of the previous job.

**Changes in version 2.8** (owner-approved 2026-11-30, for xNMS review; built on
`next`, tested on XNMS1 by xNMS): sandbox swarms that group `xnms` creates and
destroys through the delegate (§3.2, xNMS phase 3b). Swarm names may
contain `-` (max 24). `xcesp-swarm init` checks every argument before it
writes a definition. Instance names refuse shell metacharacters
(xcespconfig 1.1.1-dev1, ikata-agents#85; §2.1).

**Changes in version 3.0** (owner decision 2026-12-03; built on `next`, xcesppkg
1.1.1-dev13; **incompatible**): a merge file deletes with `delete`, exactly as
interactive config mode: `delete <type> [<instance>]` (top level or inside the
parent block) and `delete <attr>`. `no` only turns a boolean attribute off. A
`no` line that would delete something (a node, a non-boolean attribute, a
top-level line) is **refused** with `ERROR: <source>:<line>: '<line>' in <path>:
'no' only turns a boolean attribute off; use 'delete ...' ...` and nothing is
applied (exit 1). No transition period. `--replace-config` also refuses a
top-level `delete` line (§2.1, §2.1.1). Key rotation: `delete public-key <old>`
(§1).

**Changes in version 2.9** (owner-approved 2026-12-03, xNMS request; built on
`next`, xcesppkg 1.1.1-dev12): xNMS can reach a node's web interface (xcespweb)
through SSH forwarding as user `xnms`, only to the web port in effect (§1.1).
xcespweb accepts a proxy prefix in `X-Forwarded-Prefix` (§1.1). New status
keys `server/web/*` give the web interface in effect and whether a committed
change waits for a reboot light (§2.2).

**Changes in version 4.0** (owner decision 2026-12-08; built on `next`, xcesppkg
1.1.1-dev16; **incompatible for the web proxy**): the web interface serves
**HTTPS** and requires a **login** with a node's `management aaa` user. The
xNMS proxy speaks TLS to the forward target and checks the node's
certificate against the new status key `server/web/certificate-fingerprint`.
The xNMS user logs in through the proxy on the node's own login page
(option 1 of the owner's choice); the proxy passes the session cookie
through. The node's role decides what the user may do (role 4: no tdmtest
actions, no recordings). New status keys `server/web/{https,login,
certificate,certificate-fingerprint,certificate-expiry,session-timeout}`
(§2.2). Proxy rules and limits in §1.1. Images `xcesp:1.1.1-dev15` and
earlier keep plain HTTP without login.

**Changes in version 4.0.1** (answers to the xNMS review of 4.0, text only):
the forwarded headers include `Content-Length` and the GET request headers;
HTTP/1.0 with `Content-Length` works; request bodies are limited to 1 MiB
(`413`); `xcesp_session` is the only cookie xcespweb reads or sets; what
`management web login false` means for sandbox nodes; how an absent
`server/web/*` key reads, and the exit status of a failed status read
(xcespcli 1.1.1-dev8) (§1.1, §2.2).

**Changes in version 4.1** (xNMS request of 2026-12-08, owner-approved;
built on `next`, xcespcli 1.1.1-dev8, ships in the xcesppkg pre-release
after 1.1.1-dev16): commands that ask "Continue? [y/N]" take a trailing
`force` that skips the question, so `ssh node -- -c "reboot light force"`
works without a terminal. A question that is not answered `y` / `yes`
(also no input) prints `cancelled` and exits **1** (was 0); an unknown
extra word exits 2 (§2).

**Changes in version 4.2** (fleet key, owner decision 2026-12-11; built on
`next`, ships in the xcesppkg pre-release after 1.1.1-dev18): secrets are
stored `${enc:v2:<key-id>:…}` and a fleet key makes a config portable
between nodes that hold it. New command `secrets-key` (role 1), status keys
`server/secrets/*`, seed file `fleet.key`, and the error a twin returns for
a backup whose key it lacks (§6.5). `reset` keeps the device's key (§3).

**Changes in version 4.3** (accepted by xNMS 2026-12-11; xcesp-swarm
on `next`, no new image): a swarm-wide secrets key. Swarm setting
`FLEET_KEY=<name>` names the root-only key file `/etc/xcesp-swarm/keys/<name>.key`;
swarms that name the same file share the key. Precedence: device seed
`fleet.key` > seed `default/fleet.key` > `FLEET_KEY` > the device's current
key. New command `secrets-key <swarm> [<dev>|all] [--json]` installs it on
running devices, state kept; also delegated. Sandboxes get the key of
`SANDBOX_FLEET_KEY` in `delegate.conf` (§3.2, §6.5).

**Changes in version 4.11.0** (xNMS licensing request of 2027-01-02, §6.3 agreed by
xNMS with four changes, all owner-approved 2027-01-02; ships in xcesppkg 1.2.1-dev4 and
its images, the node side also in xcesppkg 1.1.4): licensing swarms and twins (§6.3).
Licence key `swarm-mac`, the same on every device of a swarm, from a per-swarm identity
that xNMS can export and import for its backup (`license-id`). Swarm-wide codes
(`license-codes`). `license-enforce <swarm> true|false` with §3.4 progress lines. Twins
enforce their field node's own licence (`reset --license-from`, `license-auth twin`).
New stable status keys `server/license/auth`, `key`, `enforced`, `expiry`,
`codes/valid`, `codes/invalid` (§2.2). New `delegate.conf` key `LICENSE_ROOT` (§3.1).

**Changes in version 4.10.0** (xNMS phase 17 rest and wish list K2/K3,
owner-approved 2026-12-31; ships in xcesppkg 1.2.1-dev2): the readiness test copy,
tier 1 with `copy log` (works from 1.1.1, exit codes measured) and tier 2
`copy probe <url>` with stable reasons (§2.8). Stable key `server/sw/package`
(§2.2). `copy sw` refuses another host's build (§2.6). Host keys and `xnms` keys
are kept across the §2.6 upgrade (§2.6). Swarm images: `images --json`, `image load
<file> --sha256 <hex>` gated by the new `delegate.conf` key `IMAGE_LOAD_ROOT`,
`image remove <tag>`, version labels in every image, the image tars and their
SHA-256 in the signed `MANIFEST.json` (§3.5). Swarm `upgrade --json` reports
progress, one `start` and one `device` line per device, before the result line,
which gains `"event":"result"` (§3.4, wish list K4).

**Changes in version 4.9.0** (xNMS phase 17, question 1; accepted by xNMS and
owner-approved 2026-12-30): the node's SSH client identity under `-c` (§2.7):
`show ssh identity` (roles 1-4) with a stable output format and `ssh-key generate`
(roles 1-3), their output and exit codes with and without an identity, and where the
identity survives (ISO and tarball nodes: `software-install` + `reboot`; swarm
devices: not across `upgrade` or a recreate). No code change: both commands behave
this way from 1.1.1.

**Changes in version 4.8.0** (xNMS wish list K1 of 2026-12-29, owner-approved for the
1.1.1 GA): software and OS-patch upgrades from xNMS in two steps, push then activate
(§2.6). Stable keys `server/sw/backup/release` (and the not-stable
`server/sw/backup/version`) for the staged release (§2.2). Fixes: `copy` and
`ssh-key push` no longer ask for a password without a terminal, so `-c "copy sw
<url> backup-sw"` with key authentication exits 0 when it works (before: the prompt
alone made it exit 1, and the command waited while stdin stayed open); the prompt in a
terminal no longer counts as an error under `-c`; `os-patch-install` refused for the
role exits 2 (was 1). New swarm command `upgrade <swarm> --image xcesp:<tag>
[--devices ...]`: devices move to another image one at a time with their state kept,
JSON result, delegated for the swarms in the new `delegate.conf` key `UPGRADE_SWARMS`
(§3.4). Fix: a device that `scale +k` started kept the swarm's scale lock open (its
conmon inherited it), so the next `scale` of that swarm waited 120 s and was refused.

**Changes in version 4.7.0** (owner decision on ikata-agents#119, 2026-12-24; ships
in xcesppkg 1.1.1-dev27): Debian OS security-patch levels on nodes installed from the
ISO. New status keys `server/os-patch/level`, `-state`, `-staged`, `-reboot-required`
and `server/sw/main/release-full` (§2.2): the owner asks xNMS to show the level after
the XCESP version (`1.1.1 SEC-DEB13-02`). The keys exist on every node (empty when no
level is installed, and always on swarm/container nodes). Additive only: no key or
command changes. Also from 1.1.1-dev27: a detail `show` of an object that does not
exist (`show tdm-pw <name> domain <d>`, `show pstn-rvp`, `show modem`,
`show conditions name`, `show xc-service name`) prints
`error: <type> '<name>' not found in domain '<d>'` and exits 1 with `-c`;
before, it printed an empty record and exited 0 (xNMS finding 2026-12-23).

**Changes in version 4.6.0** (xNMS request of 2026-12-23 for xNMS 1.3.0 onboarding of
physical nodes, owner-approved; ships in xcesppkg 1.1.1-dev26): new show-mode command
`system onboard` prints the fingerprints of the node's SSH host keys and whether user
`xnms` has a public key, so the node-side onboarding steps are CLI only (§2.5). Fix:
an interactive SSH login of a `management aaa` user with `sshd-integration true` closed
at once in 1.1.1-dev2..dev25 (`'/usr/lib/xcesp/xcesp-login' is not a known node type`);
`ssh user@node "<command>"` and `--merge-config -` were not affected (§2.5).

**Changes in version 4.5.0** (xNMS request W7 of 2026-12-20, owner-approved;
ships in xcesppkg 1.1.1-dev25, new image needed): node-wide restart status
`server/restart-needed` + `server/restart-needed-reasons` (§2.2); the
one-key form also reads full `domain/...` keys, with stable pseudowire rate
and clock keys (§2.4); a tdm-pw that receives nothing gives the XC services
`rx-idle-data` (default `ff`, mu-law silence) instead of `00`, and CAS
`rx-idle-cas` (default `0`) (§2.4); a domain clocked from a pseudowire whose
far end runs the slow internal pseudoclock no longer flaps at `debugrate 1`
(XNMS1 2026-12-19), so `debugrate 1` (the default) is valid on such links
again (§2.4). xcespqa reports mark negative tests (§2.4).

**Changes in version 4.4.1** (fix, xNMS report of 2026-12-16): `scale -k`
stopped half-way when the container engine reported an error while
removing a device that it had in fact removed: `NODES` was lowered, but the
state was not deleted and the inventory not rewritten. A device now counts
as removed when its container is gone; the inventory is always rewritten;
a device that really cannot be removed gives `"result":"failed"` (§3.3).

**Changes in version 4.4** (xNMS request of 2026-12-16, owner-approved;
accepted by xNMS after the first root run on XNMS1, 2026-12-16;
xcesp-swarm on `next`, ships in xcesppkg 1.1.1-dev23, no new image): group
`xnms` may grow or shrink the swarms listed in the new `delegate.conf` key
`SCALE_SWARMS` (preprod and twins) by a relative step,
`scale <swarm> +<k>|-<k>`, never to an absolute count. Devices are added
after the highest one and removed from the highest down. An added device
starts from a fresh state and the seed, and `+k` returns when it is up,
with its SSH host keys in the inventory; a removed device's state is
deleted. Ceiling `SCALE_MAX_NODES`, step limit `SCALE_MAX_STEP` (default 1;
a larger step requires `--expect <nodes>`), host-memory check
`SCALE_MIN_FREE_MB`, one scale per swarm at a time. `xcesp-swarm scale`
gains the same relative form and options for the operator (§3.1, §3.3).
The inventory files are written atomically (§5).

## 0. Baseline

* **Release line.** xNMS targets XCESP **1.1.1 or later** (branch `next`).
  Until 1.1.1 GA, swarms run `next` pre-releases (image tag
  `xcesp:1.1.1-devN`). Nothing below is backported to 1.0.x.
* **xNMS does not manage 1.0.x nodes.** Field nodes come under xNMS only
  once they run 1.1.1 or later, so every managed node and every twin has
  sshd, public keys and `-c`.
* **Schedule.** The first xNMS demo is planned for the end of December 2026.
  XCESP delivers in the order of section 8.
* **Status of this document.** It is a design. Sections marked *exists* work
  today. Everything else is planned and not built yet.

## 1. SSH access (request 1)

How SSH works on an ISO node today (*exists*): an operator configures users
under `management aaa` and turns on `aaa sshd-integration true`.
`xcesp-activate` then creates the Linux accounts (groups
`xcespg1..xcespg4` = roles 1..4) and installs the sshd drop-in that forces
`xcesp-login` → `xcespcli`. Local users log in with a **password only**.

Container plan (*planned*):

* **sshd in the image.** The image gets `openssh-server`, and the entrypoint
  starts sshd on all addresses, so it is reachable on the mgmt IP (`eth0`).
  The `systemctl` stand-in handles `reload/restart sshd` for `xcesp-activate`.
* **Host keys.** They are created on the first start into
  `<state>/lib/ssh/` and reused on every later start, re-creation and
  `reset`. They change only with `destroy --purge`.
* **Management account.** It comes from the seed config, not from swarm
  magic, so a device is set up exactly like a customer node. The seed
  `xcespserver.conf` contains the `management aaa` user (role 1 for xNMS)
  and `sshd-integration true`. xcesp-swarm adds nothing of its own.
* **Public keys** (*planned, product feature, ISO too; delivery step 3,
  right after sshd*). A `management aaa user` gets an optional public-key
  attribute (one or more OpenSSH public keys). `xcesp-activate` writes
  `authorized_keys` for that account and enables pubkey authentication for
  it in the sshd drop-in, which still forces `xcesp-login`. A user can have
  a key, a password or both. xNMS logs in with keys only, so it does **not**
  need a password-login stopgap: steps 2 and 3 ship together, before the
  demo.
  *Delivered in 1.1.1-dev1:* `public-key <label>` / `key <line>` under
  `management aaa user`. Committed keys are installed at the next XCESP
  start or with `system activate` (show mode), like every AAA change. Key
  rotation: commit the new label and `delete public-key <old>`, then
  `system activate`.
* **Health.** `status`/`health` get an `SSH` column (TCP 22 on the mgmt IP)
  next to `CLI` (TCP 9900). A device counts as `up` when **both** answer.

### 1.1 Web interface through SSH (2.9, *xcesppkg 1.1.1-dev12*; HTTPS + login 4.0, *xcesppkg 1.1.1-dev16*)

xNMS proxies a node's web interface for its users. The UI never has to
listen on the network: it keeps `management web bind-address 127.0.0.1`
(the default), and xNMS reaches it over its existing key login.

* **SSH forwarding for user `xnms`.** `xcesp-activate` writes a
  `Match User xnms` block into the sshd drop-in, before the
  `Match Group xcespg1..4` block (sshd takes the first value of each
  keyword):
  `AllowTcpForwarding local`, `PermitOpen <forward-target>`,
  `PermitListen none`. The account may open a `direct-tcpip` channel to the
  web interface in effect and to nothing else. Every other account keeps
  `AllowTcpForwarding no`. With the web interface disabled or not
  installed, the block is not written, so `xnms` has no forwarding either.
  The forced command (`xcesp-login`) is unchanged: forward with a
  session-less connection (`ssh -N`, or a direct-tcpip channel without a
  shell).
* **Which port.** xcespweb reads its address and port only when it starts
  (service start = reboot light). `xcesp-activate` records what that start
  launched in `/var/lib/xcesp/web-effective.state` and builds `PermitOpen`
  from it. It does that on every run (service start, `system activate`) and
  reloads sshd when the drop-in changes. Channels already open stay up. A
  committed change of `management web` (`enabled`, `bind-address`, `port`)
  therefore moves the UI and the `PermitOpen` together, at the next
  `save` + `reboot light`, never at the commit alone. The commit that makes
  them differ prints a CLI WARNING (`management web changed: ...`; the text
  is not stable). Read `server/web/forward-target` and
  `server/web/restart-needed` (§2.2) instead of the committed config.
* **forward-target** is `host:port` as `PermitOpen` has it: bind
  `127.0.0.1` or `0.0.0.0` gives `127.0.0.1:<port>`, `::` or `::1` gives
  `[::1]:<port>`, any other address gives that address. Connect the
  `direct-tcpip` channel to exactly that host and port.
* **Proxy prefix.** xNMS serves a node under
  `https://<xnms>/devices/<id>/web/` and sends
  `X-Forwarded-Prefix: /devices/<id>/web` (a trailing `/` is accepted).
  xcespweb writes it into the page's `<base href>`, and every URL of the UI
  (assets, `api/`, `api/stream`, the router, the `doc/` manual) is relative
  to it; the manual's directory redirects keep it. Only a plain path is
  accepted (segments of `A-Z a-z 0-9 . _ ~ -`, no `.` or `..` segment, at
  most 256 characters); anything else is ignored, logged, and the UI is
  served from `/`. *xcespweb 1.1.1-dev1.*
* **HTTPS (4.0).** From xcesppkg 1.1.1-dev16 the web interface speaks TLS
  (1.2 or later) on the forward target, also on 127.0.0.1, unless the node
  sets `management web https false` (accepted only with a loopback
  bind-address). Read `server/web/https` (§2.2): `true` = open TLS on the
  `direct-tcpip` channel, `false` = plain HTTP. The certificate is
  self-signed (made by `xcesp-activate`, new when the node's names or
  addresses change or 30 days before expiry) or one the node's operator
  imported (`management web certificate <name>`). xNMS does not verify
  it against a CA or a host name: it compares the SHA-256 of the
  certificate it receives (DER, upper-case hex with `:`, as
  `openssl x509 -fingerprint -sha256` prints it) with
  `server/web/certificate-fingerprint`, read over SSH, and refuses the
  connection when they differ. Re-read the key after a reboot light or
  when the check fails once (a new certificate comes with a service start).
* **Login (4.0).** Every API route and the manual need a session; only the
  page shell (`index.html`, `assets/`) and `POST api/login` are public.
  The xNMS user logs in on the node's login page, which the proxy serves
  like any other page, with a user of that node's `management aaa`
  (`server/web/login` = `true`). The session is a cookie
  `xcesp_session` (HttpOnly, SameSite=Strict, Secure) whose `Path` is the
  proxy prefix plus `/`, so each device has its own cookie under
  `https://<xnms>/devices/<id>/web/`. The proxy passes `Cookie` and
  `Set-Cookie` through **unchanged**. Without a session an API route
  answers `401`; the UI then shows the login page and returns to the page
  after the login. A session ends after `server/web/session-timeout` idle
  minutes (default 15; the live alarm stream does not count as activity),
  8 hours after the login, at logout, when the user is removed or its role
  changes, and at every service start.
* **What the proxy forwards.** Methods: GET, HEAD, and POST for
  `api/login`, `api/logout` and the tdmtest actions
  (`api/tdm/<domain>/services/<name>/tdmtest/<verb>`) if xNMS allows them.
  Headers, unchanged: `Host`, `Origin`, `Cookie`, `Set-Cookie`,
  `X-XCESP-Web`, `Content-Type`, `Content-Length`, `Retry-After`, plus
  `X-Forwarded-Prefix`; the usual GET request headers (`Accept`,
  `If-None-Match`, `If-Modified-Since`, ...) are harmless. HTTP/1.0 with
  `Content-Length` is accepted (no chunked body needed). Request bodies
  are limited to 1 MiB (`413`): the login body is a small JSON object
  (`{"user": ..., "password": ...}`, user at most 64 characters, password
  at most 256), tdmtest actions have no body. Streaming (`api/stream`,
  server-sent events) must not be buffered.
* **Cookies.** `xcesp_session` is the only cookie xcespweb reads, sets or
  deletes (logout sends it expired, same `Path`). A proxy may forward only
  that cookie and drop every other `Cookie` value and `Set-Cookie`.
* **Host and Origin.** POST routes (login, logout, tdmtest actions) need
  the header `X-XCESP-Web: 1` and, when the browser sends `Origin`, an
  origin equal to `http://` or `https://` plus the request's `Host`. A
  proxy that keeps both headers unchanged passes; `X-Forwarded-Host` is not
  read. Since xcespweb then trusts the `Host` it receives on 127.0.0.1, the
  proxy must be the only way to reach it.
* **Roles.** The node enforces the role of the logged-in user: roles 1-3
  see everything, run tdmtest actions and download recordings; role 4 sees
  every page but gets `403` for actions and recordings
  (`api/health` → `features.actions` / `features.records`).
  `management web records false` hides recordings for every role.
* **Limits through the proxy.** Every request reaches the node from
  127.0.0.1, so the node's lock-out (5 failed logins → refused for 30 s,
  doubling up to 15 min, `429` with `Retry-After`) counts per user **and**
  for all xNMS users of that device together, and the node's audit lines
  record `from 127.0.0.1`. xNMS keeps its own audit of who opened which
  device. A trusted client address from the proxy is a possible later
  addition, not part of 4.0.
* **Without login** (`management web login false`, only with a loopback
  bind-address, e.g. sandbox nodes whose seed has placeholder passwords):
  no session is needed, every request has role 1 (all pages, tdmtest
  actions, recordings unless `records false`), `api/login` answers `404`,
  `api/me` answers `{"login": false, ...}` and the UI shows no user.
  `server/web/login` reads `false`. HTTPS stays as configured. Access
  control is then entirely on the xNMS side. The change takes effect at
  the next service start (it is read by `xcesp-activate`).
* **xNMS policy** (xNMS side, for reference): any xNMS user of the device's
  tenant may open it and then needs a login on that node. Whether xNMS
  forwards the tdmtest POST routes is xNMS's choice; recordings are
  governed by the node's role (they were blocked by xNMS until the login
  existed).

## 2. One command over SSH, no banner (request 4)

*Built on `next` for 1.1.1-dev2 (xcespcli 1.1.1-dev1, xcespserver and
xcesppkg 1.1.1-dev2), product feature (ISO and container); exists once
1.1.1-dev2 is released. Everything in §2, §2.1 and §2.2 is in that build,
including exit status 4 and the status keys of §2.2. Operator manual:
`doc/docs/cli/scripting.md`.*

* **`xcespcli -c "<command>"`** runs one command in show mode and exits. It
  prints no logo, server or user banner and no prompt, and writes only the
  command output to stdout and errors to stderr. It respects the role
  (role 4 cannot run actions).
* **`xcesp-login`.** When `$SSH_ORIGINAL_COMMAND` is set,
  `ssh xnms@node show running` runs exactly that one command through
  `xcespcli -c` and returns its output and exit status. Without a command,
  the interactive session with banners is unchanged.
* **Exit status:**

  | Code | Meaning |
  |---|---|
  | 0 | OK |
  | 1 | The command was rejected or failed (the reason is on stderr) |
  | 2 | Usage error, or not allowed for the role |
  | 3 | No connection to xcespserver |
  | 4 | `confirm` with no timer-commit pending (*planned*, version 3, §9 point 2) |

* **Commands that ask for confirmation (4.1).** `reboot [light]`,
  `software-install`, `erase-startup-config`,
  `copy config <src> startup-config` and `clear ssh known-hosts` ask
  `... Continue? [y/N]` on stdout and read the answer from stdin. Add the
  trailing keyword **`force`** to skip the question:
  `-c "reboot light force"`, `-c "software-install force"`,
  `-c "copy config <file> startup-config force"`. Without `force`, any
  answer but `y` / `yes`, and end of input (`ssh` without a terminal),
  prints `cancelled` and exits **1**: nothing ran. Any other extra word is
  a usage error (exit 2). `reboot light force` returns when xcespserver
  has started the service restart (`XCESP service restart initiated`);
  the SSH session and xcespserver go down a moment later, so wait for the
  node to answer `-c` again before the next command. *xcespcli 1.1.1-dev8
  (the xcesppkg pre-release after 1.1.1-dev16). Earlier releases: no
  `force` (`reboot light force` there asks, and is cancelled), and a
  cancelled question exits 0 with `cancelled` on stdout.*
* **Config over SSH.** `ssh node -- --merge-config -` (the file on stdin) and
  later `--replace-config -` follow the same pattern.

### 2.1 Changing config over SSH (the xNMS change sequence)

**What `--merge-config` does today** (*exists*, checked in the 1.0.1
code): xcespcli reads the running config, applies the `delete …` lines (3.0; was `no …`), merges
the file into it, and sends the result as **one commit**. xcespserver
checks the whole new config before it changes anything (parse, schema,
Python validation hooks, licence gates). If any check fails, the commit is
rejected and the running config is **unchanged**: nothing is ever partly
applied. It commits but does **not** `save`. It cannot be wrapped in a
timer-commit yet, and on stdout it prints only `OK`, or `ERROR:<reason>` on
stderr.

A commit that is applied but needs more prints `WARNING: <message>` lines
on **stderr** after `OK`, with exit status 0 (*xcespserver/xcespcli
1.1.1-dev6/-dev5*). Today the only case is a changed `server <id> /
processes` list, which takes effect after `save` and `reboot light` (see
`server/processes/restart-needed`, §2.2). The message text is not stable.

**Planned (product, ISO too, delivery step 5):**

*Note (found testing 1.1.1-dev2 over sshd):* the OpenSSH command-line
client parses options after the destination, so a remote command that
starts with `-` needs `--` in front of it (`ssh xnms@node -- -c confirm`,
`ssh xnms@node -- --merge-config - --check`). Libraries that send the exec
request as one string are not affected. Commands without a leading `-`
(`ssh xnms@node show running`, `confirm`, `save`) work either way.

| Need | Command (over SSH: `ssh xnms@node -- <args>`) |
|---|---|
| Dry run: merge and check, do not commit | `--merge-config - --check` |
| Merge and commit with automatic rollback | `--merge-config - --timer-commit <10-3600>` |
| Confirm the pending timer-commit | `-c confirm` |
| Save running to the startup config | `-c save` |
| Read back | `-c "show running"`, `-c "show candidate"` |

* `-c` runs any **show-mode** command the role allows: `show …`, `save`,
  `confirm` and actions. `commit` and `timer-commit` need a candidate,
  which a one-shot session does not have. That is why the timer is an
  option of `--merge-config`.
* `--timer-commit` arms the server-side timer **before** the commit, as
  the interactive `timer-commit` does. If the SSH session dies right after
  the commit, the node still rolls back. A rejected commit cancels the
  timer. Without `confirm` within the time, XCESP restarts with the saved
  configuration (light restart, not a reboot).
* The xNMS sequence becomes:
  `--merge-config - --check` → `--merge-config - --timer-commit 300` →
  checks (any `-c "show …"`) → `-c confirm` → `-c save`.

**Errors.** On exit status 1, stderr has one line per error, all errors
(not only the first one), and **nothing was applied**:

```
ERROR: <source>:<line>: <message>          parse error in the merged file
ERROR: <config-path>: <message>            schema or validation-hook error
ERROR: <message>                           licence gate or apply failure
```

`<source>` is `-` for stdin. Line numbers refer to the file as sent
(a top-level `delete` line keeps its line).

**Deletion lines (3.0, *xcespcli 1.1.1-dev6*).** Same rules as interactive
config mode:

| Line | Effect |
|---|---|
| `delete <type> [<instance>]` at column 0 | deletes that top-level node; absent: nothing to do |
| `delete <type> [<instance>]` inside the parent block | deletes that child node and its subtree; absent: `ERROR: <source>:<line>: <path>: no such node in the running config` |
| `delete <attr>` inside its block | removes the attribute (schema default, booleans too); absent: nothing to do; mandatory: refused |
| `no <attr>` inside its block | boolean attribute only: sets it `false` |

Deletions apply to the running config first, then the rest of the file is
merged. A trailing `!` is accepted and ignored. A `no` line that would delete
is refused, exit 1, nothing applied:
```
ERROR: <source>:<line>: 'no <words>' in <path>: 'no' only turns a boolean attribute off; use 'delete <words>' to remove the node|the attribute
```
`<path>` is the enclosing block (`router r1/vrf default`) or `(top level)`. The
text `'no' only turns a boolean attribute off` is stable. Other refusals:
`'delete <type> [inst]': '<type>' is not a top-level node; put the 'delete'
line inside its parent block`, `a 'delete' line cannot open a block`,
`'<word>' is not an attribute or child node of '<type>'`, `... is a mandatory
attribute of '<type>' and cannot be removed`. `<config-path>` is the
node path, node types and instance names joined with `/`, every level
included, and may end with the attribute in error, for example
`router/r1/vrf/default/interface/ge1/mtu` or
`router/r1/vrf/default/interface/ge1` (checked on 1.1.1-dev3; 2.6.1: the
example before had no `vrf` level, which was wrong). Errors of a node's
validation hook use
`<type>[<instance>]` instead, for example `router[r1]`. A parse error
stops before the server is asked. A validation error comes from the
server's checks of the whole merged config, so it can point at a node that
the file did not touch but that the change made invalid.

**Stability rule** (same as the inventory, §5). The three `ERROR:` line
shapes above, the exit codes of §2 and the `OK` line are a stable
interface. Adding a new line shape or exit code keeps them compatible, and
xNMS treats an unknown shape as `ERROR: <message>`. Changing or removing a
shape, or the meaning of an exit code, needs a new version of this contract
agreed by both projects. The `<message>` text itself is **not** stable:
xNMS shows it and does not parse it.

### 2.2 Reading server status keys (*built for 1.1.1-dev2*, delivery step 5)

`-c "show status server <key>"` prints **only the value** of one key,
followed by a newline. An empty value prints an empty line. An unknown key
exits with status 1 and `ERROR: <key>: unknown status key`. The keys xNMS
reads are stable:

| Key | Value |
|---|---|
| `server/config/saved` | `true` \| `false`: running equals the startup file |
| `server/processes/restart-needed` | `true` \| `false`: the running `server <id> / processes` list differs from the one the node started with; it runs only after `save` and `reboot light` (*xcespserver 1.1.1-dev6*) |
| `server/web/enabled` | `true` \| `false`: the web interface launched at the last service start is running (*xcespserver 1.1.1-dev7*; the `server/web/*` keys below exist only on an installed node, where `xcesp-activate` wrote `web-effective.state`) |
| `server/web/bind-address`, `server/web/port` | the address and port that start launched it with |
| `server/web/forward-target` | `host:port` the `xnms` SSH forwarding may open (§1.1); empty when the web interface is not running |
| `server/web/restart-needed` | `true` \| `false`: the committed `management web` differs from the interface in effect; it follows after `save` and `reboot light`. Always `false` without a `management web` block |
| `server/web/https` | `true` \| `false`: the interface in effect speaks TLS (§1.1) (*xcespserver 1.1.1-dev9 with xcesppkg 1.1.1-dev16*; this and the keys below exist when the web interface runs) |
| `server/web/login` | `true` \| `false`: a login is required |
| `server/web/certificate-fingerprint` | SHA-256 of the certificate in effect, upper-case hex with `:` (`77:A2:FE:...`); empty with `https` `false` |
| `server/web/certificate` | the cert store name in use; empty = self-signed |
| `server/web/certificate-expiry` | expiry date of that certificate, for people (`Mar 12 09:51:25 2029 GMT`); the format is not stable |
| `server/web/session-timeout` | idle minutes before a web session ends; `0` = none |
| `server/restart-needed` | `true` \| `false`: some committed change takes effect only after `save` and `reboot light` (any `server/<part>/restart-needed` is `true`) (*xcespserver 1.1.1-dev16*) |
| `server/restart-needed-reasons` | comma list of those parts in a fixed order, today `processes`, `web`; empty when nothing waits. New parts may be added to the list: xNMS restarts on `server/restart-needed` and shows the reasons (*xcespserver 1.1.1-dev16*) |

A key that does not exist on the node (an older release, or the
`server/web/*` keys while the web interface does not run) exits with
status 1 and `ERROR: <key>: unknown status key` on stderr. No connection to
xcespserver exits with status 3 (§2). A status read that fails prints
`ERROR: <key>: status read failed` and exits with status 1 from xcespcli
1.1.1-dev8 (earlier: status 0 with empty stdout; treat that as a transient
failure). To tell an older node from a node
without a running web interface, read `server/sw/main/release` and
`server/web/enabled`.
| `server/commit-timer/remaining-s` | seconds left, empty when no timer is pending (*exists*) |
| `server/detected/arch` | `x86_64` \| `arm64` |
| `server/sw/package` | the `MANIFEST.json` asset key of the package this host takes: `debian-x86_64` (Debian hosts: ISO nodes, containers, swarm devices) \| `x86_64` (Fedora/RHEL hosts) \| `arm64`. The file to push in §2.6 is `MANIFEST.json[<key>]`. Set at start, also on a development tree (it describes the host). *Key exists from xcespserver 1.1.3 / 1.2.1-dev2*; on older nodes use `xcespkg-debian-<v>.tar.gz` for ISO nodes (4.10.0) |
| `server/sw/main/release` | the running platform version, bare: `1.1.1-dev1`, `1.1.1` (the version token of `/var/xcesp/mainsw/VERSION`). Empty when XCESP does not run from an installed package (development tree). *Key exists from xcespserver 1.1.1-dev2*; read it with the one-key form once step 5 ships. |
| `server/sw/main/release-full` | the release, then the Debian OS patch level when one is installed, one space apart: `1.1.1 SEC-DEB13-02`; equal to `server/sw/main/release` when no level is installed. The owner's form for fields that carry one string (*xcespserver 1.1.1-dev18*) |
| `server/sw/backup/release` | the release staged in the backup slot, bare like `server/sw/main/release`: set by `copy sw <src> backup-sw` when the copy succeeds, swapped with the main release by `software-install`. Empty when the slot is empty or XCESP does not run from an installed package. *Key exists from xcespserver 1.1.1-dev2 (xcesppkg 1.1.1-dev3); not on 1.0.x nodes.* Stable from 4.8.0 (§2.6) |
| `server/sw/backup/version` | the full first line of the backup slot's `VERSION`, like `server/sw/main/version`: for people, **not stable** |
| `server/os-patch/level` | installed Debian OS patch level, `SEC-DEB<major>-<NN>` (levels are cumulative: a higher NN contains every lower one); empty when none is installed, and always empty on containers and non-Debian hosts (*xcespserver 1.1.1-dev18*) |
| `server/os-patch/state` | result of the last `os-patch-install`: `running` \| `ok` \| `failed`; empty when none ran |
| `server/os-patch/staged` | level staged by `copy os-patch ... staged` and not installed yet; empty when none |
| `server/os-patch/reboot-required` | `true` after an installed level changed the kernel, libc, systemd, D-Bus or OpenSSL and the host has not rebooted since; else `false` |
| `server/license/auth` | the licence method in use: `system-mac` \| `mac-device` \| `swarm-mac` \| `twin`; empty when none (4.11.0, §6.3; *xcespserver 1.2.1-dev4 and 1.1.4*) |
| `server/license/key` | the 12-hex-digit licence key in use, lower case; empty when none (4.11.0) |
| `server/license/enforced` | `true` \| `false`: `[SERVER] LICENSE_ENFORCE` of this node (4.11.0) |
| `server/license/expiry` | the earliest expiry among the valid time-limited codes, `YYYY-MM-DD` (the last day of the code's expiry week); empty when every valid code is permanent or there is none (4.11.0) |
| `server/license/codes/valid`, `server/license/codes/invalid` | how many of the node's codes (config, swarm-wide, twin) are valid / refused for its key; a code listed twice counts once (4.11.0) |
| `server/license/feature/<name>` | `true` \| `false` per licensed feature, `dynamic-routing`, `tdm-pw` (*exists*; stable from 4.11.0) |
| `server/license/object/<type>/count` | licensed object count per type, `routing`, `tdm-pw`; present for the types of the valid codes (*exists*; stable from 4.11.0) |

`server/sw/main/version` (the full line, e.g. `XCESPKG 1.1.1-dev1
(debian 13 x86_64)`) is not stable: use `server/sw/main/release`. The
`xcespcli vX.Y.Z` banner is the CLI's own build version, not the
platform's.

**Stability rule** (as in §2.1): these key names and their value formats
change only with a new version of this contract. More keys can be added.
The full, multi-line `show status server` output is meant for people and
is **not** stable: xNMS uses the one-key form only.

### 2.3 Users, SSH keys and AAA: when a change takes effect (2.7)

A commit changes the configuration of `management aaa` (users, public
keys, `sshd-integration`, TACACS+/RADIUS, audit) at once, but **not** the
node's SSH access, local accounts and AAA. Those follow the configuration
only when **`system activate`** runs, or at the next start of XCESP. This
is by design: an access change is applied when the operator asks for it.

`system activate` is reachable as `ssh xnms@node system activate` (or
`-- -c "system activate"`), needs a role that may run actions (1–3), and is
synchronous: it returns after about a second with the change in effect.
It changes no traffic path (routing, TDM, MODEM). It reloads sshd only when
its SSH settings change (open sessions stay), and restarts the SNMP agent
only when the SNMP settings change (a few seconds without SNMP). Without
changes it changes nothing.

**Change sequence for an `access` change** (§4.2):

1. `--merge-config - --timer-commit <s>` (or `--replace-config`).
2. `system activate`, inside the timer window.
3. Check with a **new** SSH session, with the key(s) that stay.
4. `confirm`, then `save`.

**Rollback and restarts** (*fixed in xcespserver 1.1.1-dev3*). When the
timer expires, XCESP restarts with the saved configuration and re-applies
its users, keys and AAA, so the rollback also undoes an activated access
change. The same holds after any restart with unsaved changes. Before
1.1.1-dev3 (xcesppkg 1.1.1-dev4 and earlier), a rollback left sshd on the
**unconfirmed** change: on those versions run `system activate` once the
node is back.

### 2.4 Pseudowire rate, clock state and conditioning (4.5.0, *xcesppkg 1.1.1-dev25*)

The one-key form of §2.2 also reads a full key that starts with `domain/`
(*xcespcli 1.1.1-dev15*; older releases prefix it with `server/` and answer
`unknown status key`). Same output and exit rules as §2.2. Stable keys:

| Key | Value |
|---|---|
| `domain/<d>/tdm-pw/<p>/oper-status` | `UP` \| `DOWN` (existing key) |
| `domain/<d>/tdm-pw/<p>/los`, `.../rdi`, `.../lld` | `true` \| `false` (existing keys) |
| `domain/<d>/tdm-pw/<p>/remote-los` | `true` \| `false`: the far end signals that it receives nothing from this pw |
| `domain/<d>/tdm-pw/<p>/rx-expected-rate` | expected packets per second, rounded, at least 1 while a rate is known (existing key) |
| `domain/<d>/tdm-pw/<p>/rx-expected-milli-rate` | expected packets per 1000 s (`672` = 0.672 pkt/s: payload 24 on a far end at the `debugrate 1` pseudoclock) |
| `domain/<d>/tdm-pw/<p>/rx-los-window-sec` | the LOS measurement window, 1..10 s (time of 3 expected packets) |
| `domain/<d>/tdm-pw/<p>/rx-last-second` | packets received in the last second (selected leg) |
| `domain/<d>/tdm-pw/<p>/far-end-slow-clock` | `true` \| `false`: the far end runs its internal pseudoclock at the slow legacy tick (`debugrate 1`, 16 frames/s) |
| `domain/<d>/clock/active-source` | `real-pw` \| `internal-pseudoclock` \| `none` |
| `domain/<d>/clock/active-pacemaker` | the tdm-pw that drives the domain; empty unless `real-pw` |

Values are refreshed by the status poll (3 s on xcesptest, 30 s on an
installed node). A domain without a `clock` block has no `clock/*` keys.

**Conditioning (config, not status).** While a tdm-pw delivers no frame
(never connected, LOS, receive buffer empty) the XC services using its
timeslots receive `rx-idle-data` (hex byte, default `ff` = mu-law silence;
`d5` = A-law silence) and `rx-idle-cas` (hex nibble, default `0`), both
attributes of `tdm-pw`. Before 1.1.1-dev25 they received `00` (mu-law full
scale). On twins (pws never connected) voice detectors and recorders now
see silence, as on a working network with idle lines.

**Pseudoclock links.** From 1.1.1-dev25 a domain with `clock-source <pw>`
follows the rate that pw carries; when its far end runs the internal
pseudoclock at `debugrate 1` the domain ticks and transmits at that rate
(16 frames/s), with no LOS / REMOTE-LOS / FIFO overflow (xcespqa ON-XC-BASIC
ch10). The `debugrate 100` workaround is no longer needed on such links;
`debugrate 1` (default) and `100` both work. Both ends of a pw must still
use the same `debugrate`.

**xcespqa negative tests.** From xcespqa on `next` after 1.1.1-dev25, a test
that proves a limit or a refusal (not a configuration to copy) is printed
as `[PASS] [negative] 13.1 ...` in `summary.txt` and with `[negative]` after
the result in `report.md` (every test of the commit-gate chapters, ON-XC-
SERVICES 13.1 / 13.3 / 14.4). An attachment that is an interactive CLI
session is written as `cli_session.txt` ("CLI session"), not
`merge_config.conf`.

### 2.5 Onboarding a physical node: `system onboard` (4.6.0, *xcesppkg 1.1.1-dev26*)

A node installed from the ISO (outside the swarms) is onboarded with XCESP CLI
commands only, as a role 1 user (e.g. `admin`, created at `xcesp-setup`):

```
config
<the management aaa block from xNMS: sshd-integration true, user xnms, role 1,
 public-key xnms / key <tenant's OpenSSH public key>>
commit
save
end
system activate
system onboard
```

`system onboard` (show mode, exactly these two words; bare `system` keeps
navigating; roles 1 and 2, like `system activate`) reads the host keys the
node's own sshd serves on `127.0.0.1:22` and prints their fingerprints in
`ssh-keygen -lf` form without the host field, one per line, ED25519 first,
then ECDSA, then RSA (a type the node does not serve is left out), then one
line on user `xnms`:

```
256 SHA256:Qm9vZXhhbXBsZWtleWVkMjU1MTlmaW5nZXJwcmludA (ED25519)
256 SHA256:RXhhbXBsZWVjZHNhbmlzdHAyNTZmaW5nZXJwcmludA0 (ECDSA)
3072 SHA256:RXhhbXBsZXJzYTMwNzJiaXRrZXlmaW5nZXJwcmludA0 (RSA)
user xnms: 1 public key installed
```

Stable format: fingerprint lines match `^[0-9]+ SHA256:[A-Za-z0-9+/]+ \((ED25519|ECDSA|RSA)\)$`.
The last line is one of `user xnms: <n> public key(s) installed`, `user xnms: no
public key installed`, `user xnms: not found (paste the management aaa block,
commit, save, system activate)`. The admin pastes the `SHA256:...` text of any
line (ED25519 preferred) into xNMS's Onboard field.

Errors (one line on stderr, exit status 1 over `-c`):
- `error: SSH is off: set management aaa sshd-integration true, commit, system activate`
  — the AAA sshd configuration is not active (sshd-integration false, or
  `system activate` not run after the commit);
- the same line followed by ` (sshd does not answer on 127.0.0.1:22)` — sshd is
  down or serves no key;
- `error: command 'system onboard' not permitted (role <n>: configuration mode disabled)`
  — roles 3 and 4.

**Interactive SSH (fix in 1.1.1-dev26).** In 1.1.1-dev2..dev25 an interactive
`ssh <user>@node` of a `management aaa` user with `sshd-integration true`
closed at once (`invalid: '/usr/lib/xcesp/xcesp-login' is not a known node
type`): sshd runs the ForceCommand through the login shell, and `xcesp-login`
took that as a remote command. `ssh <user>@node "<command>"`, `--merge-config -`
and `--replace-config -` were not affected. From dev26 the interactive login
opens the CLI.

### 2.6 Upgrading a node from xNMS: push, then activate (4.8.0, *xcesppkg 1.1.1 GA*)

Nodes installed from the ISO or a tarball (not swarm devices: §3.4). The release file,
its `MANIFEST.json` and `MANIFEST.json.sig` lie side by side on a file server that
the node reaches by SCP or SFTP. Every command below runs as
`ssh xnms@node "<command>"` (role 1; `copy` needs role 1-3, `os-patch-install` role
1-2) with the exit codes of §2: 0 done, 1 failed (the reason on stderr as
`error: <reason>`), 2 usage or role, 3 no xcespserver.

**Authentication to the file server.** Key authentication: the node's identity
(`ssh-key generate`, §2.7, then `ssh-key push scp://<user>@<server>` once, from a terminal,
with the server password) is in the server account's `authorized_keys`. Without a
terminal `copy` asks nothing: no password prompt (*xcespcli 1.1.1 GA*; older
releases: see the note at the end) and no host-key question (first contact accepted
and recorded in `/home/xcesp/.ssh/known_hosts`; a later key change is refused with
exit 1). A password can also be given in the URL (`scp://user:pass@host/...`), but it
then appears in the node's command history and logs: use keys.

**Step 1, push (node stays in service):**

    ssh xnms@node "copy sw scp://<user>@<server>/<path>/xcespkg-debian-<v>.tar.gz backup-sw" </dev/null

(`xcespkg-<v>.tar.gz` on non-Debian hosts; `sftp://` works the same.) The command
returns when the file is copied, its signature checked against the signed
`MANIFEST.json` and the release unpacked into the backup slot: exit 0, and
`show status server server/sw/backup/release` then prints `<v>`. Keep the SSH
session open until the command returns: closing it cancels the transfer, deletes the
partial file and leaves the backup slot as it was. There is no time limit on the
transfer and no progress key; on failure (no route, authentication, a bad signature,
not enough space) exit 1 with the reason, and the backup slot is unchanged.

**Wrong build for the host** (4.10.0; *xcesppkg 1.1.2 and 1.2.1-dev1 onward*). A signed
tarball that is not the host's build is refused before the backup slot is touched,
exit 1:

    error: software not installed: <file> is the <key> build; this host needs <hostkey>

`<key>` and `<hostkey>` are `MANIFEST.json` asset keys (`x86_64`, `debian-x86_64`,
`arm64`); `<hostkey>` equals `server/sw/package` (§2.2). The text up to the first `:`
after `software not installed` and the two keys are stable. Without a trusted manifest
(`ALLOW_UNSIGNED_SOFTWARE`, lab only) the copy goes on with a warning line. Older nodes
installed the wrong build and failed at start: push `MANIFEST.json[server/sw/package]`.

**Step 2, activate (restarts the node):**

    ssh xnms@node "software-install force"     # swap main <-> backup, returns at once
    ssh xnms@node "reboot force"               # full restart from the new main slot

`software-install force` swaps the slots and exits 0 within a second; the release's
voice libraries are then installed in the background (at most 5 min; without internet
it logs a warning and the node runs without them; it does not block the reboot).
Without `force` it asks and, with no terminal, prints `cancelled` and exits 1 (§2).
`reboot force` returns when the restart has started; the session then closes. The
upgrade worked when the node answers `-c` again and:

* `server/sw/main/release` = `<v>`;
* `server/restart-needed` = `false`;
* `server/config/saved` = `true` (the saved config is kept across the swap and the
  reboot; commit and `save` before step 2: an unsaved running config is lost by the
  reboot).

**SSH host keys and the `xnms` key** (4.10.0). The node's SSH host keys
(`/etc/ssh/ssh_host_*`, made when the OS is installed) are not touched by `copy sw`,
`software-install` or `reboot`, nor by any XCESP release: xNMS may pin them (the
`system onboard` fingerprints, §2.5) for the node's life. Only a reinstall from the ISO
makes new ones. The `xnms` public key is written from the committed configuration at
every start (`/etc/ssh/xcesp-authorized-keys/xnms`), so it is the same after the
upgrade as long as the saved configuration is. Swarm devices: §3.4 (host keys kept in
the device state).

Rollback = step 2 again: the previous release is now in the backup slot. Run step 1
again for a newer release. `copy sw latest backup-sw` downloads from the public
GitHub releases and needs internet: xNMS uses its own file server.

**OS patch level (Debian ISO nodes only).** The same two steps:

    ssh xnms@node "copy os-patch scp://<user>@<server>/<path>/xcesp-secpatch-deb13-<NN>-amd64.tgz staged" </dev/null
    ssh xnms@node "os-patch-install force"

The copy behaves like `copy sw` (signed check; `server/os-patch/staged` = the level
when it returns 0). `os-patch-install force` starts the install detached and exits 0
at once; follow `server/os-patch/state` (`running`, then `ok` or `failed`) and reboot
(`reboot force`) when `server/os-patch/reboot-required` is `true`. Refused for the
role: exit 2. On a container the level is refused (`this is a container: OS patches
come with a rebuilt image`, exit 1).

**Older nodes.** Up to 1.1.1-dev29 a `copy` without a password in the URL printed a
password prompt on stderr and read stdin: run it with stdin closed (`</dev/null`, as
above) and judge the result by `server/sw/backup/release`, not by the exit status
(the prompt made it 1). `os-patch-install` refused for the role exited 1.

### 2.7 The node's SSH client identity (4.9.0, *behaviour of xcesppkg 1.1.1; contract from the first xcesppkg 1.2.1-devN*)

The identity is the key pair xcespserver uses for its outgoing `copy` and `ssh-key push`
transfers (§2.6). Both commands run as `ssh xnms@node "<command>" </dev/null` with the
exit codes of §2. Output goes to stdout, errors to stderr as `error: <reason>`.

**`show ssh identity`** — roles 1-4, read only.

With an identity, exit 0 and these lines, in this order:

    path: /home/xcesp/.ssh/id_<type>.pub
    fingerprint: <bits> SHA256:<fingerprint> xcespserver (<TYPE>)
    public-key:
    <type> <base64> xcespserver

The line after `public-key:` is the public key in OpenSSH `authorized_keys` format:
xNMS parses that line. Stable: the three labels `path:`, `fingerprint:` and
`public-key:`, their order, and the key line. Not stable: the path, and the text of the
`fingerprint:` line (it is what `ssh-keygen -lf` prints).

Without an identity, exit 0 and exactly one line:

    (no identity yet — run `ssh-key generate` to create one)

Check it with the prefix `(no identity yet`. When several key types exist, the
command shows the first of ed25519, rsa, ecdsa.

**`ssh-key generate [type ed25519|rsa|ecdsa] [overwrite]`** — roles 1-3 (role 4:
exit 2). Default type `ed25519`, no passphrase.

| Situation | Output | Exit |
|---|---|---|
| no key of that type | `generated /home/xcesp/.ssh/id_<type>` (and a hint line) | 0 |
| a key of that type exists, no `overwrite` | `error: /home/xcesp/.ssh/id_<type> already exists; rerun with overwrite to replace`; the key is unchanged | 1 |
| a key of that type exists, `overwrite` | the old key is deleted and a new one made: `generated ...` | 0 |
| unknown type or token | `error: ...` | 1 |

A key of ANOTHER type does not block `generate`: `type rsa` while `id_ed25519` exists
adds `id_rsa`, and `show ssh identity` still shows the ed25519 key. Safe pattern for
xNMS (agreed): `show ssh identity` first; plain `ssh-key generate` (no `type`, no
`overwrite`) only when it printed `(no identity yet`. `overwrite` replaces the key
the file servers trust: never use it in automation.

**Where the identity survives.**

* ISO and tarball nodes: the identity and `known_hosts` live in `/home/xcesp/.ssh`,
  which `copy sw`, `software-install` and `reboot` do not touch. They are kept across
  the §2.6 upgrade. A reinstall from the ISO makes a new node with no identity.
* Swarm devices and other containers: `/home/xcesp/.ssh` is inside the image, not in
  the device's kept state (`cfg`, `lib`, `dsk`, `log`). A swarm `upgrade` (§3.4), a
  `reset` to the container path or any recreate starts with no identity and an empty
  `known_hosts`. Swarm devices do not take software pushes (they change release by
  image), so this does not affect §2.6. The SSH host keys of a device are kept
  (`/var/lib/xcesp/ssh`).

**Releases.** The commands work as described under `-c` from 1.1.1. On 1.0.x the text
is the same, but `-c` could exit 1 on harmless stderr lines; xNMS does not manage 1.0.x
nodes (§0).

### 2.8 Readiness test copy: can the node read from the file server? (4.10.0)

Before a push (§2.6), xNMS checks that the node reaches its file server with the
node's identity (§2.7) and that the server's host key is the recorded one. Two forms;
both read one small file (xNMS keeps e.g. `xcesp/.probe` in the release account) and
run as `ssh xnms@node "<command>" </dev/null`, roles 1-3. The URL path is relative to
the account's login directory (the chroot start directory): `sftp://xnmsrel@xnms/xcesp/.probe`
reads `<login dir>/xcesp/.probe`. First contact records the server's host key in
`/home/xcesp/.ssh/known_hosts` (TOFU, as every `copy`).

**Tier 1, every node from 1.1.1** (measured on xcespserver 1.2.1-dev1, OpenSSH scp):

    copy log sftp://<user>@<server>/<path>/.probe xnms-probe.txt
    delete log xnms-probe.txt

| Case | `copy log` exit | stderr (last line) |
|---|---|---|
| read ok | 0 (stdout ends `transfer complete: <path>`) | — |
| file missing on the server | 1 | `error: transfer failed (exit 1)` |
| key refused, host key changed, server unreachable or refused | 1 | `error: transfer failed (exit 255)` |

Stable: the exit status and `transfer failed (exit <N>)`, with N 255 = SSH level and
N 1 = the file. The tool's own lines before it (on stdout) are for people. A server
that drops packets waits for the TCP timeout (about 75 s measured); xNMS bounds it with
its own SSH timeout. Always run `delete log xnms-probe.txt` after a 0 (exit 0
`deleted: xnms-probe.txt`; exit 1 when the file does not exist).

**Tier 2, `copy probe <url>`** (*xcesppkg 1.2.1-dev2 onward*): the same read with the
same identity, `known_hosts` and options, into a temporary file that is removed again
(nothing is kept on the node), at most 15 s to connect.

| Result | Exit | Output |
|---|---|---|
| read ok | 0 | stdout last line `probe ok` |
| failed | 1 | stderr `error: probe failed: <reason> (<tool message>)` |
| usage (no URL, not `scp://` / `sftp://`) | 2 | `usage: copy probe ...` |

`<reason>`, stable: `auth-refused` (the server refused the node's key), `host-key-changed`
(the server's host key differs from the recorded one), `unreachable` (connection
refused, no route, unknown host name), `timeout` (no answer within 15 s), `not-found`
(no such file), `no-access` (the file exists but cannot be read), `failed` (anything
else), `cancelled` (the SSH session closed). The text in parentheses is the tool's
last message, for people, not stable. All reasons were measured on the dev stack
(2026-12-31). The first stdout line (`probing <scheme>://<host>`) is for people.
Without a terminal nothing is asked (§2.6); a password in the URL works as for `copy`.
Nodes without `copy probe` (up to 1.2.1-dev1 and 1.1.x) print a line starting
`usage: copy {config|sw|` on stderr: recognise them by that text (or by
`server/sw/main/release`) and use tier 1 there.

## 3. Resetting a device (request 2)

*Built 2026-11-29 (delivery step 6), released in xcesppkg 1.1.1-dev3
(xcesp-swarm lives in the xcesppkg repo; image `xcesp:1.1.1-dev3` and later).*

```
xcesp-swarm reset <swarm> <dev> [--soft] [--seed <name>] [--timeout <sec>] [--json]
```

1. Stop the device.
2. Wipe `cfg/` and the config-derived runtime state in `lib/` (users, keys
   and AAA state, ifIndex map, leases, ...). Restore the image defaults.
3. Apply the seed: the swarm's seed, or `--seed <name>` (a seed under
   `/etc/xcesp-swarm/seeds/`, not a path). Write `LICENSE_ENFORCE`.
4. Start the device and wait for health `up` (CLI + SSH) **and** for the
   seed's users and SSH keys to be applied, so a key login works as soon as
   `reset` returns. `--timeout` (10–3600, default 180) bounds the wait.
5. Print the elapsed time. `--json` prints one line,
   `{"device":"twins-007","result":"up"|"timeout","seconds":N.N,"mode":"hard"|"soft"}`.
   The exit status is 0 only when the device is up. `mode` is additive
   (2.4): xNMS may ignore it.

**Failures** (2.4.1). Any failure other than a timeout (unknown or bad
seed name, device not created or above `NODES`, bad option, a failing
`podman stop` / `start`) prints an `xcesp-swarm: …` line on stderr, **no**
JSON line, and exits non-zero (1, or podman's status). So: no JSON line,
or a non-zero exit, or a `result` other than `up` means the reset failed.
Through the delegate a refused call exits 2 (§3.1). A second reset of the
same device waits for the first one's lock for at most `--timeout`
seconds; that wait is **not** part of `seconds` and is bounded on its own,
so one call takes at most twice `--timeout`.

The reset **keeps** the container, the identity (hostname, mgmt IP, MACs),
the SSH host keys (`lib/ssh/`), `instance-machine-id`,
the secrets key (`lib/keys/`, 4.2; the device's key file of §6.5 replaces it, 4.3),
the licence store (`lib/license/`: swarm identity, swarm-wide codes, twin licence;
4.11.0, §6.3) and `dsk/`, `log/`. Licence codes in the config come from the seed like
everything else; swarm-wide codes and the twin licence stay (§6.3). Resets of one device are serialised (a lock per
device).

**`--soft`** (delivery step 7): the device keeps running. The seed's
`xcespserver.conf` becomes the running config with
`xcespcli --replace-config -`, then `save`, then `system activate` (2.7.1:
the seed's users and keys are in effect when `reset` returns, also after a
job that changed and activated them; §2.3). Only `xcespserver.conf` is
applied; other seed files (ini) need the container path. When the soft path
cannot be used (device not up, the seed config is empty, the commit is
rejected, an image without `--replace-config`), `reset` warns on stderr
and uses the container path; the JSON line then says `"mode":"hard"`.

A timer-commit left pending by an earlier job is ended first (`confirm`;
2.4.1): otherwise the `save` would be refused, and the old timer could fire
a light restart during the next job. The soft reset replaces that job's
config anyway. A soft reset keeps the runtime state in `lib/` (leases,
ifIndex map, users and keys state, rewritten from the new config), so a
soft twin is not byte-identical to a freshly reset one; its running and
startup configs are.

**Timing.** First measurements, 2026-11-25 and 2026-11-29. Rootless podman
on a 2-vCPU, 8 GB dev VM, image `xcesp:1.0.1` (2026-11-25) and
`xcesp:1.1.1-dev2` (2026-11-29), empty config or a twin seed (aaa user with
key, hostname):

| Operation | Time |
|---|---|
| 3 devices created + started → CLI answers | ~5 s |
| 10 devices (8 in parallel) → all CLI answer | 24 s |
| `down` of 10 devices | 26 s |
| `up` of 10 stopped devices → all CLI answer | 31 s |
| Idle device | ~17 MB (podman stats), ~45 MB summed process RSS, 2–4 % of one core |
| `reset` (container path), twin seed, until key login works | 17–19 s (5 runs) |
| `reset --soft`, twin seed | 1.0–1.2 s |

The container path is slower than the first estimate (5–10 s): most of it
is the stack's start and the first-start activation of users and keys,
which `reset` waits for. **`reset --soft`** is the time of one commit plus
`save`, so a twin can be reset on every job. Root podman on XNMS1 and a
realistic config (FRR, charon, xcespproc objects deployed) will be measured
and replace these numbers.

**In-device path** (*built 2026-11-29, product feature, ISO too, delivery
step 7*): `xcespcli --replace-config <file>` (`-` = stdin). The file
becomes the whole running config in one commit: top-level nodes that are
not in the file are deleted, and the nodes in the file are taken **exactly**
as written (attributes and children it leaves out are removed too, it is
not a merge). The server checks the whole file first; a rejected file
changes nothing. `--check`, `--timer-commit`, the `OK` / `ERROR:` lines and
the exit statuses are those of §2, §2.1. Role 1 only (it replaces
`management aaa`). A top-level `delete` or `no` line is refused (nested
`no <attr>` lines such as `no shutdown` are config); an empty file is
refused. Both refusals exit **1** ("rejected, nothing applied"), like a
parse error: a top-level `delete`/`no` line gives `ERROR: <source>:<line>: …`, an
empty file `ERROR: <source>: empty config refused …` (an unknown shape for
§2.1: shown as a message). Exit 2 stays "usage or role" (§2): wrong option
combinations, or a role other than 1. Over SSH:
`ssh xnms@node -- --replace-config - [--check|--timer-commit <s>]`.

### 3.1 Delegating to user `xnms` (request: reset without root)

*Built on `next` 2026-11-29 (delivery step 6).* Devices are privileged
containers, so a free `xcesp-swarm exec`/`shell` is root on the host. It
is **not** delegated. Instead, `xcesp-swarm install` ships:

* `/usr/local/sbin/xcesp-swarm-delegate`: a root wrapper that accepts only
  the commands below, checks every argument (swarm and device names, no
  options other than those listed), and runs them only on the swarms listed
  in `/etc/xcesp-swarm/delegate.conf` (`DELEGATE_SWARMS="twins"`). The
  preprod swarm is managed like field nodes and is not delegated, except
  for its size (4.4, §3.3). The file
  is read, not sourced, and must be root-owned and not group or world
  writable; `install` writes it with nothing delegated. `xcesp-swarm` runs
  with an empty environment. A refused call exits 2; `list` shows only the
  delegated swarms.
* `/etc/sudoers.d/xcesp-swarm`:
  `%xnms ALL=(root) NOPASSWD: /usr/local/sbin/xcesp-swarm-delegate`

| Delegated | Not delegated |
|---|---|
| `status`, `health`, `inventory`, `list`, `show` (read only) | `exec`, `shell`, `install` |
| `reset <swarm> <dev> [--soft] [--seed <name>] [--timeout <sec>] [--json]`, where a seed is a name under `/etc/xcesp-swarm/seeds/`, not a path | `init`, `up`, `down`, `destroy` |
| `restart <swarm> <dev>` | `log` (may show secrets), `recreate` |
| `secrets-key <swarm> [<dev>\|all] [--json]` (4.3, §6.5) | |
| `scale <swarm> +<k>\|-<k> [--expect <nodes>] [--timeout <sec>] [--json]`, only on the swarms in `SCALE_SWARMS` (4.4, §3.3) | `scale` to an absolute count |
| `license-id`, `license-codes`, `license-enforce` (4.11.0, §6.3), only on the swarms in `DELEGATE_SWARMS`, never sandboxes; `reset ... --license-from <file> \| --license-clear`. Files below `LICENSE_ROOT` | |

xNMS reaches every twin over SSH like a managed node, so nothing that runs
inside a device is delegated.

**Invocation** (2.4.1). Always the full path and `sudo -n`, so a missing
rule fails at once instead of asking for a password:

```
sudo -n /usr/local/sbin/xcesp-swarm-delegate reset twins twins-007 --soft --json
sudo -n /usr/local/sbin/xcesp-swarm-delegate inventory twins --format json
sudo -n /usr/local/sbin/xcesp-swarm-delegate health twins
```

`<dev>` is `7`, `007` or `twins-007`. stdout and stderr are those of
xcesp-swarm, unchanged (the JSON line on stdout, warnings on stderr), and
so is the exit status; only `list` is filtered. Refused: exit 2 and one
`xcesp-swarm-delegate: …` line on stderr.

**Reading inventories without sudo.** `up` and `scale` write
`/var/lib/xcesp-swarm/<swarm>/inventory.json` (and `.csv`, `hosts`) mode
0644 in directories mode 0755, for **every** swarm, preprod included. User
`xnms` reads them as plain files, as `import-swarm` does; the delegate's
`list` / `inventory` filter only what they print, not the files.

**Twin seeds hold the xNMS key.** Each seed under `/etc/xcesp-swarm/seeds/`
(root-owned, written once when XNMS1 is installed) contains the `management
aaa` user for xNMS with the **xNMS public key** and `sshd-integration
true`. A `reset` therefore leaves the twin reachable with the key. The
xNMS side documents this in its `docs/deploy-xnms1.md`. When the xNMS key
changes, the seeds are updated and the twins reset.

### 3.2 Sandbox swarms for xNMS (2.8)

*Built 2026-11-30 on `next`; owner-approved design; tested under sudo on
XNMS1 by xNMS (A1–A6, B1–B9), symlink refusal and refusal cleanup added.* Group `xnms` creates and destroys whole swarms named
`sbx-<name>` (`[a-z0-9-]{1,20}`, not ending in `-`) through one delegate
command. Preprod and twins are never touched by it.

```
sudo -n /usr/local/sbin/xcesp-swarm-delegate sandbox create sbx-<name> \
     --nodes N --image xcesp:<tag> --seed-dir <dir> [--nets "<n1> .."] [--links "<a>:<if>-<b>:<if> .."]
sudo -n /usr/local/sbin/xcesp-swarm-delegate sandbox up|down|destroy sbx-<name>
sudo -n /usr/local/sbin/xcesp-swarm-delegate sandbox recreate sbx-<name> <dev>|all
```

`status`, `health`, `show`, `inventory`, `reset` and `restart` (§3.1)
accept `sbx-*` swarms too, and `list` shows them.

**Enabling and limits** — keys in the root-owned `delegate.conf`, read
and never sourced:

| Key | Meaning |
|---|---|
| `SANDBOX_SEED_ROOT` | `--seed-dir` must resolve below it; empty = sandboxes disabled (the default) |
| `SANDBOX_IDS` | range of swarm ids for sandboxes, e.g. `40-55`; `create` takes the first free one |
| `SANDBOX_MAX_NODES` | devices per sandbox |
| `SANDBOX_MAX_TOTAL` | devices over all sandboxes |
| `SANDBOX_FLEET_KEY` | 4.3: secrets key of every sandbox, a name under `/etc/xcesp-swarm/keys/`; `create` writes it as the sandbox's `FLEET_KEY`; empty = per-device keys (§6.5) |

**`create`** checks every value, then: the image must be `xcesp:<tag>` and
already loaded on the host (no pull). The seed files are read **as the
calling user** (sudo's `SUDO_USER`), never as root, and only these:
`<dir>/default/{xcespserver.conf,ports}` and
`<dir>/sbx-<name>-NNN/{xcespserver.conf,ports}`, at most 1 MiB each. Other
files (ini) are ignored. A seed file that is a symlink, or resolves outside
`<dir>` (a symlinked device dir), is refused; since the files are read as
the caller, a hard link gives no more than the caller could read anyway.
The files are copied into a root-owned staging dir, which a refused
`create` removes again; the swarm runs with `LICENSE_ENFORCE=false`.
`create` = define + `up` (exit status of `up`); the device names, MACs,
LINKS and ports rules of §4 apply.

**`destroy`** removes containers, networks, state, the definition and the
staged seed (the id is free again). **`recreate`** applies a changed ports
file only after a new `create` (the staged copy is taken at `create`).

Refusals exit 2 with one `xcesp-swarm-delegate: …` line, as in §3.1.

### 3.3 Growing and shrinking a swarm (4.4)

*Built 2026-12-16 on `next`, ships in xcesppkg 1.1.1-dev23. `xcesp-swarm
scale` tested rootless (2 → 3 → 2 → 3 devices with a link and a swarm key;
refusals; lock release); the delegate tested as root on XNMS1 by xNMS
(refusals, `preprod +1` to 53 devices with SSH key login, `-1` back to
52).* Swarms serve the twins
and lab/preproduction, never production (owner, 2026-12-16). An xNMS admin
can add a device to a swarm and onboard it, or remove the last one:

```
sudo -n /usr/local/sbin/xcesp-swarm-delegate scale preprod +1 --json
sudo -n /usr/local/sbin/xcesp-swarm-delegate scale preprod -1 --json
sudo -n /usr/local/sbin/xcesp-swarm-delegate scale twins +3 --expect 12 --json
```

**Enabling and limits** — keys in the root-owned `delegate.conf`, read and
never sourced (§3.1):

| Key | Meaning |
|---|---|
| `SCALE_SWARMS` | swarms whose size group `xnms` may change, e.g. `"preprod twins"`; empty = none (the default). A swarm may be listed here without being in `DELEGATE_SWARMS`: only `scale` is then delegated for it. |
| `SCALE_MAX_NODES` | most devices a scaled swarm may have after `+k`. Required: `scale` is refused while it is unset. A swarm above it can still shrink. |
| `SCALE_MAX_STEP` | most devices one call adds or removes; default 1 |
| `SCALE_MIN_FREE_MB` | host memory (MemAvailable) that must remain after the added devices; default 2048 |

**Arguments.** The step is always relative, `+<k>` or `-<k>`, with
`1 <= k <= SCALE_MAX_STEP`; an absolute count is refused. A step above 1
requires `--expect <nodes>`, the device count the caller believes the
swarm has: the call is refused, and nothing changes, when the swarm has
another count. `--expect` is accepted with a step of 1 too, and is
recommended whenever xNMS acts on a view it read earlier. `--timeout`
(10..3600 s, default 180) bounds the wait of `+k`.

**What `+k` does.** Under the swarm's scale lock (one `scale` per swarm at
a time; a second call waits up to 120 s, then is refused):

1. Checks `--expect`, the ceiling, the image, and the host memory: the
   devices to add need the swarm's `MEMORY` limit each, or, without one,
   the mean memory use of the swarm's running devices, at least 512 MiB
   (1024 MiB when none runs). Refused when MemAvailable minus that is below
   `SCALE_MIN_FREE_MB`.
2. Takes the next numbers after the highest device (`NODES+1` ..
   `NODES+k`). State left in their state directories by an earlier
   operator scale-down is deleted first, so every added device is new:
   seeded, new SSH host keys, new instance identity.
3. Creates the devices exactly as `up` does: config from the seed
   (`<seed>/<swarm>-NNN/` when it exists, else `<seed>/default/`, with the
   placeholders of §3), the secrets key by the precedence of §6.5 (seed
   `fleet.key`, else the swarm's `FLEET_KEY`, written into the new `cfg/`
   as `fleet.key`), `LICENSE_ENFORCE` of the swarm, its networks and
   `LINKS` ends. If a device cannot be created, the devices of this call
   are removed again and `NODES` is restored (exit 1).
4. Writes the inventory, waits until every added device is up (CLI and
   SSH answer and the first-start activation of the seed's users, keys and
   AAA is done, as for `reset`), then writes the inventory again. The SSH
   host keys are generated at the device's first start, so they are in
   `inventory.json` when `+k` returns `up`.

   **Expected time.** It grows with the number of devices on the host:

   | Where | `+1` | `-1` |
   |---|---|---|
   | Rootless, 2–3 devices, image defaults | 12.6–19.1 s | 14.4 s |
   | XNMS1, preprod 52 → 53 (72 devices running on the host), preprod seed | 95.1 s | 55.9 s |

   Each inventory write reads every device of the swarm (its image and
   host keys) with separate container-engine calls, and `+k` writes the
   inventory twice; the engine also answers more slowly with many
   containers. `-1` includes the device's orderly stop. Use
   `--timeout 300` for `+1` on a large swarm.

**What `-k` does.** Removes the `k` highest devices (`NODES` down to
`NODES-k+1`), never one from the middle, deletes their state directories
(config, keys, logs, recordings), and writes the inventory. A later `+1`
therefore brings the same number back as a new device. Removing a device
does not touch the others: a `LINKS` end on a remaining device stays,
without carrier, until its peer comes back.

**Result.** One JSON line with `--json`, on stdout:

```json
{"swarm":"preprod","from":40,"nodes":41,"added":["preprod-041"],"removed":[],"result":"up","seconds":63.2,"left":[]}
{"swarm":"preprod","from":41,"nodes":40,"added":[],"removed":["preprod-041"],"result":"removed","seconds":1.4,"left":[]}
```

`result` is `up` (all added devices up), `timeout` (created, not all up
within `--timeout`; the devices stay, `NODES` stays raised, exit 1),
`removed`, or `failed` (4.4.1: `-k` could not remove a device; `NODES` is
lowered, the device that is still there is listed in the additive field
`left`, not in `removed`, keeps its state and is listed by `up` as above
`NODES`, exit 1). `left` (4.4.1) is always present, `[]` unless `failed`. Additive fields may follow (§5 stability
rule).

Whatever the outcome, the inventory files match `NODES` and the containers
when `scale` returns (4.4.1). A device counts as removed when its container
no longer exists: an error that the container engine reports after it has
removed the container (seen on XNMS1: `netavark: setns: IO error: Invalid
argument` during the network teardown) is printed as a warning on stderr.
This holds for every command that removes devices (`scale`, `recreate`,
`destroy`).

**Exit status.** 0 done; 1 failure or `timeout`; 2 refused, with one line
on stderr: `xcesp-swarm-delegate: …` for arguments and policy (swarm not in
`SCALE_SWARMS`, step, missing `--expect`), `xcesp-swarm: scale: …` for the
checks made under the lock (`--expect` mismatch, ceiling, at least 1
device, image, host memory, another scale still running). A refusal
changes nothing.

**Links.** Every device is created with all its `LINKS` ends, also those
whose peer is above `NODES`. When `+1` creates the peer, its end joins the
same link bridge and the link comes up; nothing else is needed. Exception:
a lower device created before the link was added to `LINKS` lacks the end
until `recreate` (operator, §4); `up` warns about it.

**Notes.**

* A new device gets a new instance identity, but the same licence key as every
  device of its swarm, and the swarm-wide codes (4.11.0, §6.3).
* The operator's `xcesp-swarm scale <swarm> <N>` keeps its behaviour
  (absolute count, state of removed devices kept). The relative form and
  the options `--expect`, `--max`, `--min-free`, `--fresh`, `--purge`,
  `--wait`, `--timeout`, `--json` are available to the operator too; the
  delegate always passes `--fresh --wait` with `+k` and `--purge` with
  `-k`.
* Sandboxes (`sbx-*`) are not scaled: they are created with their size
  (§3.2).

### 3.4 Moving swarm devices to another image (4.8.0, *xcesp-swarm in xcesppkg 1.1.1 GA, no new image*)

`copy sw` / `software-install` do not last on a device: the software lives in the
image, and it is lost when the container is re-created. A swarm device changes release
by changing image:

    podman load -i xcesp-<tag>.tar                        # operator, on the swarm host
    sudo -n /usr/local/sbin/xcesp-swarm-delegate upgrade preprod --image xcesp:<tag> \
         [--devices <list>|all] [--expect-version <v>] [--timeout <sec>] [--keep-going] --json

* **Devices.** `all` (default) or a list: `1,5,7`, `3-6`, `preprod-001 preprod-002`.
  One device at a time (rolling): the device's container is removed and created again
  from the new image with the **same state directory** (config, startup config, SSH
  host keys and `xnms` keys, licence identity, secrets key, `dsk/`, `log/`), then the
  command waits until its CLI and SSH answer (`--timeout`, default 300 s per device,
  30..3600). The other devices stay in service.
* **First failure stops.** A device that does not come up within the timeout ends the
  call; the devices after it are `skipped` (with `--keep-going` the call goes on).
  The failed device keeps the new image; `upgrade ... --image <old> --devices <it>`
  moves it back.
* **Image of the swarm.** When every device of the swarm runs the new image after a
  successful call, it becomes the swarm's pinned image (`IMAGE` in the definition,
  used for devices added by `scale`), `"pinned":true`. After a call with some
  devices only, those devices keep their own image: the inventory's per-device
  `image` / `xcesp_version` (§5) show it, and `recreate`, `up` and `reset` keep it.
* **Refused, exit 2, nothing changed:** image not loaded, not an XCESP image,
  `--expect-version` differs from the image's version, a device outside 1..`NODES`,
  another `scale` or `upgrade` of the swarm running (waits up to 120 s first), a
  swarm not in `UPGRADE_SWARMS`, an option that is not delegated.
* **Progress** (4.10.0, wish list K4; *xcesp-swarm in xcesppkg 1.2.1-dev2*). With
  `--json`, stdout carries one JSON line per event while the call runs, each written
  in one piece as it happens (the delegate passes them through unbuffered):

  ```json
  {"event":"start","swarm":"preprod","device":"preprod-007","from":"xcesp:1.1.1","image":"xcesp:1.1.2","index":7,"total":52}
  {"event":"device","swarm":"preprod","device":"preprod-007","from":"xcesp:1.1.1","image":"xcesp:1.1.2","xcesp_version":"1.1.2","result":"up","seconds":83.4,"index":7,"total":52}
  ```

  `start` when a device begins, `device` when it is done (`result` as in the result
  line below; a `skipped` device gets only a `device` line, with `seconds` 0). `index`
  counts 1..`total` over the listed devices, in the order they are moved. Order: for
  each device `start` then `device`, then the result line last. A refused call (exit 2)
  prints no progress lines. xcesp-swarm 4.8.0-4.9.0 (xcesppkg up to 1.2.1-dev1) print
  only the result line.
* **Result.** With `--json`, the last line on stdout:

  ```json
  {"event":"result","swarm":"preprod","image":"xcesp:1.1.1","xcesp_version":"1.1.1","result":"done","pinned":true,
   "devices":[{"device":"preprod-001","from":"xcesp:1.1.1-dev25","result":"up","seconds":16.9}]}
  ```

  `"event":"result"` from 4.10.0 (a reader that takes the last line keeps working).

  `result` = `done` | `failed`; per device `result` = `up` | `timeout` | `failed` |
  `skipped`, `from` = the image it ran before. Additive fields may follow (§5
  stability rule). **Exit status:** 0 every listed device up; 1 any device not up;
  2 refused.
* **Delegation.** `delegate.conf` key `UPGRADE_SWARMS="preprod twins"` (empty = none;
  `xcesp-swarm install` writes the key, empty, into a new file; add it by hand to an
  existing one). `--image` must be `xcesp:<tag>`. Loading the image file stays an
  operator step (root on the host); there is no image signature check yet.
* **Twins** follow the version of the node they mirror (§6.1): upgrade a twin together
  with its field node, with the twin's device list.
* **Loading the image** from xNMS: §3.5 (from 4.10.0).

### 3.5 Swarm images: list, load, remove (4.10.0, *xcesp-swarm in xcesppkg 1.2.1-dev2, no new image needed*)

Every command runs as `sudo -n /usr/local/sbin/xcesp-swarm-delegate <command>`. Image
names are `xcesp:<tag>` (podman shows `localhost/xcesp:<tag>`; the commands accept and
print the short form).

**`images [--json]`**, read only, always delegated. With `--json`, one line per loaded
`xcesp:<tag>` image, sorted by tag version:

```json
{"image":"xcesp:1.1.2","tag":"1.1.2","xcesp_version":"1.1.2","image_id":"6b6979fd1c96",
 "size_bytes":520627834,"created":"2026-12-30T09:45:57Z",
 "used_by":[{"swarm":"preprod","default":true,"devices":["preprod-001","preprod-002"]}]}
```

`xcesp_version`: the image's label `xcesp.version` (images built from xcesppkg
1.2.1-dev2: `container/build.sh` and `docker/build.sh` also set
`org.opencontainers.image.version` = the tag version, `.revision`, `.created`), else the
version in `/var/xcesp/mainsw/VERSION` inside the image (older images; slower: a
throw-away container is started once per image). `image_id`: the first 12 hex digits.
`created`: when the image was built, UTC. `used_by`: every swarm on the host (not only
delegated ones) whose pinned `IMAGE` is this image (`default` true) or that has devices
running it; `[]` = unused. Exit 0; 3 = the container engine is not available. Without
`--json` a table for people (not stable).

**`image load <file> --sha256 <hex> [--json]`**, only when `delegate.conf` sets
`IMAGE_LOAD_ROOT` (a directory xNMS writes the image tars to, e.g.
`/var/lib/xnms/images`; empty or missing = refused). The flow for xNMS:

1. Download `xcesp-<v>-x86_64.tar` (arm64 modem: `xcesp-modem-<v>-arm64.tar`) with the
   release's `MANIFEST.json` and `MANIFEST.json.sig`; verify the signature with the
   release public key; take the expected hash from `MANIFEST.json`:
   `sha256["ctr-x86_64"]` (file name in `"ctr-x86_64"`), resp. `"ctr-modem-arm64"`.
   No signed hash, no load (final releases from 1.2.1 GA are signed; 1.2.1-devN
   pre-releases have unsigned manifests).
2. Put the tar below `IMAGE_LOAD_ROOT` and call
   `image load /var/lib/xnms/images/xcesp-<v>-x86_64.tar --sha256 <hex> --json`.

The delegate accepts only an absolute path of a regular file (no symlink) below
`IMAGE_LOAD_ROOT`, copies it into a root-owned staging directory, and loads the copy
only when its SHA-256 is `<hex>` and the archive holds exactly one image tagged
`xcesp:<tag>` that is an XCESP image. Result with `--json`, one line:

```json
{"result":"ok","action":"loaded","image":"xcesp:1.2.1","tag":"1.2.1","xcesp_version":"1.2.1","image_id":"0d2c4e1a9b7f"}
```

`action` = `loaded`, or `already-loaded` when that tag is already loaded with the same
image id (nothing changes). **Exit status:** 0 ok; 1 refused by a check, nothing loaded
(message on stderr `xcesp-swarm: image load: <reason>`): SHA-256 mismatch, not an image
archive, more than one image or another name than `xcesp:<tag>`, the tag already loaded
with ANOTHER image (`image remove <tag>` first), not an XCESP image; 2 refused by the
delegate (not delegated, path not below `IMAGE_LOAD_ROOT`, not a regular file, usage);
3 container engine not available. The delegate does not check the signature: xNMS does.
xNMS may delete its tar after exit 0.

**`image remove <tag> [--json]`**, same gate. Refused, exit 1, while `images` shows the
image as used (a swarm's pinned `IMAGE` or any device); exit 1 also when the tag is not
loaded. Result `{"result":"ok","action":"removed","image":"xcesp:<tag>",...}`, exit 0.

**Stability rule** as §5: key names, values and exit codes change only with a new
version of this contract; more keys may follow. `xcesp-swarm images`, `image load` and
`image remove` work the same for the root operator.

## 4. Ports and topology (request 3)

**Ethernet only.** A container has no E1/T1 engine, no serial ports and no
SFPs.

| Field port | In a swarm |
|---|---|
| Ethernet | traffic interface (below) |
| E1/T1 (TDM) | dedicated XCESP containers running **TDMTEST** services (software TDM, no E1 engine). A twin checks the config and the software TDM paths, not the physical layer. |
| Serial (modem DTE) | the **TCP equivalent** of the modem DTE endpoint |
| SFP | not available, no equivalent |

**Port names.** There are two levels, and both are already in XCESP
(*exists*).

* The XCESP `interface <name>` is the logical port name that xNMS sees in
  the config. `device <linux-dev>` maps it to the Linux interface.
* Linux interface names have at most 15 characters and cannot contain `/`.
  The swarm makes the Linux names match the field node, so the field config
  is replayed unchanged.

  *Built 2026-11-30 on `next` (delivery step 8):* an optional per-device
  file `<seed>/<device>/ports` (else `<seed>/default/ports`), one line per
  interface to rename, `<network-or-link> <linux-name>`, for example
  `net1 enp3s0` or `l002 p2p9`. The key may also be the default name
  (`eth3`), which is needed when both ends of one link are on the same
  device. `#` lines are comments. Podman creates each interface with its
  final name; nothing is renamed after XCESP has started. Without the file
  the names are `eth1..ethN` for the traffic networks (in order) and the
  `LINKS` name for each link end. A name is 1–15 of `A-Z a-z 0-9 _ . -`
  (no `/`), not `eth0` (mgmt) or `lo`, and unique on the device; a bad
  file stops `up` for that device with an `xcesp-swarm:` error. The ports
  file is not copied into the device's `cfg/`, and a `<seed>/<device>/`
  holding only `ports` still takes its config from `<seed>/default/`.

**Topology** (*built 2026-11-30, delivery step 8*):

* **Shared L2 networks.** `TRAFFIC_NETS` may list any number of them
  (bridges `xs<id>n<k>`). The names `l000`–`l999` are reserved for links.
* **Point-to-point links.** `LINKS="001:eth3-002:eth3 …"` in the swarm
  definition (`init --links`) gives each link its own 2-port internal
  bridge `xs<id>l<n>`; link *n* (in `LINKS` order) is the network `lNNN`.
  **Append only:** removing or reordering entries renumbers the links.
  Both ends on one device are allowed if the interfaces differ. An end on a
  device above `NODES` stays unconnected (`up` warns). In a `LINKS` entry an
  interface name has no `-`; the ports file can rename the end to any valid
  name. MAC of a link end: see the layout below.
* **MAC layout** (6 octets, hex; 2.5.1), for device number *d* (1–999):
  `02:58:<id>:<net>:<d-hi>:<d-lo>`, where `<d-hi>:<d-lo>` is *d* as a
  16-bit number (device 1 = `00:01`, device 300 = `01:2c`) and `<id>` the
  swarm id. `<net>` is `00` for mgmt (`eth0`), `<k>` (`01`, `02`, …) for
  the *k*-th `TRAFFIC_NETS` network, and `80 + j` (`81`, `82`, …) for the
  device's *j*-th link end, counted in `LINKS` order. Example, swarm 2,
  device 1: mgmt `02:58:02:00:00:01`, net1 `02:58:02:01:00:01`, first link
  end `02:58:02:81:00:01`. So every MAC in a swarm is unique, and swarms on
  one host never share one.
* **Interfaces exist from creation.** Podman attaches networks when it
  creates the container. After a change of `TRAFFIC_NETS`, `LINKS` or a
  ports file, `up` lists the devices whose networks differ, and
  `xcesp-swarm recreate <swarm> <dev>|all` re-creates them from the
  definition. The state (`cfg/`, `lib/`, host keys, machine-id) is kept,
  as with `scale`. A renamed interface alone is not detected: re-create the
  device after editing its ports file.
* **Limits.** At most 999 devices per swarm, and at most 1024 ports per
  Linux bridge (shared networks: one port per device). At most 127 link
  ends per device.

### 4.1 Field configs with E1/T1, serial or SFP ports (replay unchanged)

Checked in the code (*exists*): whether XCESP accepts a config never
depends on the hardware that is present. Parsing, the schema, the Python
validation hooks and the licence gates read only the config, and no hook
looks for devices, TDM ports, ttys or SFPs. So a twin **accepts** a field
config with E1/T1, serial or SFP references, and **rejects it exactly when
the field node would** (same image version, see §6.1).

What the twin cannot show is the result *after* the commit: objects bound
to missing hardware deploy and then report down (no device, LOS, link
down) in `show status`. For xNMS:

* **No transform is needed for accept/reject.** Replay the config unchanged.
* **Not validated by a twin:** physical-layer state and alarms of E1/T1
  ports, serial line control (DTR/RTS/CTS, real baud rates), SFP/optics,
  clock recovery from a real line, and anything measured on the wire.
  Treat `show status` of those objects on a twin as meaningless.
* **One platform check:** TDM-PW FEC (`fec-data`, `fec-protect`) is allowed
  only on x86_64. Twins are x86_64, so a twin accepts FEC that an arm64
  field node rejects. xNMS must check FEC against the node's architecture
  (in its inventory) itself.
* **`device <linux-dev>` bindings** need no ports file on a twin: a
  binding to a Linux device that does not exist is accepted, the object
  deploys and reports down. The one config item that reads a Linux device
  is `server … / license-auth mac-device <dev>`. In a container it is ignored:
  swarm devices use `swarm-mac` or `twin` (4.11.0, §6.3).
* Transforms are still needed for the **mgmt** part, not for hardware
  ports. See §6.2.

### 4.2 Config items that can cut management reachability (2.6)

*Built 2026-11-30 on `next`.* `xcesppkg/swarm/mgmt-impact.json` lists the
config items whose change can cut the access of a management system to a
node (SSH, CLI port, web, SNMP). It is **generated from the schema** by
`swarm/xcesp-mgmt-impact.py`, not written by hand. The xcesppkg build
refuses to package a schema whose list is out of date, so the file at an
xcesppkg release tag is the list of that release. The generator also fails
when a schema change adds a node type that nobody has classified yet, or
when a listed attribute or node disappears.

```json
{
  "schema_version": 1,
  "host_context": "router/default",
  "reasons": { "access": "who may log in and how: …", … },
  "entries": [
    { "path": "management/aaa", "node": "aaa", "attrs": null, "subtree": true, "reason": "access" },
    { "path": "router/default/vrf/*/interface/*", "node": "interface",
      "attrs": ["shutdown", "mtu", "type", "phy-managed"], "subtree": false, "reason": "link-state" },
    …
  ]
}
```

* **`path`** has the config-path form of §2.1, with `*` for any instance
  name. `router/default` is the host's own routing context, where
  management traffic arrives; most entries are below it. Entries under
  `router/*` hold for every router (binding the management port in another
  router moves it out of the host context).
* **`subtree: true`**: the node and everything below it. **`attrs`**: only
  these attributes of the node; its other attributes were checked and
  cannot cut management.
* **`reason`** is a stable id: `access`, `service`, `address`,
  `link-state`, `port-binding`, `routing`, `vrf`, `filter`, `ipsec`.
  `reasons` gives the text. A new id may be added; xNMS treats an unknown
  id as "can cut management".
* **Creating or deleting a node** that matches the path of an entry
  touches that entry, whether it lists `attrs` or a subtree, and so does
  creating or deleting any node above it (2.6.1). Deleting the management
  interface, deleting its VRF, or moving it to another VRF (deleted under
  one, created under the other) are such changes.
* **Matching is a union** (2.6.1): one path can match several entries
  (`router/default/vrf/*/interface/*` is in four, for `address`,
  `link-state`, `port-binding` and `filter`); `(path, node)` is not unique.
  A change touches every entry it matches and carries all their reasons.
  An error path that ends with an attribute name matches the entry of its
  node when the attribute is in `attrs`.
* **Not listed**, after checking: DNS, NTP, DHCP server/relay, VRRP, BFD,
  MPLS-LDP, QoS, GRE / L2TP / VXLAN tunnels, monitors, the `server` node
  (licences, processes, CPU layout, feature flags: turning
  `dynamic-routing` or `ipsec` off while a router still uses it is
  rejected), `management system`, the TDM/MODEM `domain`. `router default` `shutdown` / `forwarding` and the default VRF's
  `shutdown` change only the reported status in the host context and are
  not listed; `shutdown` of a non-default VRF is (`vrf`).
* **Use for the replica transform (§6.2):** the items of a backup that
  match `access`, `address`, `routing`, `vrf` or `port-binding` on the
  management interface are what the transform replaces with the twin's.
  **Use for changes:** a change that touches a listed item gets
  `--timer-commit`. The list says *can* cut, not *will*: whether it does
  depends on which interface carries management, which a config does not
  mark (on an ISO node the management address is set outside the config by
  the first setup, and `unmanaged-address` leaves it alone).

`--replace-config` replaces `management aaa` (`access`), and `--check`
does not catch a file that drops the caller's own user or key. *Wished for
version 3 (optional):* a server-side guard against that (§9 point 4).

## 5. Inventory (request 5)

`<state>/inventory.json` is written on every `up`, `scale` and `recreate` (not on `reset`, which changes nothing it lists). `scale +k` writes it again when the added devices are up, with their SSH host keys (§3.3). Every write is atomic (4.4): the file is written under a temporary name in the same directory and renamed over the old one, so a reader sees either the previous or the new inventory, never a partial one.
`xcesp-swarm inventory <swarm> --format json` prints the same data.

**Stability rule.** Adding fields keeps `schema_version`. Renaming or
removing a field, or changing its meaning, increases it. xNMS must ignore
fields it does not know.

```json
{
  "schema_version": 1,
  "generated": "2026-12-01T10:00:00Z",
  "swarm": "replica", "id": 2,
  "image": "xcesp:1.1.1-dev3", "xcesp_version": "1.1.1-dev3",
  "mgmt": { "subnet": "10.202.0.0/16", "gateway": "10.202.0.1" },
  "networks": [
    { "name": "net1", "kind": "shared", "bridge": "xs2n1" },
    { "name": "l001", "kind": "link",   "bridge": "xs2l1",
      "ends": [ { "device": "replica-001", "interface": "eth3" },
                { "device": "replica-002", "interface": "p2p9" } ] }
  ],
  "devices": [
    {
      "device": "replica-001", "index": 1, "container": "xsw-replica-001",
      "image": "xcesp:1.1.1-dev3", "xcesp_version": "1.1.1-dev3",
      "mgmt_ip": "10.202.0.11", "mgmt_mac": "02:58:02:00:00:01",
      "ssh_port": 22, "cli_port": 9900,
      "ssh_host_keys": { "ed25519": "SHA256:…", "rsa": "SHA256:…" },
      "interfaces": [
        { "name": "eth0",   "network": "mgmt", "mac": "02:58:02:00:00:01" },
        { "name": "enp3s0", "network": "net1", "mac": "02:58:02:01:00:01" },
        { "name": "eth3",   "network": "l001", "mac": "02:58:02:81:00:01" }
      ]
    }
  ]
}
```

* **`xcesp_version`** is read once per image, without logging in.
* **`ssh_host_keys`** are read from the state directory, without logging
  in. They are present once the device has started at least once.
* **`image` / `xcesp_version` per device.** Each device carries the image
  it actually runs. They can differ from the swarm's pinned image during an
  upgrade rehearsal. The swarm-level fields give the default for new
  devices.
* **`ends`** (link networks, 2.5): the device and its interface name (after
  the ports file) of each connected end; an end on a device above `NODES`
  is left out. **`interfaces`** of a device carry the final names and
  `network` = a `TRAFFIC_NETS` name, a link name (`l001`) or `mgmt`.
* **Runtime state** (health) is not in the inventory. `xcesp-swarm status`
  and `xcesp-swarm health` report it.

## 6. Answers (request 6)

**Container and ISO behaviour.** Both install the **same Debian 13 XCESP
package** with the same `install.sh`, so the CLI, schemas and config output
are the same binaries and the same files. The container is not a perfect
copy of an ISO node, though:

* There is no systemd. A stand-in `systemctl` is used instead, and
  `reboot` restarts the XCESP stack, not a host.
* There is no hardware (section 4).
* `copy sw` / `software-install` do not survive re-creating the container.
  Upgrading means a new image.
* NETCONF is absent in both, since Debian 13 does not package sysrepo.

A twin is valid for config and control-plane behaviour, not for hardware
behaviour.

### 6.1 Version fidelity

**A twin runs the field node's 1.1.x line**: image `xcesp:<major.minor>.*`,
the newest patch of that line, or the node's exact version when xNMS asks
for it. xNMS reads the version per device from the inventory (§5). A twin
from another line can accept config that the node rejects (new nodes and
attributes), and its `show running` can differ in new defaults.

### 6.2 Seeding a twin from a backup

`--merge-config` is a **union**: nodes and attributes of the seed that are
not in the backup stay. Attributes in the backup override the seed's. So
after a plain `reset`, *seed + merged backup* is **not** equal to the
backup. It keeps the seed's mgmt and aaa entries. Worse, the backup's own
mgmt interface would move the twin off its swarm mgmt IP, so xNMS would
lose the twin.

Agreed flow:

1. `reset <swarm> <dev>` (or `--soft`).
2. xNMS applies the **replica transform** to the backup. It replaces the
   field mgmt interface address and route and the field `management aaa`
   with the twin's (taken from the seed). Everything else stays unchanged
   (§4.1).
3. `--replace-config -` with the transformed backup: the twin's running
   config is then **exactly** the transformed backup.
4. Apply the job with the change sequence (§2.1).

`--replace-config` is released in xcesppkg 1.1.1-dev3 (delivery step 7,
§3). On 1.1.1-dev2 twins, use a **minimal seed**: only
the mgmt interface and the aaa user, nothing the backup redefines. After
step 1, merging the transformed backup then gives the same result.

### 6.3 Licensing swarms and twins (4.11.0, *xcesppkg 1.2.1-dev4 and its images; node side also xcesppkg 1.1.4*)

Agreed by xNMS and owner-approved 2027-01-02 (replaces "licensing on twins", 2.x-4.10).
Sandboxes (`sbx-*`) stay unlimited: they always run with `LICENSE_ENFORCE=false`, and
xNMS labels their results "licence not checked". Devices on images older than
1.2.1-dev4 (1.1.4 for the node side) ignore everything below: no key, as before.

**Licence key of a node.** A licence code is bound to a 12-hex-digit key. The node shows
which key it uses and how it got it (`server/license/auth`, `server/license/key`, §2.2):

| `license-auth` (server 1) | Key | Where |
|---|---|---|
| `system-mac` | derived from the host's machine id | ISO and tarball nodes |
| `mac-device <if>` | the MAC of interface `<if>` | ISO and tarball nodes (ignored in containers) |
| `swarm-mac` | derived from the swarm identity (below); the same on every device of the swarm | swarm devices only |
| `twin` | the key of the field node the twin mirrors, set at reset (below) | swarm devices only |

On a swarm device a config without `license-auth` uses `swarm-mac`, or `twin` once a
twin licence was handed over. A commit with `license-auth swarm-mac` or `twin` on a node
that is not a swarm device is refused (`ERROR: license-auth swarm-mac: this node is not a
swarm device (valid here: system-mac, mac-device <interface>)`, §2.1).

**Swarm identity.** `xcesp-swarm init` creates one random identity per swarm and keeps it
root-only on the host as `/etc/xcesp-swarm/<swarm>.license-id` (0600). A swarm defined
before 1.2.1-dev4 gets it at its next `up`, `upgrade`, `scale`, `reset` or `license-id`.
Every device receives a value derived from it, which its xcespserver stores encrypted in
the device's kept state (`lib/license/`), bound to the swarm: it is not a plain file to
copy into another container or swarm. It survives `scale`, `recreate`, `upgrade` and
`reset` (both forms). All devices of a swarm show the same key, so one set of codes
licenses the whole swarm.

* `license-id <swarm> [--json]` (delegated, read only) prints the key (JSON
  `{"swarm":"..","key":"<12 hex>"}`), also before any device runs, for ordering codes.
* **Backup by xNMS:** `license-id <swarm> --export [--json]` (delegated) prints
  `{"swarm":"..","license_id":"<64 hex>","key":"<12 hex>"}`. xNMS keeps it encrypted in
  its secret store and its server backup: whoever holds it can make the same key.
* **Restore:** `license-id <swarm> --import <file> [--force] [--json]` (delegated,
  `<file>` below `LICENSE_ROOT`: the `--export` JSON, or the 64 hex digits) for a swarm
  set up again on a new or restored host. Refused (exit 1) when the swarm already has a
  different identity, unless `--force`. Existing devices get it at once (running devices
  within 5 s, stopped devices at their next start); JSON
  `{"swarm":"..","key":"..","result":"imported","devices":<n>}`.
* **Moving a swarm** to another host: `<swarm>.conf`, `<swarm>.license-id`,
  `<swarm>.license-codes` and the state directories move together.
* If `<swarm>.license-id` is lost and was not exported, the next command above creates a
  new identity: the key changes and new codes are needed.

**Swarm-wide codes.** The swarm tool keeps the codes per swarm, like the secrets key, in
`/etc/xcesp-swarm/<swarm>.license-codes`:

    xcesp-swarm license-codes <swarm> --set <file> | --add <code> | --remove <code> | --list [--json]

Delegated for `DELEGATE_SWARMS`, refused for sandboxes (`--list` excepted); `<file>` below
`LICENSE_ROOT`, one code per line (blank lines and `#` comments ignored; any other line
that is not 40 hex digits refuses the whole file). The tool writes them into every
existing device and into every device added by `scale` or reset, and they survive
`scale`, `recreate`, `upgrade` and `reset`. They live in the licence store, **not in the
device config**: no commit and no restart, a running device applies them within 5 s
(status keys, §2.2). Codes in a device's own config keep working; a code in both places
counts once. JSON: `{"swarm":"..","key":"..","codes":["<40 hex>",..]}`, and after a
change also `"result":"done"|"failed","devices":[{"device":"..","result":"ok"|"failed"},..]`.
`--list` with the status keys is xNMS's licence view.

**Enforcement.** `LICENSE_ENFORCE` stays a per-swarm setting (swarm definition, default
`false`):

    xcesp-swarm license-enforce <swarm> true|false [--timeout <sec>] [--json]

Delegated for `DELEGATE_SWARMS`, refused for sandboxes, one at a time with `scale` and
`upgrade` (same lock). It sets `LICENSE_ENFORCE` in the swarm definition and in every
device, and restarts the running devices one at a time (state kept); a stopped device
takes it at its next start. With `--json` it prints the §3.4 progress lines:
`{"event":"start","swarm":"..","device":"..","index":i,"total":n}` before and
`{"event":"device","swarm":"..","device":"..","result":"up"|"stopped"|"timeout"|"failed","seconds":s,"index":i,"total":n}`
after each device, then
`{"event":"result","swarm":"..","license_enforce":true|false,"result":"done"|"failed","devices":[..]}`.
xNMS leaves a device alone (no backups, probes or jobs) between its `start` and `device`
lines. With `true`, a device without a valid code for its key runs unlicensed (licensed
features off, licensed counts 0, so commits over the limits are refused): install the
codes first, then turn enforcement on. Exit status 0 when every device ends `up` or
`stopped`.

**Twins: the field node's licence.** A twin enforces exactly the licence of the field node
it mirrors:

1. xNMS reads the field node's key, `server/license/key` (§2.2; on nodes without the key,
   for people: `show server`), and its `license-code` lines from the field node's config
   backup.
2. At reset, xNMS hands them over through the delegate:
   `reset <twin-swarm> <dev> --license-from <file> [--soft] [--seed <name>] [--json]`,
   `<file>` below `LICENSE_ROOT`, JSON `{"key":"<12 hex>","codes":["<40 hex>",...]}`.
   The twin stores them encrypted like the swarm identity and uses `license-auth twin`.
   They stay until a reset with `--license-from` (replaces them) or `--license-clear`
   (the device goes back to `swarm-mac`).
3. The twin decodes the codes against the field node's key: a code of another key, or an
   edited one, is refused (`server/license/codes/invalid`), the same check as on the field
   node. With its swarm's `LICENSE_ENFORCE=true`, a twin run refuses what the field node
   would refuse, and xNMS drops "licence not checked" for it.

**Status keys**: §2.2, `server/license/*`. `show server` shows the method and the key for
people (`Authentication : swarm-mac  (key: ..)`); xNMS reads the keys.

**Host side.** `delegate.conf` key `LICENSE_ROOT` (§3.1): the directory below which the
files of `license-id --import`, `license-codes --set` and `reset --license-from` must lie
(regular files, at most 64 KiB, copied root-owned before use); empty = those refused.
`install` writes the key, empty, into a new `delegate.conf` and notes when an existing one lacks it.

### 6.4 Limits per host

Root podman. Memory and CPU per device: first numbers in §3, final ones
from the XNMS1 run. Further limits:

* `xcesp-swarm preflight` checks these sysctls and warns when they are
  below the recommended value:
  * `fs.inotify.max_user_instances` 8192
  * `fs.inotify.max_user_watches` 524288
  * `net.ipv4.neigh.default.gc_thresh3` and `net.ipv6.neigh.default.gc_thresh3` 8192
  * `kernel.pid_max` 4194304
  * `fs.file-max` 1000000
  * `net.bridge.bridge-nf-call-iptables` must be 0
* `nf_conntrack_max` will be added to these checks (mgmt NAT).
* At most 1024 ports per bridge.
* Each device is a privileged container with its own FRR, charon and
  xcespproc. Measuring memory per device on XNMS1 is the first test after
  SSH lands.

### 6.5 Secrets and the fleet key (4.2)

**Format.** Every secret of a config (aaa keys, SNMP communities, IPsec
PSKs, NTP and 802.1X keys) is stored `${enc:v2:<kid>:<b64>}`; `<kid>` = the
first 8 hex of sha256(key). A node decrypts a value only with the key its
kid names. 1.0.x values `${enc:v1:<b64>}` are still read; every value a
1.1.1 node writes is v2. xNMS treats the values as opaque strings: it never
decrypts or builds them.

**Key modes** (per node): `machine-id` (default, a per-node key: a config
moves to another node only with its secrets re-entered), `fleet` (key
installed with `secrets-key install`: the config of any node with that key
applies to any other), `lab` (the fixed word `PASS`, the same on every
node: sandbox swarms only, no protection).

**Commands** (§2 rules; role 1 except `show`):

| Command | Effect | Exit |
|---|---|---|
| `ssh <node> secrets-key install < fleet.key` | First line of stdin = the key (>= 32 chars). Active key = it; the old one becomes a previous key (decrypt only); running and startup re-encrypted at once (the saved state does not change). | 0; 1 = refused (`error: …` on stderr: key too short, `key <kid> is already the active key`, timer-commit pending, legacy key list) |
| `secrets-key lab` / `secrets-key remove` | Same, with the lab key / back to machine-id. | 0 / 1 |
| `secrets-key retire <kid>\|all` | Delete a previous key. Refused while the running, startup or commit-history configs use it. | 0 / 1 |
| `show secrets-key` | Mode, active key, previous keys, kids used by running / startup. | 0 |
| bad syntax | usage on stderr | 2 |

The key is never on a command line, in a reply or in a log.

**Status keys** (§2.2): `server/secrets/mode` (`machine-id` \| `fleet` \|
`lab`), `fingerprint` (kid of the active key; empty in machine-id mode),
`previous` (kids, comma-separated), `undecryptable` (count of running-config
secrets no installed key decrypts). xNMS can check that a node belongs to a
fleet by comparing `fingerprint` with the kid of the fleet's key, without
reading the key.

**Twins from field backups (§6.2).** A backup's secrets name the field
node's kid. The twin must hold that key, else `--replace-config` /
`--merge-config` is refused (§2.1 error lines); the error names each secret
and the kid it needs:

```text
<config path> (key <kid>): encrypted value cannot be decrypted on this node (installed keys: <kids>); re-enter it or install the key it was encrypted with (secrets-key install)
```

So for a fleet that uses a fleet key, the twin gets the same key: the
replica transform leaves the secrets unchanged. A field node in
machine-id mode has a key no twin can have: its secrets must be re-entered
(the replica transform replaces them) or the field node moves to a fleet
key first.

**Swarm-wide key and seed files (4.3).** The key a device gets from
xcesp-swarm is, in this order:

1. `<seed>/<device>/fleet.key` (e.g. `seeds/twins/twins-007/fleet.key`);
2. `<seed>/default/fleet.key`;
3. the swarm's `FLEET_KEY=<name>` (swarm definition, `init --fleet-key
   <name>`) = `/etc/xcesp-swarm/keys/<name>.key`;
4. none: the device keeps the key it has (machine-id on a new device).

A key file holds the key on its first line, or `PASS` for the lab key.
**The key is the first line with CR characters removed; spaces are part of
the key.** Its key id is the first 8 hex of sha256 of exactly that string.
xcesp-swarm (`show`, `secrets-key` output), the device
(`server/secrets/fingerprint`, `${enc:v2:<kid>:…}`) and `secrets-key
install` over SSH (stdin or `file`) all apply this rule, so the ids are
equal; tested with a CRLF file whose key line ends in spaces.
Files under `keys/` must be regular files (no symlink), owned by root, mode
0600 (`install` creates `keys/` with mode 0700); otherwise the device is
not created / reset and the command fails with the file's path (never its
content). Swarms that name the same file share the key: on XNMS1, preprod,
twins and sandboxes all use e.g. `FLEET_KEY=xnms1`, so a twin decrypts the
replica's secrets and the replica transform no longer needs placeholders
for them. Different fleets / tenants use different names.

**When the key is applied:**

| Path | Effect |
|---|---|
| `up` / `scale` (new device), `reset` (container path) | the key is written into the new `cfg/` as `fleet.key` (0600); the device installs it at start and deletes the file |
| `reset --soft` | `secrets-key install` (or `lab`) runs before `--replace-config`; "already the active key" counts as success |
| `up` of existing devices, `restart`, `recreate` | no change: the device keeps its key (state kept) |
| `secrets-key <swarm> [<dev>\|all] [--json]` | on every running device (or one): `secrets-key install` with the key on stdin; running and startup configs re-encrypted in place, nothing else changes |

`secrets-key` prints one line per device: text `<device> <result> <kid>`,
or with `--json`
`{"device":"twins-007","result":"installed"|"unchanged"|"none"|"failed","kid":"ee2b891c"}`
plus `"error":"…"` when failed (device not running, timer-commit pending,
key file missing or unsafe). `none` = no key applies to that device. Exit 0
when no device failed, 1 otherwise; a swarm where no device has a key
refuses with exit 1 (2 through the delegate for a refused argument). It is
repeatable: a second run reports `unchanged`.

**Delegation.** `secrets-key` is delegated (§3.1) for the swarms of
`DELEGATE_SWARMS` and for `sbx-*`. The caller never names a key file: the
key comes from the swarm definition and `keys/`, both root-owned. Preprod is
not delegated (§3.1): xNMS installs its key per node over SSH
(`ssh <node> secrets-key install < key`, as for field nodes), or the owner
runs `xcesp-swarm secrets-key preprod` as root.

**Sandboxes.** `sandbox create` takes the key from `SANDBOX_FLEET_KEY` in
`delegate.conf` (§3.2), checked before anything is created. A `fleet.key`
in a sandbox seed directory is ignored (the delegate stages only
`xcespserver.conf` and `ports`).

**Visibility.** `show <swarm>` prints the key name and its key id, never the
key. Per device, xNMS reads `server/secrets/fingerprint` (§2.2). The key is
never on a command line, in output or in a log; tested: no key material in
the device logs, `cfg/` or state outside `lib/keys/`.

**Rollout on XNMS1** (owner-approved separately): create
`/etc/xcesp-swarm/keys/<name>.key` (root, 0600), set `FLEET_KEY` in
`preprod.conf` and `twins.conf` and `SANDBOX_FLEET_KEY` in
`delegate.conf`, then `xcesp-swarm secrets-key preprod` and `… twins`.
New sandboxes get it at `create`; existing ones with
`xcesp-swarm-delegate secrets-key sbx-<name>`.

## 7. Health states (stable, used by `status`, `monitor`, `health`)

| State | Meaning |
|---|---|
| `up` | running, and CLI 9900 + SSH 22 answer on the mgmt IP (CLI only for `next` images built before sshd, delivery step 2) |
| `starting` | running, and not all of them answer yet |
| `stopped` | the container exists but is not running |
| `missing` | the container has not been created |
| `extra` | a device above `NODES` |

## 8. Delivery order (XCESP side, branch `next`)

Demo-critical for xNMS (end of December): steps 1–4. Step 5 is nice to
have for the demo (phase 1 backups work with the banner workaround). Steps
6–8 serve the twin and replica phases afterwards.

1. **xcesp-swarm validated.** *Done rootless on 2026-11-25* (init, up,
   scale, status, health, down, destroy; L2 on traffic nets, NAT, fixed
   MACs). Still to do: the run on XNMS1 with root podman and a realistic
   config.
2. **Image:** sshd, persistent host keys, the `SSH` health column, and
   `LICENSE_ENFORCE` at seed time.
3. **Public keys for `management aaa` users** (product, ISO too). Ships
   with step 2, so xNMS needs no password stopgap.
4. **Inventory `schema_version` 1** (§5, with per-device `image`).
5. **`xcespcli -c`, `xcesp-login` `SSH_ORIGINAL_COMMAND`, the change
   sequence** (§2.1: `--merge-config -`, `--check`, `--timer-commit`, error
   lines) (product, ISO too). *Built 2026-11-27 on `next`, ships in 1.1.1-dev2.*
6. **`xcesp-swarm reset`**, timed, plus the `xnms` delegate (§3.1).
   *Built 2026-11-29 on `next` (tested rootless; the delegate under sudo
   is tested on XNMS1).*
7. **`--replace-config`** and `reset --soft` (needed to seed twins from
   backups, §6.2). *Released in xcesppkg 1.1.1-dev3 (xcespcli 1.1.1-dev2),
   image `xcesp:1.1.1-dev3` and later. The list of point 4 in §9 followed in
   2.6 (§4.2).*
8. **Ports file and point-to-point `LINKS`.** *Built 2026-11-30 on `next`
   (tested rootless), plus `recreate`; ships in the next xcesppkg
   pre-release (xcesp-swarm runs from the checkout, no new image needed).*
9. **Delegated `scale +k / -k`** (§3.3, 4.4). *Built 2026-12-16 on `next`,
   tested as root on XNMS1 by xNMS; ships in xcesppkg 1.1.1-dev23
   (xcesp-swarm runs from the checkout; after the update, `xcesp-swarm
   install` installs the new delegate; the `SCALE_*` keys are added to an
   existing `delegate.conf` by hand).*

10. **xNMS W7 (4.5.0)**: `server/restart-needed[-reasons]`, `domain/...`
    keys in the one-key form, pw conditioning, pseudoclock clocking fix,
    xcespqa negative marker. *Released in xcesppkg 1.1.1-dev25; needs the
    image `xcesp:1.1.1-dev25`.*

11. **xNMS onboarding (4.6.0)**: `system onboard`, interactive SSH login fix.
    *Ships in xcesppkg 1.1.1-dev26 (nodes installed from the ISO or a tarball;
    swarm devices are onboarded from the inventory as before).*

12. **OS patch levels (4.7.0)**: `server/os-patch/*` and
    `server/sw/main/release-full` status keys; detail `show` of an unknown
    object exits 1. *Ships in xcesppkg 1.1.1-dev27 (the keys matter on ISO
    nodes; swarm nodes report them empty).*

13. **Upgrades from xNMS (4.8.0, wish list K1)**: two-step node upgrade and OS patch
    (§2.6), `server/sw/backup/release` stable (§2.2), no password prompt without a
    terminal, `os-patch-install` role exit 2, swarm `upgrade` + `UPGRADE_SWARMS`
    (§3.4), scale lock fix. *Ships in xcesppkg 1.1.1 (GA); the swarm part needs no
    new image (xcesp-swarm on the host; `xcesp-swarm install` for the delegate).*

14. **Node SSH client identity (4.9.0, xNMS phase 17)**: `show ssh identity` and
    `ssh-key generate` under `-c`, output, exit codes and persistence (§2.7). *No code
    change: the commands behave this way from xcesppkg 1.1.1; the contract ships with
    the first xcesppkg 1.2.1-devN.*

15. **Phase 17 rest + K2/K3 (4.10.0)**: readiness test copy tier 1 (from 1.1.1) and
    `copy probe` (§2.8), `server/sw/package` (§2.2), host-fit refusal and host keys
    (§2.6), swarm `images`, `image load`, `image remove`, `IMAGE_LOAD_ROOT`, image
    labels, image tars in the signed `MANIFEST.json` (§3.5), `upgrade --json`
    progress lines (§3.4, K4). *Ships in xcesppkg
    1.2.1-dev2; `server/sw/package` also in the next 1.1.z. The swarm part needs no new
    image (xcesp-swarm on the host; `xcesp-swarm install` for the delegate); the labels
    come with images built from 1.2.1-dev2.*

16. **Licensing swarms and twins (4.11.0)**: `swarm-mac` and `twin` licence keys,
    `license-id` (`--export`, `--import`), `license-codes`, `license-enforce` with
    progress lines, `reset --license-from` / `--license-clear`, `LICENSE_ROOT`, the
    `server/license/*` status keys (§6.3, §2.2, §3.1). *Ships in xcesppkg 1.2.1-dev4:
    the swarm part needs xcesp-swarm on the host (`xcesp-swarm install` for the
    delegate) AND devices on an image from 1.2.1-dev4 (1.1.4 for the node side).
    Devices on older images ignore the licence store: no key, as before.*

## 9. Decisions

* **Decided (XCESP owner, 2026-11-25):** no 1.0.x twins, no `twin-cli`, no
  sshd or key login on 1.0.x images; nothing is backported to the
  commercial line. Settled by xNMS not managing 1.0.x (§0).
* **Decided (XCESP owner, 2026-12-08):** web login model (4.0, §1.1):
  the xNMS user logs in through the proxy with a user of the node
  (option 1). Not chosen: xNMS logging in with its own node account and
  keeping one session per device.

Still open:

* ~~**XCESP owner:** the final licensing model for swarms.~~ Decided 2027-01-02:
  §6.3 (4.11.0).
* **xNMS:** the replica transform of §6.2 (which mgmt and aaa nodes it
  replaces), using the list of point 4 below.

**Points for version 3** (xNMS, 2026-11-25; none blocks the demo):

1. **Running equal to saved?** Not available today. *Planned:* status
   key `server/config/saved` (`true` when the running config equals the
   startup file, updated on every commit and `save`), read with
   `-c "show status server"`.
2. **Timer pending, time left?** *Exists:* the status key
   `server/commit-timer/remaining-s` gives the seconds left, empty when no
   timer is pending (`-c "show status server"`). *Exists:* `confirm` with no
   timer pending fails with `no timer-commit pending`. *Planned:* under
   `-c` that case gets its own exit status **4**, so xNMS does not need to
   match the text.
3. **Architecture of a node?** Not readable from `-c` today (only the
   interactive banner shows it). *Planned:* status key
   `server/detected/arch` = `x86_64` | `arm64`, read with
   `-c "show status server"`. Inventory devices are always `x86_64`. xNMS
   applies the FEC rule of §4.1 to arm64 1.1.x nodes.
4. **Config nodes that can cut management reachability.** *Done in 2.6:*
   `swarm/mgmt-impact.json`, generated from the schema, by config path
   with a reason id (§4.2). `--replace-config` replaces `management aaa`, so
   a transformed backup without the xNMS user locks xNMS out, and
   `--check` does not catch it. xNMS always replaces with
   `--timer-commit` and checks that its user and key are in the file.
   *Wished for version 3 (optional):* a server-side guard that refuses a
   config removing the calling user's own access.
5. **Stability of the `ERROR:` lines.** Adopted in version 2.1 (§2.1).

Points 1–3 ship with delivery step 5 (`-c`). Point 4 comes before xNMS
builds the replica transform (§6.2).
