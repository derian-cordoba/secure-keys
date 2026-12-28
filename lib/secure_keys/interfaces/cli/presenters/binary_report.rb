module SecureKeys
  module CLI
    module Presenters
      # Renders a binary audit (`secure-keys validate binary`). A finding names the secret and the
      # encoding, never the value.
      class BinaryReport
        PASSED = '✓'.freeze
        FAILED = '✗'.freeze

        def initialize(out:)
          @out = out
        end

        # @param path [String] what was audited
        # @param result [Domain::BinaryAudit::Result]
        def render(path:, result:)
          @out.puts("secure-keys validate binary: #{path} (#{result.files_count} #{plural(result.files_count, 'file')})")
          @out.puts
          result.findings.each { |finding| @out.puts("  #{FAILED} #{finding.description}: #{finding.location}#{times(finding.count)}") }
          @out.puts if result.findings.any?
          notes(result)
          @out.puts(summary(result))
        end

        private

        def notes(result)
          unless result.skipped.empty?
            @out.puts('Not checked:')
            result.skipped.each { |reason| @out.puts("  - #{reason}") }
          end
          unless result.too_short.empty?
            minimum = Domain::BinaryAudit::Needles::MINIMUM_VALUE_BYTES
            @out.puts("Too short to look for (under #{minimum} bytes, they match by chance): #{result.too_short.join(', ')}")
          end
          @out.puts if result.skipped.any? || result.too_short.any?
        end

        def summary(result)
          count = result.findings.length
          return 'Nothing that must not ship was found.' if count.zero?

          "#{count} #{plural(count, 'finding')}: the app holds what secure-keys keeps out of it."
        end

        def times(count)
          count > 1 ? " (#{count} times)" : ''
        end

        def plural(count, word)
          count == 1 ? word : "#{word}s"
        end
      end
    end
  end
end
