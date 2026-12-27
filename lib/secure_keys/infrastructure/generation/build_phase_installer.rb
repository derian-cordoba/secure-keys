require_relative '../../errors'
require_relative '../../support/logger'
require 'pathname'
require_relative '../analytics/id_map'
require_relative 'paths'
require_relative 'phase_definition'
require_relative 'source_file'
require_relative 'strict_flags'
require_relative 'xcode_project'

module SecureKeys
  module Infrastructure
    module Generation
      # Adds (or updates) a Run Script phase that regenerates the encrypted Swift
      # source on every build, and adds that file to the target's Compile Sources.
      # Running it again is safe: the phase and the file reference are reused.
      # Works on both project formats through XcodeProject.
      class BuildPhaseInstaller
        PHASE_NAME = PhaseDefinition::NAME
        CONFIG_FILE = PhaseDefinition::CONFIG_FILE
        DEFAULT_COMMAND = PhaseDefinition::DEFAULT_COMMAND
        STRICT_FLAGS = StrictFlags::FLAGS
        PHASE_PATH_ENTRIES = PhaseDefinition::PATH_ENTRIES
        SCRIPT_PATH = PhaseDefinition::SCRIPT_PATH
        LEGACY_SCRIPT_PATH = PhaseDefinition::LEGACY_SCRIPT_PATH

        # The generated `SecureKeys` type would clash with the legacy framework module
        LEGACY_FRAMEWORK = /\ASecureKeys(?:-.+)?\.xcframework\z/

        # @param project_path [String] path to the .xcodeproj
        # @param target_name [String] app target that compiles the secrets
        # @param output [String] generated file path, relative to the project directory
        # @param command [String] command used to run secure-keys inside the phase
        # @param environments [Hash{String => String}] build configuration => environment name
        # @param disable_sandboxing [Boolean] turn off ENABLE_USER_SCRIPT_SANDBOXING for the target
        # @param redacted [Boolean] generate `SecureKeys.Secret` values (`source --redacted`)
        # @param strict [Boolean] add STRICT_FLAGS to OTHER_SWIFT_FLAGS
        # @param analytics [Boolean] analytics is on in .secure-keys.yml, so the phase writes the ID map
        # @param inventory [Boolean] a secret has a maximum age, so the phase writes the inventory
        # @param base_policy_inputs [Array<String>] the files of the central policy the project's
        #   policy extends, which the phase reads too (PolicyFile#base_policy_inputs)
        # @param formatter [#call] formats an Xcode 27 project like Xcode (see Projects::XcodebuildFormatter)
        def initialize(
          project_path:,
          target_name:,
          output: SourceFile::DEFAULT_PATH,
          command: DEFAULT_COMMAND,
          environments: {},
          disable_sandboxing: false,
          redacted: false,
          strict: false,
          analytics: false,
          inventory: false,
          base_policy_inputs: [],
          formatter: Projects::XcodebuildFormatter
        )
          @project_path = project_path
          @target_name = target_name
          @output = output
          @command = command
          @environments = environments
          @disable_sandboxing = disable_sandboxing
          @redacted = redacted
          @strict = strict
          @analytics = analytics
          @inventory = inventory
          @base_policy_inputs = base_policy_inputs
          @formatter = formatter
        end

        # @return [Array<String>] the legacy framework names that were unlinked
        # @raise [SecureKeys::UsageError] when the target does not exist
        def install
          project = XcodeProject.open(@project_path, formatter: @formatter)
          raise SecureKeys::UsageError, "Target '#{@target_name}' was not found in #{@project_path}" unless project.target?(@target_name)

          # Generate before anything is compiled
          project.put_script_phase_first(@target_name, phase)
          project.add_compiled_file(@target_name, relative_output) unless project.compiled?(@target_name, relative_output)

          configure_settings(project)
          removed = project.unlink_frameworks(@target_name, LEGACY_FRAMEWORK)
          warn_unformatted if project.save == :unformatted
          # Until the first build, Xcode would show the generated file as missing
          SourceFile.new.write_placeholder(path: File.join(project_directory, relative_output))
          removed
        end

        private

        def phase
          Projects::ScriptPhase.new(
            name: definition.name,
            script: definition.script,
            input_paths: definition.input_paths.map { |path| "$(SRCROOT)/#{path}" },
            output_paths: definition.output_paths.map { |path| "$(SRCROOT)/#{path}" }
          )
        end

        def definition
          @definition ||= PhaseDefinition.new(
            output: @output,
            command: @command,
            redacted: @redacted,
            analytics: @analytics,
            inventory: @inventory,
            config_file: File.exist?(File.join(project_directory, CONFIG_FILE)),
            policy_file: File.exist?(File.join(project_directory, PhaseDefinition::POLICY_FILE)),
            base_policy_inputs: @base_policy_inputs
          )
        end

        def configure_settings(project)
          project.update_target_setting(@target_name, 'SECURE_KEYS_ENV') { |configuration, value| @environments.fetch(configuration, value) }
          project.update_target_setting(@target_name, 'ENABLE_USER_SCRIPT_SANDBOXING') { |_, value| @disable_sandboxing ? 'NO' : value }
          project.update_target_setting(@target_name, 'OTHER_SWIFT_FLAGS') { |_, value| @strict ? StrictFlags.add(value) : value }
        end

        def warn_unformatted
          Support::Logger.warning(
            message: "Couldn't run Xcode 27.2 or later to format #{File.basename(@project_path)}; " \
                     'the project is valid, and Xcode reformats it the next time it saves'
          )
        end

        # The generated file, relative to the project folder
        def relative_output
          directory = Pathname.new(project_directory).expand_path
          directory.join(@output).expand_path.relative_path_from(directory).to_s
        end

        def project_directory
          File.dirname(File.expand_path(@project_path))
        end
      end
    end
  end
end
