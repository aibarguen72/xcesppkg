# makefile - xcesppkg
# Assembles a self-contained installer tarball from already-built components.
# Run 'make' in each component project first, then run 'make' here.

include PROJECT

PKG_NAME := xcespkg-$(PRJVERSION)
TARBALL  := $(PKG_NAME).tar.gz

# ---------------------------------------------------------------------------
# Component version numbers (read from each project's PROJECT file at parse time)
# ---------------------------------------------------------------------------
ver = $(shell grep PRJVERSION ../$(1)/PROJECT 2>/dev/null | awk -F':=' '{gsub(/ /,"",$$2); print $$2}')

VER_SERVER  := $(call ver,xcespserver)
VER_CLI     := $(call ver,xcespcli)
VER_PROC    := $(call ver,xcespproc)
VER_WDOG    := $(call ver,xcespwdog)
VER_ONRTR   := $(call ver,xcesp-on-rtr)
VER_ONPW    := $(call ver,xcesp-on-pw)
VER_ONXC    := $(call ver,xcesp-on-xc)
VER_MAP     := $(call ver,xcespmap)
VER_SCHEMA  := $(call ver,xcespschema)
VER_CONFIG  := $(call ver,xcespconfig)
VER_PY      := $(call ver,xcesppy)
VER_L2TPV3D := $(call ver,xcesp-l2tpv3d)
VER_WEB     := $(call ver,xcespweb)

# ---------------------------------------------------------------------------
# Python wheels (0.5.122+): every XCESP Python package ships pre-built so the
# target never builds anything (building needs setuptools from the package
# index, unavailable offline).  WHEEL_PY is the build host's Python: the
# bundled third-party wheels (aiohttp for xcespweb) match its version + CPU
# (bundle-cp<MAJ><MIN>-<machine>); install falls back to them only when the
# package index is unreachable (scripts/xcesp-pyinstall).
# ---------------------------------------------------------------------------
WHEEL_PY     ?= /usr/bin/python3.14
WHEEL_VENV   := build/wheelvenv
WEB_DEPS     := aiohttp>=3.9
BUNDLE_TAG   := $(shell $(WHEEL_PY) -c 'import sys, platform; print("cp%d%d-%s" % (sys.version_info[0], sys.version_info[1], platform.machine()))' 2>/dev/null)
# Cached per XCESPKG version, so every release ships the CURRENT third-party
# wheels (1.0.9 still shipped the ones first downloaded).  pip itself ships
# too (ikata-agents#102): xcesp-pyinstall upgrades the venv's pip from it.
BUNDLE_CACHE := build/bundle-$(PRJVERSION)-$(BUNDLE_TAG)
PIP_CACHE    := build/pip-$(PRJVERSION)
PIP_REQ      := pip>=26.2

# ---------------------------------------------------------------------------
# Source paths
# ---------------------------------------------------------------------------

# Binaries
XCESPSERVER := ../xcespserver/bin/xcespserver
XCESPCLI    := ../xcespcli/bin/xcespcli
XCESPPROC   := ../xcespproc/bin/xcespproc
XCESPWDOG   := ../xcespwdog/bin/xcespwdog
XCESPRECX   := ../xcesp-on-xc/bin/xcesp-recexport

# Schema: direct files from xcesptest + each ON library's own schema directory.
# (xcesptest/schema uses broken relative symlinks for on-rtr/on-pw/on-xc —
#  we bypass those and copy from the actual source trees instead.)
SCHEMA_DIRECT := ../xcesptest/schema/domain.schema \
                 ../xcesptest/schema/domain.validate.py \
                 ../xcesptest/schema/_types.schema  \
                 ../xcesptest/schema/udpbert.schema  \
                 ../xcesptest/schema/udpbert.status  \
                 ../xcesptest/schema/udptester.schema \
                 ../xcesptest/schema/udptester.status

SCHEMA_ONRTR   := ../xcesp-on-rtr/schema
SCHEMA_ONPW    := ../xcesp-on-pw/schema
SCHEMA_ONXC    := ../xcesp-on-xc/schema
SCHEMA_ONSERVER := ../xcespserver/schema

