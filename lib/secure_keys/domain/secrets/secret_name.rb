module SecureKeys
  module Domain
    class SecretUnavailable < StandardError; end

    # Raised when secret names cannot be turned into valid, unique Swift identifiers
    class InvalidSecretName < StandardError; end

    # Raised when a secret must not be embedded in an app binary
    class SecretRejected < StandardError; end

    # Raised when a secret already exists and the caller did not ask to replace it
    class SecretConflict < StandardError; end

    class SecretName
      attr_reader :value

      def initialize(value:)
        @value = value.to_s.strip.freeze
        freeze
      end

      def swift_name
        words = value.split(/(?<=[a-z])(?=[A-Z])|[-_\s]+/).map(&:downcase)
        [words.first, *words.drop(1).map(&:capitalize)].join
      end
    end
  end
end
