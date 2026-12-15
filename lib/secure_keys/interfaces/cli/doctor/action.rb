require 'colorize'
require_relative 'handler'
require_relative '../logger'
require_relative '../runtime_configuration'
require_relative '../secret_selection'
require_relative '../env_file'
require_relative '../../../application/diagnose'
require_relative '../../../application/validate_secret'
require_relative '../../../infrastructure/configuration/min_length'
require_relative '../../../infrastructure/diagnostics/project_inspector'
require_relative '../../../infrastructure/diagnostics/secret_locators'
require_relative '../../../infrastructure/diagnostics/toolchain_inspector'
require_relative '../../../infrastructure/environments/yaml_repository'
require_relative '../../../infrastructure/generation/source_renderer'
require_relative '../../../infrastructure/secrets/keychain_store'

module SecureKeys
  module Doctor
    # `secure-keys doctor`: runs every check and prints a report. Never prints a secret value.
    class Action
      SYMBOLS = { pass: '✓', warn: '!', fail: '✗', skip: '-' }.freeze
      COLORS = { pass: :green, warn: :yellow, fail: :red, skip: :light_black }.freeze

      # Collaborators can be replaced in specs; the defaults talk to the Keychain, Xcode and the shell.
      def initialize(keychain_store: nil, project_inspector: nil, toolchain: nil, output: $stdout)
        @keychain_store = keychain_store
        @project_inspector = project_inspector
        @toolchain = toolchain || Infrastructure::Diagnostics::ToolchainInspector.new
        @output = output
      end

      def run
        checks = diagnose.env_file(loaded: CLI::EnvFile.loaded) + secret_checks + project_checks + toolchain_checks
        report = Domain::Diagnostics::Report.new(checks:)
        print_report(report)
        exit(report.ok? ? 0 : 1)
      rescue Environment::Error => e
        Core::Console::Logger.error(message: e.message)
        exit(1)
      end

      private

      def option(key)
        Console::Argument::Handler.arguments[key]
      end

      # --env, else SECURE_KEYS_ENV (the same default as `secure-keys source`)
      def selection
        @selection ||= CLI::SecretSelection.new(environment_name: option(:env).to_s.empty? ? ENV.fetch('SECURE_KEYS_ENV', nil) : option(:env))
      end

      def diagnose
        @diagnose ||= Application::Diagnose.new(
          source: selection.source,
          locator:,
          inspector: Validation::ValidateSecret.new(
            minimum_lengths: Validation::MIN_LENGTHS,
            entropy_threshold: Validation::Globals.min_entropy_threshold
          ),
          name_validator: Swift::SourceRenderer.new
        )
      end

      def locator
        if selection.ci?
          Infrastructure::Diagnostics::EnvironmentLocator.new(source: selection.source)
        else
          Infrastructure::Diagnostics::KeychainLocator.new(
            store: @keychain_store || Infrastructure::KeychainStore.new,
            identifier: selection.identifier
          )
        end
      end

      def secret_checks
        diagnose.secrets(
          request: Application::DiagnoseRequest.new(
            environment: selection.environment_name,
            ci: selection.ci?,
            identifier: selection.identifier,
            delimiter: selection.delimiter,
            names: selection.names,
            server_only: selection.server_only,
            allow_production: option(:allow_production).to_s.to_bool,
            keys_flags:
          )
        )
      end

      # Flags that make `secure-keys keys add` write where this check looked
      def keys_flags
        return " --env #{selection.environment_name}" if selection.environment_name
        return '' if selection.identifier == Globals.default_key_access_identifier

        " --identifier #{selection.identifier}"
      end

      def project_path
        @project_path ||= option(:xcodeproj).to_s.empty? ? Dir.glob('*.xcodeproj').first : option(:xcodeproj)
      end

      def project_checks
        unless project_path && File.directory?(project_path)
          return diagnose.project_skipped(
            reason: 'No .xcodeproj in this folder; skipped the project checks',
            hint: 'Run from the folder with your .xcodeproj, or pass --xcodeproj PATH'
          )
        end

        @targets = project_inspector.targets(target_name: option(:target).to_s.empty? ? nil : option(:target))
        diagnose.project(targets: @targets, project: File.basename(project_path), defined_environments:, keychain: !selection.ci?)
      rescue ArgumentError => e
        diagnose.project_skipped(reason: e.message, status: :fail)
      end

      def project_inspector
        @project_inspector || Infrastructure::Diagnostics::ProjectInspector.new(project_path:)
      end

      def defined_environments
        repository = Environment::Config.new
        repository.exists? ? repository.environment_names : nil
      end

      def toolchain_checks
        command = Array(@targets).map(&:command).compact.first || Swift::BuildPhaseInstaller::DEFAULT_COMMAND
        diagnose.toolchain(resolution: @toolchain.resolve(command:, ci_mode: Globals.ci?), swift_version: @toolchain.swift_version)
      end

      # MARK: output

      def print_report(report)
        @output.puts(heading)
        report.groups.each do |group, checks|
          @output.puts
          @output.puts(paint(group, :bold))
          width = checks.select(&:detail).map { |check| check.label.length }.max.to_i.clamp(0, 28)
          checks.each { |check| print_check(check, width:) }
        end
        @output.puts
        @output.puts(summary(report))
      end

      def heading
        source = selection.ci? ? 'environment variables' : 'Keychain'
        scope = selection.environment_name ? "environment '#{selection.environment_name}', " : ''
        "secure-keys doctor (#{scope}#{source}, identifier: #{selection.identifier})"
      end

      def print_check(check, width:)
        line = "  #{paint(SYMBOLS[check.status], COLORS[check.status])} #{check.detail ? check.label.ljust(width) : check.label}"
        line += "  #{paint(check.detail, :light_black)}" if check.detail
        @output.puts(line)
        @output.puts("      → #{check.hint}") if check.hint && check.status != :pass
      end

      def summary(report)
        return paint('All checks passed', :green) if report.failures.empty? && report.warnings.empty?

        parts = []
        parts << pluralize(report.failures.length, 'problem') unless report.failures.empty?
        parts << pluralize(report.warnings.length, 'warning') unless report.warnings.empty?
        text = parts.join(', ')
        paint(text, report.ok? ? :yellow : :red)
      end

      # Colors only on a terminal, so a redirected report stays plain text
      def paint(text, style)
        return text.to_s unless @output.respond_to?(:tty?) && @output.tty?

        style == :bold ? text.to_s.bold : text.to_s.colorize(style)
      end

      def pluralize(count, word)
        "#{count} #{word}#{'s' unless count == 1}"
      end
    end
  end
end
