require_relative '../../invocation'

require_relative '../../generation/fetchable'

module SecureKeys
  module Validation
    module Console
      module Argument
        module Scan
          # Stores and provides access to the resolved CLI arguments for the scan subcommand
          class Handler
            class << self
              include Core::Console::Argument::Fetchable

              def arguments
                invocation = SecureKeys::CLI::Invocation.current
                invocation ? invocation.options(handler: self, defaults: DEFAULTS) : @arguments
              end
            end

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

            @arguments = DEFAULTS.dup
          end
        end
      end
    end
  end
end
