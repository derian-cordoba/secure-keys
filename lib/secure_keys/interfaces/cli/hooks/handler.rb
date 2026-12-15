require_relative '../invocation'
require_relative '../generation/fetchable'

module SecureKeys
  module Hooks
    module Console
      module Argument
        # Resolved options for `secure-keys hooks`.
        class Handler
          class << self
            include Core::Console::Argument::Fetchable

            def arguments
              invocation = SecureKeys::CLI::Invocation.current
              invocation ? invocation.options(handler: self, defaults: DEFAULTS) : @arguments
            end
          end

          DEFAULTS = {
            command: nil,
            force: nil,
          }.freeze

          @arguments = DEFAULTS.dup
        end
      end
    end
  end
end
