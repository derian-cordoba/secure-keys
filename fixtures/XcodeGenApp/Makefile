# Makefile — XcodeGenApp
# Requires XcodeGen 2.x (`brew install xcodegen`), Xcode and secure-keys.
#
#   make generate   Generate the project with XcodeGen
#   make doctor     Check the secrets and the generated project without building
#   make build      Generate, then build for the iOS Simulator
#   make clean      Delete the generated project and the generated secrets
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys"), DOCTOR_FLAGS and
# XCODEBUILD_FLAGS pass extra arguments (CI uses --env ci and SECURE_KEYS_ENV=ci).

SECURE_KEYS ?= secure-keys
DOCTOR_FLAGS ?=
XCODEBUILD_FLAGS ?=

.PHONY: check-xcodegen generate doctor build clean

check-xcodegen:
	@command -v xcodegen >/dev/null || { echo "XcodeGen is required: run 'brew install xcodegen'" >&2; exit 1; }

# No placeholder needed: project.yml lists the generated file with `optional: true`
generate: check-xcodegen
	xcodegen generate

doctor:
	$(SECURE_KEYS) doctor --target XcodeGenApp --xcodeproj XcodeGenApp.xcodeproj $(DOCTOR_FLAGS)

build: generate
	xcodebuild -project XcodeGenApp.xcodeproj -scheme XcodeGenApp \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData \
		CODE_SIGNING_ALLOWED=NO $(XCODEBUILD_FLAGS) build

clean:
	rm -rf XcodeGenApp.xcodeproj DerivedData .secure-keys
