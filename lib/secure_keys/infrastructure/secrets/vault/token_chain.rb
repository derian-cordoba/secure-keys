require_relative 'id_token'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Vault
        # Finds a Vault token the way a CI job and a Mac each have one, first match wins:
        # 1. a JWT role (vault: role:) and the job's OIDC token: logged in at auth/<auth_mount>/login,
        #    so CI keeps no Vault token;
        # 2. VAULT_TOKEN, as hashicorp/vault-action or any CI sets it;
        # 3. ~/.vault-token, which `vault login` writes on a Mac.
        class TokenChain
          # @param settings [Domain::Environments::VaultSettings]
          # @param client [Client]
          def initialize(settings:, client:, env: ENV, id_token: IdToken.new(audience: settings.audience, env:), home: Dir.home)
            @settings = settings
            @client = client
            @env = env
            @id_token = id_token
            @home = home
          end

          # @return [String] the token
          # @raise [Domain::SecretUnavailable]
          def fetch
            @fetch ||= resolve
          end

          # Where the token came from, for messages
          attr_reader :origin

          private

          def resolve
            return login if @settings.role && @id_token.available?

            from_variable || from_file || missing
          end

          def login
            document = @client.post(path: "auth/#{@settings.auth_mount}/login", body: { 'role' => @settings.role, 'jwt' => @id_token.fetch })
            token = document.dig('auth', 'client_token').to_s
            raise Domain::SecretUnavailable, "Vault's JWT login for role #{@settings.role} returned no token" if token.empty?

            @origin = "JWT role #{@settings.role}"
            token
          rescue Failure => e
            raise Domain::SecretUnavailable, "Vault refused the JWT login for role #{@settings.role} at auth/#{@settings.auth_mount} (#{e.message})"
          end

          def from_variable
            value = @env.fetch('VAULT_TOKEN', '').to_s.strip
            return if value.empty?

            @origin = 'VAULT_TOKEN'
            value
          end

          def from_file
            path = File.join(@home.to_s, '.vault-token')
            value = File.file?(path) ? File.read(path).strip : ''
            return if value.empty?

            @origin = '~/.vault-token'
            value
          rescue SystemCallError
            nil
          end

          def missing
            hint = if @settings.role
                     "no OIDC token for role #{@settings.role} (GitHub Actions needs permissions: id-token: write; GitLab, id_tokens: #{IdToken::VARIABLE})"
                   else
                     'no vault: role: for OIDC'
                   end

            raise Domain::SecretUnavailable, "No Vault token: #{hint}, no VAULT_TOKEN, and no ~/.vault-token (run vault login)"
          end
        end
      end
    end
  end
end
