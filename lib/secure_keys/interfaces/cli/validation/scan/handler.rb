require_relative '../../option_handler'

module SecureKeys
  module Validation
    module Console
      module Argument
        module Scan
          # Stores and provides access to the resolved CLI arguments for the scan subcommand
          class Handler < SecureKeys::CLI::OptionHandler
            # Default argument values for the scan subcommand
            DEFAULTS = {
              path: '.',
              staged: false,
              output: nil,
              extensions: nil,
              excludes: nil,
              format: nil,
              baseline: nil,
              update_baseline: nil,
            }.freeze
          end
        end
      end
    end
  end
end
