require_relative '../invocation'

require 'optparse'
require_relative '../logger'
require_relative 'scan/handler'
require_relative 'scan/parser'
require_relative 'actions/scan'
require_relative 'lint/handler'
require_relative 'lint/parser'
require_relative 'actions/lint'

module SecureKeys
  module Validation
    module Console
      module Argument
        # Routes the `validate` subcommand to the appropriate sub-parser and action.
        # The constructor reads the subcommand token from ARGV; +execute+ then
        # delegates to the matching sub-parser and runs the action.
        class Parser < OptionParser
          # Initialize the validate argument parser and capture the subcommand token
          def initialize
            super('Usage: secure-keys validate [subcommand] [--options]')
            separator('')
            configure!
            @subcommand = SecureKeys::CLI::Invocation.argv.shift
          end

          # Dispatch to the correct sub-parser and action based on the subcommand
          # @return [void]
          def execute
            case @subcommand
            when 'scan'
              Scan::Parser.new
              Actions::Scan.new.run
            when 'lint'
              Lint::Parser.new
              Actions::Lint.new.run
            when nil, '--help', '-h'
              puts self
              exit(0)
            else
              Core::Console::Logger.error(message: "Unknown validate subcommand: '#{@subcommand}'")
              puts self
              exit(1)
            end
          end

          private

          # Configure the validate-level help text and available subcommands
          # @return [void]
          def configure!
            on('-h', '--help', 'Show help for the validate command') do
              puts self
              exit(0)
            end
            separator('')
            separator('Subcommands:')
            separator("\tscan [path]   Scan a directory or staged git changes for exposed secrets")
            separator("\tlint [path]   Find secrets passed to print/logging calls in Swift and Objective-C")
            separator('')
            separator('Examples:')
            separator("\tsecure-keys validate scan")
            separator("\tsecure-keys validate scan ./src")
            separator("\tsecure-keys validate scan --staged")
            separator("\tsecure-keys validate scan --output report.json")
            separator("\tsecure-keys validate lint Sources")
          end
        end
      end
    end
  end
end
