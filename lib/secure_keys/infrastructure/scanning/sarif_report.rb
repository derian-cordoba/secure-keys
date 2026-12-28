require_relative '../../domain/scanning/baseline'
require_relative '../reports/sarif'

module SecureKeys
  module Infrastructure
    module Scanning
      # Renders a scan result as SARIF 2.1.0, the format GitHub code scanning uploads
      # (github/codeql-action/upload-sarif). Messages carry only masked text.
      class SarifReport
        SCHEMA = Reports::Sarif::SCHEMA
        LEVELS = { critical: 'error', high: 'error', medium: 'warning', low: 'note' }.freeze

        # @param sarif [Reports::Sarif]
        def initialize(sarif: Reports::Sarif.new)
          @sarif = sarif
        end

        # @param result [ScanResult]
        # @return [Hash]
        def render(result:)
          @sarif.document(rules: rules(findings: result.findings), results: result.findings.map { |finding| entry(finding) })
        end

        private

        def rules(findings:)
          findings.uniq(&:type).sort_by { |finding| finding.type.to_s }.map do |finding|
            {
              'id' => finding.type.to_s,
              'name' => finding.type.to_s.split('_').map(&:capitalize).join,
              'shortDescription' => { 'text' => finding.description },
              'defaultConfiguration' => { 'level' => level(finding) },
            }
          end
        end

        def entry(finding)
          {
            'ruleId' => finding.type.to_s,
            'level' => level(finding),
            'message' => { 'text' => "#{finding.description}: #{finding.matched_text}" },
            'locations' => [@sarif.location(uri: finding.file.to_s.delete_prefix('./'), line: finding.line, column: finding.column.to_i + 1)],
            'partialFingerprints' => { 'secureKeys/v1' => Domain::Scanning::Baseline.fingerprint(finding) },
          }
        end

        def level(finding)
          LEVELS.fetch(finding.severity, 'warning')
        end
      end
    end
  end
end
