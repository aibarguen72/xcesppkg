#!/usr/bin/env python3
"""xcesp-mgmt-impact — config items that can cut management reachability.

XNMS-INTERFACE.md §4.2 (§9 point 4).  Built from the XCESP schema, not by
hand: the schema files are parsed, every path below the roots is walked,
and the RULES table below marks the paths whose change can cut the access
of a management system (SSH, CLI port, web, SNMP) to the node, with a
stable reason id.  Every node type reachable below `router`, `management`
and `server` must be either in RULES or in NO_IMPACT, and every root in
ROOTS_WALKED or ROOTS_NO_IMPACT: a node type in neither makes the run
fail, so a schema change cannot silently fall out of the list.

Usage:
  xcesp-mgmt-impact.py [--schema-dir DIR]                 JSON on stdout
  xcesp-mgmt-impact.py [--schema-dir DIR] --check FILE    exit 1 when FILE
                       differs from what the schema gives (xcesppkg `make`
                       runs it on swarm/mgmt-impact.json, so each xcesppkg
                       release carries the list of its own schema)
  xcesp-mgmt-impact.py [--schema-dir DIR] --tree                 all paths (debug)

DIR defaults to ../../xcesptest/schema (the full tree of the sibling
checkout).  Paths use the config-path form of §2.1: node types and instance
names joined with '/', '*' for any instance; `router/default` is the host's
own routing context, where management traffic arrives.
"""
import argparse
import json
import os
import sys


# ---------------------------------------------------------------- schema
def parse_schema_dir(root):
    """Return {node_type: {"multi": bool, "attrs": [..], "children": [(type, multi)]}}."""
    nodes = {}
    files = []
    for d, _subdirs, names in os.walk(root, followlinks=True):
        files += [os.path.join(d, n) for n in names if n.endswith(".schema")]
    for path in sorted(files):
        cur = None
        with open(path, encoding="utf-8") as f:
            for raw in f:
                line = raw.split("#", 1)[0].strip()
                if not line:
                    continue
                tok = line.split()
                if tok[0] == "node":
                    cur = {"multi": "multi=false" not in tok[2:], "attrs": [], "children": []}
                    if tok[1] in nodes:
                        raise SystemExit(f"{path}: node '{tok[1]}' defined twice")
                    nodes[tok[1]] = cur
                elif tok[0] == "!":
                    cur = None
                elif cur is None:
                    continue          # scalar type definitions etc. outside node blocks
                elif tok[0] == "attr":
                    cur["attrs"].append(tok[1])
                elif tok[0] == "child":
                    cur["children"].append((tok[1], "multi=false" not in tok[2:]))
    if not nodes:
        raise SystemExit(f"no node definitions under {root}")
    return nodes


def seg_match(path, pat, prefix=False):
    """Match config paths segment by segment ('*' = one segment).  With
    prefix=True, path may continue below pat."""
    a, b = path.split("/"), pat.split("/")
    if len(a) < len(b) or (not prefix and len(a) != len(b)):
        return False
    return all(y == "*" or x == y for x, y in zip(a, b))


def roots(nodes):
    childs = {c for n in nodes.values() for c, _m in n["children"]}
    return sorted(t for t in nodes if t not in childs)


def walk(nodes, prefix, ntype, multi, seen, out):
    """Collect (path, node_type) for ntype and everything below it."""
    path = f"{prefix}{ntype}/*" if multi else f"{prefix}{ntype}"
    out.append((path, ntype))
    if ntype in seen:            # recursive schema: stop
        return
    for ctype, cmulti in nodes[ntype]["children"]:
        walk(nodes, path + "/", ctype, cmulti, seen | {ntype}, out)


# ----------------------------------------------------------------- rules
# Reason ids are stable (XNMS-INTERFACE §4.2): xNMS may key on them.
REASONS = {
    "access":     "who may log in and how: users, keys, SSH integration, central AAA",
    "service":    "a management service (web, SNMP, NETCONF) that a management system may use",
    "address":    "the address of a host-context interface (also: who owns it, DHCP)",
    "link-state": "administrative state or physical/link settings of a host-context interface",
    "port-binding": "which router owns a Linux device: binding the management port in another "
                    "router moves it out of the host context; bridges and VLANs take ports over",
    "routing":    "routes of the host context (static or learned) that can replace the "
                  "route back to the management system",
    "vrf":        "a VRF of the host context: its table, or `shutdown` of a non-default VRF "
                  "(deletes the VRF and the addresses in it); moving the management interface "
                  "into another VRF changes its routing table",
    "filter":     "packet filters, NAT or port authentication in the host context",
    "ipsec":      "IPsec policies of the host context can capture management traffic",
}

