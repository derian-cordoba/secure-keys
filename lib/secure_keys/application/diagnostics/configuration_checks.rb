require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # The Configuration group: which dotenv file this run loaded.
      class ConfigurationChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        GROUP = 'Configuration'.freeze

        # Stable ids of the problems these checks find (see Domain::Diagnostics::Check)
        ENV_FILE_SKIPPED = 'configuration.env_file_skipped'.freeze
        ANALYTICS_SALT = 'configuration.analytics_salt'.freeze

        # @param loaded [#path, #mode] the env file this run loaded (CLI::EnvFile::Loaded), or nil
        # @return [Array<Check>] empty when no file was loaded
        def call(loaded:)
          case loaded&.mode
          when :explicit
            [Check.new(
              group: GROUP,
              status: :pass,
              label: "Loaded #{loaded.path} (--env-file or SECURE_KEYS_ENV_FILE)"
            )]
          when :skipped
            [Check.new(
              group: GROUP,
              status: :warn,
              label: "Found #{loaded.path} but didn't load it",
              detail: 'since 3.0 a dotenv file is loaded only when asked for',
              fix: Fix.new(kind: :load_env_file, details: { path: loaded.path }),
              id: ENV_FILE_SKIPPED,
              subject: loaded.path
            )]
          else
            []
          end
        end

        # @param settings [Domain::Analytics::Settings]
        # @param salt_source [Symbol, nil] :environment, :keychain or nil (from the salt store, without reading it)
        # @param ci_mode [Boolean] where doctor runs, which decides the fix for a missing salt
        # @return [Array<Check>] empty when analytics is off
        def analytics(settings:, salt_source:, ci_mode:)
          return [] unless settings.enabled

          [
            Check.new(
              group: GROUP,
              status: :pass,
              label: "Analytics on for #{settings.configurations.join(', ')} (#{settings.report})"
            ),
            salt(salt_source:, ci_mode:)
          ]
        end

        private

        def salt(salt_source:, ci_mode:)
          case salt_source
          when :environment then Check.new(
            group: GROUP,
            status: :pass,
            label: 'Analytics salt from SECURE_KEYS_ANALYTICS_SALT'
          )
          when :keychain then Check.new(
            group: GROUP,
            status: :pass,
            label: 'Analytics salt from the Keychain'
          )
          else
            Check.new(
              group: GROUP,
              status: :fail,
              label: 'No analytics salt',
              detail: 'builds that include the hook need it to derive secret IDs',
              fix: Fix.new(kind: ci_mode ? :export_analytics_salt : :create_analytics_salt),
              id: ANALYTICS_SALT
            )
          end
        end
      end
    end
  end
end
