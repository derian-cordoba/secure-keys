module SecureKeys
  module Domain
    # One secret ready for Swift generation: the AES-256-GCM output, its own key, and
    # optionally the key's two XOR shares (only to reproduce a previous file byte for byte).
    # All byte fields are arrays of integers.
    EncryptedSecret = Data.define(:name, :ciphertext, :nonce, :tag, :key, :shares) do
      def initialize(name:, ciphertext:, nonce:, tag:, key:, shares: nil)
        super
      end

      # @param encryption [Hash] what OpenSSL::Cipher#encrypt returns: { value:, iv:, tag: }
      def self.from_encryption(name:, encryption:, key:, shares: nil)
        new(name:, ciphertext: encryption.fetch(:value), nonce: encryption.fetch(:iv), tag: encryption.fetch(:tag), key:, shares:)
      end
    end
  end
end
