require 'securerandom'
require_relative '../../domain/errors'
require_relative '../secrets/security_framework'

module SecureKeys
  module Infrastructure
    module Analytics
      # The salt that turns secret names into opaque analytics IDs. It never goes into the app:
      # CI reads it from SECURE_KEYS_ANALYTICS_SALT, and a developer machine from the Keychain.
      # Local and CI builds produce the same IDs only when they share it.
      class SaltStore
        VARIABLE = 'SECURE_KEYS_ANALYTICS_SALT'.freeze
        SERVICE = 'secure-keys-analytics'.freeze
        ACCOUNT = 'salt'.freeze
        MINIMUM_LENGTH = 32

        # @param framework [#read, #exist?, #write] Keychain access (Secrets::SecurityFramework)
        def initialize(framework: Secrets::SecurityFramework.new, env: ENV)
          @framework = framework
          @env = env
        end

        # @return [String, nil] the salt, from the environment first, then the Keychain
        def fetch
          variable || @framework.read(service: SERVICE, account: ACCOUNT)
        end

        # Where the salt would come from, without reading the Keychain value
        # @return [Symbol, nil] :environment, :keychain or nil
        def source
          return :environment if variable
          return :keychain if @framework.exist?(service: SERVICE, account: ACCOUNT)

          nil
        end

        # Creates a random salt in the Keychain. A new salt changes every analytics ID, so an
        # existing one is only replaced with +force+.
        # @raise [Domain::SecretConflict] when a salt exists and +force+ is false
        def create(force: false)
          if !force && @framework.exist?(service: SERVICE, account: ACCOUNT)
            raise Domain::SecretConflict,
                  'An analytics salt already exists; pass --force to replace it (every analytics ID will change)'
          end

          @framework.write(service: SERVICE, account: ACCOUNT, value: SecureRandom.hex(32))
          nil
        end

        private

        def variable
          value = @env.fetch(VARIABLE, nil).to_s
          value.empty? ? nil : value
        end
      end
    end
  end
end
