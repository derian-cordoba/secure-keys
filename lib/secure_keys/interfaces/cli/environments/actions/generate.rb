require_relative '../../../../infrastructure/environments/artifact_store'
require_relative '../../../../infrastructure/environments/yaml_repository'
require_relative '../generate/handler'
require_relative '../../generation/handler'
require_relative '../../logger'
require_relative '../../../../bootstrap/generator'

module SecureKeys
  module Environment
    module Actions
      # Generates a SecureKeys.xcframework for one or all configured environments.
      class Generate
        # Run the generate action
        # @return [void]
        def run
          config = EnvironmentCatalog.new(repository: Config.new)

          if all?
            generate_all(config:)
          else
            generate_one(config:)
          end
          exit(0)
        rescue Environment::Error => e
          Core::Console::Logger.error(message: e.message)
          exit(1)
        end

        private

        # Returns true when --all was passed
        # @return [Boolean]
        def all?
          Console::Argument::Generate::Handler.fetch(key: :all, default: false)
        end

        # Returns the environment name provided as a positional argument
        # @return [String, nil]
        def environment_name
          Console::Argument::Generate::Handler.fetch(key: :name)
        end

        # Generate for a single named environment
        # @param config [Config] The loaded environment configuration
        # @return [void]
        def generate_one(config:)
          name = environment_name

          unless name
            Core::Console::Logger.error(message: "Environment name is required — run 'secure-keys env generate <name>'")
            Core::Console::Logger.message(message: "Available environments: #{config.all.map(&:name).join(', ')}")
            exit(1)
          end

          env = config.fetch(name:)
          generate_environment(env:)
        end

        # Generate for every configured environment in order
        # @param config [Config] The loaded environment configuration
        # @return [void]
        def generate_all(config:)
          Core::Console::Logger.important(message: "Generating all environments: #{config.all.map(&:name).join(', ')}")

          config.all.each do |env|
            generate_environment(env:)
          end
        end

        # Generate the xcframework for a single environment config.
        # The core generator is run inside a temporary directory so that its
        # pre_actions (rm -rf .secure-keys) cannot delete outputs from previously
        # generated environments. The xcframework is then moved to the configured
        # env.output path under the original project directory.
        # @param env [EnvironmentConfig] The environment to generate
        # @return [void]
        def generate_environment(env:)
          Core::Console::Logger.important(message: "Generating environment: #{env.name}")
          Core::Console::Logger.message(message: "\tIdentifier : #{env.identifier}")
          Core::Console::Logger.message(message: "\tSource     : #{env.source}")
          Core::Console::Logger.message(message: "\tKeys       : #{env.keys.join(', ')}")
          Core::Console::Logger.message(message: "\tOutput     : #{env.output}")

          ArtifactStore.new.build(output: env.output) do
            source = if env.ci_mode?
                       Core::Environment::CI.new(delimiter: env.delimiter)
                     else
                       Core::Environment::Keychain.new(identifier: env.identifier)
                     end

            Core::Generator.new(
              secrets_source: source,
              key_identifier: env.identifier,
              delimiter: env.delimiter
            ).generate
          end
        end
      end
    end
  end
end
