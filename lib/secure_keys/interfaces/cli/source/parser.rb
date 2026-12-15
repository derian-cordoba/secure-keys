require_relative '../invocation'

require 'optparse'
require_relative 'handler'
require_relative 'actions'
require_relative '../generation/handler'

module SecureKeys
  module Source
    module Console
      module Argument
        # `secure-keys source [install|uninstall] [--options]`
        class Parser < OptionParser
          def initialize
            super('Usage: secure-keys source [install|uninstall] [--options]')
            separator('')
            @subcommand = SUBCOMMANDS.include?(SecureKeys::CLI::Invocation.argv.first) ? SecureKeys::CLI::Invocation.argv.shift : nil
            configure!
            parse!(SecureKeys::CLI::Invocation.argv, into: Handler.arguments)
          end

          SUBCOMMANDS = %w[install uninstall].freeze

          def execute
            case @subcommand
            when 'install' then Actions::Install.new.run
            when 'uninstall' then Actions::Uninstall.new.run
            else Actions::Generate.new.run
            end
          end

          private

          def configure!
            on('-h', '--help', 'Show help for the source command') do
              puts self
              exit(0)
            end

            separator('Generate the encrypted Swift source (run by the Xcode build phase):')
            on('-o', '--output PATH', String, 'Generated file (default: .secure-keys/Generated/SecureKeys.swift)')
            on('-e', '--env NAME', String, 'Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)')
            on('--access-level LEVEL', %w[internal public], 'Swift access level: internal or public (default: internal)') do |value|
              Handler.set(key: :access_level, value:)
            end
            on('--type-name NAME', String, 'Name of the generated Swift namespace (default: SecureKeys)') do |value|
              Handler.set(key: :type_name, value:)
            end
            on('--redacted', 'Expose secrets as SecureKeys.Secret, which prints as <redacted> (read with reveal())') do
              Handler.set(key: :redacted, value: true)
            end
            on('--allow-production', 'Embed values that look like live production credentials') do
              Handler.set(key: :allow_production, value: true)
            end
            on('--ci', 'Read secrets from environment variables (default: auto-detected)') do
              Core::Console::Argument::Handler.set(key: :ci, value: true)
            end
            on('-i', '--identifier IDENTIFIER', String, 'Key list identifier (default: "secure-keys")') do |value|
              Core::Console::Argument::Handler.set(key: :identifier, value:)
            end
            on('-d', '--delimiter DELIMITER', String, 'Key list delimiter (default: ",")') do |value|
              Core::Console::Argument::Handler.set(key: :delimiter, value:)
            end
            # Handled by CLI::EnvFile before this parser runs; listed here for --help
            on('--env-file PATH', String, 'Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)')
            on('--no-env-file', 'Load no dotenv file, not even ./.env')

            separator('')
            separator('Install the build phase (secure-keys source install):')
            on('-t', '--target NAME', String, 'Xcode target that compiles the secrets')
            on('--xcodeproj PATH', String, 'Xcode project (default: first *.xcodeproj in the current directory)')
            on('--command COMMAND', String, 'Command run by the phase (default: secure-keys; e.g. "bundle exec secure-keys")')
            on('--environments MAP', String, 'Environment per build configuration, e.g. Debug=development,Release=production')
            on('--disable-script-sandboxing', 'Set ENABLE_USER_SCRIPT_SANDBOXING=NO on the target') do
              Handler.set(key: :disable_script_sandboxing, value: true)
            end
            on('--strict', 'Install with --redacted and fail the build when a secret is printed or logged (Swift 6.1+)') do
              Handler.set(key: :strict, value: true)
            end
            on('--verbose', 'Enable verbose output') do
              Core::Console::Argument::Handler.set(key: :verbose, value: true)
            end

            separator('')
            separator('Remove the build phase (secure-keys source uninstall --target NAME):')
            on('--clean', 'Also delete the generated file') do
              Handler.set(key: :clean, value: true)
            end

            separator('')
            separator('Examples:')
            separator("\tsecure-keys source install --target MyApp")
            separator("\tsecure-keys source install --target MyApp --strict")
            separator("\tsecure-keys source install --target MyApp --environments Debug=development,Release=production")
            separator("\tsecure-keys source uninstall --target MyApp --clean")
            separator("\tsecure-keys source --env production --output Generated/SecureKeys.swift")
          end
        end
      end
    end
  end
end
