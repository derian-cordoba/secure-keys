require_relative '../invocation'

require 'optparse'
require_relative 'handler'
require_relative 'action'
require_relative '../logger'
require_relative '../generation/handler'

module SecureKeys
  module Doctor
    module Console
      module Argument
        # `secure-keys doctor [--options]`
        class Parser < OptionParser
          def initialize
            super('Usage: secure-keys doctor [--options]')
            separator('')
            separator('Check that every secret resolves and that the Xcode integration and toolchain are')
            separator('set up, without printing any value. Exits 1 when a check fails.')
            separator('')
            configure!
            parse!(SecureKeys::CLI::Invocation.argv, into: Handler.arguments)
            return if SecureKeys::CLI::Invocation.argv.empty?

            Core::Console::Logger.error(message: "Unexpected argument: '#{SecureKeys::CLI::Invocation.argv.first}'")
            puts self
            exit(1)
          end

          def execute
            Action.new.run
          end

          private

          def configure!
            on('-h', '--help', 'Show help for the doctor command') do
              puts self
              exit(0)
            end
            on('-e', '--env NAME', String, 'Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)')
            on('-t', '--target NAME', String, 'Xcode target to check (default: every target with the secure-keys phase)')
            on('--xcodeproj PATH', String, 'Xcode project (default: first *.xcodeproj in the current directory)')
            on('--allow-production', 'Report live production credentials as a warning instead of a failure') do
              Handler.set(key: :allow_production, value: true)
            end
            on('--ci', 'Check environment variables instead of the Keychain (default: auto-detected)') do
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
            separator('Examples:')
            separator("\tsecure-keys doctor")
            separator("\tsecure-keys doctor --env development --target MyApp")
            separator("\tsecure-keys doctor --ci   # in a CI job, before xcodebuild")
          end
        end
      end
    end
  end
end
