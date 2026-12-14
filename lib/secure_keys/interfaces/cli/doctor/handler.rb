require_relative '../invocation'
require_relative '../generation/fetchable'

module SecureKeys
  module Doctor
    module Console
      module Argument
        # Resolved options for `secure-keys doctor`.
        class Handler
          class << self
            include Core::Console::Argument::Fetchable

            def arguments
              invocation = SecureKeys::CLI::Invocation.current
              invocation ? invocation.options(handler: self, defaults: DEFAULTS) : @arguments
            end
          end

          DEFAULTS = {
            env: nil,
            target: nil,
            xcodeproj: nil,
            allow_production: nil,
          }.freeze

          @arguments = DEFAULTS.dup
        end
      end
    end
  end
end
