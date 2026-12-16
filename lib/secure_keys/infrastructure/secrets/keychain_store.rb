require_relative 'security_framework'

module SecureKeys
  module Infrastructure
    # Read/write access to generic passwords in the Keychain, for `secure-keys keys` and
    # `secure-keys doctor`. Values travel through Security.framework (see SecurityFramework),
    # never through a process argument list.
    class KeychainStore
      # @param framework [#read, #exist?, #write, #delete]
      def initialize(framework: SecurityFramework.new)
        @framework = framework
      end

      # @return [String, nil]
      def fetch(service:, account:)
        @framework.read(service:, account:)
      end

      def exist?(service:, account:)
        @framework.exist?(service:, account:)
      end

      def write(service:, account:, value:)
        @framework.write(service:, account:, value:)
      end

      # @return [Boolean] false when there was nothing to delete
      def delete(service:, account:)
        @framework.delete(service:, account:)
      end
    end
  end
end
