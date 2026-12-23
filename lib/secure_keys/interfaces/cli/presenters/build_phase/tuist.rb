require 'json'

module SecureKeys
  module CLI
    module Presenters
      module BuildPhase
        # The phase for a Tuist Project.swift: the generated file for `sources`, a `.pre`
        # TargetScript, and the settings. Tuist adds only files that exist when it generates the
        # project, so `source phase --placeholder` writes one first. Tuist writes the paths as
        # given; Xcode resolves them from the project folder.
        module Tuist
          module_function

          # @param definition [Infrastructure::Generation::PhaseDefinition]
          # @return [String]
          def render(definition)
            lines = [
              '// In the app target of Project.swift (secure-keys source phase --format tuist).',
              '// Run `secure-keys source phase --placeholder` before every `tuist generate`, so the',
              '// generated file exists and Tuist adds it to the target.',
              '',
              '// sources: add the generated file',
              "#{string(definition.output)},",
              '',
              '// scripts: the phase that writes it, before the sources compile'
            ]
            lines.concat(script(definition))
            settings = settings(definition)
            lines.push('', '// settings', *settings) if settings
            "#{lines.join("\n")}\n"
          end

          def script(definition)
            lines = ['.pre(', '    script: """']
            definition.script.each_line { |line| lines << "    #{escape(line.chomp)}".rstrip }
            lines << '    """,'
            lines << "    name: #{string(definition.name)},"
            lines << "    inputPaths: #{array(definition.input_paths)}," unless definition.input_paths.empty?
            lines << "    outputPaths: #{array(definition.output_paths)},"
            lines << '    basedOnDependencyAnalysis: false'
            lines << '),'
          end

          # @return [Array<String>, nil] nil when the phase needs no settings
          def settings(definition)
            base = definition.base_settings
            configurations = definition.configuration_settings
            return if base.empty? && configurations.empty?

            lines = ['.settings(']
            lines << "    base: #{dictionary(base)}#{',' unless configurations.empty?}" unless base.empty?
            unless configurations.empty?
              lines << '    configurations: ['
              configurations.each do |name, settings|
                kind = name.casecmp('release').zero? ? 'release' : 'debug'
                lines << "        .#{kind}(name: #{string(name)}, settings: #{dictionary(settings)}),"
              end
              lines << '    ]'
            end
            lines << '),'
          end

          # Inside a multi-line string literal, only a backslash would change the script
          def escape(text)
            text.gsub('\\', '\\\\\\\\')
          end

          def string(text)
            JSON.generate(text)
          end

          def array(values)
            "[#{values.map { |value| string(value) }.join(', ')}]"
          end

          def dictionary(settings)
            "[#{settings.map { |key, value| "#{string(key)}: #{string(value)}" }.join(', ')}]"
          end
        end
      end
    end
  end
end
