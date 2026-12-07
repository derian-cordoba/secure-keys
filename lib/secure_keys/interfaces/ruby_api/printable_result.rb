require_relative '../cli/logger'
require_relative '../../domain/validation/validation_result'

module SecureKeys
  module Validation
    class ValidationResult
      # Prints the full validation result to the console via Logger
      def print
        Core::Console::Logger.message(message: "\nValidation Result for '#{key}':")
        Core::Console::Logger.message(message: '-' * 70)

        if detected_type
          Core::Console::Logger.message(message: "Detected Type: #{detected_type[:description]}")
          Core::Console::Logger.message(message: "Severity:      #{detected_type[:severity]}")
        end

        if issues.empty?
          Core::Console::Logger.success(message: '✅ No issues found')
        else
          Core::Console::Logger.message(message: '')
          issues.each { |issue| Core::Console::Logger.message(message: "  #{issue}") }
        end

        Core::Console::Logger.message(message: '-' * 70)
      end
    end
  end
end
