require_relative '../../invocation'

require_relative '../../generation/fetchable'

module SecureKeys
  module Validation
    module Console
      module Argument
        module Lint
          # Stores and provides access to the resolved CLI arguments for the lint subcommand
          class Handler
            class << self
              include Core::Console::Argument::Fetchable

              def arguments
                invocation = SecureKeys::CLI::Invocation.current
                invocation ? invocation.options(handler: self, defaults: DEFAULTS) : @arguments
              end
            end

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

            @arguments = DEFAULTS.dup
          end
        end
      end
    end
  end
end
