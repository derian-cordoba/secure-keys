# shellcheck shell=bash
# Exports the staging secrets for `secure-keys source --env staging`, which reads
# environment variables (source: environment in .secure-keys.yml).
#
# Source it, so the variables stay in your shell:
#   source ./scripts/setup-staging.sh
#
# Values come from STAGING_* variables when they are set (in CI, from masked secrets),
# and fall back to placeholders for a local try-out.

export apiKey="${STAGING_API_KEY:-staging-api-key-replace-me}"
export analyticsKey="${STAGING_ANALYTICS_KEY:-staging-analytics-key-replace-me}"
export featureFlagKey="${STAGING_FEATURE_FLAG_KEY:-staging-feature-flag-replace-me}"

echo "Exported apiKey, analyticsKey and featureFlagKey for staging."
echo "Check them with: secure-keys doctor --env staging --ci"
