require_relative '../../invocation'

require_relative '../../generation/fetchable'

module SecureKeys
  module Environment
    module Console
      module Argument
        module Generate
          # Stores and provides access to the resolved CLI arguments for the env generate subcommand
          class Handler
            class << self
              include Core::Console::Argument::Fetchable

              def arguments
                invocation = SecureKeys::CLI::Invocation.current
                invocation ? invocation.options(handler: self, defaults: DEFAULTS) : @arguments
              end
            end

            # Default argument values for the env generate subcommand
            DEFAULTS = {
              name: nil,
              all: false,
            }.freeze

            @arguments = DEFAULTS.dup
          end
        end
      end
    end
  end
end
