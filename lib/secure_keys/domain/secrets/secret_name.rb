module SecureKeys
  module Domain
    class SecretUnavailable < StandardError; end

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
