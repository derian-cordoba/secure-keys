require_relative '../oidc/github_actions_token'

module SecureKeys
  module Infrastructure
    module Secrets
      module Vault
        # Finds the CI job's OIDC token for Vault's JWT login. In order:
        # - SECURE_KEYS_VAULT_ID_TOKEN, the token itself (GitLab CI's id_tokens, or any CI);
        # - GitHub Actions, for jobs with `permissions: id-token: write`, with the role's audience.
        class IdToken
          VARIABLE = 'SECURE_KEYS_VAULT_ID_TOKEN'.freeze

          # @param audience [String] the `aud` claim the JWT role's bound_audiences expects
          # @param env [Hash]
          # @param github [#available?, #fetch] Oidc::GithubActionsToken
          def initialize(audience:, env: ENV, github: Oidc::GithubActionsToken.new(env:))
            @audience = audience
            @env = env
            @github = github
          end

          def available?
            !variable.nil? || @github.available?
          end

          # @return [String, nil]
          # @raise [Domain::SecretUnavailable] when GitHub refuses one
          def fetch
            variable || (@github.available? ? @github.fetch(audience: @audience) : nil)
          end

          private

          def variable
            value = @env.fetch(VARIABLE, '').to_s.strip
            value.empty? ? nil : value
          end
        end
      end
    end
  end
end
