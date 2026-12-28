require_relative '../application/diagnose'
require_relative '../application/environment_catalog'
require_relative '../application/generate_source'
require_relative '../application/manage_keychain_secrets'
require_relative '../application/pull_central_policy'
require_relative '../domain/secret_policy/validate_secret'
require_relative '../infrastructure/configuration/min_length'
require_relative '../infrastructure/analytics/id_map'
require_relative '../infrastructure/analytics/salt_store'
require_relative '../infrastructure/analytics/secret_ids'
require_relative '../infrastructure/diagnostics/project_inspector'
require_relative '../infrastructure/diagnostics/toolchain_inspector'
require_relative '../infrastructure/encryption/aes_gcm'
require_relative '../infrastructure/environments/yaml_repository'
require_relative '../infrastructure/generation/build_phase_installer'
require_relative '../infrastructure/generation/build_phase_uninstaller'
require_relative '../infrastructure/generation/phase_definition'
require_relative '../infrastructure/generation/source_file'
require_relative '../infrastructure/generation/source_renderer'
require_relative '../infrastructure/git/hook_installer'
require_relative '../infrastructure/git/repository_prefix'
require_relative '../infrastructure/binary/bundle'
require_relative '../infrastructure/binary/chunked_search'
require_relative '../application/audit_binary'
require_relative '../infrastructure/policy/base_fetcher'
require_relative '../infrastructure/policy/policy_cache'
require_relative '../infrastructure/policy/policy_file'
require_relative '../infrastructure/rotation/inventory_file'
require_relative '../infrastructure/scanning/baseline_file'
require_relative '../infrastructure/scanning/sarif_report'
require_relative '../infrastructure/secrets/security_framework'
require_relative '../interfaces/ruby_api/scanner'

module SecureKeys
  module Bootstrap
    # The composition root: the one place that knows which concrete classes the commands use.
    # Commands ask it for use cases and adapters; specs pass a container whose methods return fakes.
    class Container
      # MARK: configuration

      def environment_repository
        Infrastructure::Environments::YamlRepository.new
      end

      def environment_catalog
        Application::EnvironmentCatalog.new(repository: environment_repository)
      end

      # MARK: secrets

      def keychain
        Infrastructure::Secrets::SecurityFramework.new
      end

      # Live-credential and value checks shared by generation and doctor
      def secret_inspector
        Domain::SecretPolicy::ValidateSecret.new(
          minimum_lengths: Infrastructure::Configuration::MIN_LENGTHS,
          entropy_threshold: Infrastructure::Configuration::ScannerSettings.min_entropy_threshold
        )
      end

      def name_validator
        Infrastructure::Generation::SourceRenderer.new
      end

      def manage_keychain(scope:)
        Application::ManageKeychainSecrets.new(
          store: keychain,
          scope:,
          name_validator:
        )
      end

      # MARK: generation

      def generate_source(source:, access_level:, type_name:, redacted:)
        file = Infrastructure::Generation::SourceFile.new
        Application::GenerateSource.new(
          source:,
          cipher_factory: ->(key: nil) { Infrastructure::Encryption::AesGcm.new(key:) },
          renderer: Infrastructure::Generation::SourceRenderer.new(access_level:, type_name:, redacted:),
          writer: file,
          previous: file,
          inspector: secret_inspector
        )
      end

      # @param project_path [String] the .xcodeproj, whose folder holds the policy the phase reads
      def build_phase_installer(project_path:, **)
        directory = File.dirname(File.expand_path(project_path))

        Infrastructure::Generation::BuildPhaseInstaller.new(
          project_path:,
          base_policy_inputs: Infrastructure::Policy::PolicyFile.new(directory:).base_policy_inputs,
          **
        )
      end

      def build_phase_uninstaller(**)
        Infrastructure::Generation::BuildPhaseUninstaller.new(**)
      end

      # The build phase, for `source phase` to print for project generators
      def phase_definition(**)
        Infrastructure::Generation::PhaseDefinition.new(**)
      end

      def source_file
        Infrastructure::Generation::SourceFile.new
      end

      # MARK: doctor

      def diagnose(source:)
        Application::Diagnose.new(
          source:,
          inspector: secret_inspector,
          name_validator:
        )
      end

      # MARK: organization policy

      # @param path [String, nil] --policy, else .secure-keys-policy.yml in the current folder
      def policy_file(path: nil)
        Infrastructure::Policy::PolicyFile.new(path:)
      end

      # The copy of the central policy a repository's file extends, in .secure-keys/policy/
      def policy_cache
        Infrastructure::Policy::PolicyCache.new
      end

      # `secure-keys policy pull`: downloads that central policy and keeps it
      # @param path [String, nil] --policy
      # @param env [Hash] where extends.token_env is read
      def pull_central_policy(path: nil, env: ENV)
        Application::PullCentralPolicy.new(
          policy_file: policy_file(path:),
          fetcher: Infrastructure::Policy::BaseFetcher.new(env:),
          cache: policy_cache
        )
      end

      def inventory_file(env: ENV)
        Infrastructure::Rotation::InventoryFile.new(env:)
      end

      def project_inspector(project_path:)
        Infrastructure::Diagnostics::ProjectInspector.new(project_path:)
      end

      def toolchain
        Infrastructure::Diagnostics::ToolchainInspector.new
      end

      # MARK: validation

      def scanner(options:, rule: nil)
        return Validation::Scanner.new(options:, rule:) if rule

        Validation::Scanner.new(options:)
      end

      def baseline_file(path:)
        Infrastructure::Scanning::BaselineFile.new(path:)
      end

      def sarif_report
        Infrastructure::Scanning::SarifReport.new
      end

      # MARK: analytics

      # @param env [Hash] the command's environment (SECURE_KEYS_ANALYTICS_SALT in CI)
      def analytics_salt_store(env:)
        Infrastructure::Analytics::SaltStore.new(framework: keychain, env:)
      end

      def secret_ids(salt:)
        Infrastructure::Analytics::SecretIds.new(salt:)
      end

      def analytics_id_map
        Infrastructure::Analytics::IdMap.new
      end

      # MARK: hooks

      def hook_installer
        Infrastructure::HookInstaller.new
      end

      # MARK: reports

      def repository_prefix
        Infrastructure::Git::RepositoryPrefix.new
      end

      # MARK: binary audit

      def binary_bundle(path:, include_dsyms: false)
        Infrastructure::Binary::Bundle.new(path:, include_dsyms:)
      end

      def audit_binary
        Application::AuditBinary.new(search: Infrastructure::Binary::ChunkedSearch.new)
      end
    end
  end
end
