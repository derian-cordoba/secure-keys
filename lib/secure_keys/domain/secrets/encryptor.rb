module SecureKeys
  module Core
    module Contracts
      # Port for an object that encrypts secret values and exposes its key material.
      module Encryptor
        def encrypt(value:)
          raise NotImplementedError, "#{self.class} must implement #encrypt(value:)"
        end

        def secure_key_bytes
          raise NotImplementedError, "#{self.class} must implement #secure_key_bytes"
        end
      end
    end
  end
end
