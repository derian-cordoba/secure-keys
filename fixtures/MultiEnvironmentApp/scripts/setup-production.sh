# shellcheck shell=bash
# Exports the production secrets for `secure-keys source --env production`.
#
# Production values never go into a developer's Keychain. In CI, map your masked secrets
# to PROD_API_KEY and PROD_ANALYTICS_KEY, then source this file:
#   source ./scripts/setup-production.sh
#
# There are no placeholders: a missing value stops here instead of building with a fake one.

if [ -z "${PROD_API_KEY:-}" ] || [ -z "${PROD_ANALYTICS_KEY:-}" ]; then
  echo "Set PROD_API_KEY and PROD_ANALYTICS_KEY first (from your CI secrets)." >&2
  # return when sourced; exit when someone runs the file instead
  # shellcheck disable=SC2317
  return 1 2>/dev/null || exit 1
fi

export apiKey="$PROD_API_KEY"
export analyticsKey="$PROD_ANALYTICS_KEY"

echo "Exported apiKey and analyticsKey for production."
