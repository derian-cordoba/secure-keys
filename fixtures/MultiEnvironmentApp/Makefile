# Makefile — MultiEnvironmentApp
# Convenience wrappers around the `secure-keys env` CLI.
#
# Usage:
#   make setup-dev            Install development secrets into the Keychain
#   make generate-dev         Generate the development SecureKeys.swift
#   make generate-staging     Generate the staging SecureKeys.swift (requires env vars)
#   make generate-production  Generate the production SecureKeys.swift (requires env vars)
#   make generate-all         Generate SecureKeys.swift for every environment
#   make diff ENV_A=dev ENV_B=production   Compare two environments
#   make list                 List all configured environments
#   make init                 Create .secure-keys.yml from the default template

.PHONY: init list diff generate-dev generate-staging generate-production generate-all setup-dev clean

# ─── Configuration ────────────────────────────────────────────────────────────

ENV_A ?= development
ENV_B ?= production

# ─── Targets ──────────────────────────────────────────────────────────────────

init:
	secure-keys env init

list:
	secure-keys env list

diff:
	secure-keys env diff $(ENV_A) $(ENV_B)

setup-dev:
	./scripts/setup-development.sh

generate-dev:
	secure-keys source --env development --output .secure-keys/development/SecureKeys.swift

generate-staging:
	secure-keys source --env staging --output .secure-keys/staging/SecureKeys.swift

generate-production:
	secure-keys source --env production --output .secure-keys/production/SecureKeys.swift

generate-all:
	$(MAKE) generate-dev generate-staging generate-production

clean:
	rm -rf .secure-keys
