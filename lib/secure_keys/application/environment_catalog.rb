require_relative '../domain/environments/errors'

module SecureKeys
  module Application
    class EnvironmentCatalog
      def initialize(repository:)
        @repository = repository
      end

      def all
        require_config
        @repository.environments.values
      end

      def fetch(name:)
        require_config
        @repository.get(name:)
      rescue Domain::Environments::UnknownEnvironment => e
        raise Domain::Environments::ConfigurationError, "#{e.message}\nAvailable environments: #{@repository.environment_names.join(', ')}"
      end

      private

      def require_config
        return if @repository.exists?

        raise Domain::Environments::ConfigurationError, "#{@repository.path} not found — run 'secure-keys env init' to create it"
      end
    end
  end
end
