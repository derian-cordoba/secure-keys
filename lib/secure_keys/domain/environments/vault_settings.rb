require_relative 'errors'

module SecureKeys
  module Domain
    module Environments
      # Where a `vault` source reads: one HashiCorp Vault KV secret, with one key per secret name.
      # +address+ defaults to VAULT_ADDR and +namespace+ to VAULT_NAMESPACE. +role+ is the JWT auth
      # role CI logs in to with its OIDC token, at +auth_mount+ and for +audience+.
      VaultSettings = Data.define(:address, :path, :mount, :kv_version, :namespace, :role, :auth_mount, :audience)

      # In a class body rather than Data.define's block, so the constants belong to the class
      class VaultSettings
        DEFAULT_MOUNT = 'secret'.freeze
        DEFAULT_AUTH_MOUNT = 'jwt'.freeze
        DEFAULT_AUDIENCE = 'vault'.freeze
        KV_VERSIONS = [1, 2].freeze
        ADDRESS = %r{\Ahttps?://}

        # @param environment [String] the environment's name, for messages
        # @param data [Hash, nil] the `vault:` mapping of .secure-keys.yml
        # @return [VaultSettings]
        # @raise [ConfigurationError] without path:, or with an invalid address or kv_version
        def self.from_hash(environment:, data:)
          data = {} if data.nil?
          raise ConfigurationError, "Environment '#{environment}': vault: must be a mapping with path:" unless data.is_a?(Hash)

          settings = new(**data.transform_keys(&:to_sym).slice(*members))
          settings.validate!(environment)
        end

        def initialize(path: nil, address: nil, mount: nil, kv_version: nil, namespace: nil, role: nil, auth_mount: nil, audience: nil)
          blank = ->(value) { value.to_s.strip.empty? ? nil : value.to_s.strip.freeze }
          super(
            address: blank.call(address)&.delete_suffix('/'),
            path: blank.call(path)&.delete_prefix('/')&.delete_suffix('/'),
            mount: (blank.call(mount) || DEFAULT_MOUNT).delete_prefix('/').delete_suffix('/'),
            kv_version: kv_version.nil? ? 2 : Integer(kv_version, exception: false) || kv_version,
            namespace: blank.call(namespace),
            role: blank.call(role),
            auth_mount: (blank.call(auth_mount) || DEFAULT_AUTH_MOUNT).delete_prefix('/').delete_suffix('/'),
            audience: blank.call(audience) || DEFAULT_AUDIENCE
          )
        end

        # @return [VaultSettings] self
        # @raise [ConfigurationError]
        def validate!(environment)
          if path.nil?
            raise ConfigurationError,
                  "Environment '#{environment}' reads secrets from Vault, so vault: needs path: (the KV secret, e.g. path: mobile/ios/production)"
          end
          raise ConfigurationError, "Environment '#{environment}': vault: kv_version: must be 1 or 2" unless KV_VERSIONS.include?(kv_version)
          raise ConfigurationError, "Environment '#{environment}': vault: address: must start with https:// or http://" if address && !address.match?(ADDRESS)

          self
        end

        # "secret/mobile/ios/production"
        # @return [String]
        def location
          "#{mount}/#{path}"
        end
      end
    end
  end
end
