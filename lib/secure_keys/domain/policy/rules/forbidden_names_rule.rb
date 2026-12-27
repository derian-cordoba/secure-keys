require_relative '../schema'
require_relative '../violation'

module SecureKeys
  module Domain
    module Policy
      module Rules
        # Names no app in the organization may embed, as case-insensitive globs: an organization-wide
        # server_only, which --allow-production doesn't lift.
        #
        #   secrets:
        #     forbidden: ["*SecretKey", "stripe*", "awsSecret*"]
        class ForbiddenNamesRule
          KEYS = %w[forbidden].freeze
          # The id of the violation it reports, which exceptions name
          FORBIDDEN = 'secrets.forbidden'.freeze
          IDS = [FORBIDDEN].freeze
          FLAGS = File::FNM_CASEFOLD | File::FNM_EXTGLOB

          # @param data [Hash, nil] the `secrets:` section
          # @raise [InvalidPolicy]
          def self.parse(data)
            section = Schema.mapping(data, section: 'secrets', keys: KEYS)
            new(patterns: Schema.strings(section['forbidden'], key: 'secrets.forbidden') || [])
          end

          attr_reader :patterns

          def initialize(patterns: [])
            @patterns = patterns
          end

          # The stricter of this rule and +other+: names either forbids
          # @param other [ForbiddenNamesRule]
          # @return [ForbiddenNamesRule]
          def tighten(other)
            ForbiddenNamesRule.new(patterns: (@patterns + other.patterns).uniq.freeze)
          end

          # What it requires, by setting, leaving out what it doesn't restrict (`policy show`)
          # @return [Hash{String => Object}]
          def settings
            @patterns.empty? ? {} : { 'secrets.forbidden' => @patterns }
          end

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            return [] if facts.names.nil? || @patterns.empty?

            matched = facts.names.to_h { |name| [name, @patterns.find { |pattern| File.fnmatch?(pattern, name, FLAGS) }] }.compact
            return [] if matched.empty?

            listed = matched.map { |name, pattern| "#{name} (#{pattern})" }.join(', ')
            [Violation.new(id: FORBIDDEN, message: "forbidden secret names: #{listed}", fix: :policy_forbidden_names, details: { names: matched.keys })]
          end
        end
      end
    end
  end
end
