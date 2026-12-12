require_relative '../../../../infrastructure/environments/yaml_repository'
require_relative '../../logger'

module SecureKeys
  module Environment
    module Actions
      # Prints all configured environments and their settings to the console
      class List
        # Run the list action
        # @return [void]
        def run
          config = EnvironmentCatalog.new(repository: Config.new)
          separator = '-' * 70

          Core::Console::Logger.message(message: '')
          Core::Console::Logger.message(message: 'Configured environments:')
          Core::Console::Logger.message(message: separator)

          config.all.each do |env|
            print_environment(env:)
          end

          Core::Console::Logger.message(message: separator)
          exit(0)
        rescue Environment::Error => e
          Core::Console::Logger.error(message: e.message)
          exit(1)
        end

        private

        # Print the details of a single environment
        # @param env [EnvironmentConfig] The environment to display
        # @return [void]
        def print_environment(env:)
          Core::Console::Logger.message(message: '')
          Core::Console::Logger.important(message: "\t#{env.name}")
          Core::Console::Logger.message(message: "\t  Identifier : #{env.identifier}")
          Core::Console::Logger.message(message: "\t  Source     : #{env.source}")
          Core::Console::Logger.message(message: "\t  Delimiter  : #{env.delimiter}")
          Core::Console::Logger.message(message: "\t  Keys       : #{env.keys.join(', ')}")
          Core::Console::Logger.message(message: "\t  Output     : #{env.output}")
        end
      end
    end
  end
end
