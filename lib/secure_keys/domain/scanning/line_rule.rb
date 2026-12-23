require_relative '../secret_policy/patterns'
require_relative 'finding'
require_relative 'xcconfig_assignment'

module SecureKeys
  module Domain
    module Scanning
      class LineRule
        SUSPICIOUS = /(?i)(api_?key|secret|token|password|passwd|pwd|auth|credential)\s*[=:]\s*['"]([^'"]{8,})['"]/

        # Check a single line against all known secret patterns and suspicious assignments
        # @param file_path [String] The path of the file being scanned
        # @param line_number [Integer] The current line number within the file
        # @param line [String] The content of the line to check
        # @param is_addition [Boolean] Whether the line is a git diff addition (default: false)
        def call(
          findings:,
          file_path:,
          line_number:,
          line:,
          is_addition: false
        )
          return if line.strip.start_with?('#', '//', '/*', '*')
          return if line.length < 10

          seen = {}

          SecretPolicy::PATTERNS.each do |type, config|
            # Report every occurrence, not only the first, so a second secret on the same line is not missed
            line.to_enum(:scan, config[:pattern]).map { Regexp.last_match }.each do |match|
              signature = [match.begin(0), match[0]]
              next if seen[signature]

              seen[signature] = true
              masked = mask_secret(secret: match[0])

              findings << Finding.new(
                file: file_path,
                line: line_number,
                column: match.begin(0),
                type:,
                description: config[:description],
                severity: config[:severity],
                matched_text: masked,
                full_line: redacted_line(line:, file_path:),
                is_addition:
              )
            end
          end

          check_suspicious_assignments(
            findings:,
            file_path:,
            line_number:,
            line:,
            is_addition:
          )

          check_xcconfig_assignment(
            findings:,
            file_path:,
            line_number:,
            line:,
            is_addition:
          )
        end

        # Check a line for generic suspicious variable assignment patterns not caught by SecretPolicy::PATTERNS
        # @param file_path [String] The path of the file being scanned
        # @param line_number [Integer] The current line number within the file
        # @param line [String] The content of the line
        # @param is_addition [Boolean] Whether the line is a git diff addition
        def check_suspicious_assignments(
          findings:,
          file_path:,
          line_number:,
          line:,
          is_addition:
        )
          return unless line.match?(SUSPICIOUS)
          return if already_matched_by_pattern?(line:)

          match = line.match(SUSPICIOUS)
          masked = mask_secret(secret: match[0])

          findings << Finding.new(
            file: file_path,
            line: line_number,
            column: match.begin(0),
            type: :suspicious_assignment,
            description: 'Suspicious secret assignment',
            severity: :low,
            matched_text: masked,
            full_line: redacted_line(line:, file_path:),
            is_addition:
          )
        end

        # Check an `.xcconfig` build setting with a sensitive name and an unquoted literal value,
        # which the quoted SUSPICIOUS assignment never matches
        # @param file_path [String] The path of the file being scanned
        # @param line_number [Integer] The current line number within the file
        # @param line [String] The content of the line
        # @param is_addition [Boolean] Whether the line is a git diff addition
        def check_xcconfig_assignment(
          findings:,
          file_path:,
          line_number:,
          line:,
          is_addition:
        )
          assignment = XcconfigAssignment.parse(file_path:, line:)
          return unless assignment

          return if line.match?(SUSPICIOUS) || already_matched_by_pattern?(line:)

          findings << Finding.new(
            file: file_path,
            line: line_number,
            column: assignment.begin,
            type: :xcconfig_secret,
            description: 'Secret in an .xcconfig build setting',
            severity: :medium,
            matched_text: mask_secret(secret: assignment.text(line:)),
            full_line: redacted_line(line:, file_path:),
            is_addition:
          )
        end

        # Check whether a line was already captured by one of the specific SecretPolicy::PATTERNS
        # @param line [String] The line content to check
        # @return [Boolean] true if the line matches any known pattern
        def already_matched_by_pattern?(line:)
          SecretPolicy::PATTERNS.values.any? { |config| line.match?(config[:pattern]) }
        end

        # Collect every match on the original line before masking overlapping ranges.
        # In an `.xcconfig`, the value of a sensitive build setting is masked too.
        def redacted_line(line:, file_path: nil)
          ranges = []
          assignment = XcconfigAssignment.parse(file_path:, line:)
          ranges << [assignment.value_begin, assignment.value_end] if assignment

          (SecretPolicy::PATTERNS.values.map { |config| config.fetch(:pattern) } + [SUSPICIOUS]).each do |pattern|
            line.scan(pattern) do
              match = Regexp.last_match
              ranges << [match.begin(0), match.end(0)]
            end
          end
          result = line.dup
          ranges.sort.reverse_each { |first, last| result[first...last] = '*' * (last - first) }
          result.strip
        end

        # Mask a secret value so only the first four characters are visible
        # @param secret [String] The secret string to mask
        # @return [String] The masked string, safe for display in logs
        def mask_secret(secret:)
          return '***' if secret.length <= 6

          "#{secret[0..3]}#{'*' * (secret.length - 4)}"
        end
      end
    end
  end
end
