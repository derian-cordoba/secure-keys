module SecureKeys
  module CLI
    module Presenters
      # The policy in effect, as `policy show --format json` prints it and the text report reads it.
      # The layout is versioned like doctor's: fields may be added, never renamed or removed.
      module PolicyDocument
        SCHEMA_VERSION = 1

        module_function

        # @param policy [Domain::Policy::OrganizationPolicy]
        # @param lock [Infrastructure::Policy::PolicyLock, nil] the copy of a central policy from a URL
        # @return [Hash]
        def build(policy:, lock:)
          {
            schema_version: SCHEMA_VERSION,
            origin: policy.origin,
            base: base(reference: policy.base, lock:),
            rules: policy.settings,
            exceptions_policy: policy.exception_policy.to_h,
            exceptions: policy.exceptions.map { |exception| exception(exception:, today: policy.today) }
          }
        end

        def base(reference:, lock:)
          return if reference.nil?

          fetched_at = lock&.fetched_at
          {
            location: reference.label,
            pinned: reference.pinned?,
            sha256: lock&.sha256 || reference.sha256,
            fetched_at: fetched_at&.utc&.iso8601
          }
        end

        def exception(exception:, today:)
          exception.to_h.merge(expires: exception.expires.iso8601, state: exception.state(today:).to_s)
        end
        private_class_method :base, :exception
      end
    end
  end
end
