require_relative '../../errors'
require 'pathname'
require_relative 'build_phase_installer'
require_relative 'output_cleaner'
require_relative 'strict_flags'
require_relative 'xcode_project'

module SecureKeys
  module Infrastructure
    module Generation
      # Reverses BuildPhaseInstaller for one target. Removes only what is unambiguously
      # secure-keys': the generation phase, the generated file in Compile Sources (and its
      # file reference when no other target compiles it), SECURE_KEYS_ENV and the --strict
      # flags. ENABLE_USER_SCRIPT_SANDBOXING is left alone, because install doesn't record
      # whether it or the user set it. Running it again is safe. Works on both project
      # formats through XcodeProject.
      class BuildPhaseUninstaller
        # phase: whether the phase was removed
        # output: the generated file, relative to the project folder (nil when unknown)
        # source_removed: whether the file left Compile Sources
        # settings: build settings changed, as "Configuration: KEY"
        # sandboxing_disabled: configurations that still have ENABLE_USER_SCRIPT_SANDBOXING = NO
        # cleaned: whether the generated file was deleted (--clean)
        Result = Data.define(:phase, :output, :source_removed, :settings, :sandboxing_disabled, :cleaned) do
          def changed?
            phase || source_removed || !settings.empty? || cleaned
          end
        end

        STRICT_FLAGS = StrictFlags::FLAGS

        # @param output [String] generated file to look for when the phase is already gone
        # @param clean [Boolean] also delete the generated file
        # @param formatter [#call] formats an Xcode 27 project like Xcode (see Projects::XcodebuildFormatter)
        def initialize(project_path:, target_name:, output: SourceFile::DEFAULT_PATH, clean: false, formatter: Projects::XcodebuildFormatter)
          @project_path = project_path
          @target_name = target_name
          @output = output
          @clean = clean
          @formatter = formatter
        end

        # @return [Result]
        # @raise [SecureKeys::UsageError] when the target does not exist
        def uninstall
          project = XcodeProject.open(@project_path, formatter: @formatter)
          raise SecureKeys::UsageError, "Target '#{@target_name}' was not found in #{@project_path}" unless project.target?(@target_name)

          phase = project.script_phase(@target_name, BuildPhaseInstaller::PHASE_NAME)
          output = phase&.output || @output
          project.remove_script_phase(@target_name, BuildPhaseInstaller::PHASE_NAME)

          source_removed = project.remove_compiled_file(@target_name, relative(output))
          settings = remove_settings(project)
          project.save

          Result.new(
            phase: !phase.nil?,
            output:,
            source_removed:,
            settings:,
            sandboxing_disabled: project.target_setting(@target_name, 'ENABLE_USER_SCRIPT_SANDBOXING').select { |_, value| value == 'NO' }.keys,
            cleaned: @clean && OutputCleaner.new(directory: project_directory).delete(output)
          )
        end

        private

        # @return [Array<String>] "Configuration: KEY" for each setting removed or changed
        def remove_settings(project)
          changed = Hash.new { |hash, configuration| hash[configuration] = [] }
          project.update_target_setting(@target_name, 'SECURE_KEYS_ENV') do |configuration, value|
            changed[configuration] << 'SECURE_KEYS_ENV' unless value.nil?
            nil
          end
          project.update_target_setting(@target_name, 'OTHER_SWIFT_FLAGS') do |configuration, value|
            changed[configuration] << 'OTHER_SWIFT_FLAGS' if StrictFlags.present?(value)
            StrictFlags.remove(value)
          end
          project.configurations(@target_name).flat_map { |configuration| changed[configuration].map { |key| "#{configuration}: #{key}" } }
        end

        # The output, relative to the project folder
        def relative(output)
          directory = Pathname.new(project_directory).expand_path
          directory.join(output).expand_path.relative_path_from(directory).to_s
        end

        def project_directory
          File.dirname(File.expand_path(@project_path))
        end
      end
    end
  end
end
