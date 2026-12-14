module SecureKeys
  module Domain
    module Diagnostics
      STATUSES = %i[pass warn fail skip].freeze

      # One line of a `secure-keys doctor` report. Never carries a secret value.
      # group: heading it is printed under; label: what was checked;
      # detail: what was found; hint: what to run or change when it is not a pass
      Check = Data.define(:group, :status, :label, :detail, :hint) do
        def initialize(group:, status:, label:, detail: nil, hint: nil)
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
