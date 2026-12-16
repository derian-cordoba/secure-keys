require_relative '../../version'
require_relative '../../domain/scanning/baseline'

module SecureKeys
  module Infrastructure
    module Scanning
      # Renders a scan result as SARIF 2.1.0, the format GitHub code scanning uploads
      # (github/codeql-action/upload-sarif). Messages carry only masked text.
      class SarifReport
        SCHEMA = 'https://json.schemastore.org/sarif-2.1.0.json'.freeze
        LEVELS = { critical: 'error', high: 'error', medium: 'warning', low: 'note' }.freeze

        # @param result [ScanResult]
        # @return [Hash]
        def render(result:)
          {
            '$schema' => SCHEMA,
            'version' => '2.1.0',
            'runs' => [
              {
                'tool' => { 'driver' => driver(findings: result.findings) },
                'results' => result.findings.map { |finding| entry(finding) },
              }
            ],
          }
        end

        private

        def driver(findings:)
          {
            'name' => 'secure-keys',
            'version' => VERSION,
            'informationUri' => HOMEPAGE_URI,
            'rules' => findings.uniq(&:type).sort_by { |finding| finding.type.to_s }.map do |finding|
              {
                'id' => finding.type.to_s,
                'name' => finding.type.to_s.split('_').map(&:capitalize).join,
                'shortDescription' => { 'text' => finding.description },
                'defaultConfiguration' => { 'level' => level(finding) },
              }
            end,
          }
        end

        def entry(finding)
          {
            'ruleId' => finding.type.to_s,
            'level' => level(finding),
            'message' => { 'text' => "#{finding.description}: #{finding.matched_text}" },
            'locations' => [
              {
                'physicalLocation' => {
                  'artifactLocation' => { 'uri' => finding.file.to_s.delete_prefix('./') },
                  'region' => { 'startLine' => finding.line, 'startColumn' => finding.column.to_i + 1 },
                },
              }
            ],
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
