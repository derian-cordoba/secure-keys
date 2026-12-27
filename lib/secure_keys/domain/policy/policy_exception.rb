require 'date'
require_relative 'errors'
require_relative 'schema'
require_relative 'rules/forbidden_names_rule'
require_relative 'rules/generation_rule'
require_relative 'rules/rotation_rule'

module SecureKeys
  module Domain
    module Policy
      # One audited exception to a rule, from the policy's `exceptions:` list:
      #
      #   exceptions:
      #     - rule: secrets.forbidden
      #       names: [legacyStripeKey]      # optional scope: names, targets, configurations
      #       reason: Moving the charge call to the backend
      #       ticket: SEC-1234
      #       owner: payments-team
      #       expires: 2027-03-31           # the last day it applies
      #
      # Without a scope it waives every violation of the rule. With one, it waives only what the
      # scope covers: the listed names or configurations, in the listed targets.
      PolicyException = Data.define(:rule, :names, :targets, :configurations, :reason, :ticket, :owner, :expires)

      class PolicyException
        KEYS = %w[rule names targets configurations reason ticket owner expires].freeze
        REQUIRED = %w[rule reason ticket owner expires].freeze
        # The rules each scope can narrow: a scope on any other rule would never apply
        SCOPES = {
          'names' => [Rules::ForbiddenNamesRule::FORBIDDEN, *Rules::RotationRule::IDS].freeze,
          'configurations' => [Rules::GenerationRule::SCRIPT_SANDBOXING].freeze,
          'targets' => [Rules::GenerationRule::SCRIPT_SANDBOXING, Rules::GenerationRule::REDACTION].freeze
        }.freeze

        # @param data [Array, nil] the `exceptions:` list
        # @param rule_ids [Array<String>] the ids a rule may have
        # @return [Array<PolicyException>]
        # @raise [InvalidPolicy]
        def self.parse_list(data:, rule_ids:)
          return [] if data.nil?
          raise InvalidPolicy, 'exceptions: must be a list' unless data.is_a?(Array)

          data.each_with_index.map { |entry, index| parse(data: entry, key: "exceptions[#{index}]", rule_ids:) }.freeze
        end

        # @param data [Hash] one entry of the list
        # @param key [String] where it is, for messages
        # @return [PolicyException]
        # @raise [InvalidPolicy]
        def self.parse(data:, key:, rule_ids:)
          section = Schema.mapping(data, section: key, keys: KEYS)
          missing = REQUIRED.reject { |name| present?(value: section[name]) }
          raise InvalidPolicy, "#{key}: missing #{missing.join(', ')}" unless missing.empty?

          rule = Schema.rule_ids([section['rule']], key: "#{key}.rule", known: rule_ids).first
          label = "#{key} (#{section['ticket']})"
          check_scopes!(section:, rule:, label:)

          new(
            rule:,
            names: Schema.strings(section['names'], key: "#{label}.names") || [],
            targets: Schema.strings(section['targets'], key: "#{label}.targets") || [],
            configurations: Schema.strings(section['configurations'], key: "#{label}.configurations") || [],
            reason: section['reason'].to_s.strip,
            ticket: section['ticket'].to_s.strip,
            owner: section['owner'].to_s.strip,
            expires: date(value: section['expires'], key: "#{label}.expires")
          )
        end

        # A scope the rule can't be narrowed by would never apply, so it is a mistake
        def self.check_scopes!(section:, rule:, label:)
          SCOPES.each do |scope, scoped_rules|
            next if section[scope].nil? || scoped_rules.include?(rule)

            raise InvalidPolicy, "#{label}.#{scope}: #{rule} can't be scoped by #{scope} (only #{scoped_rules.join(', ')})"
          end
        end

        # YAML reads an unquoted 2027-03-31 as a Date, and a quoted one as a String
        def self.date(value:, key:)
          return value if value.instance_of?(Date)

          Date.strptime(value.to_s.strip, '%Y-%m-%d')
        rescue Date::Error
          raise InvalidPolicy, "#{key}: must be a date like 2027-03-31, not '#{value}'"
        end

        def self.present?(value:)
          !value.nil? && !value.to_s.strip.empty?
        end
        private_class_method :check_scopes!, :date, :present?

        def initialize(rule:, reason:, ticket:, owner:, expires:, names: [], targets: [], configurations: [])
          super
        end

        # Whether it still applies on +today+ (it does through its expiry date)
        # @param today [Date, nil] nil when the date isn't known, so no exception applies
        def active?(today:)
          !today.nil? && today <= expires
        end

        def expired?(today:)
          !today.nil? && today > expires
        end

        # :active, :expired, or :unknown without a date
        def state(today:)
          return :unknown if today.nil?

          expired?(today:) ? :expired : :active
        end

        # @return [Integer] whole days until it expires, 0 on its last day, negative once expired
        def days_left(today:)
          (expires - today).to_i
        end

        # Whether it is still active but ends within +notice_days+
        def expiring?(today:, notice_days:)
          active?(today:) && days_left(today:) <= notice_days
        end

        # Whether it narrows the rule to some names or configurations, rather than waiving it whole
        def scoped_items?
          !names.empty? || !configurations.empty?
        end

        # Whether it applies to +target+: an exception for some targets needs to know which one
        def covers_target?(target:)
          targets.empty? || (!target.nil? && targets.include?(target))
        end

        # Whether it applies to a violation of +rule_id+ in +target+
        def applies_to?(rule_id:, target:)
          rule == rule_id && covers_target?(target:)
        end

        # "SEC-1234 (payments-team, until 2027-03-31)"
        def label
          "#{ticket} (#{owner}, until #{expires.iso8601})"
        end
      end
    end
  end
end
