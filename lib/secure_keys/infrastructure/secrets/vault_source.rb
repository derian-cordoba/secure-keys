require_relative 'vault/client'
require_relative 'vault/kv_reader'
require_relative 'vault/token_chain'
require_relative '../http/client'
require_relative '../../domain/errors'
require_relative '../../domain/secrets/secret_location'
require_relative '../../domain/secrets/secret_source'

module SecureKeys
  module Infrastructure
    module Secrets
      # Reads every secret from one HashiCorp Vault KV secret, one key per secret name. It calls
      # Vault's HTTP API directly, without the vault CLI, once per process. The token comes from
      # Vault::TokenChain: a JWT login with the OIDC token on CI, `vault login`'s token on a Mac.
      class VaultSource
        include Domain::SecretSource

        # @param settings [Domain::Environments::VaultSettings]
        # @param env [Hash] for VAULT_ADDR, VAULT_NAMESPACE, VAULT_CACERT and the token
        # @param client [Vault::Client, nil] built from the settings by default
        # @param tokens [#fetch, #origin, nil] Vault::TokenChain, built by default
        def initialize(settings:, env: ENV, client: nil, tokens: nil)
          @settings = settings
          @env = env
          @client = client
          @tokens = tokens
        end

        # @param key [String] the secret's name, a key of the KV secret
        # @return [String, nil] its value; nil when it is empty
        # @raise [Domain::SecretUnavailable] when Vault can't be read, or the secret has no such key
        def fetch(key:)
          raise Domain::SecretUnavailable, "#{describe} has no key '#{key}'" unless values.key?(key)

          value = values[key]
          raise Domain::SecretUnavailable, "#{describe}: '#{key}' is a JSON #{value.is_a?(Hash) ? 'object' : 'array'}, not a string" if value.is_a?(Hash) || value.is_a?(Array)

          value.to_s.empty? ? nil : value.to_s
        end

        # @return [Domain::SecretLocation]
        def locate(name:)
          found = !fetch(key: name).nil?
          Domain::SecretLocation.new(found:, where: found ? describe : nil, tried: found ? [] : ["#{describe} (the key '#{name}' is empty)"])
        rescue Domain::SecretUnavailable => e
          Domain::SecretLocation.new(found: false, where: nil, tried: [e.message])
        end

        # When the secret's current version was created (KV v2); every name in it shares that date
        # @return [Time, nil] nil for KV v1, which keeps no date, or when the secret can't be read
        def changed_at(name: nil) # rubocop:disable Lint/UnusedMethodArgument -- one date for every name
          values
          @created_at
        rescue Domain::SecretUnavailable
          nil
        end

        # For headings: "Vault secret/mobile/ios/production"
        def label
          "Vault #{@settings.location}"
        end

        private

        def describe
          "Vault secret #{@settings.location}#{" (namespace #{namespace})" if namespace}"
        end

        # Read once; a failure is kept too, so `doctor` doesn't call Vault again for every name
        def values
          raise @failure if @failure

          @values ||= read
        rescue Domain::SecretUnavailable => e
          @failure = e
          raise
        end

        def read
          token = tokens.fetch
          secret = Vault::KvReader.new(client:).secret(settings: @settings, token:)
          @created_at = secret.created_at
          secret.values
        rescue Vault::Failure => e
          raise Domain::SecretUnavailable, "Vault refused #{@settings.location} with #{tokens.origin} (#{e.message})"
        end

        def client
          @client ||= Vault::Client.new(address:, namespace:, http: Http::Client.new(ca_file: present('VAULT_CACERT')))
        end

        def tokens
          @tokens ||= Vault::TokenChain.new(settings: @settings, client:, env: @env)
        end

        def address
          @settings.address || present('VAULT_ADDR')&.delete_suffix('/') ||
            raise(Domain::SecretUnavailable, "#{describe}: set address: under vault:, or export VAULT_ADDR")
        end

        def namespace
          @settings.namespace || present('VAULT_NAMESPACE')
        end

        def present(name)
          value = @env.fetch(name, '').to_s.strip
          value.empty? ? nil : value
        end
      end
    end
  end
end
