module SecureKeys
  module Domain
    module Rotation
      # A maximum age: 90d, 12w, 1y, 12h or 30min, or a number of days. Kept in seconds, so a
      # short limit (a fixture's 1min) follows the same rules as a real 90d one.
      module Duration
        MINUTE = 60
        HOUR = 60 * MINUTE
        DAY = 24 * HOUR
        UNITS = {
          'min' => MINUTE,
          'h' => HOUR,
          'd' => DAY,
          'w' => 7 * DAY,
          'y' => 365 * DAY
        }.freeze
        FORMAT = /\A(?<count>\d+)\s*(?<unit>min|h|d|w|y)\z/i
        # The units ages are described in, largest first
        WORDS = [[DAY, 'day'], [HOUR, 'hour'], [MINUTE, 'minute'], [1, 'second']].freeze

        module_function

        # @param value [String, Integer] an Integer is a number of days
        # @return [Integer, nil] the number of seconds, or nil when +value+ isn't a positive duration
        def seconds(value)
          return value * DAY if value.is_a?(Integer) && value.positive?

          match = FORMAT.match(value.to_s.strip)
          return unless match

          seconds = match[:count].to_i * UNITS.fetch(match[:unit].downcase)
          seconds.positive? ? seconds : nil
        end

        # How it's written in a configuration file
        # @param seconds [Integer]
        # @return [String] "90d", "12h" or "30min"
        def format(seconds)
          return "#{seconds / DAY}d" if (seconds % DAY).zero?
          return "#{seconds / HOUR}h" if (seconds % HOUR).zero?
          return "#{seconds / MINUTE}min" if (seconds % MINUTE).zero?

          "#{seconds}s"
        end

        # In words, in its largest whole unit, rounded down. Under an hour it keeps the seconds, so
        # a value 63 seconds old doesn't read as the same age as its 1-minute limit.
        # @param seconds [Integer]
        # @return [String] "90 days", "3 hours", "1 minute 3 seconds"
        def describe(seconds)
          minutes, rest = seconds.divmod(MINUTE)
          return "#{count(minutes, 'minute')} #{count(rest, 'second')}" if seconds.between?(MINUTE, HOUR - 1) && rest.positive?

          size, word = WORDS.find { |unit, _| seconds >= unit } || WORDS.last
          count(seconds / size, word)
        end

        def count(number, word)
          "#{number} #{word}#{'s' unless number == 1}"
        end
      end
    end
  end
end
