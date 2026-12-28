require 'json'
require 'time'
require_relative '../../../../version'
require_relative 'fixes'

module SecureKeys
  module CLI
    module Presenters
      # Renders a Diagnostics::Report as JSON for dashboards, audits and other tools
      # (`secure-keys doctor --format json`). The layout is versioned by SCHEMA_VERSION: fields
      # may be added within a version, never renamed or removed. Like the text report, it never
      # holds a secret value: checks don't carry any.
      class DiagnosticsJson
        SCHEMA_VERSION = 1

        def initialize(out:)
          @out = out
        end

        # @param context [Hash] what was checked: environment, source, identifier, ci
        # @param report [Domain::Diagnostics::Report]
        # @param rotation [Array<Domain::Rotation::Status>] each secret's age, when one has a maximum
        def render(context:, report:, rotation: [])
          @out.puts(JSON.pretty_generate(document(context:, report:, rotation:)))
        end

        # @return [Hash] the document, with string keys once serialized
        def document(context:, report:, rotation: [])
          {
            schema_version: SCHEMA_VERSION,
            tool: { name: 'secure-keys', version: SecureKeys::VERSION },
            context:,
            ok: report.ok?,
            summary: summary(report),
            checks: report.checks.map { |check| check_hash(check) },
            rotation: rotation.map { |status| rotation_hash(status) }
          }
        end

        private

        def summary(report)
          counts = report.checks.map(&:status).tally
          { passed: counts.fetch(:pass, 0), warnings: counts.fetch(:warn, 0), failures: counts.fetch(:fail, 0), skipped: counts.fetch(:skip, 0) }
        end

        # Dates and limits only: never a value
        def rotation_hash(status)
          {
            name: status.name,
            status: status.state,
            changed_at: status.changed_at&.utc&.iso8601,
            age_seconds: status.age,
            max_age_seconds: status.max_age
          }
        end

        # A fix only for a check that isn't a pass, as the text report shows it: the kind and its
        # details as data, and the text a person would follow. id and subject (added in 3.8, schema
        # version 1 still) identify a problem across runs; both are null for a pass.
        def check_hash(check)
          fix = check.fix && check.status != :pass ? { kind: check.fix.kind, details: check.fix.details, text: Fixes.text(check.fix) } : nil

          {
            group: check.group,
            status: check.status,
            label: check.label,
            detail: check.detail,
            fix:, id: check.id,
            subject: check.subject
          }
        end
      end
    end
  end
end
