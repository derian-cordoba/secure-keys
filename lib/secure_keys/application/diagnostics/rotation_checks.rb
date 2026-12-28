require_relative '../../domain/diagnostics/check'
require_relative '../../domain/rotation/duration'

module SecureKeys
  module Application
    module Diagnostics
      # The Rotation group: how old each secret's value is against its maximum age. Only the date
      # each value last changed is read, never the value.
      class RotationChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix
        Duration = Domain::Rotation::Duration

        GROUP = 'Rotation'.freeze

        # Stable ids of the problems these checks find (see Domain::Diagnostics::Check)
        OVERDUE = 'rotation.overdue'.freeze
        DUE_SOON = 'rotation.due_soon'.freeze
        UNKNOWN_AGE = 'rotation.unknown_age'.freeze

        # Why a store has no date to give
        UNDATED = {
          'environment' => 'environment variables keep no change date',
          'command' => 'a command source keeps no change date',
          'vault' => 'a KV v1 secret keeps no change date'
        }.freeze

        # @param statuses [Array<Domain::Rotation::Status>]
        # @param request [DiagnoseRequest] the environment and backend, for the fixes
        # @param unknown_fails [Boolean] the organization policy fails a secret with no change date
        # @return [Array<Check>]
        def call(statuses:, request:, unknown_fails: false)
          statuses.map { |status| check(status:, request:, unknown_fails:) }
        end

        private

        def check(status:, request:, unknown_fails:)
          case status.state
          when :unknown then unknown(status:, request:, unknown_fails:)
          when :overdue
            failing(
              status:,
              request:,
              level: :fail,
              id: OVERDUE,
              detail: "overdue by #{Duration.describe(-status.remaining)}: #{status.changed}, max #{Duration.describe(status.max_age)}"
            )
          when :due_soon
            failing(
              status:,
              request:,
              level: :warn,
              id: DUE_SOON,
              detail: "due in #{Duration.describe(status.remaining)}: #{status.changed}, max #{Duration.describe(status.max_age)}"
            )
          when :unlimited
            Check.new(
              group: GROUP,
              status: :pass,
              label: status.name,
              detail: "#{status.changed} (no max age)"
            )
          else
            Check.new(
              group: GROUP,
              status: :pass,
              label: status.name,
              detail: "#{status.changed}, rotate within #{Duration.describe(status.remaining)}"
            )
          end
        end

        def failing(status:, request:, level:, id:, detail:)
          Check.new(
            group: GROUP,
            status: level,
            label: status.name,
            detail:,
            fix: Fix.new(kind: :rotate_secret, details: { name: status.name, environment: request.environment }),
            id:,
            subject: status.name
          )
        end

        def unknown(status:, request:, unknown_fails:)
          detail = "age unknown: #{UNDATED.fetch(request.backend, 'the source keeps no change date')}"
          return Check.new(group: GROUP, status: :skip, label: status.name, detail:) unless unknown_fails

          Check.new(
            group: GROUP,
            status: :fail,
            label: status.name,
            detail: "#{detail}, and the organization policy requires one",
            fix: Fix.new(kind: :policy_rotation_unknown, details: { names: [status.name] }),
            id: UNKNOWN_AGE,
            subject: status.name
          )
        end
      end
    end
  end
end
