#!/usr/bin/env python3
"""secpatch-resolve.py: helpers of build-secpatch.sh, run inside the debian:trixie
container (ikata-agents#119).

  fake-status <lists dir> <apt -s output>
      dpkg status (on stdout) with every package apt would install, at the
      version it would install, marked "install ok installed".
  patches <fake status> <current lists dir> <repo dir> <previous.json> <level> <baseline>
      PATCHES.json (on stdout) for the .deb files in <repo dir>.
"""
import glob
import gzip
import io
import json
import os
import re
import subprocess
import sys
import tarfile

CVE_RE = re.compile(r"CVE-\d{4}-\d{4,}")


def stanzas(path):
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8", errors="replace") as f:
        block = []
        for line in f:
            if line.strip() == "":
                if block:
                    yield block
                    block = []
            else:
                block.append(line.rstrip("\n"))
        if block:
            yield block


def field(block, name):
    p = name + ":"
    for line in block:
        if line.startswith(p):
            return line[len(p):].strip()
    return ""


def package_files(lists_dir):
    return sorted(glob.glob(os.path.join(lists_dir, "*_Packages")) +
                  glob.glob(os.path.join(lists_dir, "*_Packages.gz")))


def fake_status(lists_dir, sim_path):
    want = {}
    for line in open(sim_path):
        m = re.match(r"^Inst (\S+) (?:\[\S+\] )?\((\S+) ", line)
        if m:
            want[m.group(1).split(":")[0]] = m.group(2)
    done = set()
    for pf in package_files(lists_dir):
        for b in stanzas(pf):
            name, ver = field(b, "Package"), field(b, "Version")
            if want.get(name) == ver and name not in done:
                done.add(name)
                out = [b[0], "Status: install ok installed"] + b[1:]
                print("\n".join(out) + "\n")
    missing = set(want) - done
    if missing:
        sys.exit("baseline stanza not found for: " + " ".join(sorted(missing)))


def vcmp(a, op, b):
    return subprocess.run(["dpkg", "--compare-versions", a, op, b]).returncode == 0


def deb_fields(deb):
    out = subprocess.run(["dpkg-deb", "-f", deb, "Package", "Version", "Source"],
                         capture_output=True, text=True, check=True).stdout
    f = {}
    for line in out.splitlines():
        k, _, v = line.partition(":")
        f[k.strip()] = v.strip()
    src = f.get("Source", "") or f["Package"]
    srcname, _, srcver = src.partition(" ")
    srcver = srcver.strip("()") or f["Version"]
    return f["Package"], f["Version"], srcname, srcver


def deb_changelog(deb):
    """Text of usr/share/doc/*/changelog.Debian.gz in the .deb, or None."""
    data = subprocess.run(["dpkg-deb", "--fsys-tarfile", deb],
                          capture_output=True, check=True).stdout
    with tarfile.open(fileobj=io.BytesIO(data)) as t:
        for m in t.getmembers():
            if m.isfile() and re.match(r"^\./usr/share/doc/[^/]+/changelog\.Debian\.gz$", m.name):
                return gzip.decompress(t.extractfile(m).read()).decode("utf-8", "replace")
    return None


def cves_since(text, srcname, since):
    """CVE ids in the changelog entries newer than version `since`."""
    found, cur = [], None
    head = re.compile(r"^(\S+) \(([^)]+)\) ")
    for line in text.splitlines():
        m = head.match(line)
        if m:
            cur = m.group(2)
            if since and not vcmp(cur, "gt", since):
                break
            continue
        if cur:
            for c in CVE_RE.findall(line):
                if c not in found:
                    found.append(c)
    return found


def origin_of(lists_dir, name, ver):
    for pf in package_files(lists_dir):
        for b in stanzas(pf):
            if field(b, "Package") == name and field(b, "Version") == ver:
                base = os.path.basename(pf)
                if "security" in base:
                    return "security"
                if "trixie-updates" in base:
                    return "updates"
                return "point-release"
    return "unknown"


def patches(status, lists_dir, repo, prev_path, level, baseline):
    base_ver, base_src = {}, {}
    for b in stanzas(status):
        n, v = field(b, "Package"), field(b, "Version")
        base_ver[n] = v
        s = field(b, "Source") or n
        sname, _, sver = s.partition(" ")
        base_src.setdefault(sname, sver.strip("()") or v)
    prev = json.load(open(prev_path)) if os.path.getsize(prev_path) > 2 else {}
    prev_pk = {e["package"]: e for e in prev.get("packages", [])}

    debs = sorted(glob.glob(os.path.join(repo, "*.deb")))
    info = [(d,) + deb_fields(d) for d in debs]
    logs = {}
    for d, n, v, s, sv in info:
        if s not in logs:
            txt = deb_changelog(d)
            if txt:
                logs[s] = txt
    pk = []
    for d, n, v, s, sv in info:
        since = base_src.get(s)
        cves = cves_since(logs[s], s, since) if s in logs else []
        p = prev_pk.get(n)
        changed = p["level_changed"] if p and p.get("version") == v else level
        pk.append({"package": n, "version": v, "baseline": base_ver.get(n),
                   "source": s, "source_version": sv,
                   "origin": origin_of(lists_dir, n, v),
                   "level_changed": changed, "cves": cves})
    json.dump({"level": level, "debian": "13", "arch": "amd64",
               "baseline": "Debian 13.8 (snapshot.debian.org " + baseline + ")",
               "supersedes": prev.get("level"),
               "packages": pk}, sys.stdout, indent=1)
    sys.stdout.write("\n")


if __name__ == "__main__":
    if sys.argv[1] == "fake-status":
        fake_status(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "patches":
        patches(*sys.argv[2:8])
    else:
        sys.exit(__doc__)
