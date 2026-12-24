require_relative '../../domain/secrets/secret_name'
require_relative '../../domain/secrets/secret_source'
require_relative 'security_framework'
require_relative '../../domain/secrets/secret_location'

module SecureKeys
  module Infrastructure
    module Secrets
      class KeychainSource
        include Domain::SecretSource

        private

        attr_reader :identifier

        public

        # @param identifier [String] Keychain account of every value entry
        # @param framework [#read, #exist?] Security.framework access (Infrastructure::Secrets::SecurityFramework)
        def initialize(identifier:, framework: Infrastructure::Secrets::SecurityFramework.new)
          @framework = framework
          @identifier = identifier
        end

        # Fetches the value of the Keychain item whose service is +key+ and whose account is the identifier.
        # @param key [String] the secret name
        # @return [String, nil] the value, or nil when there is no such item
        def fetch(key:)
          @framework.read(service: key, account: @identifier)
        rescue Domain::SecretUnavailable
          raise
        rescue StandardError
          raise Domain::SecretUnavailable, "Error fetching the key: #{key} from Keychain."
        end

        # When +name+'s value last changed, from its Keychain item, without reading the value
        # @return [Time, nil] nil when there is no item, or its date can't be read
        def changed_at(name:)
          @framework.modified_at(service: name, account: @identifier)
        rescue StandardError
          nil
        end

        # Where +name+'s value would come from, without reading it
        # @return [Domain::SecretLocation]
        def locate(name:)
          found = @framework.exist?(service: name, account: @identifier)
          Domain::SecretLocation.new(
            found:,
            where: "Keychain (service #{name}, account #{@identifier})",
            tried: found ? [] : ["Keychain service #{name}, account #{@identifier}"]
          )
        end
      end
    end
  end
end
