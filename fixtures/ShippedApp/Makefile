# Makefile — ShippedApp
# Needs a Mac with swiftc (the Command Line Tools are enough) and secure-keys; ios-check needs full
# Xcode. No Keychain or network.
#
#   make binary-check   Build the app, audit it clean, then plant each leak and check it's found
#   make ios-check      Build SwiftUIApp's .app, .xcarchive, .ipa and an .xcframework, audit each
#                       clean, then plant a leak in each (needs full Xcode)
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys").

SECURE_KEYS ?= secure-keys

.PHONY: binary-check ios-check

binary-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/binary-check

ios-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/ios-check
