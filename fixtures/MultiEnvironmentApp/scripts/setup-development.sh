#!/usr/bin/env bash
# Stores the development secrets in your login Keychain, in the layout that
# `secure-keys source --env development` reads (the names come from keys: in .secure-keys.yml).
#
# Each value is asked with a hidden prompt, so it never lands in this file, your shell
# history or the terminal. Running it again replaces the values.
#
# Usage:
#   ./scripts/setup-development.sh

set -euo pipefail
cd "$(dirname "$0")/.."

for name in apiKey debugToken analyticsKey featureFlagKey; do
  secure-keys keys add "$name" --env development --update
done

secure-keys keys list --env development
