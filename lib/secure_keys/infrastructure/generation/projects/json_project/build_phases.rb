require_relative '../../../../errors'
require_relative '../script_phase'

module SecureKeys
  module Infrastructure
    module Generation
      module Projects
        class JSONProject
          # One target's `build-phases`: the ordered list of its phases, built-in ones as strings
          # ("compile-sources") and others as objects (`kind: script`). A target without the list
          # has no build phases at all.
          class BuildPhases
            # Xcodeproj's display names, so `doctor` says the same thing for both formats
            DISPLAY_NAMES = {
              'compile-sources' => 'Sources',
              'frameworks' => 'Frameworks',
              'resources' => 'Resources',
              'headers' => 'Headers'
            }.freeze

            # The script phase keys secure-keys writes; any other key of an existing phase is kept
            SCRIPT_KEYS = %w[kind name log-environment-variables input-paths output-paths run-on-every-build shell script].freeze

            # @param target [Hash] the target in the document
            # @param project_name [String] for error messages
            def initialize(target, project_name:)
              @target = target
              @project_name = project_name
            end

            # @return [Array<String>] the phases, by Xcodeproj's display names
            def names
              list.map do |phase|
                next DISPLAY_NAMES.fetch(phase) { phase.to_s.split('-').map(&:capitalize).join(' ') } if phase.is_a?(String)

                phase['name'] || phase['kind'].to_s.capitalize
              end
            end

            # @return [ScriptPhase, nil]
            def script(name)
              phase = find(name)
              phase && ScriptPhase.new(
                name:,
                # Xcode stores the script one entry per line
                script: phase['script'].is_a?(Array) ? phase['script'].join("\n") : phase['script'].to_s,
                input_paths: Array(phase['input-paths']),
                output_paths: Array(phase['output-paths'])
              )
            end

            # @return [Integer, nil]
            def index(name)
              phase = find(name)
              phase && list.index { |candidate| candidate.equal?(phase) }
            end

            # Adds or replaces the script phase, as the first phase
            # @raise [SecureKeys::UsageError] when the target has no build-phases list
            def put_first(script_phase)
              phases = @target['build-phases']
              raise SecureKeys::UsageError, "Target '#{@target['name']}' has no build phases in #{@project_name}" unless phases.is_a?(Array)

              existing = find(script_phase.name)
              phases.delete(existing)
              phases.unshift(serialize(script_phase).merge(existing.to_h.except(*SCRIPT_KEYS)))
            end

            # @return [Boolean] whether a phase was removed
            def remove(name)
              phase = find(name)
              phase ? !list.delete(phase).nil? : false
            end

            private

            def list
              Array(@target['build-phases'])
            end

            def find(name)
              list.find { |phase| phase.is_a?(Hash) && phase['kind'] == 'script' && phase['name'] == name }
            end

            # In the key order Xcode writes. Runs on every build, without logging the environment.
            def serialize(script_phase)
              phase = { 'kind' => 'script', 'name' => script_phase.name }
              phase['input-paths'] = script_phase.input_paths unless script_phase.input_paths.empty?
              phase['output-paths'] = script_phase.output_paths
              phase['run-on-every-build'] = true
              phase['shell'] = '/bin/sh'
              phase['script'] = script_phase.script.split("\n", -1)
              phase
            end
          end
        end
      end
    end
  end
end
