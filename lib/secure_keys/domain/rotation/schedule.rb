require_relative 'duration'
require_relative 'status'

module SecureKeys
  module Domain
    module Rotation
      # The maximum age of each secret: the environment's own (rotation: in .secure-keys.yml, with
      # per-key overrides), capped by the organization policy's rotation.max_age. A secret the
      # project sets no limit for gets the cap.
      class Schedule
        # A secret is due soon 14 days before its limit, or in the last quarter of a shorter limit
        WARNING = 14 * Duration::DAY

        # @param default [Integer, nil] the environment's max age, in seconds
        # @param keys [Hash{String => Integer}] per-secret max ages, in seconds
        # @param cap [Integer, nil] the organization's max age, in seconds
        def initialize(default: nil, keys: {}, cap: nil)
          @default = default
          @keys = keys.freeze
          @cap = cap
          freeze
        end

        attr_reader :cap

        # Whether any secret has a maximum age, so ages are worth reading
        def active?
          !@default.nil? || !@cap.nil? || !@keys.empty?
        end

        # @return [Integer, nil] the limit that applies to +name+, in seconds
        def max_age(name)
          [configured(name), @cap].compact.min
        end

        # What the project sets for each name, before the cap: the organization policy checks it
        # @return [Hash{String => Integer}]
        def limits(names)
          names.to_h { |name| [name, configured(name)] }.compact
        end

        # @param name [String]
        # @param changed_at [Time, nil]
        # @param now [Time]
        # @return [Status]
        def assess(name:, changed_at:, now:)
          limit = max_age(name)
          return Status.new(name:, changed_at: nil, age: nil, max_age: limit, state: :unknown) if changed_at.nil?

          age = [(now - changed_at).floor, 0].max
          Status.new(name:, changed_at:, age:, max_age: limit, state: state(age, limit))
        end

        private

        def configured(name)
          @keys.fetch(name, @default)
        end

        def state(age, limit)
          return :unlimited if limit.nil?
          return :overdue if age > limit
          return :due_soon if age >= limit - [WARNING, limit / 4].min

          :ok
        end
      end
    end
  end
end
