# Release-signing public keys (ikata-agents#105)

Public keys of the XCESPKG release-signing key pairs, EC P-256 PEM
(`xcesp-release-<YYYY>.pub`). The private keys are held offline by the owner
and never enter a repository, a build machine or an agent's environment.

- `make sign XCESP_SIGNING_KEY=<private key>` signs MANIFEST.json and checks
  the signature against these files.
- Every package ships them in `keys/` (on a host: `/var/xcesp/mainsw/keys/`),
  so an operator can check a release by hand:
  `openssl dgst -sha256 -verify /var/xcesp/mainsw/keys/<key>.pub -signature MANIFEST.json.sig MANIFEST.json`
- xcespserver trusts the same keys, compiled in (`xcespserver/src/ReleaseKeys.h`).
  A key is added there and here together, one release before it signs.
