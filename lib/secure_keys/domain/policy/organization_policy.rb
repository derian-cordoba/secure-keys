require_relative 'base_reference'
require_relative 'errors'
require_relative 'evaluation'
require_relative 'exception_matcher'
require_relative 'exception_policy'
require_relative 'facts'
require_relative 'policy_exception'
require_relative 'policy_merge'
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
      # security team protects (CODEOWNERS). The one way to relax a rule is an exception, which
      # names its ticket, owner and expiry date, and is reported wherever it applies.
      class OrganizationPolicy
        VERSIONS = [1].freeze
        # Each section that holds rules, and the rule class that reads it
        RULE_SECTIONS = {
          'secure_keys' => Rules::VersionRule,
          'sources' => Rules::SourceRule,
          'secrets' => Rules::ForbiddenNamesRule,
          'generation' => Rules::GenerationRule,
          'analytics' => Rules::AnalyticsRule,
          'rotation' => Rules::RotationRule
        }.freeze
        SECTIONS = ['version', 'extends', *RULE_SECTIONS.keys, 'exceptions', 'exceptions_policy'].freeze
        RULE_IDS = RULE_SECTIONS.values.flat_map { |rule| rule::IDS }.freeze

        # @param data [Hash] the parsed document
        # @param origin [String] where it came from, for messages
        # @param today [Date, nil] the date exceptions are checked against; without one, none applies
        # @return [OrganizationPolicy]
        # @raise [InvalidPolicy] for an unknown version, section or key, or an invalid value
        def self.parse(data:, origin:, today: nil)
          raise InvalidPolicy, "#{origin}: must be a mapping" unless data.is_a?(Hash)

          document = Schema.mapping(data, section: origin, keys: SECTIONS)
          raise InvalidPolicy, "#{origin}: version: must be #{VERSIONS.join(' or ')}" unless VERSIONS.include?(document['version'])

          new(
            origin:,
            rules: RULE_SECTIONS.map { |section, rule| rule.parse(document[section]) },
            exceptions: PolicyException.parse_list(data: document['exceptions'], rule_ids: RULE_IDS),
            exception_policy: (ExceptionPolicy.parse(data: document['exceptions_policy'], rule_ids: RULE_IDS) if document.key?('exceptions_policy')),
            base: BaseReference.parse(data: document['extends']),
            today:
          )
        rescue InvalidPolicy => e
          raise if e.message.start_with?(origin)

          raise InvalidPolicy, "#{origin}: #{e.message}"
        end

        # @param base [OrganizationPolicy] the central policy
        # @param local [OrganizationPolicy] the repository's own
        # @return [OrganizationPolicy] the two merged (see PolicyMerge)
        # @raise [InvalidPolicy]
        def self.merge(base:, local:)
          PolicyMerge.call(base:, local:)
        end

        # declared_exception_policy: the file's own exceptions_policy, nil when it sets none
        attr_reader :origin, :rules, :exceptions, :declared_exception_policy, :base, :today

        # @param exceptions [Array<PolicyException>]
        # @param exception_policy [ExceptionPolicy, nil] nil when the file has no exceptions_policy
        # @param base [BaseReference, nil] the central policy the file extends
        # @param today [Date, nil]
        # @raise [InvalidPolicy] for an exception the exception policy refuses
        def initialize(origin:, rules:, exceptions: [], exception_policy: nil, base: nil, today: nil)
          @origin = origin
          @rules = rules.freeze
          @exceptions = exceptions.freeze
          @declared_exception_policy = exception_policy
          @base = base
          @today = today
          self.exception_policy.check!(exceptions: @exceptions, today:)
          freeze
        end

        # The rules about exceptions, with the defaults when the file sets none
        # @return [ExceptionPolicy]
        def exception_policy
          @declared_exception_policy || ExceptionPolicy.new
        end

        # Whether the build phase must run in Xcode's user script sandbox
        def sandbox_required?
          @rules.any? { |rule| rule.is_a?(Rules::GenerationRule) && rule.sandbox_required? }
        end

        # The rotation rules, the defaults when the policy has no `rotation:` section
        # @return [Rules::RotationRule]
        def rotation
          @rules.find { |rule| rule.is_a?(Rules::RotationRule) } || Rules::RotationRule.new
        end

        # What every rule requires, by setting (`policy show`)
        # @return [Hash{String => Object}]
        def settings
          @rules.map(&:settings).reduce({}, :merge)
        end

        # The exceptions that still apply today
        # @return [Array<PolicyException>]
        def active_exceptions
          @exceptions.select { |exception| exception.active?(today: @today) }
        end

        # @param facts [Facts]
        # @return [Evaluation] the violations that stand, and the ones exceptions waive
        def evaluate(facts)
          matcher = ExceptionMatcher.new(exceptions: active_exceptions)
          @rules.flat_map { |rule| rule.violations(facts).map { |violation| matcher.apply(rule:, violation:, facts:) } }
                .reduce(Evaluation.new, :+)
        end

        # @param facts [Facts]
        # @return [Array<Violation>] the violations no exception waives
        def violations(facts)
          evaluate(facts).violations
        end

        # @param facts [Facts]
        # @return [Array<Waiver>] what exceptions waived, for the build to warn about
        # @raise [PolicyViolation] naming every broken rule
        def enforce!(facts)
          evaluation = evaluate(facts)
          return evaluation.waivers if evaluation.passed?

          raise PolicyViolation, "The organization policy (#{@origin}) forbids this: #{evaluation.violations.map(&:message).join('; ')}"
        end
      end
    end
  end
end
