require 'pathname'
require 'xcodeproj'
require_relative 'script_phase'

module SecureKeys
  module Infrastructure
    module Generation
      module Projects
        # A project.pbxproj, read and edited with the xcodeproj gem.
        class PbxprojProject
          # @param project [Xcodeproj::Project]
          def initialize(project)
            @project = project
            @directory = Pathname.new(project.path).dirname.expand_path
          end

          # @return [Array<String>]
          def target_names
            @project.targets.map(&:name)
          end

          def target?(name)
            !target(name).nil?
          end

          # @return [Array<String>] the target's build configurations
          def configurations(name)
            target(name).build_configurations.map(&:name)
          end

          # MARK: Build phases

          # @return [ScriptPhase, nil]
          def script_phase(name, phase_name)
            phase = shell_phase(name, phase_name)
            phase && ScriptPhase.new(name: phase.name, script: phase.shell_script.to_s, input_paths: phase.input_paths.to_a, output_paths: phase.output_paths.to_a)
          end

          # @return [Integer, nil] the phase's position among the target's build phases
          def phase_index(name, phase_name)
            phase = shell_phase(name, phase_name)
            phase && target(name).build_phases.index(phase)
          end

          # @return [Array<String>]
          def phase_names(name)
            target(name).build_phases.map(&:display_name)
          end

          # Adds or updates the phase, as the target's first phase
          def put_script_phase_first(name, script_phase)
            target = target(name)
            phase = shell_phase(name, script_phase.name) || target.new_shell_script_build_phase(script_phase.name)
            phase.shell_path = '/bin/sh'
            phase.shell_script = script_phase.script
            phase.input_paths = script_phase.input_paths
            phase.output_paths = script_phase.output_paths
            # Secrets live in the Keychain or the environment, which Xcode cannot track
            phase.always_out_of_date = '1'
            phase.show_env_vars_in_log = '0'

            target.build_phases.delete(phase)
            target.build_phases.unshift(phase)
          end

          # @return [Boolean] whether a phase was removed
          def remove_script_phase(name, phase_name)
            phase = shell_phase(name, phase_name)
            phase&.remove_from_project
            !phase.nil?
          end

          # MARK: Compile Sources

          def compiled?(name, path)
            absolute = absolute(path)
            target(name).source_build_phase.files_references.compact.any? { |reference| real_path(reference) == absolute }
          end

          # Adds the file to Compile Sources, reusing its file reference when there is one
          def add_compiled_file(name, path)
            absolute = absolute(path)
            reference = @project.files.find { |candidate| real_path(candidate) == absolute }
            reference ||= @project.main_group.new_reference(absolute.relative_path_from(@directory).to_s)
            target(name).source_build_phase.add_file_reference(reference, true)
          end

          # Drops the file from the target's Compile Sources, and its reference once nothing compiles it
          # @return [Boolean] whether the target compiled it
          def remove_compiled_file(name, path)
            absolute = absolute(path)
            matches = ->(reference) { reference && real_path(reference) == absolute }
            phase = target(name).source_build_phase
            build_files = phase.files.select { |build_file| matches.call(build_file.file_ref) }
            build_files.each { |build_file| phase.remove_build_file(build_file) }

            @project.files.select { |reference| matches.call(reference) }.each do |reference|
              reference.remove_from_project unless compiled_elsewhere?(reference)
            end
            !build_files.empty?
          end

          # Drops matching frameworks from the target's link and Embed Frameworks (copy files) phases,
          # their FRAMEWORK_SEARCH_PATHS entries, and their file references once only groups still
          # point at them (another target may still link them). A left-over embed entry would fail
          # the next build on a file that no longer exists.
          # @return [Array<String>] the framework names that were unlinked
          def unlink_frameworks(name, pattern)
            target = target(name)
            names = target.frameworks_build_phase.files_references.compact.map { |reference| File.basename(reference.path.to_s) }.grep(pattern).uniq
            names.each { |filename| unlink_framework(target, filename) }
            names
          end

          # MARK: Build settings

          # @return [Hash{String => String}] configuration => the target's own value (an array is joined)
          def target_setting(name, key)
            target(name).build_configurations.to_h { |configuration| [configuration.name, joined(configuration.build_settings[key])] }.compact
          end

          # @return [Hash{String => String}] configuration => value, project settings and xcconfig files included
          def resolved_setting(name, key)
            target(name).resolved_build_setting(key).transform_values { |value| joined(value) }.compact
          rescue StandardError
            {}
          end

          # Rewrites a target setting per configuration. The block gets each configuration and its
          # current value and returns the new one (nil removes it).
          def update_target_setting(name, key)
            target(name).build_configurations.each do |configuration|
              settings = configuration.build_settings
              value = yield(configuration.name, settings[key])
              next if value == settings[key]

              value.nil? ? settings.delete(key) : settings[key] = value
            end
          end

          # @return [Symbol] :saved
          def save
            @project.save
            :saved
          end

          private

          def target(name)
            @project.targets.find { |candidate| candidate.name == name }
          end

          def shell_phase(name, phase_name)
            target(name).shell_script_build_phases.find { |candidate| candidate.name == phase_name }
          end

          def absolute(path)
            @directory.join(path).expand_path
          end

          def real_path(reference)
            reference.real_path.expand_path
          rescue StandardError
            nil
          end

          # PBXFileReference#build_files forgets the remaining build files once one is removed,
          # so ask every target's build phases instead
          def compiled_elsewhere?(reference)
            @project.targets.flat_map(&:build_phases).flat_map(&:files).any? { |build_file| build_file.file_ref.equal?(reference) }
          end

          def unlink_framework(target, filename)
            [target.frameworks_build_phase, *target.copy_files_build_phases].each do |phase|
              phase.files.to_a.each { |file| file.remove_from_project if File.basename(file.file_ref&.path.to_s) == filename }
            end

            @project.files.select { |reference| File.basename(reference.path.to_s) == filename }.each do |reference|
              reference.remove_from_project if reference.referrers.all? { |owner| owner.isa == 'PBXGroup' }
            end

            target.build_configurations.each do |configuration|
              paths = configuration.build_settings['FRAMEWORK_SEARCH_PATHS']
              retained = Array(paths).reject { |path| File.basename(path.delete('"')) == filename }
              configuration.build_settings['FRAMEWORK_SEARCH_PATHS'] = retained if retained != Array(paths)
            end
          end

          def joined(value)
            value.is_a?(Array) ? value.join(' ') : value
          end
        end
      end
    end
  end
end
