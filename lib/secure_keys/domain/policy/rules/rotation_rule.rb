require_relative '../schema'
require_relative '../violation'
require_relative '../../rotation/duration'

module SecureKeys
  module Domain
    module Policy
      module Rules
        # How old a secret's value may get:
        #
        #   rotation:
        #     max_age: 180d        # the cap: no secret may be older, and no project may allow more
        #     unknown_age: fail    # allow (default) or fail a secret whose source keeps no change date
        #     enforce: build       # doctor (default) or build: fail the build too, not only doctor
        #
        # doctor reports each secret's age in its Rotation group, under the cap; this rule reports a
        # project limit above the cap, and fails a build only with enforce: build.
        class RotationRule
          KEYS = %w[max_age unknown_age enforce].freeze
          # The ids of the violations it reports, which exceptions name
          MAX_AGE = 'rotation.max_age'.freeze
          OVERDUE = 'rotation.overdue'.freeze
          UNKNOWN_AGE = 'rotation.unknown_age'.freeze
          IDS = [MAX_AGE, OVERDUE, UNKNOWN_AGE].freeze
          UNKNOWN = %w[allow fail].freeze
          ENFORCE = %w[doctor build].freeze

          # @param data [Hash, nil] the `rotation:` section
          # @raise [InvalidPolicy]
          def self.parse(data)
            section = Schema.mapping(data, section: 'rotation', keys: KEYS)
            max_age = section['max_age']
            seconds = max_age.nil? ? nil : Rotation::Duration.seconds(max_age)
            raise InvalidPolicy, "rotation.max_age: must be a duration like 90d, 12w, 1y, 12h or 30min, not '#{max_age}'" if !max_age.nil? && seconds.nil?

            new(
              max_age: seconds,
              unknown_age: Schema.choice(
                section['unknown_age'],
                key: 'rotation.unknown_age',
                allowed: UNKNOWN,
                default: 'allow'
              ),
              enforce: Schema.choice(
                section['enforce'],
                key: 'rotation.enforce',
                allowed: ENFORCE,
                default: 'doctor'
              )
            )
          end

          attr_reader :max_age, :unknown_age, :enforce

          def initialize(max_age: nil, unknown_age: 'allow', enforce: 'doctor')
            @max_age = max_age
            @unknown_age = unknown_age
            @enforce = enforce
          end

          # Whether a secret whose age can't be known fails
          def unknown_fails?
            @unknown_age == 'fail'
          end

          # Whether builds fail on an overdue (or, with unknown_age: fail, undated) secret
          def enforced_in_build?
            @enforce == 'build'
          end

          # The stricter of this rule and +other+: the shorter cap, and failing wherever either fails
          # @param other [RotationRule]
          # @return [RotationRule]
          def tighten(other)
            RotationRule.new(
              max_age: [@max_age, other.max_age].compact.min,
              unknown_age: unknown_fails? || other.unknown_fails? ? 'fail' : 'allow',
              enforce: enforced_in_build? || other.enforced_in_build? ? 'build' : 'doctor'
            )
          end

          # What it requires, by setting, leaving out what it doesn't restrict (`policy show`)
          # @return [Hash{String => Object}]
          def settings
            {
              'rotation.max_age' => @max_age && Rotation::Duration.format(@max_age),
              'rotation.unknown_age' => (@unknown_age if unknown_fails?),
              'rotation.enforce' => (@enforce if enforced_in_build?)
            }.compact
          end

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            [limits_violation(facts), overdue_violation(facts), unknown_violation(facts)].compact
          end

          private

          def limits_violation(facts)
            return if @max_age.nil? || facts.rotation_limits.nil?

            above = facts.rotation_limits.select { |_, limit| limit > @max_age }
            return if above.empty?

            Violation.new(
              id: MAX_AGE,
              message: "rotation max_age is above the organization's #{Rotation::Duration.format(@max_age)}: " \
                       "#{above.map { |name, limit| "#{name} (#{Rotation::Duration.format(limit)})" }.join(', ')}",
              fix: :policy_rotation_max_age,
              details: { max_age: Rotation::Duration.format(@max_age), names: above.keys }
            )
          end

          def overdue_violation(facts)
            overdue = Array(facts.rotation).select(&:overdue?)
            return if overdue.empty?

            Violation.new(
              id: OVERDUE,
              message: "secrets are past their rotation date: #{overdue.map { |status| "#{status.name} (#{Rotation::Duration.describe(status.age)} old, max #{Rotation::Duration.describe(status.max_age)})" }.join(', ')}",
              fix: :rotate_secrets,
              details: { names: overdue.map(&:name) }
            )
          end

          def unknown_violation(facts)
            return unless unknown_fails?

            unknown = Array(facts.rotation).select(&:unknown?)
            return if unknown.empty?

            Violation.new(
              id: UNKNOWN_AGE,
              message: "the age of #{unknown.map(&:name).join(', ')} can't be known: the source keeps no change date",
              fix: :policy_rotation_unknown,
              details: { names: unknown.map(&:name) }
            )
          end
        end
      end
    end
  end
end
