module SecureKeys
  module Core
    module Models
      # Immutable representation of one encrypted secret ready for Swift generation.
      class EncryptedSecret
        attr_reader :name, :value, :iv, :tag

        def initialize(
          name:,
          value:,
          iv:, # rubocop:disable Naming/MethodParameterName
          tag:
        )
          @name = name.to_s.freeze
          @value = value.dup.freeze
          @iv = iv.dup.freeze
          @tag = tag.dup.freeze
          freeze
        end

        def self.from_encryption(name:, encrypted_data:)
          new(name:, **encrypted_data)
        end

        # Retain the writer's established hash contract at the presentation boundary.
        def to_h
          { name:, value:, iv:, tag: }
        end
      end
    end
  end
end
