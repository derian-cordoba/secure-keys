module SecureKeys
  module Domain
    # One secret ready for Swift generation: the AES-256-GCM output, its own key, and
    # optionally the key's two XOR shares (only to reproduce a previous file byte for byte), and
    # the opaque analytics ID when the build reports reads. All byte fields are arrays of integers.
    EncryptedSecret = Data.define(:name, :ciphertext, :nonce, :tag, :key, :shares, :access_id) do
      def initialize(name:, ciphertext:, nonce:, tag:, key:, shares: nil, access_id: nil)
        super
      end

      # @param encryption [Hash] what OpenSSL::Cipher#encrypt returns: { value:, iv:, tag: }
      def self.from_encryption(name:, encryption:, key:, shares: nil, access_id: nil)
        new(name:, ciphertext: encryption.fetch(:value), nonce: encryption.fetch(:iv), tag: encryption.fetch(:tag), key:, shares:, access_id:)
      end
    end
  end
end
