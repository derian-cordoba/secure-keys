require_relative '../domain/environments/environment_configuration'
require_relative 'diagnostics/configuration_checks'
require_relative 'diagnostics/project_checks'
require_relative 'diagnostics/secret_checks'
require_relative 'diagnostics/toolchain_checks'

module SecureKeys
  module Application
    # environment: the selected environment name, or nil
    # backend: where values come from: "keychain", "environment" (variables), "command", "1password", "aws" or "vault"
    # identifier / delimiter / names / server_only: as in SourceRequest
    DiagnoseRequest = Data.define(:environment, :backend, :identifier, :delimiter, :names, :server_only, :allow_production) do
      # True when values come from environment variables
      def ci
        backend == 'environment'
      end

      def keychain?
        backend == 'keychain'
      end

      # True when values come from a secret manager, which has no name list under the identifier
      def external?
        Domain::Environments::EnvironmentConfig::EXTERNAL_SOURCES.include?(backend)
      end
    end

    # What `secure-keys doctor` runs: one check object per group. Performs no I/O: secrets come
    # through the source port, project and toolchain facts are passed in, and each failed check
    # carries a Domain::Diagnostics::Fix rather than a command line.
    class Diagnose
      # @param source [#fetch, #locate] the secret store; #locate never reads a value
      # @param inspector [#detect_type] live-credential patterns
      # @param name_validator [#validate_names!]
      def initialize(source:, inspector:, name_validator:)
        @secrets = Diagnostics::SecretChecks.new(source:, inspector:, name_validator:)
        @project = Diagnostics::ProjectChecks.new
        @toolchain = Diagnostics::ToolchainChecks.new
        @configuration = Diagnostics::ConfigurationChecks.new
      end

      def secrets(request:)
        @secrets.call(request:)
      end

      def project(targets:, project:, defined_environments:, keychain:)
        @project.call(targets:, project:, defined_environments:, keychain:)
      end

      def project_skipped(reason:, status: :skip, fix: nil)
        @project.skipped(reason:, status:, fix:)
      end

      def toolchain(resolution:, swift_version:)
        @toolchain.call(resolution:, swift_version:)
      end

      def env_file(loaded:)
        @configuration.call(loaded:)
      end

      def analytics(settings:, salt_source:, ci_mode:)
        @configuration.analytics(settings:, salt_source:, ci_mode:)
      end
    end
  end
end
