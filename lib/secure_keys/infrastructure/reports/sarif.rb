require_relative '../../../version'

module SecureKeys
  module Infrastructure
    module Reports
      # The SARIF 2.1.0 skeleton every secure-keys report shares (`validate scan`, `validate lint`,
      # `doctor`): the schema, the tool, its rules and the results, which callers build as plain
      # hashes. GitHub code scanning reads it with github/codeql-action/upload-sarif.
      class Sarif
        SCHEMA = 'https://json.schemastore.org/sarif-2.1.0.json'.freeze
        SARIF_VERSION = '2.1.0'.freeze
        TOOL_NAME = 'secure-keys'.freeze

        # @param rules [Array<Hash>] tool.driver.rules, each with an 'id'
        # @param results [Array<Hash>]
        # @param automation_id [String, nil] the run's category: code scanning matches alerts only
        #   within one, so each kind of run (an environment, say) closes only its own alerts
        # @return [Hash]
        def document(rules:, results:, automation_id: nil)
          run = { 'tool' => { 'driver' => driver(rules:) }, 'results' => results }
          run['automationDetails'] = { 'id' => automation_id } if automation_id

          { '$schema' => SCHEMA, 'version' => SARIF_VERSION, 'runs' => [run] }
        end

        # A result's location: GitHub shows no result without one
        # @param uri [String] relative to the repository's root
        # @param line [Integer]
        # @param column [Integer, nil] 1-based
        # @return [Hash]
        def location(uri:, line:, column: nil)
          region = { 'startLine' => line }
          region['startColumn'] = column if column

          { 'physicalLocation' => { 'artifactLocation' => { 'uri' => uri }, 'region' => region } }
        end

        private

        def driver(rules:)
          { 'name' => TOOL_NAME, 'version' => SecureKeys::VERSION, 'informationUri' => HOMEPAGE_URI, 'rules' => rules }
        end
      end
    end
  end
end
