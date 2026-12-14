require 'open3'
require_relative '../../domain/secrets/secret_name'
require_relative 'osx_keychain_loader'

module SecureKeys
  module Infrastructure
    # Read/write access to generic passwords in the login Keychain.
    #
    # Values are read and written through osx_keychain (Security.framework), so they never
    # appear in a process argument list. Existence checks and deletes use /usr/bin/security,
    # whose arguments are only the service and account names.
    class KeychainStore
      SECURITY = '/usr/bin/security'.freeze

      # `security` exits with errSecItemNotFound (44) when no item matches
      NOT_FOUND = 44

      # @param keychain [#[], #[]=] defaults to OSXKeychain, loaded lazily
      # @param command [#call] runs an argv, returns [output, exit status]
      def initialize(keychain: nil, command: nil)
        @keychain = keychain
        @command = command || lambda { |argv|
          output, status = Open3.capture2e(*argv)
          [output, status.exitstatus]
        }
      end

      def fetch(service:, account:)
        keychain[service, account]
      rescue Domain::SecretUnavailable
        raise
      rescue StandardError
        raise Domain::SecretUnavailable, "Couldn't read '#{service}' from the Keychain"
      end

      def exist?(service:, account:)
        _, status = @command.call([SECURITY, 'find-generic-password', '-s', service, '-a', account])
        return false if status == NOT_FOUND
        return true if status.zero?

        raise Domain::SecretUnavailable, "Couldn't look up '#{service}' in the Keychain (security exited with #{status})"
      end

      def write(service:, account:, value:)
        keychain[service, account] = value
      rescue Domain::SecretUnavailable
        raise
      rescue StandardError
        raise Domain::SecretUnavailable, "Couldn't write '#{service}' to the Keychain"
      end

      # @return [Boolean] false when there was nothing to delete
      def delete(service:, account:)
        _, status = @command.call([SECURITY, 'delete-generic-password', '-s', service, '-a', account])
        return false if status == NOT_FOUND
        return true if status.zero?

        raise Domain::SecretUnavailable, "Couldn't delete '#{service}' from the Keychain (security exited with #{status})"
      end

      private

      def keychain
        @keychain ||= OSXKeychainLoader.new.load
      end
    end
  end
end
