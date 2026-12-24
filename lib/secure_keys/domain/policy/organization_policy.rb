require_relative 'errors'
require_relative 'facts'
require_relative 'schema'
require_relative 'rules/analytics_rule'
require_relative 'rules/forbidden_names_rule'
require_relative 'rules/generation_rule'
require_relative 'rules/source_rule'
require_relative 'rules/rotation_rule'
require_relative 'rules/version_rule'

module SecureKeys
  module Domain
    module Policy
      # The rules an organization sets for every app, from .secure-keys-policy.yml. Commands check
      # what they know (Facts) against it: the build fails, `source install` refuses, and `doctor`
      # reports each broken rule. There is no option to skip it; the file itself is what a
      # security team protects (CODEOWNERS).
      class OrganizationPolicy
        VERSIONS = [1].freeze
        SECTIONS = %w[version sources secrets generation analytics rotation secure_keys].freeze

        # @param data [Hash] the parsed document
        # @param origin [String] where it came from, for messages
        # @return [OrganizationPolicy]
        # @raise [InvalidPolicy] for an unknown version, section or key, or an invalid value
        def self.parse(data:, origin:)
          raise InvalidPolicy, "#{origin}: must be a mapping" unless data.is_a?(Hash)

          document = Schema.mapping(data, section: origin, keys: SECTIONS)
          raise InvalidPolicy, "#{origin}: version: must be #{VERSIONS.join(' or ')}" unless VERSIONS.include?(document['version'])

          new(
            origin:,
            rules: [
              Rules::VersionRule.parse(document['secure_keys']),
              Rules::SourceRule.parse(document['sources']),
              Rules::ForbiddenNamesRule.parse(document['secrets']),
              Rules::GenerationRule.parse(document['generation']),
              Rules::AnalyticsRule.parse(document['analytics']),
              Rules::RotationRule.parse(document['rotation'])
            ]
          )
        rescue InvalidPolicy => e
          raise if e.message.start_with?(origin)

          raise InvalidPolicy, "#{origin}: #{e.message}"
        end

        attr_reader :origin, :rules

        def initialize(origin:, rules:)
          @origin = origin
          @rules = rules.freeze
          freeze
        end

        # Whether the build phase must run in Xcode's user script sandbox
        def sandbox_required?
          @rules.any? { |rule| rule.is_a?(Rules::GenerationRule) && rule.sandbox_required? }
        end

        # The rotation rules: the cap on every secret's age, and how strictly it applies
        # @return [Rules::RotationRule]
        def rotation
          @rules.find { |rule| rule.is_a?(Rules::RotationRule) } || Rules::RotationRule.new
        end

        # @param facts [Facts]
        # @return [Array<Violation>]
        def violations(facts)
          @rules.flat_map { |rule| rule.violations(facts) }
        end

        # @param facts [Facts]
        # @raise [PolicyViolation] naming every broken rule
        def enforce!(facts)
          found = violations(facts)
          return if found.empty?

          raise PolicyViolation, "The organization policy (#{@origin}) forbids this: #{found.map(&:message).join('; ')}"
        end
      end
    end
  end
end
