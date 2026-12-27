require_relative 'errors'
require_relative 'schema'

module SecureKeys
  module Domain
    module Policy
      # The rules about exceptions themselves, from `exceptions_policy:`, which belongs to whoever
      # owns the policy (the central one, when a repository extends it):
      #
      #   exceptions_policy:
      #     local: allowed       # allowed (default) or forbidden: may the repository's file list exceptions
      #     max_days: 90         # no exception may expire later than this many days from today
      #     not_waivable: [secure_keys.minimum_version]
      ExceptionPolicy = Data.define(:local, :max_days, :not_waivable)

      class ExceptionPolicy
        KEYS = %w[local max_days not_waivable].freeze
        LOCAL = %w[allowed forbidden].freeze

        # @param data [Hash, nil] the `exceptions_policy:` section
        # @param rule_ids [Array<String>] the ids a rule may have
        # @return [ExceptionPolicy]
        # @raise [InvalidPolicy]
        def self.parse(data:, rule_ids:)
          section = Schema.mapping(data, section: 'exceptions_policy', keys: KEYS)
          max_days = section['max_days']
          raise InvalidPolicy, 'exceptions_policy.max_days: must be a whole number of days, 1 or more' unless max_days.nil? || (max_days.is_a?(Integer) && max_days.positive?)

          new(
            local: Schema.choice(
              section['local'],
              key: 'exceptions_policy.local',
              allowed: LOCAL,
              default: 'allowed'
            ),
            max_days:,
            not_waivable: Schema.rule_ids(section['not_waivable'], key: 'exceptions_policy.not_waivable', known: rule_ids) || []
          )
        end

        def initialize(local: 'allowed', max_days: nil, not_waivable: [])
          super
        end

        def local_allowed?
          local == 'allowed'
        end

        # Checks exceptions against these rules
        # @param exceptions [Array<PolicyException>]
        # @param today [Date, nil] nil skips the max_days check (no exception applies anyway)
        # @raise [InvalidPolicy] for an exception that waives a rule that can't be waived, or that
        #   expires later than max_days allows
        def check!(exceptions:, today:)
          exceptions.each do |exception|
            raise InvalidPolicy, "exceptions: #{exception.ticket} waives #{exception.rule}, which the policy says can't be waived" if not_waivable.include?(exception.rule)
            next unless too_long?(exception:, today:)

            raise InvalidPolicy, "exceptions: #{exception.ticket} expires #{exception.expires.iso8601}, more than #{max_days} days from today (exceptions_policy.max_days)"
          end
        end

        private

        def too_long?(exception:, today:)
          !today.nil? && !max_days.nil? && exception.days_left(today:) > max_days
        end
      end
    end
  end
end
