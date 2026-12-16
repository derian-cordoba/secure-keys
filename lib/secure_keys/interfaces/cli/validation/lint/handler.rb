require_relative '../../option_handler'

module SecureKeys
  module Validation
    module Console
      module Argument
        module Lint
          # Stores and provides access to the resolved CLI arguments for the lint subcommand
          class Handler < SecureKeys::CLI::OptionHandler
            # Default argument values for the lint subcommand
            DEFAULTS = {
              path: '.',
              staged: false,
              output: nil,
              extensions: nil,
              excludes: nil,
              format: nil,
              baseline: nil,
              update_baseline: nil,
              type_name: nil,
            }.freeze
          end
        end
      end
    end
  end
end
