require_relative '../../../../domain/environments/comparison'

require_relative '../../../../infrastructure/environments/yaml_repository'
require_relative '../../logger'

module SecureKeys
  module Environment
    module Actions
      # Compares two configured environments and prints their differences
      class Diff
        # @param name_a [String] The first environment name
        # @param name_b [String] The second environment name
        def initialize(name_a:, name_b:)
          @name_a = name_a
          @name_b = name_b
        end

        # Run the diff action
        # @return [void]
        def run
          config = EnvironmentCatalog.new(repository: Config.new)
          env_a = config.fetch(name: @name_a)
          env_b = config.fetch(name: @name_b)

          print_diff(env_a:, env_b:)
          exit(0)
        rescue Environment::Error => e
          Core::Console::Logger.error(message: e.message)
          exit(1)
        end

        private

        # Print a side-by-side diff of two environment configurations
        # @param env_a [EnvironmentConfig] The first environment
        # @param env_b [EnvironmentConfig] The second environment
        # @return [void]
        def print_diff(env_a:, env_b:)
          separator = '-' * 70

          Core::Console::Logger.message(message: '')
          Core::Console::Logger.message(message: "Comparing: #{env_a.name} → #{env_b.name}")
          Core::Console::Logger.message(message: separator)

          comparison = Comparison.between(left: env_a, right: env_b)
          print_config_diff(
            env_a:,
            env_b:,
            comparison:
          )
          print_key_diff(
            env_a:,
            env_b:,
            comparison:
          )

          Core::Console::Logger.message(message: separator)
        end

        # Print configuration field differences (identifier, source, delimiter, output)
        # @param env_a [EnvironmentConfig] The first environment
        # @param env_b [EnvironmentConfig] The second environment
        # @return [void]
        def print_config_diff(
          env_a:,
          env_b:,
          comparison:
        )
          if comparison.changed.empty?
            Core::Console::Logger.success(message: "\tConfiguration: identical")
          else
            Core::Console::Logger.message(message: "\tConfiguration differences:")
            comparison.changed.each do |field|
              Core::Console::Logger.warning(message: "\t  #{field}:")
              Core::Console::Logger.message(message: "\t    #{env_a.name}: #{env_a.send(field)}")
              Core::Console::Logger.message(message: "\t    #{env_b.name}: #{env_b.send(field)}")
            end
          end

          Core::Console::Logger.message(message: '')
        end

        # Print key list differences (only in a, only in b, shared)
        # @param env_a [EnvironmentConfig] The first environment
        # @param env_b [EnvironmentConfig] The second environment
        # @return [void]
        def print_key_diff(
          env_a:,
          env_b:,
          comparison:
        )
          Core::Console::Logger.message(message: "\tKeys (#{env_a.name}: #{env_a.keys.length}, #{env_b.name}: #{env_b.keys.length}):")

          comparison.shared.each do |key|
            Core::Console::Logger.success(message: "\t\t✓ #{key}")
          end

          comparison.removed.each do |key|
            Core::Console::Logger.warning(message: "\t\t− #{key} (only in #{env_a.name})")
          end

          comparison.added.each do |key|
            Core::Console::Logger.important(message: "\t\t+ #{key} (only in #{env_b.name})")
          end
        end
      end
    end
  end
end
