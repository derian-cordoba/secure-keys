require 'optparse'
require_relative 'options'
require_relative 'settings'
require_relative 'secret_selection'
require_relative 'policy_facts'
require_relative '../../domain/rotation/schedule'
require_relative '../../support/logger'
require_relative '../../errors'

module SecureKeys
  module CLI
    # What every command receives: the factory for use cases and adapters, the streams, the
    # environment, and the dotenv file this run loaded (for `doctor`).
    Context = Data.define(:container, :input, :out, :err, :env, :env_file)

    # Base of every command. A command parses its own arguments into Options and returns an
    # exit status from #call. It never calls `exit`: errors are raised (SecureKeys::Error,
    # OptionParser::ParseError) and turned into messages and statuses by CLI::App.
    #
    # Status lines go through the logger; data (help, lists, reports) goes to context.out.
    class Command
      def initialize(context:)
        @context = context
      end

      # @param argv [Array<String>] the arguments after the command name
      # @return [Integer] the exit status
      def call(argv)
        raise NotImplementedError, "#{self.class} must implement #call(argv)"
      end

      private

      def container
        @context.container
      end

      def out
        @context.out
      end

      def logger
        Support::Logger
      end

      # Builds an OptionParser whose options write into a fresh Options. `-h` only records the
      # request; the caller prints the help and returns 0.
      # @yieldparam parser [OptionParser]
      # @yieldparam values [Hash]
      # @return [Array(OptionParser, Options)]
      def parser(banner)
        values = {}
        parser = OptionParser.new(banner)
        parser.separator('')
        yield(parser, values)
        [parser, Options.new(values, env: @context.env)]
      end

      # Parses +argv+ in place, so positional arguments are left in it, and turns on verbose
      # logging when asked
      def parse!(parser, options, argv)
        parser.parse!(argv)
        Support::Logger.verbose_check = -> { true } if options.flag?(:verbose)
        options
      end

      def settings(options)
        Settings.new(options:, env: @context.env)
      end

      # Where secrets come from: --env (or SECURE_KEYS_ENV), else --identifier and CI detection
      def selection(options)
        SecretSelection.new(
          environment_name: options[:env],
          settings: settings(options),
          catalog: container.environment_catalog
        )
      end

      # The organization policy: --policy (or SECURE_KEYS_POLICY), else .secure-keys-policy.yml in
      # the current folder; nil without one
      # @raise [Domain::Policy::InvalidPolicy]
      def policy(options)
        return @policy if defined?(@policy)

        @policy = container.policy_file(path: options[:policy]).load
      end

      # Each secret's maximum age: the environment's rotation:, capped by the organization policy
      # @param policy [Domain::Policy::OrganizationPolicy, nil]
      # @return [Domain::Rotation::Schedule]
      def rotation_schedule(selection, policy)
        settings = selection.environment&.rotation
        Domain::Rotation::Schedule.new(default: settings&.max_age, keys: settings&.keys || {}, cap: policy&.rotation&.max_age)
      end

      # Whether any environment, or the organization policy, sets a maximum age: the build phase
      # then records the inventory
      def rotation_configured?(options)
        repository = container.environment_repository
        configured = repository.exists? && repository.environment_names.any? { |name| repository.get(name:).rotation }
        configured || !policy(options)&.rotation&.max_age.nil?
      end

      # Whether .secure-keys.yml turns analytics on
      def analytics_enabled?
        repository = container.environment_repository
        repository.exists? && repository.analytics.enabled
      end

      def help(parser)
        out.puts(parser)
        0
      end

      def paint(text, color)
        Support::Logger.paint(text, color, out)
      end

      # The first *.xcodeproj in the current folder, unless --xcodeproj says otherwise
      def project_path(options)
        options[:xcodeproj] || Dir.glob('*.xcodeproj').first
      end
    end
  end
end
