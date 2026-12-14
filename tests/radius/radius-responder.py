#!/usr/bin/env python3
"""Minimal RADIUS responder for testing xcesp-radius-auth (ikata-agents#104).

Answers Access-Requests on UDP (RFC 2865) and checks the request's
Message-Authenticator (RFC 2869 §5.14 / RFC 3579 §3.2): it must be the
first attribute and valid, otherwise the request gets an Access-Reject.
The reply's Message-Authenticator depends on --mode:

  ok      valid Message-Authenticator, first attribute (default)
  no-ma   none, like a server from before Blast-RADIUS (CVE-2024-3596)
  bad-ma  present but wrong (as a forged reply would be)

The Response-Authenticator is always valid, so the client only tells the
modes apart by the Message-Authenticator.  Standard library only.

  radius-responder.py --secret s3cr3t --user alice --password pw \\
      --service-type 6 [--reject] [--mode ok|no-ma|bad-ma] [--port 0] \\
      [--port-file F] [--count N]

Prints one line per request: `request user=... password=ok|bad
message-authenticator=first-valid|missing|not-first|invalid reply=...`.
"""

import argparse
import hashlib
import hmac
import socket
import struct
import sys

ACCESS_REQUEST, ACCESS_ACCEPT, ACCESS_REJECT = 1, 2, 3
ATTR_USER_NAME, ATTR_USER_PASSWORD, ATTR_SERVICE_TYPE = 1, 2, 6
ATTR_REPLY_MESSAGE, ATTR_MESSAGE_AUTHENTICATOR = 18, 80


def parse_attrs(pkt):
    attrs, off = [], 20
    while off + 2 <= len(pkt):
        t, l = pkt[off], pkt[off + 1]
        if l < 2 or off + l > len(pkt):
            raise ValueError("bad attribute length")
        attrs.append((t, off, pkt[off + 2:off + l]))
        off += l
    return attrs


def decrypt_password(cipher, secret, req_auth):
    plain, prev = b"", req_auth
    for i in range(0, len(cipher), 16):
        b = hashlib.md5(secret + prev).digest()
        chunk = cipher[i:i + 16]
        plain += bytes(x ^ y for x, y in zip(chunk, b))
        prev = chunk
    return plain.rstrip(b"\0")


def check_request_ma(pkt, attrs, secret):
    mas = [a for a in attrs if a[0] == ATTR_MESSAGE_AUTHENTICATOR]
    if not mas:
        return "missing"
    t, off, val = mas[0]
    if len(mas) != 1 or len(val) != 16:
        return "invalid"
    zeroed = pkt[:off + 2] + b"\0" * 16 + pkt[off + 18:]
    if not hmac.compare_digest(hmac.new(secret, zeroed, hashlib.md5).digest(), val):
        return "invalid"
    return "first-valid" if attrs[0][0] == ATTR_MESSAGE_AUTHENTICATOR else "not-first"


def build_reply(code, ident, req_auth, attrs, secret, mode):
    body = b"".join(struct.pack("!BB", t, 2 + len(v)) + v for t, v in attrs)
    if mode != "no-ma":
        body = struct.pack("!BB", ATTR_MESSAGE_AUTHENTICATOR, 18) + b"\0" * 16 + body
    length = 20 + len(body)
    pkt = struct.pack("!BBH", code, ident, length) + req_auth + body
    if mode != "no-ma":
        # RFC 3579 §3.2: HMAC over the reply with the Request-Authenticator
        # in the header, computed before the Response-Authenticator.
        mac = hmac.new(secret, pkt, hashlib.md5).digest()
        if mode == "bad-ma":
            mac = bytes([mac[0] ^ 0xFF]) + mac[1:]
        pkt = pkt[:22] + mac + pkt[38:]
    resp_auth = hashlib.md5(pkt + secret).digest()
    return pkt[:4] + resp_auth + pkt[20:]


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=1812)
    ap.add_argument("--port-file", help="write the bound port here (use with --port 0)")
    ap.add_argument("--secret", required=True)
    ap.add_argument("--user", required=True)
    ap.add_argument("--password", required=True)
    ap.add_argument("--service-type", type=int, default=6)
    ap.add_argument("--reject", action="store_true", help="always Access-Reject")
    ap.add_argument("--mode", choices=("ok", "no-ma", "bad-ma"), default="ok")
    ap.add_argument("--count", type=int, default=0, help="exit after N requests (0 = never)")
    a = ap.parse_args()
    secret = a.secret.encode()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind((a.bind, a.port))
    if a.port_file:
        with open(a.port_file, "w") as f:
            f.write("%d\n" % sock.getsockname()[1])
    served = 0
    while a.count == 0 or served < a.count:
        pkt, peer = sock.recvfrom(4096)
        if len(pkt) < 20 or pkt[0] != ACCESS_REQUEST:
            continue
        ident, req_auth = pkt[1], pkt[4:20]
        try:
            attrs = parse_attrs(pkt[:struct.unpack("!H", pkt[2:4])[0]])
        except ValueError:
            print("request malformed", flush=True)
            continue
        vals = {t: v for t, _, v in attrs}
        user = vals.get(ATTR_USER_NAME, b"").decode(errors="replace")
        pw_ok = (ATTR_USER_PASSWORD in vals and
                 decrypt_password(vals[ATTR_USER_PASSWORD], secret, req_auth) ==
                 a.password.encode())
        ma = check_request_ma(pkt, attrs, secret)
        if a.reject or not pw_ok or user != a.user or ma != "first-valid":
            code, rattrs = ACCESS_REJECT, [(ATTR_REPLY_MESSAGE, b"rejected by test responder")]
        else:
            code, rattrs = ACCESS_ACCEPT, [(ATTR_SERVICE_TYPE, struct.pack("!I", a.service_type))]
        print("request user=%s password=%s message-authenticator=%s reply=%s mode=%s" % (
            user, "ok" if pw_ok else "bad", ma,
            "accept" if code == ACCESS_ACCEPT else "reject", a.mode), flush=True)
        sock.sendto(build_reply(code, ident, req_auth, rattrs, secret, a.mode), peer)
        served += 1


if __name__ == "__main__":
    sys.exit(main())
