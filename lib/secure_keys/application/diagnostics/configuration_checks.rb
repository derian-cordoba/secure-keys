require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # The Configuration group: which dotenv file this run loaded.
      class ConfigurationChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        GROUP = 'Configuration'.freeze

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
          when :implicit
            [Check.new(
              group: GROUP,
              status: :warn,
              label: "Loaded #{loaded.path} implicitly (deprecated, removed in 3.0)",
              detail: 'values in it are used unless the environment already sets them',
              fix: Fix.new(kind: :pin_env_file, details: { path: loaded.path })
            )]
          else
            []
          end
        end
      end
    end
  end
end
