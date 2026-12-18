require_relative '../environments/errors'

module SecureKeys
  module Domain
    module Analytics
      # The `analytics:` block of .secure-keys.yml: whether the generated code reports secret
      # reads, for which build configurations, and how often. Reports carry an opaque ID per
      # secret, never its name or value.
      #
      # enabled: include the access hook at all
      # configurations: Xcode build configurations whose builds include it (default: Debug)
      # report: :first_per_launch (each secret once per launch) or :every_read
      # sample_rate: fraction of reads reported with :every_read (0.0–1.0)
      # event_name: event name the built-in platform adapters log
      Settings = Data.define(:enabled, :configurations, :report, :sample_rate, :event_name) do
        REPORTS = %i[first_per_launch every_read].freeze
        DEFAULT_CONFIGURATIONS = %w[Debug].freeze
        DEFAULT_EVENT_NAME = 'secure_keys_access'.freeze
        # Firebase's rule (a letter, then letters, digits or underscores, at most 40), which the
        # other common platforms also accept
        EVENT_NAME = /\A[A-Za-z][A-Za-z0-9_]{0,39}\z/

        def initialize(
          enabled: false,
          configurations: DEFAULT_CONFIGURATIONS,
          report: :first_per_launch,
          sample_rate: 1.0,
          event_name: DEFAULT_EVENT_NAME
        )
          super(
            enabled:,
            configurations: configurations.map(&:to_s).freeze,
            report: report.to_sym,
            sample_rate: sample_rate.to_f,
            event_name: event_name.to_s
          )
        end

        # @param data [Hash, nil] the raw `analytics:` mapping
        # @raise [Environments::ConfigurationError] for a value secure-keys can't use
        def self.from_hash(data, source: '.secure-keys.yml')
          return new if data.nil?
          raise Environments::ConfigurationError, "analytics in #{source} must be a mapping of settings" unless data.is_a?(Hash)

          unknown = data.keys.map(&:to_s) - %w[enabled configurations report sample_rate event_name]
          raise Environments::ConfigurationError, "Unknown analytics setting in #{source}: #{unknown.join(', ')}" unless unknown.empty?

          new(
            enabled: boolean(data.fetch('enabled', false), 'enabled', source),
            configurations: configurations(data.fetch('configurations', DEFAULT_CONFIGURATIONS), source),
            report: report(data.fetch('report', 'first_per_launch'), source),
            sample_rate: sample_rate(data.fetch('sample_rate', 1.0), source),
            event_name: event_name(data.fetch('event_name', DEFAULT_EVENT_NAME), source)
          )
        end

        def self.boolean(value, key, source)
          return value if [true, false].include?(value)

          raise Environments::ConfigurationError, "analytics.#{key} in #{source} must be true or false"
        end

        def self.configurations(value, source)
          list = value.is_a?(String) ? value.split(',').map(&:strip) : value
          valid = list.is_a?(Array) && !list.empty? && list.all? { |name| name.is_a?(String) && !name.strip.empty? }
          raise Environments::ConfigurationError, "analytics.configurations in #{source} must list build configurations, e.g. [Debug]" unless valid

          list
        end

        def self.report(value, source)
          return value.to_sym if REPORTS.include?(value.to_s.to_sym)

          raise Environments::ConfigurationError, "analytics.report in #{source} must be #{REPORTS.join(' or ')}"
        end

        def self.sample_rate(value, source)
          return value.to_f if value.is_a?(Numeric) && value.between?(0, 1)

          raise Environments::ConfigurationError, "analytics.sample_rate in #{source} must be a number from 0 to 1"
        end

        def self.event_name(value, source)
          return value if value.is_a?(String) && value.match?(EVENT_NAME)

          raise Environments::ConfigurationError,
                "analytics.event_name in #{source} must start with a letter and use only letters, digits and _ (at most 40)"
        end
        private_class_method :boolean, :configurations, :report, :sample_rate, :event_name

        # Whether a build of +configuration+ (Xcode's CONFIGURATION) includes the hook
        def active_for?(configuration)
          enabled && configurations.include?(configuration.to_s)
        end

        # What the generated code of a +configuration+ build needs
        # The generated API for a build of +configuration+, or nil when analytics is off. In a
        # configuration that isn't listed the API is inactive: app code that configures analytics
        # still compiles, but no read is reported.
        def hook(configuration:)
          return unless enabled

          Hook.new(active: active_for?(configuration), report:, sample_rate:, configuration: configuration.to_s, event_name:)
        end
      end

      # The generated access hook of one build: how often to report, the configuration it was
      # built with, and the event name the built-in platform reporters log
      Hook = Data.define(:active, :report, :sample_rate, :configuration, :event_name)
    end
  end
end
