require_relative '../../errors'
require 'open3'
require 'pathname'
require 'xcodeproj'
require_relative '../generation/build_phase_installer'
require_relative '../generation/xcode_project'

module SecureKeys
  module Infrastructure
    module Diagnostics
      # What `secure-keys doctor` needs to know about one target that has the generation phase.
      # phase_position: index among the target's build phases (0 = first)
      # phase_before: name of the first build phase when the generation phase isn't it
      # output: generated file, relative to the project folder
      # output_compiled: whether that file is in Compile Sources
      # output_ignored: true / false from git, nil outside a git repository
      # command: what the phase runs (SECURE_KEYS_COMMAND build setting or variable, else the installed default)
      # sandboxed_configurations: configurations with ENABLE_USER_SCRIPT_SANDBOXING = YES
      # environments: configuration => SECURE_KEYS_ENV
      TargetFacts = Data.define(
        :name,
        :phase_position,
        :phase_before,
        :output,
        :output_compiled,
        :output_ignored,
        :command,
        :sandboxed_configurations,
        :environments
      )

      # Reads (never edits) an Xcode project to describe its secure-keys integration.
      class ProjectInspector
        PHASE_NAME = Infrastructure::Generation::BuildPhaseInstaller::PHASE_NAME
        COMMAND_DEFAULT = /\$\{SECURE_KEYS_COMMAND:-(?<command>[^}]+)\}/

        # @param git [#call] runs `git check-ignore` for a path, returns the exit status
        def initialize(project_path:, variables: ENV, git: nil)
          @project_path = project_path
          @variables = variables
          @git = git || lambda { |path, directory|
            _, status = Open3.capture2e('git', 'check-ignore', '-q', path, chdir: directory)
            status.exitstatus
          }
        end

        # @param target_name [String, nil] one target, or nil for every target that has the phase
        # @return [Array<TargetFacts>]
        # @raise [SecureKeys::UsageError] when +target_name+ is not in the project
        def targets(target_name: nil)
          project = Generation::XcodeProject.open(@project_path)
          candidates = if target_name
                         [project.targets.find { |target| target.name == target_name } ||
                           raise(SecureKeys::UsageError, "Target '#{target_name}' was not found in #{@project_path}")]
                       else
                         project.targets.select { |target| phase(target) }
                       end
          candidates.map { |target| facts(target) }
        end

        private

        def phase(target)
          target.shell_script_build_phases.find { |candidate| candidate.name == PHASE_NAME }
        end

        def facts(target)
          generation = phase(target)
          output = output_path(generation)
          TargetFacts.new(
            name: target.name,
            phase_position: generation && target.build_phases.index(generation),
            phase_before: generation && target.build_phases.first != generation ? target.build_phases.first.display_name : nil,
            output:,
            output_compiled: output ? compiled?(target, output) : false,
            output_ignored: output ? ignored?(output) : nil,
            command: command(target, generation),
            sandboxed_configurations: setting(target, 'ENABLE_USER_SCRIPT_SANDBOXING').select { |_, value| value == 'YES' }.keys,
            environments: setting(target, 'SECURE_KEYS_ENV').reject { |_, value| value.to_s.empty? }
          )
        end

        def output_path(generation)
          path = generation&.output_paths&.first
          path&.sub(%r{\A\$\(SRCROOT\)/}, '')
        end

        def compiled?(target, output)
          absolute = Pathname.new(File.join(project_directory, output)).expand_path
          target.source_build_phase.files_references.compact.any? do |reference|
            reference.real_path.expand_path == absolute
          rescue StandardError
            false
          end
        end

        # Files under .secure-keys/ are ignored by the .gitignore that generation writes there
        def ignored?(output)
          return true if output.start_with?("#{Infrastructure::Generation::KEYS_DIRECTORY}/")

          case @git.call(output, project_directory)
          when 0 then true
          when 1 then false
          end
        end

        def command(target, generation)
          configured = setting(target, 'SECURE_KEYS_COMMAND').values.compact.reject(&:empty?).first
          configured || @variables['SECURE_KEYS_COMMAND'].then { |value| value.to_s.empty? ? nil : value } ||
            generation&.shell_script.to_s[COMMAND_DEFAULT, :command] || Infrastructure::Generation::BuildPhaseInstaller::DEFAULT_COMMAND
        end

        # @return [Hash{String => String}] configuration name => value, project settings included
        def setting(target, key)
          target.resolved_build_setting(key).transform_values { |value| Array(value).join(' ') }
        rescue StandardError
          {}
        end

        def project_directory
          File.dirname(File.expand_path(@project_path))
        end
      end
    end
  end
end
