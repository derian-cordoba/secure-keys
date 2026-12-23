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

        # NAME and any number of [condition=value] qualifiers, up to `=`. The value, which runs to a `//` comment,
        # is cut with string operations: a regex for it (`=\s*(.*?)\s*(?://.*)?\z`) backtracks polynomially.
        HEAD = /\A\s*(?<name>[A-Za-z_][A-Za-z0-9_]*)(?:\[[^\]]*\])*\s*=/
        COMMENT = '//'.freeze
        SENSITIVE_NAME = /api_?key|secret|token|password|passwd|pwd|auth|credential|private_?key/i
        MINIMUM_LENGTH = 8
        BOOLEANS = %w[YES NO].freeze

        attr_reader :name, :value, :begin, :value_begin, :value_end

        # @param file_path [String] the scanned file
        # @param line [String] one line of it
        # @return [XcconfigAssignment, nil] the assignment when the line sets a sensitive name to a literal value
        def self.parse(file_path:, line:)
          return unless File.extname(file_path.to_s) == EXTENSION

          match = line.match(HEAD)
          return unless match

          assignment = new(match:, line:)
          assignment if assignment.secret?
        end

        def initialize(match:, line:)
          @name = match[:name]
          @begin = match.begin(:name)

          start = match.end(0)
          raw = line[start...(line.index(COMMENT, start) || line.length)]
          @value = raw.strip
          @value_begin = start + (raw.length - raw.lstrip.length)
          @value_end = @value_begin + @value.length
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
