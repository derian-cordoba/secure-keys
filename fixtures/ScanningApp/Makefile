# Makefile — ScanningApp
# Needs secure-keys and git; no Xcode, Keychain or Mac (it runs on Linux too).
#
#   make scan-check    Plant each kind of leak in a copy of this folder and check it's caught
#   make scan          Scan this folder
#   make lint          Look for secrets passed to print or logging calls
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys").

SECURE_KEYS ?= secure-keys

.PHONY: scan-check scan lint

scan-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/scan-check

scan:
	$(SECURE_KEYS) validate scan

lint:
	$(SECURE_KEYS) validate lint
