require_relative '../domain/scanning/scan_result'

module SecureKeys
  module Application
    class ScanSource
      # A line containing this marker, usually in a trailing comment, is not checked:
      # `let sample = "sk_test_…" // secure-keys:ignore`
      IGNORE = /secure-keys:ignore\b/

      def initialize(rule:)
        @rule = rule
      end

      def call(source:, **selection)
        findings = []
        count = source.each_line(**selection) do |**line|
          @rule.call(findings:, **line) unless line[:line].to_s.match?(IGNORE)
        end
        Domain::Scanning::ScanResult.new(findings:, files_count: count)
      end
    end
  end
end
