# Makefile — SecretManagers
# Needs secure-keys and Ruby; no Xcode, Keychain, account or network (it runs on Linux too).
#
#   make managers-check   Read the secrets from each kind of secret manager, against local stand-ins
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys").

SECURE_KEYS ?= secure-keys

.PHONY: managers-check

managers-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/managers-check
