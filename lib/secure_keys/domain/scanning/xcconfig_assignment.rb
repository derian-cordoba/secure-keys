module SecureKeys
  module Domain
    module Scanning
      # A build setting in an `.xcconfig` file whose name says it holds a secret and whose value is a literal:
      #
      #   STRIPE_SECRET_KEY = 4f9c2b7e1d8a6035
      #   API_KEY[config=Release][sdk=iphoneos*] = 4f9c2b7e1d8a6035 // trailing comment
      #
      # Values in an `.xcconfig` are not quoted, so the quoted-assignment check in LineRule never sees them.
      # A value that refers to another setting (`$(inherited)`, `${API_KEY}`) is not a literal and is skipped.
      class XcconfigAssignment
        EXTENSION = '.xcconfig'.freeze

        # NAME, any number of [condition=value] qualifiers, `=`, then the value up to a `//` comment
        LINE = %r{\A\s*(?<name>[A-Za-z_][A-Za-z0-9_]*)(?:\[[^\]]*\])*\s*=\s*(?<value>.*?)\s*(?://.*)?\z}
        SENSITIVE_NAME = /api_?key|secret|token|password|passwd|pwd|auth|credential|private_?key/i
        MINIMUM_LENGTH = 8
        BOOLEANS = %w[YES NO].freeze

        attr_reader :name, :value, :begin, :value_begin, :value_end

        # @param file_path [String] the scanned file
        # @param line [String] one line of it
        # @return [XcconfigAssignment, nil] the assignment when the line sets a sensitive name to a literal value
        def self.parse(file_path:, line:)
          return unless File.extname(file_path.to_s) == EXTENSION

          match = line.chomp.match(LINE)
          return unless match

          assignment = new(match:)
          assignment if assignment.secret?
        end

        def initialize(match:)
          @name = match[:name]
          @value = match[:value]
          @begin = match.begin(:name)
          @value_begin = match.begin(:value)
          @value_end = match.end(:value)
        end

        # @return [Boolean] whether the name looks sensitive and the value is a literal long enough to be a credential
        def secret?
          name.match?(SENSITIVE_NAME) && literal?
        end

        # @return [String] the text from the name to the end of the value, to be masked before display
        def text(line:)
          line[self.begin...value_end]
        end

        private

        def literal?
          literal = value.delete_prefix('"').delete_suffix('"')
          return false if literal.length < MINIMUM_LENGTH
          return false if literal.include?('$')
          return false if literal.match?(/\s/)

          !BOOLEANS.include?(literal.upcase)
        end
      end
    end
  end
end
