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

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            [production_violation(facts), sandboxing_violation(facts), redaction_violation(facts)].compact
          end

          private

          def production_violation(facts)
            return if @allow_production || !facts.allow_production

            Violation.new(
              rule: 'generation',
              message: '--allow-production is not allowed',
              fix: :policy_allow_production
            )
          end

          def sandboxing_violation(facts)
            disabled = facts.sandbox_disabled
            return if @sandboxing == 'optional' || disabled.nil? || disabled.empty?

            Violation.new(
              rule: 'generation',
              message: "the user script sandbox must stay on (ENABLE_USER_SCRIPT_SANDBOXING is NO in #{disabled.join(', ')})",
              fix: :policy_sandboxing,
              details: { configurations: disabled }
            )
          end

          def redaction_violation(facts)
            level = facts.redaction
            return if level.nil? || LEVELS.index(level.to_s) >= LEVELS.index(@redaction)

            Violation.new(
              rule: 'generation',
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
