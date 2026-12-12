require_relative '../../invocation'

require 'optparse'
require_relative 'handler'
require_relative '../../generation/handler'

module SecureKeys
  module Validation
    module Console
      module Argument
        module Lint
          # Parses CLI options for `secure-keys validate lint [path]`
          class Parser < OptionParser
            def initialize
              super('Usage: secure-keys validate lint [path] [--options]')
              separator('')
              configure!
              parse!(SecureKeys::CLI::Invocation.argv, into: Handler.arguments)
              Handler.set(key: :path, value: SecureKeys::CLI::Invocation.argv.shift) unless SecureKeys::CLI::Invocation.argv.empty?
            end

            private

            def configure!
              on('-h', '--help', 'Show help for the lint subcommand') do
                puts self
                exit(0)
              end
              on('--staged', 'Lint staged git changes instead of a directory (default: false)') do
                Handler.set(key: :staged, value: true)
              end
              on('-o', '--output FILE', String, 'Save the lint report as JSON to FILE')
              on('--extensions EXTENSIONS', String, 'Comma-separated file extensions to lint (default: .swift,.m,.mm)')
              on('--excludes EXCLUDES', String, 'Comma-separated directory names to exclude')
              on('--type-name NAME', String, 'Name of the generated Swift namespace (default: SecureKeys)') do |value|
                Handler.set(key: :type_name, value:)
              end
              on('--verbose', 'Enable verbose output (default: false)') do
                Core::Console::Argument::Handler.set(key: :verbose, value: true)
              end
            end
          end
        end
      end
    end
  end
end
