require_relative 'client'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Vault
        # Reads one secret from a KV secrets engine, version 2 (/<mount>/data/<path>, the default)
        # or version 1 (/<mount>/<path>).
        class KvReader
          # @param client [Client]
          def initialize(client:)
            @client = client
          end

          # @param settings [Domain::Environments::VaultSettings]
          # @param token [String]
          # @return [Hash{String => Object}] the secret's keys and values
          # @raise [Domain::SecretUnavailable]
          def read(settings:, token:)
            path = settings.kv_version == 2 ? "#{settings.mount}/data/#{settings.path}" : settings.location
            document = @client.get(path:, token:)
            data = settings.kv_version == 2 ? document.dig('data', 'data') : document['data']
            raise Domain::SecretUnavailable, "Vault secret #{settings.location} has no data (deleted, or not a KV v#{settings.kv_version} secret?)" unless data.is_a?(Hash)

            data
          end
        end
      end
    end
  end
end
