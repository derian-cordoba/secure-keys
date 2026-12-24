# Makefile — RotationClock
# Needs a Mac (the Keychain) and secure-keys; no Xcode.
#
#   make clock     Play the rotation schedule out in about a minute, checking each state
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys").

SECURE_KEYS ?= secure-keys

.PHONY: clock

clock:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/rotation-clock
