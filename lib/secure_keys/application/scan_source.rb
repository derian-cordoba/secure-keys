require_relative '../domain/scanning/scan_result'

module SecureKeys
  module Validation
    class ScanSource
      def initialize(rule:)
        @rule = rule
      end

      def call(source:, **selection)
        findings = []
        count = source.each_line(**selection) { |**line| @rule.call(findings:, **line) }
        ScanResult.new(findings:, files_count: count)
      end
    end
  end
end
