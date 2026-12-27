require_relative '../command'
require_relative '../../../application/generate_source'
require_relative '../../../infrastructure/generation/build_phase_installer'
require_relative '../../../infrastructure/generation/source_file'
require_relative '../presenters/build_phase'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys source [install|uninstall|phase]`: write the encrypted Swift source (what the
      # build phase runs), add / remove that build phase in an Xcode target, or print it for a
      # project generator (Tuist, XcodeGen) that would drop a phase added by `install`.
      class Source < Command
        SUBCOMMANDS = %w[install uninstall phase].freeze

        def call(argv)
          subcommand = SUBCOMMANDS.include?(argv.first) ? argv.shift : nil
          option_parser, options = parser('Usage: secure-keys source [install|uninstall|phase] [--options]') { |parser, values| define(parser, values) }
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          case subcommand
          when 'install' then install(options)
          when 'uninstall' then uninstall(options)
          when 'phase' then phase(options)
          else generate(options)
          end
        end

        private

        def generate(options)
          selection = selection(options)
          waivers = policy(options)&.enforce!(PolicyFacts.build(selection:, options:, env: @context.env, analytics: analytics_enabled?, ci: settings(options).ci?)) || []
          output = options.fetch(:output, Infrastructure::Generation::SourceFile::DEFAULT_PATH)
          result = container.generate_source(
            source: selection.source,
            access_level: options.fetch(:access_level, 'internal'),
            type_name: options.fetch(:type_name, 'SecureKeys'),
            redacted: options.flag?(:redacted)
          ).call(
            request: request(selection:, options:),
            output:,
            analytics: (analytics = analytics_request(options))
          )

          suffix = analytics_suffix(analytics&.hook)
          if result.written
            logger.success(message: "Generated #{result.names.length} secret(s) in #{output}#{suffix}")
          else
            logger.success(message: "#{output} is up to date (#{result.names.length} secret(s) unchanged)#{suffix}")
          end
          report_rotation(statuses: result.rotation, selection:)
          (waivers + result.waivers).each { |waiver| build_warning(waiver.message) }
          0
        end

        # Ages warn rather than fail, unless the organization policy says otherwise (it then failed
        # the build before anything was written). The inventory records what this build embedded.
        def report_rotation(statuses:, selection:)
          return if statuses.empty?

          statuses.each do |status|
            case status.state
            when :overdue
              build_warning("#{status.name} is #{describe(status.age)} old, past its limit of #{describe(status.max_age)}: rotate it (secure-keys doctor shows how)")
            when :due_soon
              build_warning("#{status.name} is due for rotation in #{describe(status.remaining)} (limit: #{describe(status.max_age)})")
            end
          end

          inventory = container.inventory_file(env: @context.env)
          return if inventory.write(statuses:, environment: selection.environment_name, backend: selection.backend) == :written

          logger.warning(message: "Skipped #{inventory.path}: the build phase doesn't declare it; run `secure-keys source install` again to record the inventory")
        end

        def describe(seconds)
          Domain::Rotation::Duration.describe(seconds)
        end

        # Xcode shows a script's "warning: " lines as build warnings
        def build_warning(message)
          if @context.env.fetch('SRCROOT', '').to_s.empty?
            logger.warning(message:)
          else
            @context.err.puts("warning: #{message}")
          end
        end

        def analytics_suffix(hook)
          return '' unless hook
          return " (analytics: #{hook.report})" if hook.active

          " (analytics: not reported in #{hook.configuration.empty? ? 'this configuration' : hook.configuration})"
        end

        # The access hook, when .secure-keys.yml turns analytics on for this build's configuration
        # (Xcode's CONFIGURATION, or --configuration when run by hand)
        def analytics_request(options)
          configuration = options[:configuration] || @context.env.fetch('CONFIGURATION', nil)
          hook = container.environment_repository.analytics.hook(configuration:)
          return unless hook
          # Other configurations get the API without reporting: no IDs, so no salt
          return Application::AnalyticsRequest.new(hook:, ids: nil, map: nil) unless hook.active

          salt = container.analytics_salt_store(env: @context.env).fetch
          if salt.to_s.empty?
            raise Domain::SecretUnavailable,
                  "Analytics is on for #{configuration} builds but there is no salt: run `secure-keys analytics init` " \
                  '(in CI, set SECURE_KEYS_ANALYTICS_SALT)'
          end

          Application::AnalyticsRequest.new(hook:, ids: container.secret_ids(salt:), map: container.analytics_id_map)
        end

        def request(selection:, options:)
          Application::SourceRequest.new(
            identifier: selection.identifier,
            delimiter: selection.delimiter,
            names: selection.names,
            server_only: selection.server_only,
            allow_production: options.flag?(:allow_production),
            policy: policy(options),
            rotation: rotation_request(selection:, options:)
          )
        end

        def rotation_request(selection:, options:)
          schedule = rotation_schedule(selection, policy(options))
          return unless schedule.active?

          Application::RotationRequest.new(schedule:, enforced: policy(options)&.rotation&.enforced_in_build? || false)
        end

        def install(options)
          target_name, project = target_and_project(options, purpose: 'the Xcode target that should compile the secrets')
          policy(options)&.enforce!(PolicyFacts.install(options:, analytics: analytics_enabled?))
          strict = options.flag?(:strict)
          redacted = strict || options.flag?(:redacted)
          removed = container.build_phase_installer(
            project_path: project,
            target_name:,
            output: options.fetch(:output, Infrastructure::Generation::SourceFile::DEFAULT_PATH),
            command: options.fetch(:command, Infrastructure::Generation::BuildPhaseInstaller::DEFAULT_COMMAND),
            environments: environments(options),
            disable_sandboxing: options.flag?(:disable_script_sandboxing),
            redacted:,
            strict:,
            analytics: analytics_enabled?,
            inventory: rotation_configured?(options)
          ).install

          logger.success(message: "Installed the secure-keys build phase in target '#{target_name}' (#{project})")
          logger.warning(message: "Unlinked legacy #{removed.join(', ')} from '#{target_name}'") unless removed.empty?
          logger.message(message: next_step(redacted:))
          0
        end

        def uninstall(options)
          target_name, project = target_and_project(options, purpose: 'the Xcode target to remove the build phase from')
          result = container.build_phase_uninstaller(
            project_path: project,
            target_name:,
            output: options.fetch(:output, Infrastructure::Generation::SourceFile::DEFAULT_PATH),
            clean: options.flag?(:clean)
          ).uninstall
          report_uninstall(result:, target_name:, project:)
          0
        end

        # Prints the build phase (and its settings) for a project generator; touches no project.
        # Paths are relative to the current folder, the project's, where .secure-keys.yml is read.
        def phase(options)
          policy(options)&.enforce!(PolicyFacts.install(options:, analytics: analytics_enabled?))
          strict = options.flag?(:strict)
          output = options.fetch(:output, Infrastructure::Generation::SourceFile::DEFAULT_PATH)
          definition = container.phase_definition(
            output:,
            command: options.fetch(:command, Infrastructure::Generation::PhaseDefinition::DEFAULT_COMMAND),
            redacted: strict || options.flag?(:redacted),
            analytics: analytics_enabled?,
            inventory: rotation_configured?(options),
            config_file: File.exist?(Infrastructure::Generation::PhaseDefinition::CONFIG_FILE),
            policy_file: File.exist?(Infrastructure::Generation::PhaseDefinition::POLICY_FILE),
            base_policy_inputs: container.policy_file.base_policy_inputs,
            environments: environments(options),
            strict:,
            disable_sandboxing: options.flag?(:disable_script_sandboxing)
          )

          # Tuist adds only files that exist when it generates the project. With --format, the
          # output is only the snippet, so it can be redirected to a file.
          if options.flag?(:placeholder)
            written = container.source_file.write_placeholder(path: output)
            unless options.given?(:format)
              logger.message(message: written ? "Wrote a placeholder #{output} for the project generator" : "#{output} already exists")
              return 0
            end
          end

          out.print(Presenters::BuildPhase.render(definition, format: options.fetch(:format, 'script'), target: options[:target]))
          0
        end

        # @raise [UsageError] without --target, or without an Xcode project
        def target_and_project(options, purpose:)
          target_name = options[:target].to_s
          raise UsageError, "Missing --target: #{purpose}" if target_name.empty?

          project = project_path(options)
          raise UsageError, 'No .xcodeproj found; pass --xcodeproj PATH' unless project && File.directory?(project)

          [target_name, project]
        end

        def next_step(redacted:)
          return 'Next: remove `import SecureKeys` and change `key(for: .name)` to `key(for: \\.name).reveal()`.' if redacted

          'Next: remove `import SecureKeys` and change `key(for: .name)` to `key(for: \\.name)` (or use `SecureKeys.name`).'
        end

        # "Debug=development,Release=production" => {"Debug" => "development", "Release" => "production"}
        def environments(options)
          options[:environments].to_s.split(',').to_h do |pair|
            configuration, name = pair.split('=', 2).map(&:strip)
            raise UsageError, "Invalid --environments entry '#{pair}' (expected Configuration=environment)" if configuration.to_s.empty? || name.to_s.empty?

            [configuration, name]
          end
        end

        def report_uninstall(result:, target_name:, project:)
          unless result.changed?
            logger.message(message: "Nothing to remove: target '#{target_name}' has no secure-keys build phase (#{project})")
            return
          end

          logger.success(message: "Removed the secure-keys build phase from target '#{target_name}' (#{project})") if result.phase
          logger.message(message: "Removed #{result.output} from Compile Sources") if result.source_removed
          logger.message(message: "Removed build settings: #{result.settings.join(', ')}") unless result.settings.empty?
          logger.message(message: "Deleted #{result.output}") if result.cleaned
          unless result.sandboxing_disabled.empty?
            logger.warning(
              message: "ENABLE_USER_SCRIPT_SANDBOXING is still NO (#{result.sandboxing_disabled.join(', ')}). " \
                       'If secure-keys set it, set it back to YES in Build Settings'
            )
          end
          logger.message(message: 'Your Keychain entries and .secure-keys.yml are unchanged. Remove the code that reads SecureKeys before building.')
        end

        def define(parser, values)
          parser.on('-h', '--help', 'Show help for the source command') { values[:help] = true }

          parser.separator('Generate the encrypted Swift source (run by the Xcode build phase):')
          parser.on('-o', '--output PATH', String, 'Generated file (default: .secure-keys/Generated/SecureKeys.swift)') { |value| values[:output] = value }
          parser.on('-e', '--env NAME', String, 'Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)') { |value| values[:env] = value }
          parser.on('--access-level LEVEL', %w[internal public], 'Swift access level: internal or public (default: internal)') do |value|
            values[:access_level] = value
          end
          parser.on('--type-name NAME', String, 'Name of the generated Swift namespace (default: SecureKeys)') do |value|
            values[:type_name] = value
          end
          parser.on('--redacted', 'Expose secrets as SecureKeys.Secret, which prints as <redacted> (read with reveal())') do
            values[:redacted] = true
          end
          parser.on('--allow-production', 'Embed values that look like live production credentials') do
            values[:allow_production] = true
          end
          parser.on('--ci', 'Read secrets from environment variables (default: auto-detected)') do
            values[:ci] = true
          end
          parser.on('-i', '--identifier IDENTIFIER', String, 'Key list identifier (default: "secure-keys")') do |value|
            values[:identifier] = value
          end
          parser.on('-d', '--delimiter DELIMITER', String, 'Key list delimiter (default: ",")') do |value|
            values[:delimiter] = value
          end
          parser.on('--configuration NAME', String, 'Build configuration, for analytics (default: $CONFIGURATION, set by Xcode)') do |value|
            values[:configuration] = value
          end
          parser.on('--policy PATH', String, 'Organization policy (default: $SECURE_KEYS_POLICY, else .secure-keys-policy.yml)') do |value|
            values[:policy] = value
          end
          # Handled by CLI::EnvFile before this parser runs; listed here for --help
          parser.on('--env-file PATH', String, 'Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)')
          parser.on('--no-env-file', 'Load no dotenv file, even if SECURE_KEYS_ENV_FILE is set')

          parser.separator('')
          parser.separator('Install the build phase (secure-keys source install):')
          parser.on('-t', '--target NAME', String, 'Xcode target that compiles the secrets') { |value| values[:target] = value }
          parser.on('--xcodeproj PATH', String, 'Xcode project (default: first *.xcodeproj in the current directory)') { |value| values[:xcodeproj] = value }
          parser.on('--command COMMAND', String, 'Command run by the phase (default: secure-keys; e.g. "bundle exec secure-keys")') { |value| values[:command] = value }
          parser.on('--environments MAP', String, 'Environment per build configuration, e.g. Debug=development,Release=production') { |value| values[:environments] = value }
          parser.on('--disable-script-sandboxing', 'Set ENABLE_USER_SCRIPT_SANDBOXING=NO on the target') do
            values[:disable_script_sandboxing] = true
          end
          parser.on('--strict', 'Install with --redacted and fail the build when a secret is printed or logged (Swift 6.1+)') do
            values[:strict] = true
          end
          parser.on('--verbose', 'Enable verbose output') do
            values[:verbose] = true
          end

          parser.separator('')
          parser.separator('Print the build phase for Tuist or XcodeGen (secure-keys source phase); takes the install options above:')
          parser.on('--format FORMAT', Presenters::BuildPhase::FORMATS, "#{Presenters::BuildPhase::FORMATS.join(', ')} (default: script)") do |value|
            values[:format] = value
          end
          parser.on('--placeholder', 'Write a placeholder generated file, so the generator adds it to the target') do
            values[:placeholder] = true
          end

          parser.separator('')
          parser.separator('Remove the build phase (secure-keys source uninstall --target NAME):')
          parser.on('--clean', 'Also delete the generated file') do
            values[:clean] = true
          end

          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys source install --target MyApp")
          parser.separator("\tsecure-keys source install --target MyApp --strict")
          parser.separator("\tsecure-keys source install --target MyApp --environments Debug=development,Release=production")
          parser.separator("\tsecure-keys source uninstall --target MyApp --clean")
          parser.separator("\tsecure-keys source phase --format xcodegen --target MyApp")
          parser.separator("\tsecure-keys source phase --format tuist --placeholder")
          parser.separator("\tsecure-keys source --env production --output Generated/SecureKeys.swift")
        end
      end
    end
  end
end
