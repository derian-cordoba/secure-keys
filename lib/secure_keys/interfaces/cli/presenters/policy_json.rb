require 'json'

module SecureKeys
  module CLI
    module Presenters
      # `secure-keys policy show --format json`: the PolicyDocument, for audits and other tools
      class PolicyJson
        def initialize(out:)
          @out = out
        end

        # @param document [Hash] PolicyDocument.build
        def render(document:)
          @out.puts(JSON.pretty_generate(document))
        end
      end
    end
  end
end
