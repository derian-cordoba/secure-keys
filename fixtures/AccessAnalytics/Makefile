# Makefile — AccessAnalytics
# Needs a Mac with swiftc (the Command Line Tools are enough) and secure-keys; no Xcode project.
#
#   make analytics-check   Build the app for Debug and Release, run it, and check what it reports
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys").

SECURE_KEYS ?= secure-keys

.PHONY: analytics-check

analytics-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/analytics-check
