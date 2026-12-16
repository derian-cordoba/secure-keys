require_relative 'printable_result'
require_relative '../../infrastructure/configuration/min_length'
require_relative '../../domain/secret_policy/validate_secret'

module SecureKeys
  module Validation
    class Validator
      def initialize(policy: nil)
        @policy = policy || Domain::SecretPolicy::ValidateSecret.new(
          minimum_lengths: Infrastructure::Configuration::MIN_LENGTHS,
          entropy_threshold: Infrastructure::Configuration::ScannerSettings.min_entropy_threshold
        )
      end

      def validate(
        key:,
        value:,
        options: {}
      )
        @policy.validate(
          key:,
          value:,
          options:
        )
      end

      def detect_type(value:)
        @policy.detect_type(value:)
      end

      # Returns security recommendations for a given key name
      # @param key [Symbol] The key identifier
      # @return [Array<String>] List of actionable recommendations
      def recommendations(key:)
        result = []
        formatted_key = key.to_s.downcase

        if formatted_key.include?('github')
          result << 'Use GitHub Personal Access Tokens with minimal required scopes'
          result << 'Consider fine-grained tokens with repository-specific access'
        end

        if formatted_key.include?('aws')
          result << 'Use AWS IAM roles instead of long-lived access keys when possible'
          result << 'Enable MFA for all IAM users with access keys'
          result << 'Rotate AWS access keys every 90 days'
        end

        if formatted_key.include?('stripe')
          result << 'Never commit live Stripe keys to version control'
          result << 'Use Stripe test keys for development and staging'
          result << 'Consider Stripe restricted keys with minimal permissions'
        end

        if formatted_key.include?('api') || formatted_key.include?('key')
          result << 'Rotate this key regularly (every 90 days recommended)'
          result << 'Use environment-specific keys for dev, staging, and production'
        end

        result
      end
    end

    # Result type returned by the public API, under the name 2.x documented
    ValidationResult = Domain::SecretPolicy::ValidationResult
  end
end
