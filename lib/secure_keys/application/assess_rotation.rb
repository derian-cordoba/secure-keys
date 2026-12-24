require_relative '../domain/errors'
require_relative '../domain/rotation/schedule'

module SecureKeys
  module Application
    # How old each secret's value is against its maximum age. Asks the store when a value last
    # changed (#changed_at, which never returns the value); a store without that answer, such as
    # environment variables or a command, leaves the age unknown.
    class AssessRotation
      # @param source [#changed_at, nil] the secret store
      # @param clock [#call] the current time
      def initialize(source:, clock: -> { Time.now })
        @source = source
        @clock = clock
      end

      # @param names [Array<String>]
      # @param schedule [Domain::Rotation::Schedule]
      # @return [Array<Domain::Rotation::Status>] empty when no secret has a maximum age
      def call(names:, schedule:)
        return [] unless schedule.active?

        now = @clock.call
        names.map { |name| schedule.assess(name:, changed_at: changed_at(name), now:) }
      end

      private

      def changed_at(name)
        @source.respond_to?(:changed_at) ? @source.changed_at(name:) : nil
      rescue Domain::SecretUnavailable
        nil
      end
    end
  end
end
