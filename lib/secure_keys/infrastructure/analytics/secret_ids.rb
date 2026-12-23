require_relative '../encryption/sha256'
require_relative '../../domain/errors'
require_relative 'salt_store'

module SecureKeys
  module Infrastructure
    module Analytics
      # Derives the opaque ID analytics events use instead of a secret's name: "sk_" and 16 hex
      # characters of HMAC-SHA256(salt, name). Stable across builds that share the salt, and
      # not reversible to the name without it (a plain hash of "apiKey" would be guessable).
      class SecretIds
        PREFIX = 'sk_'.freeze
        HEX_LENGTH = 16

        # @param salt [String] from SaltStore#fetch
        # @param hash [Encryption::Sha256]
        def initialize(salt:, hash: Encryption::Sha256.new)
          if salt.to_s.length < SaltStore::MINIMUM_LENGTH
            raise Domain::SecretUnavailable,
                  "The analytics salt is too short (at least #{SaltStore::MINIMUM_LENGTH} characters); run `secure-keys analytics init --force`"
          end

          @salt = salt
          @hash = hash
        end

        def id_for(name)
          "#{PREFIX}#{@hash.hmac_hexdigest(key: @salt, message: name)[0, HEX_LENGTH]}"
        end

        # @param names [Array<String>]
        # @return [Hash{String => String}] name => ID
        # @raise [Domain::InvalidSecretName] in the astronomically rare case of two names sharing an ID
        def assign(names)
          ids = names.to_h { |name| [name, id_for(name)] }
          clash = ids.group_by { |_, id| id }.find { |_, pairs| pairs.length > 1 }
          raise Domain::InvalidSecretName, "#{clash.last.map(&:first).join(' and ')} share an analytics ID; rename one" if clash

          ids
        end
      end
    end
  end
end
