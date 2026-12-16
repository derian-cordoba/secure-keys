require_relative '../../domain/secrets/secret_location'
require_relative '../../domain/secrets/secret_source'

module SecureKeys
  module Infrastructure
    module Secrets
      class EnvironmentSource
        include Domain::SecretSource

        # @param delimiter [String] separator of an inline name list (SECURE_KEYS_IDENTIFIER=apiKey,mapsKey)
        def initialize(delimiter:, variables: ENV)
          @variables = variables
          @delimiter = delimiter
        end

        # Fetches the value of the environment variable with the given key.
        # @param key [String] the key of the environment variable to fetch
        # @return [String] the value of the environment variable
        def fetch(key:)
          variable = variable_for(key:)
          variable ? @variables[variable] : inline_identifier_value(key)
        end

        # Variable names tried for +key+, in order: apiKey, APIKEY, SECURE_KEYS_APIKEY
        # @return [Array<String>]
        def candidates(key:)
          normalized_key = key.to_s.tr('-', '_').upcase
          [key.to_s, normalized_key, "SECURE_KEYS_#{normalized_key}"].uniq
        end

        # The first candidate that is set and not empty, so a blank exact-name entry
        # cannot shadow a populated fallback
        # @return [String, nil]
        def variable_for(key:)
          candidates(key:).find { |name| !@variables[name].to_s.empty? }
        end

        # The variable +name+'s value would come from, without reading it
        # @return [Domain::SecretLocation]
        def locate(name:)
          variable = variable_for(key: name)
          Domain::SecretLocation.new(
            found: !variable.nil?,
            where: variable ? "environment variable #{variable}" : nil,
            tried: variable ? [] : candidates(key: name)
          )
        end

        private

        def inline_identifier_value(key)
          key if key.to_s.include?(@delimiter)
        end
      end
    end
  end
end
