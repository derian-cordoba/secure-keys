# Makefile — CentralPolicy
# Needs secure-keys and Ruby; no Xcode, Keychain, network or Mac (it runs on Linux too).
#
#   make central-check   Pull, tamper with and merge a central policy, against a local stand-in host
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys").

SECURE_KEYS ?= secure-keys

.PHONY: central-check

central-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/central-check
