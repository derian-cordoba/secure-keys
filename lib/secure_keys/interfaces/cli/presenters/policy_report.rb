module SecureKeys
  module CLI
    module Presenters
      # `secure-keys policy show`: the policy in effect, where it comes from, each rule it sets and
      # each exception with its state, from a PolicyDocument.
      class PolicyReport
        def initialize(out:)
          @out = out
        end

        # @param document [Hash] PolicyDocument.build
        def render(document:)
          [*origin(document:), '', *rules(rules: document[:rules]), *exceptions(exceptions: document[:exceptions])]
            .each { |line| @out.puts(line) }
        end

        private

        def origin(document:)
          base = document[:base]
          header = ["Organization policy: #{document[:origin]}"]
          return header if base.nil?

          fetched = base[:fetched_at] ? ", pulled #{base[:fetched_at]}" : ''
          header + ["Central policy: #{base[:location]}#{fetched}#{', pinned' if base[:pinned]}"]
        end

        def rules(rules:)
          return ['Rules:', '  (none: the policy restricts nothing)'] if rules.empty?

          width = rules.keys.map(&:length).max
          ['Rules:', *rules.map { |key, value| "  #{key.ljust(width)}  #{Array(value).join(', ')}" }]
        end

        def exceptions(exceptions:)
          return [] if exceptions.empty?

          ['', 'Exceptions:', *exceptions.flat_map { |exception| exception_lines(exception:) }]
        end

        def exception_lines(exception:)
          items = exception[:names] + exception[:configurations]
          scope = items.empty? ? '' : " (#{items.join(', ')})"
          targets = exception[:targets].empty? ? '' : " in #{exception[:targets].join(', ')}"
          [
            "  #{exception[:ticket]}  #{exception[:rule]}#{scope}#{targets}, #{exception[:owner]}, until #{exception[:expires]} [#{exception[:state]}]",
            "    #{exception[:reason]}"
          ]
        end
      end
    end
  end
end
