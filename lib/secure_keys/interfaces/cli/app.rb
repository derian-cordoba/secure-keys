require 'optparse'
require_relative 'command'
require_relative 'env_file'
require_relative 'commands/analytics'
require_relative 'commands/doctor'
require_relative 'commands/env'
require_relative 'commands/hooks'
require_relative 'commands/keys'
require_relative 'commands/policy'
require_relative 'commands/source'
require_relative 'commands/validate'
require_relative '../../bootstrap/container'
require_relative '../../version'

module SecureKeys
  module CLI
    # The command-line entry point: loads the dotenv file, dispatches to a command, and turns
    # errors into one-line messages and exit statuses. Nothing below it calls `exit`.
    class App
      COMMANDS = {
        'source' => Commands::Source,
        'keys' => Commands::Keys,
        'doctor' => Commands::Doctor,
        'validate' => Commands::Validate,
        'hooks' => Commands::Hooks,
        'env' => Commands::Env,
        'analytics' => Commands::Analytics,
        'policy' => Commands::Policy,
      }.freeze

      def initialize(container: Bootstrap::Container.new, input: $stdin, out: $stdout, err: $stderr, env: ENV)
        @container = container
        @input = input
        @out = out
        @err = err
        @env = env
      end

      # @return [Integer] the exit status
      def call(argv)
        argv = argv.dup
        env_file = EnvFile.new(variables: @env).prepare!(argv:)
        name = argv.shift
        command = COMMANDS[name]
        return command.new(context: context(env_file)).call(argv) if command

        top_level(name)
      rescue SecureKeys::Error => e
        logger.error(message: e.message)
        e.exit_code
      rescue OptionParser::ParseError => e
        logger.error(message: "#{e.message} (see --help)")
        1
      ensure
        Support::Logger.verbose_check = nil
      end

      private

      def context(env_file)
        Context.new(
          container: @container,
          input: @input,
          out: @out,
          err: @err,
          env: @env,
          env_file:
        )
      end

      def top_level(name)
        case name
        when nil, '-h', '--help'
          @out.puts(help)
          0
        when '-v', '--version'
          @out.puts("secure-keys version: v#{VERSION}")
          0
        when /\A-/
          raise OptionParser::InvalidOption, name
        else
          logger.error(message: "Unknown command: '#{name}'")
          @err.puts(help)
          1
        end
      end

      def help
        <<~HELP
          Usage: secure-keys <command> [--options]

          Commands:
          \tsource [install|uninstall|phase]   Generate the encrypted Swift source, or install / remove / print the build phase
          \tkeys add|list|remove               Manage secrets in the Keychain
          \tdoctor                             Check secrets, the Xcode integration and the toolchain
          \tvalidate scan|lint                 Find exposed credentials, or secrets passed to print/logging calls
          \thooks install|uninstall            Add or remove the pre-commit hook
          \tenv init|list|diff                 Manage .secure-keys.yml environments
          \tanalytics init|salt|names          Set up secret-access analytics IDs
          \tpolicy pull|show                   Pull the central organization policy, or print the policy in effect

          Options:
              -h, --help                       Show this help
              -v, --version                    Show the secure-keys version

          Run `secure-keys <command> --help` for a command's options.
        HELP
      end

      def logger
        Support::Logger
      end
    end
  end
end
