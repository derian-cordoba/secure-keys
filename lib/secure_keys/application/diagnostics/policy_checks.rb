require_relative '../../domain/diagnostics/check'
require_relative 'central_policy_checks'
require_relative 'policy_exception_checks'

module SecureKeys
  module Application
    module Diagnostics
      # The Organization policy group: every rule of .secure-keys-policy.yml that what doctor found
      # breaks, each with its fix, or one pass. A target's build settings are checked per target. A
      # violation an exception waives is shown as a warning, never hidden. The age of a central
      # policy's copy and the exceptions near their end come from their own checks.
      class PolicyChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        GROUP = 'Organization policy'.freeze

        # Stable ids of the problems these checks find (see Domain::Diagnostics::Check). A broken or
        # waived rule's id is its rule id under this prefix, such as `policy.secrets.forbidden`.
        FILE_INVALID = 'policy.file_invalid'.freeze
        RULE_PREFIX = 'policy.'.freeze

        # @param central [CentralPolicyChecks]
        # @param exceptions [PolicyExceptionChecks]
        def initialize(central: CentralPolicyChecks.new, exceptions: PolicyExceptionChecks.new)
          @central = central
          @exceptions = exceptions
        end

        # @param policy [Domain::Policy::OrganizationPolicy]
        # @param facts [Hash{String, nil => Domain::Policy::Facts}] nil for the project-wide facts,
        #   a target's name for its own
        # @param base_fetched_at [Time, nil] when the copy of the central policy from a URL was pulled
        # @return [Array<Check>]
        def call(policy:, facts:, base_fetched_at: nil)
          @central.call(policy:, fetched_at: base_fetched_at, group: GROUP) +
            rule_checks(policy:, facts:) +
            @exceptions.call(policy:, group: GROUP)
        end

        # @param message [String] why the policy can't be read
        def invalid(message:)
          [Check.new(
            group: GROUP,
            status: :fail,
            label: 'Policy file',
            detail: message,
            fix: Fix.new(kind: :policy_file),
            id: FILE_INVALID
          )]
        end

        private

        def rule_checks(policy:, facts:)
          checks = facts.flat_map do |target, target_facts|
            evaluation = policy.evaluate(target_facts)
            evaluation.violations.map { |violation| failure(violation:, target:) } +
              evaluation.waivers.map { |waiver| waived(waiver:, target:) }
          end
          checks.empty? ? [Check.new(group: GROUP, status: :pass, label: 'Every rule passes', detail: policy.origin)] : checks
        end

        def failure(violation:, target:)
          Check.new(
            group: GROUP,
            status: :fail,
            label: label(violation:, target:),
            detail: violation.message,
            fix: Fix.new(kind: violation.fix, details: violation.details.merge(target:).compact),
            id: "#{RULE_PREFIX}#{violation.id}",
            subject: target
          )
        end

        def waived(waiver:, target:)
          exception = waiver.exception
          Check.new(
            group: GROUP,
            status: :warn,
            label: label(violation: waiver.violation, target:),
            detail: waived_detail(waiver:),
            fix: Fix.new(kind: :policy_exception, details: { ticket: exception.ticket, expires: exception.expires.iso8601, rule: exception.rule }),
            id: "#{RULE_PREFIX}#{waiver.violation.id}",
            subject: target
          )
        end

        # Names what the exception waives: its items, or the whole rule's message. The violation's
        # message lists every item, waived or not, so it is quoted only for a whole-rule exception.
        def waived_detail(waiver:)
          exception = waiver.exception
          return "waived by #{exception.label}: #{waiver.violation.message} (#{exception.reason})" if waiver.items.empty?

          "waived by #{exception.label} for #{waiver.items.join(', ')} (#{exception.reason})"
        end

        def label(violation:, target:)
          target ? "#{violation.rule} (#{target})" : violation.rule
        end
      end
    end
  end
end
