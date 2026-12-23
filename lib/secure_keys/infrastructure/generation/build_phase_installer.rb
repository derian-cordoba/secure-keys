require_relative '../../errors'
require_relative '../../support/logger'
require 'pathname'
require_relative '../analytics/id_map'
require_relative 'paths'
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
        PHASE_NAME = '[secure-keys] Generate secrets'.freeze
        CONFIG_FILE = '.secure-keys.yml'.freeze
        DEFAULT_COMMAND = 'secure-keys'.freeze
        STRICT_FLAGS = StrictFlags::FLAGS

        # Other files the phase writes. Xcode's user script sandbox (on by default) lets a phase
        # create only the files it declares as outputs; SCRIPT_OUTPUT_FILE_0 stays the generated file.
        IGNORE_OUTPUT = "$(SRCROOT)/#{KEYS_DIRECTORY}/.gitignore".freeze
        ANALYTICS_OUTPUT = "$(SRCROOT)/#{Analytics::IdMap::DEFAULT_PATH}".freeze

        # The generated `SecureKeys` type would clash with the legacy framework module
        LEGACY_FRAMEWORK = /\ASecureKeys(?:-.+)?\.xcframework\z/

        # Xcode does not load the user's shell profile, so make common Ruby version
        # managers and Homebrew visible to the script.
        PHASE_PATH_ENTRIES = %w[
          $HOME/.rbenv/shims $HOME/.asdf/shims $HOME/.local/share/mise/shims /opt/homebrew/bin /usr/local/bin
        ].freeze

        # They go first when the only Ruby the phase would find is macOS's own (/usr/bin/ruby, Ruby
        # 2.6, which can't run secure-keys) or none: that is a build started from Xcode, whose PATH
        # puts /usr/bin first, so `bundle exec secure-keys` would otherwise run /usr/bin/bundle. When
        # the caller already chose a Ruby (fastlane, CI, xcodebuild from a shell), they go last, so
        # that Ruby keeps precedence. One line, so both project formats store it the same way.
        SCRIPT_PATH = [
          'case "$(command -v ruby)" in',
          "\"\"|/usr/bin/ruby) export PATH=\"#{PHASE_PATH_ENTRIES.join(':')}:$PATH\" ;;",
          "*) export PATH=\"$PATH:#{PHASE_PATH_ENTRIES.join(':')}\" ;;",
          'esac'
        ].join(' ').freeze

        # What `install` wrote up to 3.4: the entries always last, so a build from Xcode ran macOS's
        # /usr/bin/bundle. doctor asks to install the phase again when it finds this line.
        LEGACY_SCRIPT_PATH = "export PATH=\"$PATH:#{PHASE_PATH_ENTRIES.join(':')}\"".freeze

        # @param project_path [String] path to the .xcodeproj
        # @param target_name [String] app target that compiles the secrets
        # @param output [String] generated file path, relative to the project directory
        # @param command [String] command used to run secure-keys inside the phase
        # @param environments [Hash{String => String}] build configuration => environment name
        # @param disable_sandboxing [Boolean] turn off ENABLE_USER_SCRIPT_SANDBOXING for the target
        # @param redacted [Boolean] generate `SecureKeys.Secret` values (`source --redacted`)
        # @param strict [Boolean] add STRICT_FLAGS to OTHER_SWIFT_FLAGS
        # @param analytics [Boolean] analytics is on in .secure-keys.yml, so the phase writes the ID map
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
            name: PHASE_NAME,
            script:,
            input_paths:,
            output_paths: ["$(SRCROOT)/#{@output}", IGNORE_OUTPUT, (ANALYTICS_OUTPUT if @analytics)].compact
          )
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
