require_relative '../../interfaces/cli/logger'
require_relative '../../domain/secrets/secret_source'

module SecureKeys
  module Core
    module Environment
      class CI
        include Contracts::SecretSource

        def initialize(variables: ENV, delimiter: nil)
          @variables = variables
          @delimiter = delimiter || SecureKeys::Globals.key_delimiter
        end

        # Fetches the value of the environment variable with the given key.
        # @param key [String] the key of the environment variable to fetch
        # @return [String] the value of the environment variable
        def fetch(key:)
          normalized_key = key.to_s.tr('-', '_').upcase

          # Skip empty variables so a blank exact-name entry cannot shadow a populated fallback
          [key.to_s, normalized_key, "SECURE_KEYS_#{normalized_key}"]
            .map { |name| @variables[name] }
            .find { |value| !value.to_s.empty? } ||
            inline_identifier_value(key)
        rescue StandardError
          Core::Console::Logger.error(message: "Error fetching the key '#{key}' from ENV variables")
        end

        private

        def inline_identifier_value(key)
          key if key.to_s.include?(@delimiter)
        end
      end
    end
  end
end
