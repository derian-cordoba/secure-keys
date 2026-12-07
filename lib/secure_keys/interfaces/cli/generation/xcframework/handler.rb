require_relative '../../invocation'
module SecureKeys
  module Core
    module Console
      module Argument
        module XCFramework
          class Handler
            class << self
              def arguments
                invocation = SecureKeys::CLI::Invocation.current
                invocation ? invocation.options(handler: self, defaults: DEFAULTS) : @arguments
              end
            end

            # Configure the default arguments
            DEFAULTS = {
              add: true,
              configuration: 'Release',
              configurations: nil,
              replace: false,
              target: nil,
              xcodeproj: nil,
            }.freeze

            @arguments = DEFAULTS.dup
          end
        end
      end
    end
  end
end
