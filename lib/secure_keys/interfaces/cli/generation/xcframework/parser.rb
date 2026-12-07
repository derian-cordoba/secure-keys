require_relative '../../invocation'

require 'optparse'
require_relative '../../runtime_configuration'
require_relative 'handler'

module SecureKeys
  module Core
    module Console
      module Argument
        module XCFramework
          class Parser < OptionParser
            # Initialize the argument parser with the default options
            def initialize
              super('Usage: secure-keys --xcframework [--options]')
              separator('')

              # Configure the argument parser
              configure!
              order!(SecureKeys::CLI::Invocation.argv, into: Handler.arguments)
              validate!
            end

            private

            # Configure the argument parser
            def configure!
              on('-h', '--help', 'Use the provided commands to select the params') do
                puts self
                exit(0)
              end

              on(
                '--[no-]add',
                TrueClass,
                'Add the SecureKeys XCFramework to the Xcode project (default: true)'
              )
              on(
                '-c',
                '--configuration CONFIGURATION',
                String,
                'The build configuration to use (default: Release)'
              )
              on(
                '--configurations CONFIGURATIONS',
                String,
                'Comma-separated list of configurations for multi-config mode (e.g. Debug,Release)'
              )
              on('-t', '--target TARGET', String, 'The target to add the xcframework')
              on(
                '-r',
                '--replace',
                TrueClass,
                'Replace the existing xcframework in the Xcode project (default: false)'
              )
              on(
                '-x',
                '--xcodeproj XCODEPROJ',
                String,
                'The Xcode project path (default: the first found Xcode project)'
              )
            end

            # Validate mutually exclusive flags
            def validate!
              return unless Handler.arguments[:configurations] && Handler.arguments[:configuration] != 'Release'

              raise OptionParser::InvalidArgument, '--configuration and --configurations are mutually exclusive'
            end
          end
        end
      end
    end
  end
end
