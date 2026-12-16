module SecureKeys
  module Domain
    module Diagnostics
      STATUSES = %i[pass warn fail skip].freeze

      # What would fix a failed check, as data: the front end decides how to say it (the CLI
      # turns `kind: :add_keychain_secret, details: { name: 'apiKey' }` into a command to run).
      Fix = Data.define(:kind, :details) do
        def initialize(kind:, details: {})
          super
        end
      end

      # One line of a `secure-keys doctor` report. Never carries a secret value.
      # group: heading it is printed under; label: what was checked;
      # detail: what was found; fix: a Fix when it is not a pass
      Check = Data.define(:group, :status, :label, :detail, :fix) do
        def initialize(group:, status:, label:, detail: nil, fix: nil)
          raise ArgumentError, "Unknown check status: #{status}" unless STATUSES.include?(status)

          super
        end

        def failed?
          status == :fail
        end

        def warning?
          status == :warn
        end
      end

      Report = Data.define(:checks) do
        def failures
          checks.select(&:failed?)
        end

        def warnings
          checks.select(&:warning?)
        end

        def ok?
          failures.empty?
        end

        # @return [Hash{String => Array<Check>}] checks by group, in first-seen order
        def groups
          checks.group_by(&:group)
        end
      end
    end
  end
end