# Rules: direct files from xcesptest + each ON library's own rules directory.
RULES_WORKER    := ../xcesptest/rules/worker.py
RULES_C2O_XCTEST := ../xcesptest/rules/config-to-objects
RULES_S2G_XCTEST := ../xcesptest/rules/status-to-global
RULES_ONRTR     := ../xcesp-on-rtr/rules
RULES_ONPW      := ../xcesp-on-pw/rules
RULES_ONXC      := ../xcesp-on-xc/rules

# xcesppy source
XCESPPY_SRC := ../xcesppy/xcesppy

# xcespweb (web interface: aiohttp backend + Vue frontend built with npm)
XCESPWEB_SRC := ../xcespweb

# xcesp-l2tpv3d source (top-level Python daemon subproject)
XCESPL2TP_SRC   := ../xcesp-l2tpv3d
XCESPL2TP_UNIT  := ../xcesp-l2tpv3d/contrib/systemd/xcesp-l2tpv3d@.service
XCESPL2TP_LAUNCH := ../xcesp-l2tpv3d/contrib/scripts/xcesp-l2tpv3d-launch

# ---------------------------------------------------------------------------

.PHONY: sign-secpatch all clean check-bins check-mgmt-impact manifest sign test-radius

all: $(TARBALL)

# XNMS-INTERFACE §4.2: swarm/mgmt-impact.json must match the schema being
# packaged (regenerate: python3 swarm/xcesp-mgmt-impact.py > swarm/mgmt-impact.json)
check-mgmt-impact:
	@python3 -I swarm/xcesp-mgmt-impact.py --schema-dir ../xcesptest/schema --check swarm/mgmt-impact.json

# Verify all binaries are built before packaging
check-bins:
	@for b in $(XCESPSERVER) $(XCESPCLI) $(XCESPPROC) $(XCESPWDOG) $(XCESPRECX); do \
		test -f "$$b" || { echo "ERROR: $$b not found — build the component first"; exit 1; }; \
	done

