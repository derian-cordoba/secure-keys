require_relative '../schema'
require_relative '../violation'

module SecureKeys
  module Domain
    module Policy
      module Rules
        # Whether apps may, or must, report secret reads: `analytics: allowed` (default), `forbidden`
        # or `required`.
        class AnalyticsRule
          VALUES = %w[allowed forbidden required].freeze

          # @param data [String, nil] the `analytics:` value
          # @raise [InvalidPolicy]
          def self.parse(data)
            new(mode: Schema.choice(data, key: 'analytics', allowed: VALUES, default: 'allowed'))
          end

          attr_reader :mode

          def initialize(mode: 'allowed')
            @mode = mode
          end

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            enabled = facts.analytics
            return [] if enabled.nil?
            return [violation('analytics must be off (analytics: enabled: false in .secure-keys.yml)', :policy_analytics_off)] if @mode == 'forbidden' && enabled
            return [violation('analytics must be on (secure-keys analytics init)', :policy_analytics_on)] if @mode == 'required' && !enabled

            []
          end

          private

          def violation(message, fix)
            Violation.new(rule: 'analytics', message:, fix:)
          end
        end
      end
    end
  end
end
