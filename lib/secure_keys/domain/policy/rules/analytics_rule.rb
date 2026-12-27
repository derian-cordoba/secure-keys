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
          # The id of the violation it reports, which exceptions name
          MODE = 'analytics.mode'.freeze
          IDS = [MODE].freeze

          # @param data [String, nil] the `analytics:` value
          # @raise [InvalidPolicy]
          def self.parse(data)
            new(mode: Schema.choice(data, key: 'analytics', allowed: VALUES, default: 'allowed'))
          end

          attr_reader :mode

          def initialize(mode: 'allowed')
            @mode = mode
          end

          # The stricter of this rule and +other+: whichever isn't `allowed`
          # @param other [AnalyticsRule]
          # @return [AnalyticsRule]
          # @raise [InvalidPolicy] when one forbids analytics and the other requires it
          def tighten(other)
            modes = [@mode, other.mode].uniq - ['allowed']
            raise InvalidPolicy, 'analytics: one policy forbids analytics and the other requires it' if modes.length > 1

            AnalyticsRule.new(mode: modes.first || 'allowed')
          end

          # What it requires, by setting, leaving out what it doesn't restrict (`policy show`)
          # @return [Hash{String => Object}]
          def settings
            @mode == 'allowed' ? {} : { 'analytics' => @mode }
          end

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            enabled = facts.analytics
            return [] if enabled.nil?
            return [violation(message: 'analytics must be off (analytics: enabled: false in .secure-keys.yml)', fix: :policy_analytics_off)] if @mode == 'forbidden' && enabled
            return [violation(message: 'analytics must be on (secure-keys analytics init)', fix: :policy_analytics_on)] if @mode == 'required' && !enabled

            []
          end

          private

          def violation(message:, fix:)
            Violation.new(id: MODE, message:, fix:)
          end
        end
      end
    end
  end
end
