require_relative '../schema'
require_relative '../violation'

module SecureKeys
  module Domain
    module Policy
      module Rules
        # How the build phase may generate the file:
        #
        #   generation:
        #     allow_production: false       # --allow-production is refused
        #     script_sandboxing: required   # --disable-script-sandboxing, and a target with NO, are refused
        #     redaction: strict             # the least: none (default), redacted or strict
        class GenerationRule
          KEYS = %w[allow_production script_sandboxing redaction].freeze
          # The ids of the violations it reports, which exceptions name
          ALLOW_PRODUCTION = 'generation.allow_production'.freeze
          SCRIPT_SANDBOXING = 'generation.script_sandboxing'.freeze
          REDACTION = 'generation.redaction'.freeze
          IDS = [ALLOW_PRODUCTION, SCRIPT_SANDBOXING, REDACTION].freeze
          LEVELS = %w[none redacted strict].freeze
          SANDBOXING = %w[optional required].freeze

          # @param data [Hash, nil] the `generation:` section
          # @raise [InvalidPolicy]
          def self.parse(data)
            section = Schema.mapping(data, section: 'generation', keys: KEYS)
            allow = section.fetch('allow_production', true)
            raise InvalidPolicy, 'generation.allow_production: must be true or false' unless [true, false].include?(allow)

            new(
              allow_production: allow,
              sandboxing: Schema.choice(
                section['script_sandboxing'],
                key: 'generation.script_sandboxing',
                allowed: SANDBOXING,
                default: 'optional'
              ),
              redaction: Schema.choice(
                section['redaction'],
                key: 'generation.redaction',
                allowed: LEVELS,
                default: 'none'
              )
            )
          end

          attr_reader :allow_production, :sandboxing, :redaction

          def initialize(allow_production: true, sandboxing: 'optional', redaction: 'none')
            @allow_production = allow_production
            @sandboxing = sandboxing
            @redaction = redaction
          end

          def sandbox_required?
            @sandboxing == 'required'
          end

          # The stricter of this rule and +other+, setting by setting
          # @param other [GenerationRule]
          # @return [GenerationRule]
          def tighten(other)
            GenerationRule.new(
              allow_production: @allow_production && other.allow_production,
              sandboxing: sandbox_required? || other.sandbox_required? ? 'required' : 'optional',
              redaction: [@redaction, other.redaction].max_by { |level| LEVELS.index(level) }
            )
          end

          # What it requires, by setting, leaving out what it doesn't restrict (`policy show`)
          # @return [Hash{String => Object}]
          def settings
            {
              'generation.allow_production' => (false unless @allow_production),
              'generation.script_sandboxing' => (@sandboxing if sandbox_required?),
              'generation.redaction' => (@redaction unless @redaction == 'none')
            }.compact
          end

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            [production_violation(facts), sandboxing_violation(facts), redaction_violation(facts)].compact
          end

          private

          def production_violation(facts)
            return if @allow_production || !facts.allow_production

            Violation.new(
              id: ALLOW_PRODUCTION,
              message: '--allow-production is not allowed',
              fix: :policy_allow_production
            )
          end

          def sandboxing_violation(facts)
            disabled = facts.sandbox_disabled
            return if @sandboxing == 'optional' || disabled.nil? || disabled.empty?

            Violation.new(
              id: SCRIPT_SANDBOXING,
              message: "the user script sandbox must stay on (ENABLE_USER_SCRIPT_SANDBOXING is NO in #{disabled.join(', ')})",
              fix: :policy_sandboxing,
              details: { configurations: disabled }
            )
          end

          def redaction_violation(facts)
            level = facts.redaction
            return if level.nil? || LEVELS.index(level.to_s) >= LEVELS.index(@redaction)

            Violation.new(
              id: REDACTION,
              message: "secrets must be generated #{@redaction} (#{@redaction == 'strict' ? '--strict' : '--redacted'}), not #{level}",
              fix: :policy_redaction,
              details: { level: @redaction }
            )
          end
        end
      end
    end
  end
end
