# Makefile — TuistApp
# Requires Tuist 4 (`mise install` with this folder's mise.toml, or `brew install tuist`), Xcode
# and secure-keys.
#
#   make generate   Write the placeholder SecureKeys.swift, then generate the project with Tuist
#   make doctor     Check the secrets and the generated project without building
#   make build      Generate, then build for the iOS Simulator
#   make clean      Delete the generated project and the generated secrets
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys"), DOCTOR_FLAGS and
# XCODEBUILD_FLAGS pass extra arguments (CI uses --env ci and SECURE_KEYS_ENV=ci).

SECURE_KEYS ?= secure-keys
DOCTOR_FLAGS ?=
XCODEBUILD_FLAGS ?=

.PHONY: check-tuist generate doctor build clean

check-tuist:
	@command -v tuist >/dev/null || { echo "Tuist is required: run 'mise install' in this folder, or 'brew install tuist'" >&2; exit 1; }

# Tuist adds only files that exist when it generates the project, and .secure-keys/ is git-ignored
generate: check-tuist
	$(SECURE_KEYS) source phase --placeholder
	tuist generate --no-open

doctor:
	$(SECURE_KEYS) doctor --target TuistApp --xcodeproj TuistApp.xcodeproj $(DOCTOR_FLAGS)

build: generate
	xcodebuild -workspace TuistApp.xcworkspace -scheme TuistApp \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData \
		CODE_SIGNING_ALLOWED=NO $(XCODEBUILD_FLAGS) build

clean:
	rm -rf TuistApp.xcodeproj TuistApp.xcworkspace Derived DerivedData .secure-keys
