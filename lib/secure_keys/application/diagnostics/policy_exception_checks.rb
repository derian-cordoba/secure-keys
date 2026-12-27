require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # The policy's exceptions that need attention: one about to expire, after which its rule fails
      # again, and an expired one still in the file.
      class PolicyExceptionChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        # How long before an exception expires doctor starts warning, as rotation does
        NOTICE_DAYS = 14

        # @param policy [Domain::Policy::OrganizationPolicy]
        # @param group [String] the report group the checks go in
        # @return [Array<Check>]
        def call(policy:, group:)
          today = policy.today
          return [] if today.nil?

          policy.exceptions.filter_map do |exception|
            if exception.expired?(today:)
              expired(exception:, group:)
            elsif exception.expiring?(today:, notice_days: NOTICE_DAYS)
              expiring(exception:, days: exception.days_left(today:), group:)
            end
          end
        end

        private

        def expired(exception:, group:)
          check(
            exception:,
            group:,
            detail: "expired on #{exception.expires.iso8601}: #{exception.rule} applies again",
            kind: :policy_exception_expired
          )
        end

        def expiring(exception:, days:, group:)
          check(
            exception:,
            group:,
            detail: "expires #{days.zero? ? 'today' : "in #{days} day#{'s' unless days == 1}"} (#{exception.expires.iso8601}): #{exception.rule} applies again after that",
            kind: :policy_exception_expiring
          )
        end

        def check(exception:, group:, detail:, kind:)
          Check.new(
            group:,
            status: :warn,
            label: "Exception #{exception.ticket}",
            detail:,
            fix: Fix.new(kind:, details: { ticket: exception.ticket, rule: exception.rule, owner: exception.owner })
          )
        end
      end
    end
  end
end
