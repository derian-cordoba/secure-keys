require_relative 'duration'

module SecureKeys
  module Domain
    module Rotation
      # How one secret stands against its maximum age. Never carries a value.
      #
      # changed_at: when its value last changed (Time), nil when the source keeps no date
      # age: whole seconds since then; max_age: its limit in seconds, nil when it has none
      # state: :ok, :due_soon (inside the warning window), :overdue, :unknown (no date) or
      #   :unlimited (no maximum age)
      Status = Data.define(:name, :changed_at, :age, :max_age, :state) do
        def overdue?
          state == :overdue
        end

        def unknown?
          state == :unknown
        end

        # @return [Integer, nil] seconds left before the limit, negative once overdue
        def remaining
          max_age && age ? max_age - age : nil
        end

        # "changed 3 days ago (2026-12-21)", or "changed 2 minutes ago (2026-12-24 10:15 UTC)" for
        # a value younger than a day
        def changed
          return 'age unknown' if changed_at.nil?

          ago = age.zero? ? 'just now' : "#{Duration.describe(age)} ago"
          date = changed_at.utc.strftime(age < Duration::DAY ? '%Y-%m-%d %H:%M UTC' : '%Y-%m-%d')
          "changed #{ago} (#{date})"
        end
      end
    end
  end
end
