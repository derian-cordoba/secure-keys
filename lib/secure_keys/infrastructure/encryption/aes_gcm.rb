# rubocop:disable Naming/MethodParameterName

require 'openssl'
require 'securerandom'
require_relative '../../domain/secrets/encryptor'

module SecureKeys
  module Infrastructure
    module Encryption
      class AesGcm
        include Domain::Encryptor

        private

        attr_accessor :secure_key, :cipher

        public

        # Initialize the cipher with a random generated key
        # and the aes-256-gcm algorithm
        # @param bytes [Integer] the number of bytes to generate the key
        # @param key [Array<Integer>, nil] an existing key, to reproduce a previous encryption
        def initialize(bytes: 32, key: nil)
          self.secure_key = key ? key.pack('C*') : SecureRandom.random_bytes(bytes)
          self.cipher = ::OpenSSL::Cipher.new('aes-256-gcm').encrypt

          # Configure the cipher key using the random generated key
          cipher.key = secure_key
        end

        # Encrypt a value using the cipher
        # @param value [String] the value to encrypt
        # @param iv [Array<Integer>, nil] a fixed nonce, only to reproduce a previous encryption of the
        #   same value (reusing a GCM nonce for a different value under the same key breaks the cipher)
        # @return [Hash] the encrypted value, the iv and the tag
        def encrypt(value:, iv: nil)
          iv = iv ? (cipher.iv = iv.pack('C*')) : cipher.random_iv
          encrypted_value = cipher.update(value) + cipher.final
          tag = cipher.auth_tag

          { iv: iv.bytes, value: encrypted_value.bytes, tag: tag.bytes }
        end

        # Fetch the bytes of the secure key
        # @return [Array] the bytes of the secure key
        def secure_key_bytes
          secure_key.bytes
        end
      end
    end
  end
end

# rubocop:enable Naming/MethodParameterName
