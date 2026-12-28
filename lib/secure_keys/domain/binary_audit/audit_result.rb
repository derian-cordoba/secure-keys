require_relative 'finding'

module SecureKeys
  module Domain
    module BinaryAudit
      # The severities that fail an audit
      FAILING_SEVERITIES = %i[critical high].freeze

      # What an audit of a shipped app found, and what it couldn't check.
      #
      # findings: [Finding]; files_count: the files read; skipped: [String] the checks that didn't
      # run, and why; too_short: the names whose value is too short to search for
      Result = Data.define(:findings, :files_count, :skipped, :too_short) do
        def initialize(findings: [], files_count: 0, skipped: [], too_short: [])
          super
        end

        # @return [Boolean] true when nothing high or critical was found
        def clean?
          findings.none? { |finding| FAILING_SEVERITIES.include?(finding.severity) }
        end
      end
    end
  end
end
