require_relative '../../support/logger'
require_relative '../../domain/secret_policy/validation_result'

module SecureKeys
  module Validation
    # Console output for the Ruby API's validation results. Kept out of the domain class and
    # mixed into it here, so `result.print` works for API users.
    module PrintableResult
      # Prints the full validation result to the console via Logger
      def print
        Support::Logger.message(message: "\nValidation Result for '#{key}':")
        Support::Logger.message(message: '-' * 70)

        if detected_type
          Support::Logger.message(message: "Detected Type: #{detected_type[:description]}")
          Support::Logger.message(message: "Severity:      #{detected_type[:severity]}")
        end

        if issues.empty?
          Support::Logger.success(message: '✅ No issues found')
        else
          Support::Logger.message(message: '')
          issues.each { |issue| Support::Logger.message(message: "  #{issue}") }
        end

        Support::Logger.message(message: '-' * 70)
      end
    end
  end
end

SecureKeys::Domain::SecretPolicy::ValidationResult.include(SecureKeys::Validation::PrintableResult)
