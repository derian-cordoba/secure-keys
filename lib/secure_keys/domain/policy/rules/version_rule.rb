require_relative '../schema'
require_relative '../violation'

module SecureKeys
  module Domain
    module Policy
      module Rules
        # The oldest secure-keys the organization accepts, such as one with a fix it relies on:
        #
        #   secure_keys:
        #     minimum_version: 3.6.0
        class VersionRule
          KEYS = %w[minimum_version].freeze
          # The id of the violation it reports, which exceptions name
          MINIMUM_VERSION = 'secure_keys.minimum_version'.freeze
          IDS = [MINIMUM_VERSION].freeze

          # @param data [Hash, nil] the `secure_keys:` section
          # @raise [InvalidPolicy]
          def self.parse(data)
            section = Schema.mapping(data, section: 'secure_keys', keys: KEYS)
            minimum = section['minimum_version']&.to_s&.strip
            raise InvalidPolicy, "secure_keys.minimum_version: '#{minimum}' is not a version" if minimum && !Gem::Version.correct?(minimum)

            new(minimum:)
          end

          attr_reader :minimum

          def initialize(minimum: nil)
            @minimum = minimum
          end

          # The stricter of this rule and +other+: the later minimum
          # @param other [VersionRule]
          # @return [VersionRule]
          def tighten(other)
            VersionRule.new(minimum: [@minimum, other.minimum].compact.max_by { |version| Gem::Version.new(version) })
          end

          # What it requires, by setting, leaving out what it doesn't restrict (`policy show`)
          # @return [Hash{String => Object}]
          def settings
            { 'secure_keys.minimum_version' => @minimum }.compact
          end

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            return [] if @minimum.nil? || facts.version.nil? || Gem::Version.new(facts.version) >= Gem::Version.new(@minimum)

            [Violation.new(
              id: MINIMUM_VERSION,
              message: "secure-keys #{@minimum} or later is required, this is #{facts.version}",
              fix: :policy_upgrade,
              details: { version: @minimum }
            )]
          end
        end
      end
    end
  end
end
