require_relative '../../domain/secrets/secret_name'
require_relative '../../domain/secrets/secret_source'
require_relative 'security_framework'

module SecureKeys
  module Core
    module Environment
      class Keychain
        include Contracts::SecretSource

        private

        attr_accessor :keychain

        public

        def initialize(keychain: nil, identifier: nil)
          self.keychain = keychain
          @identifier = identifier
        end

        # Fetches the value of the Keychain item whose service is +key+ and whose account is the identifier.
        # @param key [String] the secret name
        # @return [String, nil] the value, or nil when there is no such item
        def fetch(key:)
          self.keychain ||= Infrastructure::SecurityFramework.new
          keychain.read(service: key, account: @identifier || SecureKeys::Globals.key_access_identifier)
        rescue Domain::SecretUnavailable
          raise
        rescue StandardError
          raise Domain::SecretUnavailable, "Error fetching the key: #{key} from Keychain."
        end
      end
    end
  end
end
