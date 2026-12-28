require_relative '../command'
require_relative '../presenters/diagnostics_report'
require_relative '../presenters/diagnostics_json'
require_relative '../presenters/diagnostics_sarif'
require_relative '../diagnostic_locations'
require_relative '../../../application/diagnose'
require_relative '../../../infrastructure/generation/build_phase_installer'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys doctor`: checks secrets, the Xcode integration and the toolchain without
      # building and without printing any value. Exits 1 when a check fails. `--format json`
      # prints the same report for other tools, and `--format sarif` for GitHub code scanning.
      class Doctor < Command
        FORMATS = %w[text json sarif].freeze
        # The files of an Xcode project, newest format last
        PROJECT_FILES = %w[project.pbxproj project.xcproj].freeze

        def call(argv)
          option_parser, options = parser('Usage: secure-keys doctor [--options]') { |parser, values| define(parser, values) }
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)
          raise UsageError, "Unexpected argument: '#{argv.first}'" unless argv.empty?

          selection = selection(options)
          diagnose = container.diagnose(source: selection.source)
          targets = []
          request = request(selection:, options:)
          rotation = rotation_statuses(diagnose:, selection:, options:, request:)
          checks = diagnose.env_file(loaded: @context.env_file) +
                   analytics_checks(diagnose:, settings: settings(options)) +
                   diagnose.secrets(request:) +
                   diagnose.rotation(statuses: rotation, request:, unknown_fails: unknown_age_fails?(options)) +
                   project_checks(diagnose:, selection:, options:, targets:) +
                   policy_checks(diagnose:, selection:, options:, request:, targets:) +
                   toolchain_checks(diagnose:, options:, targets:)

          report = Domain::Diagnostics::Report.new(checks:)

          case options[:format]
          when 'json' then Presenters::DiagnosticsJson.new(out:).render(context: context(selection), report:, rotation:)
          when 'sarif' then Presenters::DiagnosticsSarif.new(out:).render(context: context(selection), report:, locations: locations(options))
          else Presenters::DiagnosticsReport.new(out:).render(heading: heading(selection), report:)
          end

          report.ok? ? 0 : 1
        end

        private

        # The files SARIF points each problem at, from the repository's root
        def locations(options)
          configuration = Infrastructure::Environments::YamlRepository::CONFIG_FILE
          policy = options[:policy] || Infrastructure::Policy::PolicyFile::DEFAULT_PATH
          project = project_path(options)

          DiagnosticLocations.new(
            prefix: container.repository_prefix.call(directory: Dir.pwd),
            policy: (policy if File.file?(policy)),
            configuration: (configuration if File.file?(configuration)),
            project: project && PROJECT_FILES.map { |name| File.join(project, name) }.find { |path| File.file?(path) }
          )
        end

        def request(selection:, options:)
          Application::DiagnoseRequest.new(
            environment: selection.environment_name,
            backend: selection.backend,
            identifier: selection.identifier,
            delimiter: selection.delimiter,
            names: selection.names,
            server_only: selection.server_only,
            allow_production: options.flag?(:allow_production)
          )
        end

        # Fills +targets+ with the inspected targets, for the toolchain checks
        def project_checks(diagnose:, selection:, options:, targets:)
          project = project_path(options)
          unless project && File.directory?(project)
            return diagnose.project_skipped(
              reason: 'No .xcodeproj in this folder; skipped the project checks',
              fix: Domain::Diagnostics::Fix.new(kind: :open_project_folder)
            )
          end

          targets.concat(container.project_inspector(project_path: project).targets(target_name: options[:target]))
          diagnose.project(
            targets:,
            project: File.basename(project),
            defined_environments:,
            keychain: selection.backend != 'environment',
            policy: readable_policy(options),
            base_policy_inputs: container.policy_file(path: options[:policy]).base_policy_inputs
          )
        rescue UsageError => e
          diagnose.project_skipped(reason: e.message, status: :fail)
        end

        # How old each secret is, when one has a maximum age (an invalid policy adds no cap; the
        # Organization policy group reports it)
        def rotation_statuses(diagnose:, selection:, options:, request:)
          diagnose.rotation_statuses(request:, schedule: rotation_schedule(selection, readable_policy(options)))
        end

        def unknown_age_fails?(options)
          readable_policy(options)&.rotation&.unknown_fails? || false
        end

        # An invalid policy is reported by the Organization policy group
        def readable_policy(options)
          policy(options)
        rescue Domain::Policy::InvalidPolicy
          nil
        end

        # The Organization policy group, only when there is a policy
        def policy_checks(diagnose:, selection:, options:, request:, targets:)
          policy = policy(options)
          return [] unless policy

          names = diagnose.names(request:)
          facts = PolicyFacts.doctor(
            selection:,
            names:,
            analytics: analytics_enabled?,
            targets:,
            ci: settings(options).ci?,
            rotation_limits: names && rotation_schedule(selection, policy).limits(names)
          )
          diagnose.policy(policy:, facts:, base_fetched_at: (container.policy_cache.lock&.fetched_at if policy.base&.remote?))
        rescue Domain::Policy::InvalidPolicy => e
          diagnose.policy_invalid(message: e.message)
        end

        def analytics_checks(diagnose:, settings:)
          repository = container.environment_repository
          return [] unless repository.analytics.enabled

          diagnose.analytics(settings: repository.analytics, salt_source: container.analytics_salt_store(env: @context.env).source, ci_mode: settings.ci?)
        end

        def defined_environments
          repository = container.environment_repository
          repository.exists? ? repository.environment_names : nil
        end

        def toolchain_checks(diagnose:, options:, targets:)
          toolchain = container.toolchain
          command = targets.map(&:command).compact.first || phase_command_variable || Infrastructure::Generation::BuildPhaseInstaller::DEFAULT_COMMAND
          diagnose.toolchain(
            resolution: toolchain.resolve(command:, ci_mode: settings(options).ci?),
            swift_version: toolchain.swift_version
          )
        end

        # Without a target to read it from, the SECURE_KEYS_COMMAND the build phase would run, as CI templates export it
        def phase_command_variable
          value = @context.env['SECURE_KEYS_COMMAND'].to_s.strip
          value.empty? ? nil : value
        end

        # What was checked, for both formats. A secret manager has no identifier: its label names it.
        def context(selection)
          {
            environment: selection.environment_name,
            source: selection.backend,
            identifier: selection.external? ? nil : selection.identifier,
            label: selection.external? ? selection.source.label : nil,
            ci: selection.ci?
          }
        end

        def heading(selection)
          context = context(selection)
          scope = context[:environment] ? "environment '#{context[:environment]}', " : ''
          return "secure-keys doctor (#{scope}#{context[:label]})" if context[:label]

          source = context[:ci] ? 'environment variables' : 'Keychain'
          "secure-keys doctor (#{scope}#{source}, identifier: #{context[:identifier]})"
        end

        def define(parser, values)
          parser.separator('Check that every secret resolves and that the Xcode integration and toolchain are')
          parser.separator('set up, without printing any value. Exits 1 when a check fails.')
          parser.separator('')
          parser.on('-h', '--help', 'Show help for the doctor command') { values[:help] = true }
          parser.on('-e', '--env NAME', String, 'Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)') { |value| values[:env] = value }
          parser.on('-t', '--target NAME', String, 'Xcode target to check (default: every target with the secure-keys phase)') { |value| values[:target] = value }
          parser.on('--xcodeproj PATH', String, 'Xcode project (default: first *.xcodeproj in the current directory)') { |value| values[:xcodeproj] = value }
          parser.on('--allow-production', 'Report live production credentials as a warning instead of a failure') do
            values[:allow_production] = true
          end
          parser.on('--ci', 'Check environment variables instead of the Keychain (default: auto-detected)') do
            values[:ci] = true
          end
          parser.on('--policy PATH', String, 'Organization policy (default: $SECURE_KEYS_POLICY, else .secure-keys-policy.yml)') do |value|
            values[:policy] = value
          end
          parser.on('--format FORMAT', FORMATS, 'text, json (dashboards and other tools) or sarif (GitHub code scanning) (default: text)') { |value| values[:format] = value }
          parser.on('-i', '--identifier IDENTIFIER', String, 'Key list identifier (default: "secure-keys")') do |value|
            values[:identifier] = value
          end
          parser.on('-d', '--delimiter DELIMITER', String, 'Key list delimiter (default: ",")') do |value|
            values[:delimiter] = value
          end
          # Handled by CLI::EnvFile before this parser runs; listed here for --help
          parser.on('--env-file PATH', String, 'Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)')
          parser.on('--no-env-file', 'Load no dotenv file, even if SECURE_KEYS_ENV_FILE is set')

          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys doctor")
          parser.separator("\tsecure-keys doctor --env development --target MyApp")
          parser.separator("\tsecure-keys doctor --ci   # in a CI job, before xcodebuild")
          parser.separator("\tsecure-keys doctor --format json > doctor.json")
          parser.separator("\tsecure-keys doctor --ci --format sarif > doctor.sarif")
        end
      end
    end
  end
end
