require_relative '../invocation'

require 'optparse'
require_relative 'handler'
require_relative 'actions'
require_relative '../logger'
require_relative '../generation/handler'

module SecureKeys
  module Keys
    module Console
      module Argument
        # `secure-keys keys <add|list|remove> [name] [--options]`
        class Parser < OptionParser
          SUBCOMMANDS = %w[add list remove].freeze

          def initialize
            super('Usage: secure-keys keys <add|list|remove> [name] [--options]')
            separator('')
            configure!
            parse!(SecureKeys::CLI::Invocation.argv, into: Handler.arguments)
            @subcommand = SecureKeys::CLI::Invocation.argv.shift
            @name = SecureKeys::CLI::Invocation.argv.shift
          end

          def execute
            case @subcommand
            when 'add'
              Actions::Add.new(name: required_name).run
            when 'list'
              Actions::List.new.run
            when 'remove'
              Actions::Remove.new(name: required_name).run
            when nil
              puts self
              exit(0)
            else
              Core::Console::Logger.error(message: "Unknown keys subcommand: '#{@subcommand}'")
              puts self
              exit(1)
            end
          end

          private

          def required_name
            return @name unless @name.to_s.empty?

            Core::Console::Logger.error(message: "Usage: secure-keys keys #{@subcommand} <name>")
            exit(1)
          end

          def configure!
            on('-h', '--help', 'Show help for the keys command') do
              puts self
              exit(0)
            end
            on('-e', '--env NAME', String, 'Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)')
            on('-i', '--identifier IDENTIFIER', String, 'Keychain identifier (default: "secure-keys")') do |value|
              Core::Console::Argument::Handler.set(key: :identifier, value:)
            end
            on('-d', '--delimiter DELIMITER', String, 'Name list delimiter (default: ",")') do |value|
              Core::Console::Argument::Handler.set(key: :delimiter, value:)
            end
            on('--update', 'Replace the value of an existing secret (add)') do
              Handler.set(key: :update, value: true)
            end

            separator('')
            separator('Subcommands:')
            separator("\tadd <name>        Store a secret; the value is read from a hidden prompt or stdin")
            separator("\tlist              List secret names and whether each has a stored value")
            separator("\tremove <name>     Delete a secret and drop it from the name list")
            separator('')
            separator('Examples:')
            separator("\tsecure-keys keys add apiKey")
            separator("\tpbpaste | secure-keys keys add apiKey --update")
            separator("\tsecure-keys keys list --env development")
            separator("\tsecure-keys keys remove apiKey")
          end
        end
      end
    end
  end
end
