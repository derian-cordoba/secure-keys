require 'json'

module SecureKeys
  module CLI
    module Presenters
      module BuildPhase
        # The phase for an XcodeGen project.yml: the target's preBuildScripts, sources and
        # settings. `optional: true` adds the generated file before it exists; the phase writes it
        # before anything compiles.
        module XcodeGen
          module_function

          # @param definition [Infrastructure::Generation::PhaseDefinition]
          # @param target [String] the app target's name
          # @return [String]
          def render(definition, target:)
            lines = ['# In project.yml (secure-keys source phase --format xcodegen)', 'targets:', "  #{key(target)}:"]
            lines << '    sources:'
            lines << "      - path: #{string(definition.output)}"
            lines << '        optional: true'
            lines.concat(script(definition))
            lines.concat(settings(definition))
            "#{lines.join("\n")}\n"
          end

          def script(definition)
            lines = ['    preBuildScripts:', "      - name: #{string(definition.name)}", '        basedOnDependencyAnalysis: false']
            unless definition.input_paths.empty?
              lines << '        inputFiles:'
              definition.input_paths.each { |path| lines << "          - #{string("$(SRCROOT)/#{path}")}" }
            end
            lines << '        outputFiles:'
            definition.output_paths.each { |path| lines << "          - #{string("$(SRCROOT)/#{path}")}" }
            lines << '        script: |'
            definition.script.each_line { |line| lines << "          #{line.chomp}".rstrip }
            lines
          end

          def settings(definition)
            base = definition.base_settings
            configurations = definition.configuration_settings
            return [] if base.empty? && configurations.empty?

            lines = ['    settings:']
            unless base.empty?
              lines << '      base:'
              base.each { |name, value| lines << "        #{name}: #{string(value)}" }
            end
            unless configurations.empty?
              lines << '      configs:'
              configurations.each do |configuration, values|
                lines << "        #{key(configuration)}:"
                values.each { |name, value| lines << "          #{name}: #{string(value)}" }
              end
            end
            lines
          end

          # Quoted, so "$(SRCROOT)", "[secure-keys] …", "NO" and flags stay strings
          def string(text)
            JSON.generate(text)
          end

          def key(text)
            text.match?(/\A[A-Za-z0-9_.-]+\z/) ? text : JSON.generate(text)
          end
        end
      end
    end
  end
end