H = "router/default"          # the host's routing context
IF = H + "/vrf/*/interface/*"
ANYIF = "router/*/vrf/*/interface/*"
# (path pattern, attrs or None = the node and everything below it, reason)
RULES = [
    ("management/aaa", None, "access"),
    ("management/web", None, "service"),
    ("management/snmp", None, "service"),
    ("management/netconf", None, "service"),
    (IF + "/address/*", None, "address"),
    (IF, ["unmanaged-address", "dhcp-client-ipv4", "dhcp-client-ipv6"], "address"),
    (IF, ["shutdown", "mtu", "type", "phy-managed"], "link-state"),
    (IF + "/ethernet", None, "link-state"),
    (ANYIF, ["device", "link"], "port-binding"),
    (ANYIF + "/bridge", None, "port-binding"),
    (ANYIF + "/vlan", None, "port-binding"),
    (H + "/vrf/*/static-route/*", None, "routing"),
    (H + "/dynamic-routing", None, "routing"),
    (H + "/vrf/*/bgp/*", None, "routing"),
    (H + "/vrf/*/bgp-vrf/*", None, "routing"),
    (H + "/vrf/*/bgp-view/*", None, "routing"),
    (H + "/vrf/*/ospf/*", None, "routing"),
    (H + "/vrf/*/ospf6/*", None, "routing"),
    (H + "/vrf/*/rip/*", None, "routing"),
    (H + "/vrf/*/ripng/*", None, "routing"),
    (H + "/route-map/*", None, "routing"),
    (H + "/prefix-list/*", None, "routing"),
    (H + "/vrf/*", ["table", "shutdown", "vni"], "vrf"),
    (H + "/access-list/*", None, "filter"),
    (H + "/access-list-extended/*", None, "filter"),
    (H + "/access-list-l4/*", None, "filter"),
    (H + "/mac-acl/*", None, "filter"),
    (IF, ["ingress-filter", "ingress-filter-default", "egress-filter", "egress-filter-default",
          "mac-ingress-filter", "mac-ingress-filter-default"], "filter"),
    (H + "/vrf/*/nat", None, "filter"),
    (H + "/vrf/*/dot1x", None, "filter"),
    (IF + "/dot1x-authenticator", None, "filter"),
    (IF + "/dot1x-supplicant", None, "filter"),
    (H + "/ipsec", None, "ipsec"),
    (IF + "/xfrm", None, "ipsec"),
]

# Node types below the walked roots that were checked and cannot cut
# management reachability (a change there is not listed).  Types reached
# only inside a listed subtree need no entry.
NO_IMPACT = {
    # router-level services that do not carry or filter management traffic
    "bfd", "mpls-ldp", "dns", "ntp", "dhcp", "qos", "bgp-as-path-acl",
    "bgp-community-list-standard", "bgp-community-list-expanded",
    # VRF / interface parts that add, never remove, reachability or are
    # tunnels / services of their own
    "monitor", "gre", "l2tp", "vxlan", "vrrp", "dhcp-relay-ipv4", "dhcp-relay-ipv6",
    "dhcp-server-ipv4", "dhcp-server-ipv6", "action",
    # management parts without access effect
    "system",
}
# Container nodes whose own attributes were checked and are not listed:
# router/default `shutdown` / `forwarding` change nothing in the host's
# routing context (status only); `management` holds only children.
CONTAINERS = {H, "management"}
ROOTS_WALKED = {"router", "management", "server"}
ROOTS_NO_IMPACT = {"domain", "udpbert", "udptester", "banner", "probe"}


def build(nodes):
    rts = roots(nodes)
    unknown_roots = [r for r in rts if r not in ROOTS_WALKED | ROOTS_NO_IMPACT]
    if unknown_roots:
        raise SystemExit("unclassified root node types (add to ROOTS_WALKED or ROOTS_NO_IMPACT): "
                         + ", ".join(unknown_roots))
    paths = []
    for r in rts:
        if r in ROOTS_WALKED:
            walk(nodes, "", r, nodes[r]["multi"], frozenset(), paths)
    # router/* expanded for the host context too
    host = [(p.replace("router/*", H, 1), t) for p, t in paths if p.startswith("router/*")]
    allpaths = paths + host
    types = dict(allpaths)
    entries, problems = [], []
    for pat, attrs, reason in RULES:
        if pat not in types:
            problems.append(f"rule {pat} matches no schema path")
            continue
        ntype = types[pat]
        if attrs:
            missing = [x for x in attrs if x not in nodes[ntype]["attrs"]]
            if missing:
                problems.append(f"rule {pat}: '{ntype}' has no attribute(s) {', '.join(missing)}")
        entries.append({"path": pat, "node": ntype, "attrs": attrs or None,
                        "subtree": attrs is None, "reason": reason})
    # Every path under router/default and management must be classified:
    # inside a listed subtree, a node whose attributes are listed (a
    # container such as interface / vrf / router), or below a NO_IMPACT type.
    subtrees = [e["path"] for e in entries if e["subtree"]]
    attr_paths = {e["path"] for e in entries if not e["subtree"]}
    for p, t in allpaths:
        if not (p.startswith(H) or p.startswith("management")):
            continue                      # server: checked as a whole (licences, processes, CPU)
        if p in CONTAINERS or any(seg_match(p, a) for a in attr_paths):
            continue                      # a node whose attributes are listed
        if any(seg_match(p, c, prefix=True) for c in subtrees):
            continue
        parts = p.split("/")
        chain = {types.get("/".join(parts[:k])) for k in range(1, len(parts) + 1)}
        if chain & NO_IMPACT:
            continue
        problems.append(f"unclassified: {p} ({t})")
    if problems:
        raise SystemExit("xcesp-mgmt-impact: schema and rules disagree:\n  " + "\n  ".join(sorted(set(problems))))
    return entries


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--schema-dir", default=os.path.join(here, "..", "..", "xcesptest", "schema"))
    ap.add_argument("--check", metavar="FILE")
    ap.add_argument("--tree", action="store_true")
    a = ap.parse_args()
    nodes = parse_schema_dir(a.schema_dir)
    if a.tree:
        out = []
        for r in roots(nodes):
            walk(nodes, "", r, nodes[r]["multi"], frozenset(), out)
        for p, t in out:
            print(f"{p}  [{t}]")
        return 0
    doc = {"schema_version": 1, "host_context": H,
           "reasons": REASONS, "entries": build(nodes)}
    text = json.dumps(doc, indent=2) + "\n"
    if a.check:
        with open(a.check, encoding="utf-8") as f:
            if f.read() != text:
                print(f"{a.check} is out of date: regenerate it with {os.path.basename(__file__)}", file=sys.stderr)
                return 1
        print(f"{a.check}: up to date")
        return 0
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
