require_relative '../../errors'
require 'open3'
require 'pathname'
require_relative '../generation/build_phase_installer'
require_relative '../generation/strict_flags'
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
      # legacy_path: the phase still has the PATH line `install` wrote up to 3.4, so a build started
      #   from Xcode runs macOS's /usr/bin/bundle (Ruby 2.6) for `bundle exec secure-keys`
      # configurations: every build configuration of the target
      # unsandboxed_configurations: configurations with ENABLE_USER_SCRIPT_SANDBOXING = NO
      # redacted: the phase runs `source --redacted`
      # strict_configurations: configurations whose OTHER_SWIFT_FLAGS have the --strict flags
      # inputs: the phase's input files, relative to the project folder
      TargetFacts = Data.define(
        :name,
        :phase_position,
        :phase_before,
        :output,
        :output_compiled,
        :output_ignored,
        :command,
        :sandboxed_configurations,
        :environments,
        :legacy_path,
        :configurations,
        :unsandboxed_configurations,
        :redacted,
        :strict_configurations,
        :inputs
      ) do
        def initialize(legacy_path: false, configurations: [], unsandboxed_configurations: [], redacted: false, strict_configurations: [], inputs: [], **)
          super
        end

        # :strict when every configuration has the --strict flags, else :redacted or :none
        def redaction
          return :strict if redacted && !configurations.empty? && (configurations - strict_configurations).empty?

          redacted ? :redacted : :none
        end
      end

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
          names = if target_name
                    raise SecureKeys::UsageError, "Target '#{target_name}' was not found in #{@project_path}" unless project.target?(target_name)

                    [target_name]
                  else
                    project.target_names.select { |name| project.script_phase(name, PHASE_NAME) }
                  end
          names.map { |name| facts(project, name) }
        end

        private

        def facts(project, name)
          generation = project.script_phase(name, PHASE_NAME)
          position = project.phase_index(name, PHASE_NAME)
          output = generation&.output
          TargetFacts.new(
            name:,
            phase_position: position,
            phase_before: position&.positive? ? project.phase_names(name).first : nil,
            output:,
            output_compiled: output ? project.compiled?(name, relative(output)) : false,
            output_ignored: output ? ignored?(output) : nil,
            command: command(project.resolved_setting(name, 'SECURE_KEYS_COMMAND'), generation&.script),
            sandboxed_configurations: project.resolved_setting(name, 'ENABLE_USER_SCRIPT_SANDBOXING').select { |_, value| value == 'YES' }.keys,
            environments: project.resolved_setting(name, 'SECURE_KEYS_ENV').reject { |_, value| value.to_s.empty? },
            # A whole line: the current line contains the old one as its last branch
            legacy_path: generation&.script.to_s.lines.map(&:strip).include?(Infrastructure::Generation::BuildPhaseInstaller::LEGACY_SCRIPT_PATH),
            configurations: (configurations = project.configurations(name)),
            # In the project's order of configurations
            unsandboxed_configurations: configurations & project.resolved_setting(name, 'ENABLE_USER_SCRIPT_SANDBOXING').select { |_, value| value == 'NO' }.keys,
            redacted: generation&.script.to_s.include?(' --redacted'),
            strict_configurations: configurations & project.resolved_setting(name, 'OTHER_SWIFT_FLAGS').select { |_, value| Infrastructure::Generation::StrictFlags.present?(value) }.keys,
            inputs: generation ? generation.input_paths.map { |path| path.sub(%r{\A\$\(SRCROOT\)/}, '') } : []
          )
        end

        # The output, relative to the project folder
        def relative(output)
          directory = Pathname.new(project_directory).expand_path
          directory.join(output).expand_path.relative_path_from(directory).to_s
        end

        # Files under .secure-keys/ are ignored by the .gitignore that generation writes there
        def ignored?(output)
          return true if output.start_with?("#{Infrastructure::Generation::KEYS_DIRECTORY}/")

          case @git.call(output, project_directory)
          when 0 then true
          when 1 then false
          end
        end

        # The SECURE_KEYS_COMMAND build setting, else the variable, else the default written in the phase
        def command(setting, script)
          setting.values.compact.reject(&:empty?).first ||
            @variables['SECURE_KEYS_COMMAND'].then { |value| value.to_s.empty? ? nil : value } ||
            script.to_s[COMMAND_DEFAULT, :command] || Infrastructure::Generation::BuildPhaseInstaller::DEFAULT_COMMAND
        end

        def project_directory
          File.dirname(File.expand_path(@project_path))
        end
      end
    end
  end
end
