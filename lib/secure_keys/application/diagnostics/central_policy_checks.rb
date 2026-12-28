require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # The copy of a central policy pulled from a URL: builds read only that copy, so an old one may
      # miss rules added since. A pinned base can't change without a pull request, so it never ages.
      class CentralPolicyChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        # How old the copy may get before doctor asks to pull it again
        STALE_DAYS = 7

        # The stable id of the problem this check finds (see Domain::Diagnostics::Check)
        STALE = 'policy.central_stale'.freeze

        # @param policy [Domain::Policy::OrganizationPolicy]
        # @param fetched_at [Time, nil] when the copy was pulled, nil without one
        # @param group [String] the report group the check goes in
        # @return [Array<Check>] one check, or none without a copy from a URL
        def call(policy:, fetched_at:, group:)
          reference = policy.base
          return [] unless reference&.remote? && fetched_at && policy.today

          days = (policy.today - fetched_at.utc.to_date).to_i
          label = "Central policy #{reference.label}"
          return [Check.new(group:, status: :pass, label:, detail: "pulled #{ago(days:)}")] if reference.pinned? || days <= STALE_DAYS

          [Check.new(group:, status: :warn, label:, detail: "pulled #{ago(days:)}: it may have changed since", fix: Fix.new(kind: :policy_pull), id: STALE, subject: reference.label)]
        end

        private

        def ago(days:)
          days.zero? ? 'today' : "#{days} day#{'s' unless days == 1} ago"
        end
      end
    end
  end
end
