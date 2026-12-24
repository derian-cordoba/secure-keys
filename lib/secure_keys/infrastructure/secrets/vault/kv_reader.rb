require 'time'
require_relative 'client'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Vault
        # Reads one secret from a KV secrets engine, version 2 (/<mount>/data/<path>, the default)
        # or version 1 (/<mount>/<path>).
        class KvReader
          # values: the secret's keys and values; created_at: when this version was created
          # (KV v2's metadata.created_time), nil for KV v1, which keeps no date
          Secret = Data.define(:values, :created_at)

          # @param client [Client]
          def initialize(client:)
            @client = client
          end

          # @param settings [Domain::Environments::VaultSettings]
          # @param token [String]
          # @return [Hash{String => Object}] the secret's keys and values
          # @raise [Domain::SecretUnavailable]
          def read(settings:, token:)
            secret(settings:, token:).values
          end

          # @return [Secret]
          # @raise [Domain::SecretUnavailable]
          def secret(settings:, token:)
            path = settings.kv_version == 2 ? "#{settings.mount}/data/#{settings.path}" : settings.location
            document = @client.get(path:, token:)
            data = settings.kv_version == 2 ? document.dig('data', 'data') : document['data']
            raise Domain::SecretUnavailable, "Vault secret #{settings.location} has no data (deleted, or not a KV v#{settings.kv_version} secret?)" unless data.is_a?(Hash)

            Secret.new(values: data, created_at: settings.kv_version == 2 ? created_at(document.dig('data', 'metadata', 'created_time')) : nil)
          end

          private

          def created_at(text)
            text.is_a?(String) ? Time.iso8601(text).utc : nil
          rescue ArgumentError
            nil
          end
        end
      end
    end
  end
end
