require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # The Organization policy group: every rule of .secure-keys-policy.yml that what doctor found
      # breaks, each with its fix, or one pass. A target's build settings are checked per target.
      class PolicyChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        GROUP = 'Organization policy'.freeze

        # @param policy [Domain::Policy::OrganizationPolicy]
        # @param facts [Hash{String, nil => Domain::Policy::Facts}] nil for the project-wide facts,
        #   a target's name for its own
        # @return [Array<Check>]
        def call(policy:, facts:)
          checks = facts.flat_map do |target, target_facts|
            policy.violations(target_facts).map { |violation| failure(violation:, target:) }
          end
          checks.empty? ? [Check.new(group: GROUP, status: :pass, label: 'Every rule passes', detail: policy.origin)] : checks
        end

        # @param message [String] why the policy can't be read
        def invalid(message:)
          [Check.new(
            group: GROUP,
            status: :fail,
            label: 'Policy file',
            detail: message,
            fix: Fix.new(kind: :policy_file)
          )]
        end

        private

        def failure(violation:, target:)
          Check.new(
            group: GROUP,
            status: :fail,
            label: target ? "#{violation.rule} (#{target})" : violation.rule,
            detail: violation.message,
            fix: Fix.new(kind: violation.fix, details: violation.details.merge(target:).compact)
          )
        end
      end
    end
  end
end