$(TARBALL): check-bins check-mgmt-impact install.sh services/xcesp.service \
            scripts/xcesp-activate scripts/xcesp-swap.sh scripts/xcesp-pyinstall \
            scripts/xcesp-dhclient-script scripts/chrony-install.sh \
            scripts/xcesp-login scripts/xcesp-ipsec-vip-installer \
            scripts/xcesp-cpu-layout scripts/xcesp-fw-zone scripts/xcesp-hostperms \
            scripts/xcesp-ospatch \
            scripts/xcesp-buildinfo scripts/xcesp-buildinfo-fmt \
            scripts/xcesp-ip.c scripts/xcesp-tacacs-auth.cpp \
            scripts/xcesp-radius-auth.cpp \
            cfg/xcespserver.ini cfg/xcespproc.ini cfg/xcespwdog.ini \
            cfg/xcespserver.conf cfg/xcesp-snmpd.conf \
            mib/XCESP-MIB.txt mib/IKATA-SNMP-MIB.txt mib/IKATA-PRODUCTS-MIB.txt \
            yang/ietf/ietf-system@2014-08-06.yang \
            python/pyproject.toml \
            $(XCESPL2TP_SRC)/pyproject.toml \
            $(XCESPL2TP_UNIT) \
            $(XCESPL2TP_LAUNCH)
	@echo "Building package $(TARBALL) ..."
	rm -rf $(PKG_NAME)

	# --- Binaries ---
	mkdir -p $(PKG_NAME)/bin
	cp $(XCESPSERVER) $(PKG_NAME)/bin/xcespserver
	cp $(XCESPCLI)    $(PKG_NAME)/bin/xcespcli
	cp $(XCESPPROC)   $(PKG_NAME)/bin/xcespproc
	cp $(XCESPWDOG)   $(PKG_NAME)/bin/xcespwdog
	# R2: xc-service recording exporter (built by xcesp-on-xc `make`)
	cp $(XCESPRECX)   $(PKG_NAME)/bin/xcesp-recexport

	# --- xcesp-ip wrapper (compiled here so the binary's arch matches the
	# host packaging; ARM64 is built separately via xcesppkg/arm64/build.sh)
	gcc -O2 -Wall -Wextra -o $(PKG_NAME)/bin/xcesp-ip scripts/xcesp-ip.c

	# --- xcesp-tacacs-auth (0.2.10+): centralised AAA via TACACS+.
	# Implements RFC 8907 (Authentication ASCII + Authorization) directly;
	# the only external dep is libcrypto for MD5 (ubiquitous on every Linux).
	# Installed off-PATH by install.sh; called by sshd ForceCommand on the
	# xcesp-tacacs pool account.
	g++ -std=c++17 -O2 -Wall -Wextra \
	    -o $(PKG_NAME)/bin/xcesp-tacacs-auth \
	    scripts/xcesp-tacacs-auth.cpp \
	    -lcrypto

	# --- xcesp-radius-auth (0.2.16+): centralised AAA via RADIUS.
	# Implements RFC 2865 (Access-Request/Accept with Response-Authenticator
	# validation and User-Password MD5-XOR encryption) directly.  Same
	# rationale as xcesp-tacacs-auth: distro-package availability on
	# Fedora 41 (libfreeradius-client) is unreliable; the wire format is
	# small enough that a direct implementation is a smaller bug surface
	# than a library we don't control.  Only external dep is libcrypto.
	g++ -std=c++17 -O2 -Wall -Wextra \
	    -o $(PKG_NAME)/bin/xcesp-radius-auth \
	    scripts/xcesp-radius-auth.cpp \
	    -lcrypto

	# --- Config templates ---
	mkdir -p $(PKG_NAME)/cfg
	cp cfg/xcespserver.ini  $(PKG_NAME)/cfg/
	cp cfg/xcespproc.ini    $(PKG_NAME)/cfg/
	cp cfg/xcespwdog.ini    $(PKG_NAME)/cfg/
	cp cfg/xcespserver.conf $(PKG_NAME)/cfg/
	cp cfg/xcesp-snmpd.conf $(PKG_NAME)/cfg/

	# --- MIB files (operator-side, shipped for installation on NMS hosts) ---
	mkdir -p $(PKG_NAME)/mib
	cp mib/XCESP-MIB.txt mib/IKATA-SNMP-MIB.txt mib/IKATA-PRODUCTS-MIB.txt $(PKG_NAME)/mib/

	# --- YANG modules (0.4.0+, for sysrepo --install at activate time).
	# xcesp-activate's NETCONF block runs `sysrepoctl --install` for each
	# .yang file under $MAINSW/yang/ (Fedora's stock sysrepo does not
	# ship IETF YANG modules; we bundle the ones our NetconfAgent
	# subscribes to).
	mkdir -p $(PKG_NAME)/yang/ietf
	cp yang/ietf/*.yang $(PKG_NAME)/yang/ietf/

	# --- Schema ---
	# Direct xcesptest schema files
	mkdir -p $(PKG_NAME)/schema
	cp $(SCHEMA_DIRECT) $(PKG_NAME)/schema/
	# ON library schema directories (copied directly — bypasses broken symlinks)
	mkdir -p $(PKG_NAME)/schema/on-rtr $(PKG_NAME)/schema/on-pw $(PKG_NAME)/schema/on-xc \
	         $(PKG_NAME)/schema/on-server
	cp -r $(SCHEMA_ONRTR)/.   $(PKG_NAME)/schema/on-rtr/
	cp -r $(SCHEMA_ONPW)/.    $(PKG_NAME)/schema/on-pw/
	cp -r $(SCHEMA_ONXC)/.    $(PKG_NAME)/schema/on-xc/
	cp -r $(SCHEMA_ONSERVER)/. $(PKG_NAME)/schema/on-server/
	# Flatten validate hooks from plugin schemas to top-level schema dir
	find $(SCHEMA_ONRTR) $(SCHEMA_ONPW) $(SCHEMA_ONXC) $(SCHEMA_ONSERVER) -maxdepth 1 \
	    -name "*.validate.py" -exec cp {} $(PKG_NAME)/schema/ \; 2>/dev/null || true

	# --- Python rules ---
	mkdir -p $(PKG_NAME)/rules/config-to-objects $(PKG_NAME)/rules/status-to-global
	# Worker dispatcher
	cp $(RULES_WORKER) $(PKG_NAME)/rules/
	# Direct xcesptest rule files (not symlinks: udpbert, udptester)
	find $(RULES_C2O_XCTEST) -maxdepth 1 -type f -name "*.py" \
	    -exec cp {} $(PKG_NAME)/rules/config-to-objects/ \;
	find $(RULES_S2G_XCTEST) -maxdepth 1 -type f -name "*.py" \
	    -exec cp {} $(PKG_NAME)/rules/status-to-global/ \;
	# ON library rules (copied directly from source trees)
	cp $(RULES_ONRTR)/config-to-objects/*.py $(PKG_NAME)/rules/config-to-objects/
	cp $(RULES_ONRTR)/status-to-global/*.py  $(PKG_NAME)/rules/status-to-global/
	cp $(RULES_ONPW)/config-to-objects/*.py  $(PKG_NAME)/rules/config-to-objects/
	cp $(RULES_ONPW)/status-to-global/*.py   $(PKG_NAME)/rules/status-to-global/
	cp $(RULES_ONXC)/config-to-objects/*.py  $(PKG_NAME)/rules/config-to-objects/
	cp $(RULES_ONXC)/status-to-global/*.py   $(PKG_NAME)/rules/status-to-global/
	find $(PKG_NAME)/rules -name '__pycache__' -exec rm -rf {} + 2>/dev/null || true

	# --- xcesppy Python library ---
	mkdir -p $(PKG_NAME)/python/xcesppy
	# The wheel version follows xcesppy/PROJECT (the template's version line
	# is a placeholder; it stayed 0.0.2 for every release up to 0.5.122).
	sed 's/^version = ".*"/version = "$(VER_PY)"/' python/pyproject.toml \
	    > $(PKG_NAME)/python/pyproject.toml
	cp -r $(XCESPPY_SRC)/. $(PKG_NAME)/python/xcesppy/
	find $(PKG_NAME)/python -name '__pycache__' -exec rm -rf {} + 2>/dev/null || true

	# --- xcesp-l2tpv3d Python daemon (0.5.0+) ---
	# Whole subproject ships so `pip install` sees pyproject.toml + package
	# source together.  install.sh's PYTHON_MODE=venv branch runs
	# `pip install $MAINSW_DIR/python-l2tpv3d` which reads xcesp-l2tpv3d's
	# own pyproject.toml.
	mkdir -p $(PKG_NAME)/python-l2tpv3d $(PKG_NAME)/services $(PKG_NAME)/scripts
	cp $(XCESPL2TP_SRC)/pyproject.toml $(PKG_NAME)/python-l2tpv3d/
	cp $(XCESPL2TP_SRC)/README.md      $(PKG_NAME)/python-l2tpv3d/ 2>/dev/null || true
	cp -r $(XCESPL2TP_SRC)/xcesp_l2tpv3d $(PKG_NAME)/python-l2tpv3d/
	find $(PKG_NAME)/python-l2tpv3d -name '__pycache__' -exec rm -rf {} + 2>/dev/null || true
	# Systemd template unit + launcher wrapper (installed by install.sh)
	cp $(XCESPL2TP_UNIT)   $(PKG_NAME)/services/xcesp-l2tpv3d@.service
	cp $(XCESPL2TP_LAUNCH) $(PKG_NAME)/scripts/xcesp-l2tpv3d-launch
	chmod +x $(PKG_NAME)/scripts/xcesp-l2tpv3d-launch

	# --- Python wheels + web interface (0.5.122+) ---
	# The python/ and python-l2tpv3d/ source trees above stay for installs
	# whose venv is created by an older install.sh; new installs use wheels/.
	test -x $(WHEEL_VENV)/bin/pip || { $(WHEEL_PY) -m venv $(WHEEL_VENV) && \
	    $(WHEEL_VENV)/bin/pip install --quiet --upgrade pip setuptools wheel; }
	mkdir -p $(PKG_NAME)/wheels
	$(WHEEL_VENV)/bin/pip wheel --quiet --no-deps --no-build-isolation \
	    -w $(PKG_NAME)/wheels $(PKG_NAME)/python $(XCESPL2TP_SRC) $(XCESPWEB_SRC)
	rm -rf build/bdist* $(XCESPWEB_SRC)/build $(XCESPL2TP_SRC)/build
	test -n "$(BUNDLE_TAG)" || { echo "ERROR: cannot run $(WHEEL_PY) for the bundle tag"; exit 1; }
	test -d $(BUNDLE_CACHE) || $(WHEEL_VENV)/bin/pip download --quiet --only-binary=:all: \
	    -d $(BUNDLE_CACHE) '$(WEB_DEPS)'
	cp -r $(BUNDLE_CACHE) $(PKG_NAME)/wheels/bundle-$(BUNDLE_TAG)
	test -d $(PIP_CACHE) || $(WHEEL_VENV)/bin/pip download --quiet --only-binary=:all: \
	    --no-deps -d $(PIP_CACHE) '$(PIP_REQ)'
	cp $(PIP_CACHE)/pip-*-py3-none-any.whl $(PKG_NAME)/wheels/
	$(MAKE) -C $(XCESPWEB_SRC) frontend
	mkdir -p $(PKG_NAME)/web
	cp -r $(XCESPWEB_SRC)/frontend/dist $(PKG_NAME)/web/dist

	# --- Documentation (mkdocs-built static site) ---
	# DOC_PROFILE selects which documentation profile to bundle, because
	# XCESP is sold in parts and a customer must not receive chapters for
	# parts they have not bought (see doc/build-docs.sh):
	#   DOC_PROFILE=full   -> ../doc/site/        complete set (default)
	#   DOC_PROFILE=modem  -> ../doc/site-modem/  XCESP-MODEM customer set
	# Bundled only if the profile's site directory exists — gracefully
	# skipped if the doc tree has not been rebuilt locally (the doc
	# subproject is authored separately; the operator may not have
	# generated it yet).
	@doc_profile="$(or $(DOC_PROFILE),full)"; \
	if [ "$$doc_profile" = "full" ]; then doc_src=../doc/site; \
	else doc_src=../doc/site-$$doc_profile; fi; \
	if [ -d "$$doc_src" ]; then \
		mkdir -p $(PKG_NAME)/doc; \
		cp -r "$$doc_src/." $(PKG_NAME)/doc/; \
		echo "  Bundled docs ($$doc_profile profile): $$doc_src → $(PKG_NAME)/doc"; \
	else \
		echo "  Skipping docs ($$doc_src not found — run 'doc/build-docs.sh '$$doc_profile)"; \
	fi

	# --- Management scripts ---
	mkdir -p $(PKG_NAME)/scripts
	cp scripts/xcesp-activate           $(PKG_NAME)/scripts/
	cp scripts/xcesp-swap.sh            $(PKG_NAME)/scripts/
	cp scripts/xcesp-dhclient-script    $(PKG_NAME)/scripts/
	cp scripts/chrony-install.sh        $(PKG_NAME)/scripts/
	cp scripts/xcesp-login              $(PKG_NAME)/scripts/
	cp scripts/xcesp-ipsec-vip-installer $(PKG_NAME)/scripts/
	cp scripts/xcesp-cpu-layout         $(PKG_NAME)/scripts/
	cp scripts/xcesp-fw-zone            $(PKG_NAME)/scripts/
	cp scripts/xcesp-hostperms         $(PKG_NAME)/scripts/
	cp scripts/xcesp-ospatch            $(PKG_NAME)/scripts/   # #119 OS patch levels
	mkdir -p $(PKG_NAME)/keys && cp keys/README.md $(PKG_NAME)/keys/ && \
	    { cp keys/*.pub $(PKG_NAME)/keys/ 2>/dev/null || true; }   # #105 release keys
	cp scripts/xcesp-pyinstall          $(PKG_NAME)/scripts/
	chmod +x $(PKG_NAME)/scripts/xcesp-pyinstall
	chmod +x $(PKG_NAME)/scripts/xcesp-activate \
	         $(PKG_NAME)/scripts/xcesp-swap.sh  \
	         $(PKG_NAME)/scripts/xcesp-dhclient-script \
	         $(PKG_NAME)/scripts/chrony-install.sh \
	         $(PKG_NAME)/scripts/xcesp-login \
	         $(PKG_NAME)/scripts/xcesp-ipsec-vip-installer \
	         $(PKG_NAME)/scripts/xcesp-cpu-layout \
	         $(PKG_NAME)/scripts/xcesp-fw-zone \
	         $(PKG_NAME)/scripts/xcesp-hostperms \
	         $(PKG_NAME)/scripts/xcesp-ospatch

	# --- Systemd service ---
	mkdir -p $(PKG_NAME)/services
	cp services/xcesp.service $(PKG_NAME)/services/

	# --- VERSION file (generated from live PROJECT files) ---
	@{ \
		echo "XCESPKG $(PRJVERSION)"; \
		echo "Built:  $$(date -u '+%Y-%m-%d %H:%M UTC')"; \
		echo ""; \
		printf "%-22s %s\n" "Component" "Version"; \
		printf "%-22s %s\n" "---------" "-------"; \
		printf "%-22s %s\n" "xcespserver"   "$(VER_SERVER)"; \
		printf "%-22s %s\n" "xcespcli"      "$(VER_CLI)"; \
		printf "%-22s %s\n" "xcespproc"     "$(VER_PROC)"; \
		printf "%-22s %s\n" "xcespwdog"     "$(VER_WDOG)"; \
		printf "%-22s %s\n" "xcesp-on-rtr"  "$(VER_ONRTR)"; \
		printf "%-22s %s\n" "xcesp-on-pw"   "$(VER_ONPW)"; \
		printf "%-22s %s\n" "xcesp-on-xc"   "$(VER_ONXC)"; \
		printf "%-22s %s\n" "xcespmap"       "$(VER_MAP)"; \
		printf "%-22s %s\n" "xcespschema"    "$(VER_SCHEMA)"; \
		printf "%-22s %s\n" "xcespconfig"    "$(VER_CONFIG)"; \
		printf "%-22s %s\n" "xcesppy"        "$(VER_PY)"; \
		printf "%-22s %s\n" "xcesp-l2tpv3d"  "$(VER_L2TPV3D)"; \
		printf "%-22s %s\n" "xcespweb"       "$(VER_WEB)"; \
		echo ""; \
		sh scripts/xcesp-buildinfo | sh scripts/xcesp-buildinfo-fmt; \
	} > $(PKG_NAME)/VERSION

	# --- Third-party licence notices ---
	# fec.c (Luigi Rizzo / Alain Knaff, BSD-style licence) is linked into
	# xcespproc through xcesp-on-pw's libon-pw.a (tdm-pw FEC); its licence asks
	# binary distributions to carry the copyright notice.
	mkdir -p $(PKG_NAME)/licenses
	cp ../xcesp-on-pw/ext/feclib/LICENSE.fec $(PKG_NAME)/licenses/fec.c-LICENSE
	cp ../xcesp-on-pw/ext/feclib/README $(PKG_NAME)/licenses/fec.c-README

	# --- Installer script ---
	cp install.sh $(PKG_NAME)/install.sh
	chmod +x $(PKG_NAME)/install.sh

	# --- Create tarball ---
	tar czf $(TARBALL) $(PKG_NAME)
	rm -rf $(PKG_NAME)
	@echo "Package ready: $(TARBALL)"

	# --- MANIFEST.json (0.2.23+) ---
	# Sidecar manifest that `copy sw latest backup-sw` reads from
	# GitHub's /latest/download/MANIFEST.json redirect.  Maps arch
	# tokens (x86_64 / arm64) to asset names + sha256 hashes so
	# xcespserver can verify the download before installing.
	@$(MAKE) --no-print-directory manifest

# The debian-x86_64 (#107) and arm64 entries are added when those packages of
# the same version (debian/build-debian.sh, arm64/package.sh) are present:
# rerun `make manifest` after building them, then `make sign` (#105).
ARM64_TARBALL := xcespkg-arm64-$(PRJVERSION).tgz
DEBIAN_TARBALL := xcespkg-debian-$(PRJVERSION).tar.gz

# 1.2 (xNMS K3): the container image tars too, when present (container/build.sh
# --save, docker/save.sh), so xNMS loads only a signed image (swarm §3.5).
CTR_X86_TAR := xcesp-$(PRJVERSION)-x86_64.tar
CTR_MODEM_TAR := docker/xcesp-modem-$(PRJVERSION)-arm64.tar

manifest:
	@python3 scripts/xcesp-manifest.py $(PRJVERSION) x86_64=$(TARBALL) \
	    debian-x86_64=$(DEBIAN_TARBALL) arm64=$(ARM64_TARBALL) \
	    ctr-x86_64=$(CTR_X86_TAR) ctr-modem-arm64=$(CTR_MODEM_TAR) > MANIFEST.json.tmp
	@mv MANIFEST.json.tmp MANIFEST.json; rm -f MANIFEST.json.sig
	@echo "Manifest ready:  MANIFEST.json ($$(grep -c '"[a-z0-9_-]*": "[0-9a-f]\{64\}"' MANIFEST.json) files)"

# ikata-agents#105: sign MANIFEST.json for the release.  The owner runs this
# on the machine that holds the offline private key, after `make manifest`
# with every tarball present:  make sign XCESP_SIGNING_KEY=/path/to/key
# The signature must verify under one of the public keys in keys/ (the same
# keys xcespserver compiles in, src/ReleaseKeys.h), else it is removed.
sign:
	@test -n "$(XCESP_SIGNING_KEY)" || { echo "sign: set XCESP_SIGNING_KEY=<private key file>"; exit 1; }
	@test -f MANIFEST.json || { echo "sign: run make manifest first"; exit 1; }
	openssl dgst -sha256 -sign "$(XCESP_SIGNING_KEY)" -out MANIFEST.json.sig MANIFEST.json
	@for k in keys/*.pub; do \
	    [ -f "$$k" ] || continue; \
	    if openssl dgst -sha256 -verify "$$k" -signature MANIFEST.json.sig MANIFEST.json >/dev/null 2>&1; then \
	        echo "MANIFEST.json.sig verifies with $$k"; exit 0; fi; \
	done; rm -f MANIFEST.json.sig; \
	echo "sign: the signature does not verify with any keys/*.pub (wrong key?)"; exit 1

# ikata-agents#119: sign an OS patch level's MANIFEST.json (same offline key):
#   make sign-secpatch LEVEL=01 XCESP_SIGNING_KEY=/path/to/key
SECPATCH_DIR = secpatch/out/sec-deb13-$(LEVEL)
sign-secpatch:
	@test -n "$(LEVEL)" || { echo "sign-secpatch: set LEVEL=<NN>"; exit 1; }
	@test -n "$(XCESP_SIGNING_KEY)" || { echo "sign-secpatch: set XCESP_SIGNING_KEY=<private key file>"; exit 1; }
	@test -f $(SECPATCH_DIR)/MANIFEST.json || { echo "sign-secpatch: build it first: secpatch/build-secpatch.sh $(LEVEL)"; exit 1; }
	openssl dgst -sha256 -sign "$(XCESP_SIGNING_KEY)" -out $(SECPATCH_DIR)/MANIFEST.json.sig $(SECPATCH_DIR)/MANIFEST.json
	@for k in keys/*.pub; do \
	    [ -f "$$k" ] || continue; \
	    if openssl dgst -sha256 -verify "$$k" -signature $(SECPATCH_DIR)/MANIFEST.json.sig $(SECPATCH_DIR)/MANIFEST.json >/dev/null 2>&1; then \
	        echo "$(SECPATCH_DIR)/MANIFEST.json.sig verifies with $$k"; exit 0; fi; \
	done; rm -f $(SECPATCH_DIR)/MANIFEST.json.sig; \
	echo "sign-secpatch: the signature does not verify with any keys/*.pub (wrong key?)"; exit 1

# xcesp-radius-auth against a local test RADIUS responder (ikata-agents#104).
test-radius:
	tests/radius/run-tests.sh

clean:
	rm -rf $(PKG_NAME) $(TARBALL) MANIFEST.json MANIFEST.json.sig
