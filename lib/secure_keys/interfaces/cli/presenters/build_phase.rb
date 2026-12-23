require 'json'
require_relative 'build_phase/tuist'
require_relative 'build_phase/xcodegen'

module SecureKeys
  module CLI
    module Presenters
      # Prints a PhaseDefinition for `secure-keys source phase`: the bare script, JSON for other
      # tools, or a snippet to paste into a Tuist Project.swift or an XcodeGen project.yml. Paths
      # stay relative to the project folder, as both generators expect.
      module BuildPhase
        FORMATS = %w[script json tuist xcodegen].freeze

        module_function

        # @param definition [Infrastructure::Generation::PhaseDefinition]
        # @param format [String] one of FORMATS
        # @param target [String, nil] the target's name, for the XcodeGen snippet
        # @return [String]
        def render(definition, format:, target: nil)
          case format
          when 'script' then definition.script
          when 'json' then "#{JSON.pretty_generate(json(definition))}\n"
          when 'tuist' then Tuist.render(definition)
          when 'xcodegen' then XcodeGen.render(definition, target: target || 'MyApp')
          else raise ArgumentError, "Unknown format #{format.inspect}"
          end
        end

        def json(definition)
          {
            name: definition.name,
            script: definition.script,
            input_paths: definition.input_paths,
            output_paths: definition.output_paths,
            based_on_dependency_analysis: false,
            compiled_file: definition.output,
            settings: { base: definition.base_settings, configurations: definition.configuration_settings }
          }
        end
      end
    end
  end
end
