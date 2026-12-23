require 'openssl'

module SecureKeys
  module Infrastructure
    module Encryption
      # SHA-256 and HMAC-SHA256, the hash and keyed hash that request signing (AWS Signature
      # Version 4) and the analytics IDs are built on. Wraps OpenSSL, as AesGcm does for encryption.
      class Sha256
        ALGORITHM = 'SHA256'.freeze

        # @param message [String]
        # @return [String] the SHA-256 digest, as 64 lowercase hex characters
        def hexdigest(message:)
          ::OpenSSL::Digest.hexdigest(ALGORITHM, message.to_s)
        end

        # @param key [String] the key, as bytes
        # @param message [String]
        # @return [String] the HMAC-SHA256, as 32 raw bytes, to chain into another HMAC's key
        def hmac(key:, message:)
          ::OpenSSL::HMAC.digest(ALGORITHM, key, message.to_s)
        end

        # @param key [String] the key, as bytes
        # @param message [String]
        # @return [String] the HMAC-SHA256, as 64 lowercase hex characters
        def hmac_hexdigest(key:, message:)
          ::OpenSSL::HMAC.hexdigest(ALGORITHM, key, message.to_s)
        end
      end
    end
  end
end
