# Makefile — PolicyExceptions
# Needs secure-keys and Ruby; no Xcode, Keychain, network or Mac (it runs on Linux too).
#
#   make exceptions-check   Waive each kind of rule, on each boundary, and report it everywhere
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys").

SECURE_KEYS ?= secure-keys

.PHONY: exceptions-check

exceptions-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/exceptions-check
