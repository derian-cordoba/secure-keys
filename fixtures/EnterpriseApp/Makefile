# Makefile — EnterpriseApp
# Requires Xcode 16.3+ and secure-keys; Staging also needs Vault or OpenBao (brew install openbao).
#
#   make policy-check          Break each rule of the organization policy and check it's refused
#   make doctor                Check secrets, project and policy for ENV (default: development)
#   make build                 Build CONFIGURATION (default: Debug) for the iOS Simulator
#   make vault-start           Start a local Vault dev server with fake staging secrets
#   make vault-stop            Stop it
#   make staging               vault-start, then build Staging against it
#   make clean                 Delete DerivedData and the generated secrets
#
# SECURE_KEYS runs secure-keys (e.g. SECURE_KEYS="bundle exec secure-keys"); the build phase
# uses SECURE_KEYS_COMMAND the same way. XCODEBUILD_FLAGS passes extra xcodebuild arguments.

SECURE_KEYS ?= secure-keys
ENV ?= development
CONFIGURATION ?= Debug
XCODEBUILD_FLAGS ?=
VAULT_DEV = VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root

.PHONY: policy-check doctor build vault-start vault-stop staging clean

policy-check:
	SECURE_KEYS="$(SECURE_KEYS)" scripts/policy-check

doctor:
	$(SECURE_KEYS) doctor --target EnterpriseApp --env $(ENV)

build:
	xcodebuild -project EnterpriseApp.xcodeproj -scheme EnterpriseApp -configuration $(CONFIGURATION) \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData \
		CODE_SIGNING_ALLOWED=NO $(XCODEBUILD_FLAGS) build

vault-start:
	scripts/vault-dev start

vault-stop:
	scripts/vault-dev stop

staging: vault-start
	$(VAULT_DEV) $(MAKE) build CONFIGURATION=Staging
	$(VAULT_DEV) $(MAKE) doctor ENV=staging

clean:
	rm -rf DerivedData .secure-keys
