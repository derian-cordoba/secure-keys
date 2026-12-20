require_relative '../../errors'
require 'pathname'
require 'xcodeproj'
require_relative 'paths'
require_relative 'source_file'
require_relative 'xcode_project'

module SecureKeys
  module Infrastructure
    module Generation
      # Adds (or updates) a Run Script phase that regenerates the encrypted Swift
      # source on every build, and adds that file to the target's Compile Sources.
      # Running it again is safe: the phase and the file reference are reused.
      class BuildPhaseInstaller
        PHASE_NAME = '[secure-keys] Generate secrets'.freeze
        CONFIG_FILE = '.secure-keys.yml'.freeze
        DEFAULT_COMMAND = 'secure-keys'.freeze

        # Turns the deprecation guards of redacted mode into build errors (SE-0443, Swift 6.1)
        STRICT_FLAGS = '-Werror DeprecatedDeclaration'.freeze

        LEGACY_FRAMEWORK = /\ASecureKeys(?:-.+)?\.xcframework\z/

        # Xcode does not load the user's shell profile, so make common Ruby version
        # managers and Homebrew visible to the script. Appended, not prepended, so a
        # Ruby already selected by the caller (CI, xcodebuild) keeps precedence.
        PHASE_PATH_ENTRIES = %w[
          $HOME/.rbenv/shims $HOME/.asdf/shims $HOME/.local/share/mise/shims /opt/homebrew/bin /usr/local/bin
        ].freeze
        SCRIPT_PATH = "export PATH=\"$PATH:#{PHASE_PATH_ENTRIES.join(':')}\"".freeze

        # @param project_path [String] path to the .xcodeproj
        # @param target_name [String] app target that compiles the secrets
        # @param output [String] generated file path, relative to the project directory
        # @param command [String] command used to run secure-keys inside the phase
        # @param environments [Hash{String => String}] build configuration => environment name
        # @param disable_sandboxing [Boolean] turn off ENABLE_USER_SCRIPT_SANDBOXING for the target
        # @param redacted [Boolean] generate `SecureKeys.Secret` values (`source --redacted`)
        # @param strict [Boolean] add STRICT_FLAGS to OTHER_SWIFT_FLAGS
        def initialize(
          project_path:,
          target_name:,
          output: SourceFile::DEFAULT_PATH,
          command: DEFAULT_COMMAND,
          environments: {},
          disable_sandboxing: false,
          redacted: false,
          strict: false
        )
          @project_path = project_path
          @target_name = target_name
          @output = output
          @command = command
          @environments = environments
          @disable_sandboxing = disable_sandboxing
          @redacted = redacted
          @strict = strict
        end

        def install
          project = XcodeProject.open(@project_path)
          target = project.targets.find { |candidate| candidate.name == @target_name }
          raise SecureKeys::UsageError, "Target '#{@target_name}' was not found in #{@project_path}" unless target

          configure_phase(target:)
          add_source(project:, target:)
          configure_settings(target:)
          removed = remove_legacy_frameworks(project:, target:)
          project.save
          removed
        end

        private

        def configure_phase(target:)
          phase = target.shell_script_build_phases.find { |candidate| candidate.name == PHASE_NAME } ||
                  target.new_shell_script_build_phase(PHASE_NAME)

          phase.shell_path = '/bin/sh'
          phase.shell_script = script
          phase.input_paths = input_paths
          phase.output_paths = ["$(SRCROOT)/#{@output}"]
          # Secrets live in the Keychain or the environment, which Xcode cannot track,
          # so the phase runs on every build.
          phase.always_out_of_date = '1'
          phase.show_env_vars_in_log = '0'

          # Generate before anything is compiled.
          target.build_phases.delete(phase)
          target.build_phases.unshift(phase)
        end

        def input_paths
          File.exist?(File.join(project_directory, CONFIG_FILE)) ? ["$(SRCROOT)/#{CONFIG_FILE}"] : []
        end

        def script
          <<~SH
            set -e
            #{SCRIPT_PATH}
            cd "$SRCROOT"
            # Set SECURE_KEYS_COMMAND (e.g. "bundle exec secure-keys") to override the command.
            # SECURE_KEYS_ENV selects an environment from #{CONFIG_FILE}; set it per build configuration.
            ${SECURE_KEYS_COMMAND:-#{@command}} source --output "$SCRIPT_OUTPUT_FILE_0"#{' --redacted' if @redacted}
          SH
        end

        def add_source(project:, target:)
          absolute = Pathname.new(File.join(project_directory, @output)).expand_path
          return if target.source_build_phase.files_references.compact.any? { |ref| ref.real_path.expand_path == absolute }

          reference = project.files.find { |ref| ref.real_path.expand_path == absolute }
          reference ||= project.main_group.new_reference(absolute.relative_path_from(Pathname.new(project_directory).expand_path).to_s)
          target.source_build_phase.add_file_reference(reference, true)
        end

        def configure_settings(target:)
          target.build_configurations.each do |configuration|
            settings = configuration.build_settings
            environment = @environments[configuration.name]
            settings['SECURE_KEYS_ENV'] = environment if environment
            settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO' if @disable_sandboxing
            settings['OTHER_SWIFT_FLAGS'] = strict_flags(settings['OTHER_SWIFT_FLAGS']) if @strict
          end
        end

        # Append STRICT_FLAGS once, keeping existing flags (string or array form)
        def strict_flags(current)
          flags = Array(current).join(' ').strip
          flags = '$(inherited)' if flags.empty?
          flags.include?(STRICT_FLAGS) ? flags : "#{flags} #{STRICT_FLAGS}"
        end

        # The generated `SecureKeys` type would clash with the legacy framework module.
        # @return [Array<String>] the framework names that were unlinked
        def remove_legacy_frameworks(project:, target:)
          names = target.frameworks_build_phase.files_references.compact
                        .map { |reference| File.basename(reference.path.to_s) }
                        .grep(LEGACY_FRAMEWORK).uniq
          names.each { |name| unlink_framework(project:, target:, filename: name) }
          names
        end

        # Drops a framework from the target's link phase and its Embed Frameworks (copy files) phases,
        # its FRAMEWORK_SEARCH_PATHS entries, and its file reference once only groups still point at
        # it (another target may still link it). Embedding is Xcode's default for an XCFramework; a
        # left-over embed entry would fail the next build on a file that no longer exists.
        def unlink_framework(project:, target:, filename:)
          [target.frameworks_build_phase, *target.copy_files_build_phases].each do |phase|
            phase.files.to_a.each do |file|
              file.remove_from_project if File.basename(file.file_ref&.path.to_s) == filename
            end
          end

          project.files.select { |reference| File.basename(reference.path.to_s) == filename }.each do |reference|
            reference.remove_from_project if reference.referrers.all? { |owner| owner.isa == 'PBXGroup' }
          end

          target.build_configurations.each do |configuration|
            paths = configuration.build_settings['FRAMEWORK_SEARCH_PATHS']
            retained = Array(paths).reject { |path| File.basename(path.delete('"')) == filename }
            configuration.build_settings['FRAMEWORK_SEARCH_PATHS'] = retained if retained != Array(paths)
          end
        end

        def project_directory
          File.dirname(File.expand_path(@project_path))
        end
      end
    end
  end
end
