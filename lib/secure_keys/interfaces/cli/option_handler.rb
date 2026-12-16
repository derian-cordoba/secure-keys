require_relative 'generation/fetchable'

module SecureKeys
  module CLI
    # Options of one command. Subclasses define DEFAULTS. Values set by the command's parser
    # live in the current Invocation, so repeated runs in one process don't share state;
    # outside an invocation they live on the class.
    #
    # An option without a value falls back to SECURE_KEYS_<NAME> only (see Fetchable).
    class OptionHandler
      class << self
        include Core::Console::Argument::Fetchable

        def arguments
          invocation = Invocation.current
          return invocation.options(handler: self, defaults: self::DEFAULTS) if invocation

          @arguments ||= self::DEFAULTS.dup
        end
      end
    end
  end
end

# Loaded after the class: invocation's own requires reach the handlers, which subclass OptionHandler
require_relative 'invocation'
