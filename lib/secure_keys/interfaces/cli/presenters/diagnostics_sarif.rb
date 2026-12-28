require 'json'
require_relative '../../../infrastructure/reports/sarif'
require_relative '../../../infrastructure/encryption/sha256'
require_relative 'diagnostic_rules'
require_relative 'fixes'

module SecureKeys
  module CLI
    module Presenters
      # Renders a Diagnostics::Report as SARIF 2.1.0 (`secure-keys doctor --format sarif`), so
      # GitHub code scanning keeps every problem as an alert: one result per warning or failure,
      # keyed by the check's stable id and subject, and closed by code scanning once the check
      # passes. A violation an exception waives is a suppressed result carrying the exception, so
      # the dashboard shows it instead of hiding it. Passes and skips are left out. Like the other
      # formats, it never holds a secret value: checks don't carry any.
      class DiagnosticsSarif
        RULE_PREFIX = 'secure-keys/doctor/'.freeze
        FINGERPRINT = 'secureKeys/doctor/v1'.freeze
        DEFAULT_CATEGORY = 'default'.freeze
        LEVELS = { fail: 'error', warn: 'warning' }.freeze
        WAIVED = :policy_exception

        # @param out [IO]
        # @param sarif [Infrastructure::Reports::Sarif]
        # @param sha256 [Infrastructure::Encryption::Sha256]
        def initialize(out:, sarif: Infrastructure::Reports::Sarif.new, sha256: Infrastructure::Encryption::Sha256.new)
          @out = out
          @sarif = sarif
          @sha256 = sha256
        end

        # @param context [Hash] what was checked; its environment names the run's category
        # @param report [Domain::Diagnostics::Report]
        # @param locations [#call] the file and line of a check (CLI::DiagnosticLocations)
        def render(context:, report:, locations:)
          @out.puts(JSON.pretty_generate(document(context:, report:, locations:)))
        end

        # @return [Hash]
        def document(context:, report:, locations:)
          problems = report.checks.select { |check| LEVELS.key?(check.status) }

          @sarif.document(
            rules: problems.map(&:id).uniq.sort.map { |id| rule(id:) },
            results: problems.map { |check| result(check:, location: locations.call(check:)) },
            automation_id: "#{RULE_PREFIX}#{context[:environment] || DEFAULT_CATEGORY}/"
          )
        end

        private

        def rule(id:)
          rule = DiagnosticRules.rule(id:)
          {
            'id' => "#{RULE_PREFIX}#{id}",
            'name' => id,
            'shortDescription' => { 'text' => rule.description },
            'helpUri' => rule.help_uri,
            'defaultConfiguration' => { 'level' => rule.level.to_s }
          }
        end

        def result(check:, location:)
          waived = waived?(check)
          result = {
            'ruleId' => "#{RULE_PREFIX}#{check.id}",
            'level' => waived ? LEVELS[:fail] : LEVELS.fetch(check.status),
            'message' => { 'text' => message(check:) },
            'locations' => [@sarif.location(uri: location.uri, line: location.line)],
            'partialFingerprints' => { FINGERPRINT => fingerprint(check:) }
          }
          result['suppressions'] = [{ 'kind' => 'external', 'status' => 'accepted', 'justification' => check.detail.to_s }] if waived
          result
        end

        # What the text report prints: the label, the detail and the fix
        def message(check:)
          text = [check.label, check.detail].compact.join(': ')
          fix = Fixes.text(check.fix)
          fix ? "#{text}. Fix: #{fix}" : text
        end

        # The rule and the subject, never the detail, which changes between runs (ages, dates)
        def fingerprint(check:)
          @sha256.hexdigest(message: "#{check.id}\0#{check.subject}")
        end

        def waived?(check)
          check.status == :warn && check.fix&.kind == WAIVED
        end
      end
    end
  end
end
