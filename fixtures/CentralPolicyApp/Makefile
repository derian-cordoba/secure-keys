# Makefile — CentralPolicyApp
# Requires full Xcode 16.3+ and Ruby.
#
#   make sandbox-check   Build with a central policy and exceptions inside Xcode's script sandbox
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="$PWD/../../bin/secure-keys"); the build phase
# runs the same command, through SECURE_KEYS_COMMAND.

SECURE_KEYS ?= secure-keys

.PHONY: sandbox-check

sandbox-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/sandbox-check
