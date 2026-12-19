require 'io/console'
require_relative '../command'
require_relative '../../../application/manage_keychain_secrets'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys keys <add|list|remove> [name]`: manage secrets in the Keychain layout that
      # `secure-keys source` reads. Values come from a hidden prompt or stdin, never from an
      # argument, so they stay out of shell history and `ps` output.
      class Keys < Command
        SUBCOMMANDS = %w[add list remove].freeze

        def call(argv)
          option_parser, options = parser('Usage: secure-keys keys <add|list|remove> [name] [--options]') { |parser, values| define(parser, values) }
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          subcommand = argv.shift
          return help(option_parser) if subcommand.nil?
          raise UsageError, "Unknown keys subcommand: '#{subcommand}'" unless SUBCOMMANDS.include?(subcommand)

          use_case = container.manage_keychain(scope: scope(options))
          case subcommand
          when 'add' then add(use_case:, name: required_name(argv, subcommand), options:)
          when 'list' then list(use_case:)
          when 'remove' then remove(use_case:, name: required_name(argv, subcommand))
          end
          0
        end

        private

        def required_name(argv, subcommand)
          name = argv.shift.to_s
          raise UsageError, "Usage: secure-keys keys #{subcommand} <name>" if name.empty?

          name
        end

        # @raise [Domain::Environments::ConfigurationError] for an environment that doesn't read the Keychain
        def scope(options)
          selection = selection(options)
          environment = selection.environment
          if environment && selection.backend != 'keychain'
            origin = { 'command' => 'with a command', '1password' => 'from 1Password' }.fetch(selection.backend, 'from environment variables')
            raise Domain::Environments::ConfigurationError,
                  "Environment '#{environment.name}' reads secrets #{origin}; `secure-keys keys` manages the Keychain only"
          end

          Application::KeychainScope.new(identifier: selection.identifier, delimiter: selection.delimiter, names: selection.names)
        end

        def add(use_case:, name:, options:)
          result = use_case.add(name:, value: read_value(name), update: options.flag?(:update))
          verb = result == :updated ? 'Updated' : 'Added'
          logger.success(message: "#{verb} '#{name}' in the Keychain (identifier: #{use_case.identifier})")
          return if use_case.listed?(name:)

          logger.warning(message: "'#{name}' is not listed under keys: in .secure-keys.yml, so `secure-keys source` won't include it")
        end

        def list(use_case:)
          entries = use_case.list
          if entries.empty?
            logger.message(message: "No secrets listed under '#{use_case.identifier}'. Add one with `secure-keys keys add <name>`")
            return
          end

          entries.each { |entry| out.puts(entry.stored ? entry.name : "#{entry.name} (no value stored)") }
        end

        def remove(use_case:, name:)
          use_case.remove(name:)
          logger.success(message: "Removed '#{name}' from the Keychain (identifier: #{use_case.identifier})")
          return unless use_case.fixed_names? && use_case.listed?(name:)

          logger.warning(message: "'#{name}' is still listed under keys: in .secure-keys.yml; remove it there too")
        end

        # A hidden prompt on a terminal, else everything on stdin. Only the line break a terminal
        # or `echo` adds is stripped.
        def read_value(name)
          input = @context.input
          value = if input.respond_to?(:tty?) && input.tty?
                    @context.err.print("Value for '#{name}': ")
                    line = input.noecho(&:gets)
                    @context.err.puts
                    line
                  else
                    input.read
                  end
          value.to_s.chomp
        end

        def define(parser, values)
          parser.on('-h', '--help', 'Show help for the keys command') { values[:help] = true }
          parser.on('-e', '--env NAME', String, 'Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)') { |value| values[:env] = value }
          parser.on('-i', '--identifier IDENTIFIER', String, 'Keychain identifier (default: "secure-keys")') do |value|
            values[:identifier] = value
          end
          parser.on('-d', '--delimiter DELIMITER', String, 'Name list delimiter (default: ",")') do |value|
            values[:delimiter] = value
          end
          parser.on('--update', 'Replace the value of an existing secret (add)') do
            values[:update] = true
          end

          parser.separator('')
          parser.separator('Subcommands:')
          parser.separator("\tadd <name>        Store a secret; the value is read from a hidden prompt or stdin")
          parser.separator("\tlist              List secret names and whether each has a stored value")
          parser.separator("\tremove <name>     Delete a secret and drop it from the name list")
          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys keys add apiKey")
          parser.separator("\tpbpaste | secure-keys keys add apiKey --update")
          parser.separator("\tsecure-keys keys list --env development")
          parser.separator("\tsecure-keys keys remove apiKey")
        end
      end
    end
  end
end
