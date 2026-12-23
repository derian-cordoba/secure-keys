require_relative 'finding'
require_relative 'line_rule'

module SecureKeys
  module Domain
    module Scanning
      # Flags a line where a generated secret is read inside a print or logging call,
      # e.g. `print(key(for: \.apiKey))` or `logger.info("\(SecureKeys.apiKey)")`.
      # Line-based, so a call split across lines is not seen; redacted mode
      # (`secure-keys source --redacted`) covers those at compile time.
      class SinkRule
        SINKS = [
          /\b(?:print|debugPrint|dump|NSLog|os_log|fatalError|assertionFailure|preconditionFailure|assert|precondition)\s*\(/,
          # Logger / os.Logger / custom loggers: `logger.info(`, `Self.log.error(`, …
          /\.(?:trace|debug|info|notice|warning|error|critical|fault|log)\s*\(/
        ].freeze

        # @param type_name [String] name of the generated namespace (`--type-name`)
        def initialize(type_name: 'SecureKeys')
          # Reports carry the whole line, so mask any hard-coded credential in it the way LineRule does
          @redactor = LineRule.new
          @access = /
            \bkey\(\s*(?:for:\s*)?\\?\.\w+\)?  # key(for: \.name), key(\.name), legacy key(for: .name)
            | \b#{Regexp.escape(type_name)}\.\w+ # SecureKeys.name
            | \.reveal\(\) | \.withValue\b      # redacted mode
            | \.secretKey\b | \.decryptedValue\b # legacy XCFramework API
          /x
        end

        def call(
          findings:,
          file_path:,
          line_number:,
          line:,
          is_addition: false
        )
          return if line.strip.start_with?('//', '/*', '*')

          sink = SINKS.filter_map { |pattern| line.match(pattern) }.min_by { |match| match.begin(0) }
          return unless sink

          access = line.match(@access, sink.end(0))
          return unless access

          findings << Finding.new(
            file: file_path,
            line: line_number,
            column: sink.begin(0),
            type: :secret_logged,
            description: 'Secret passed to a print or logging call',
            severity: :high,
            matched_text: "#{sink[0].delete_suffix('(').strip}(… #{access[0].strip} …)",
            full_line: @redactor.redacted_line(line:, file_path:),
            is_addition:
          )
        end
      end

      # Runs several line rules over the same line
      class CompositeRule
        def initialize(*rules)
          @rules = rules
        end

        def call(**line)
          @rules.each { |rule| rule.call(**line) }
        end

        def mask_secret(secret:)
          @rules.find { |rule| rule.respond_to?(:mask_secret) }&.mask_secret(secret:)
        end
      end
    end
  end
end
