module SecureKeys
  module Environment
    class Error < StandardError; end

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
      rescue UnknownEnvironment => e
        raise Error, "#{e.message}\nAvailable environments: #{@repository.environment_names.join(', ')}"
      end

      private

      def require_config
        return if @repository.exists?

        raise Error, "#{@repository.path} not found — run 'secure-keys env init' to create it"
      end
    end

    class UnknownEnvironment < Error; end
  end
end
