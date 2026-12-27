# rubocop:disable Naming/MethodParameterName

require_relative '../schema'
require_relative '../violation'
require_relative '../../environments/environment_configuration'

module SecureKeys
  module Domain
    module Policy
      module Rules
        # Which sources environments may read from (`allowed`), and which CI builds must use (`ci`),
        # for instance to keep plain CI variables out in favor of a secret manager with OIDC:
        #
        #   sources:
        #     allowed: [keychain, aws, vault]
        #     ci: [aws, vault]
        class SourceRule
          KEYS = %w[allowed ci].freeze
          # The ids of the violations it reports, which exceptions name
          ALLOWED = 'sources.allowed'.freeze
          CI = 'sources.ci'.freeze
          IDS = [ALLOWED, CI].freeze
          SOURCES = Environments::EnvironmentConfig::SOURCES

          # @param data [Hash, nil] the `sources:` section
          # @raise [InvalidPolicy]
          def self.parse(data)
            section = Schema.mapping(data, section: 'sources', keys: KEYS)
            new(allowed: list(section['allowed'], 'sources.allowed'), ci: list(section['ci'], 'sources.ci'))
          end

          def self.list(value, key)
            sources = Schema.strings(value, key:)&.map(&:downcase)
            unknown = Array(sources) - SOURCES
            raise InvalidPolicy, "#{key}: unknown source#{'s' if unknown.length > 1} #{unknown.join(', ')} (expected #{SOURCES.join(', ')})" unless unknown.empty?

            sources
          end
          private_class_method :list

          attr_reader :allowed, :ci

          def initialize(allowed: nil, ci: nil)
            @allowed = allowed
            @ci = ci
          end

          # The stricter of this rule and +other+: only sources both allow
          # @param other [SourceRule]
          # @return [SourceRule]
          # @raise [InvalidPolicy] when the two allow no source in common
          def tighten(other)
            SourceRule.new(
              allowed: intersect(mine: @allowed, theirs: other.allowed, key: ALLOWED),
              ci: intersect(mine: @ci, theirs: other.ci, key: CI)
            )
          end

          # What it requires, by setting, leaving out what it doesn't restrict (`policy show`)
          # @return [Hash{String => Object}]
          def settings
            { 'sources.allowed' => @allowed, 'sources.ci' => @ci }.compact
          end

          # @param facts [Facts]
          # @return [Array<Violation>]
          def violations(facts)
            backend = facts.backend
            return [] if backend.nil?

            list = []
            list << violation(id: ALLOWED, message: "source '#{backend}' is not allowed (allowed: #{@allowed.join(', ')})", allowed: @allowed) if @allowed && !@allowed.include?(backend)
            list << violation(id: CI, message: "CI builds must read secrets from #{@ci.join(' or ')}, not '#{backend}'", allowed: @ci) if facts.ci && @ci && !@ci.include?(backend)
            list
          end

          private

          # nil allows every source
          def intersect(mine:, theirs:, key:)
            return mine || theirs if mine.nil? || theirs.nil?

            common = mine & theirs
            raise InvalidPolicy, "#{key}: the policies allow no source in common (#{mine.join(', ')} and #{theirs.join(', ')})" if common.empty?

            common.freeze
          end

          def violation(id:, message:, allowed:)
            Violation.new(id:, message:, fix: :policy_source, details: { allowed: })
          end
        end
      end
    end
  end
end

# rubocop:enable Naming/MethodParameterName
