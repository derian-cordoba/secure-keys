require_relative '../../domain/secrets/secret_name'
require_relative '../../domain/secrets/secret_source'
require_relative 'osx_keychain_loader'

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

        # Fetches the value of the keychain access item with the given key.
        # @param key [String] the key of the keychain access item to fetch
        # @return [String] the value of the keychain access item
        def fetch(key:)
          self.keychain ||= Infrastructure::OSXKeychainLoader.new.load
          keychain[key, @identifier || SecureKeys::Globals.key_access_identifier]
        rescue Domain::SecretUnavailable
          raise
        rescue StandardError
          raise Domain::SecretUnavailable, "Error fetching the key: #{key} from Keychain."
        end
      end
    end
  end
end
