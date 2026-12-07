require_relative '../../domain/secrets/secret_name'
require_relative '../../domain/secrets/secret_source'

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
          unless keychain
            require 'osx_keychain'
            self.keychain = OSXKeychain.new
          end
          keychain[key, @identifier || SecureKeys::Globals.key_access_identifier]
        rescue StandardError
          raise Domain::SecretUnavailable, "Error fetching the key: #{key} from Keychain."
        end
      end
    end
  end
end
