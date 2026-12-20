require_relative '../../errors'
require 'fileutils'
require 'pathname'
require 'xcodeproj'
require_relative 'build_phase_installer'
require_relative 'xcode_project'

module SecureKeys
  module Infrastructure
    module Generation
      # Reverses BuildPhaseInstaller for one target. Removes only what is unambiguously
      # secure-keys': the generation phase, the generated file in Compile Sources (and its
      # file reference when no other target compiles it), SECURE_KEYS_ENV and the --strict
      # flags. ENABLE_USER_SCRIPT_SANDBOXING is left alone, because install doesn't record
      # whether it or the user set it. Running it again is safe.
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

        STRICT_FLAGS = BuildPhaseInstaller::STRICT_FLAGS

        # @param output [String] generated file to look for when the phase is already gone
        # @param clean [Boolean] also delete the generated file
        def initialize(project_path:, target_name:, output: SourceFile::DEFAULT_PATH, clean: false)
          @project_path = project_path
          @target_name = target_name
          @output = output
          @clean = clean
        end

        # @return [Result]
        # @raise [SecureKeys::UsageError] when the target does not exist
        def uninstall
          project = XcodeProject.open(@project_path)
          target = project.targets.find { |candidate| candidate.name == @target_name }
          raise SecureKeys::UsageError, "Target '#{@target_name}' was not found in #{@project_path}" unless target

          phase = target.shell_script_build_phases.find { |candidate| candidate.name == BuildPhaseInstaller::PHASE_NAME }
          output = phase_output(phase) || @output
          phase&.remove_from_project

          source_removed = remove_source(project:, target:, output:)
          settings = remove_settings(target:)
          project.save

          Result.new(
            phase: !phase.nil?,
            output:,
            source_removed:,
            settings:,
            sandboxing_disabled: target.build_configurations.select { |configuration| configuration.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] == 'NO' }.map(&:name),
            cleaned: @clean && delete_output(output)
          )
        end

        private

        def phase_output(phase)
          return unless phase

          phase.output_paths.first&.sub(%r{\A\$\(SRCROOT\)/}, '')
        end

        def absolute(output)
          Pathname.new(File.join(project_directory, output)).expand_path
        end

        # Drop the file from this target's Compile Sources, and its reference once nothing compiles it
        def remove_source(project:, target:, output:)
          path = absolute(output)
          matches = ->(reference) { reference && real_path(reference) == path }

          build_files = target.source_build_phase.files.select { |build_file| matches.call(build_file.file_ref) }
          build_files.each { |build_file| target.source_build_phase.remove_build_file(build_file) }

          project.files.select { |reference| matches.call(reference) }.each do |reference|
            reference.remove_from_project unless compiled_elsewhere?(project:, reference:)
          end
          !build_files.empty?
        end

        # PBXFileReference#build_files forgets the remaining build files once one is removed,
        # so ask every target's build phases instead
        def compiled_elsewhere?(project:, reference:)
          project.targets.flat_map(&:build_phases).flat_map(&:files).any? { |build_file| build_file.file_ref.equal?(reference) }
        end

        def real_path(reference)
          reference.real_path.expand_path
        rescue StandardError
          nil
        end

        # @return [Array<String>] "Configuration: KEY" for each setting removed or changed
        def remove_settings(target:)
          target.build_configurations.flat_map do |configuration|
            settings = configuration.build_settings
            changed = []
            changed << 'SECURE_KEYS_ENV' if settings.delete('SECURE_KEYS_ENV')
            changed << 'OTHER_SWIFT_FLAGS' if remove_strict_flags(settings)
            changed.map { |key| "#{configuration.name}: #{key}" }
          end
        end

        # Undo BuildPhaseInstaller#strict_flags: drop the flags, and the setting when only
        # the "$(inherited)" that install added is left
        def remove_strict_flags(settings)
          flags = Array(settings['OTHER_SWIFT_FLAGS']).join(' ')
          return false unless flags.include?(STRICT_FLAGS)

          remaining = flags.sub(STRICT_FLAGS, '').split.join(' ')
          if remaining.empty? || remaining == '$(inherited)'
            settings.delete('OTHER_SWIFT_FLAGS')
          else
            settings['OTHER_SWIFT_FLAGS'] = remaining
          end
          true
        end

        # Deletes the generated file and the folders above it that become empty, up to the project
        # folder, then .secure-keys/ itself when only the .gitignore that generation wrote is left
        def delete_output(output)
          path = absolute(output)
          return false unless path.file?

          path.delete
          root = Pathname.new(project_directory).expand_path
          directory = path.dirname
          while directory.to_s.start_with?("#{root}/") && directory.empty?
            directory.rmdir
            directory = directory.dirname
          end
          remove_keys_directory(root.join(KEYS_DIRECTORY))
          true
        end

        def remove_keys_directory(keys)
          ignore = keys.join('.gitignore')
          return unless keys.directory? && keys.children == [ignore] && ignore.read == "*\n"

          FileUtils.rm_rf(keys)
        end

        def project_directory
          File.dirname(File.expand_path(@project_path))
        end
      end
    end
  end
end
