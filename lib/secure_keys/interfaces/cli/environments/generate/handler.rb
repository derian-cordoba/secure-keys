require_relative '../../option_handler'

module SecureKeys
  module Environment
    module Console
      module Argument
        module Generate
          # Stores and provides access to the resolved CLI arguments for the env generate subcommand
          class Handler < SecureKeys::CLI::OptionHandler
            # Default argument values for the env generate subcommand
            DEFAULTS = {
              name: nil,
              all: false,
            }.freeze
          end
        end
      end
    end
  end
end
