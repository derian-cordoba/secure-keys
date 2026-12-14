require_relative '../../application/diagnose'

module SecureKeys
  module Infrastructure
    module Diagnostics
      # Finds a secret's Keychain entry without reading its value.
      class KeychainLocator
        # @param store [#exist?] KeychainStore
        def initialize(store:, identifier:)
          @store = store
          @identifier = identifier
        end

        def locate(name:)
          found = @store.exist?(service: name, account: @identifier)
          Application::SecretLocation.new(
            found:,
            where: "Keychain (service #{name}, account #{@identifier})",
            tried: found ? [] : ["Keychain service #{name}, account #{@identifier}"]
          )
        end
      end

      # Finds the environment variable a secret is read from.
      class EnvironmentLocator
        # @param source [Core::Environment::CI]
        def initialize(source:)
          @source = source
        end

        def locate(name:)
          variable = @source.variable_for(key: name)
          Application::SecretLocation.new(
            found: !variable.nil?,
            where: variable ? "environment variable #{variable}" : nil,
            tried: variable ? [] : @source.candidates(key: name)
          )
        end
      end
    end
  end
end
