require_relative '../oidc/github_actions_token'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # Finds the CI job's OIDC token, which STS trades for short-lived credentials. In order:
        # - SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN, the token itself (GitLab CI's id_tokens, or any CI);
        # - AWS_WEB_IDENTITY_TOKEN_FILE, a file holding it (the AWS SDKs' variable);
        # - GitHub Actions, which hands one out to jobs with `permissions: id-token: write`.
        class WebIdentityToken
          AUDIENCE = 'sts.amazonaws.com'.freeze
          VARIABLE = 'SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN'.freeze

          # @param env [Hash]
          # @param github [#available?, #fetch] Oidc::GithubActionsToken
          def initialize(env: ENV, github: Oidc::GithubActionsToken.new(env:))
            @env = env
            @github = github
          end

          # True when a token can be had, without asking GitHub for it yet
          def available?
            !present(VARIABLE).nil? || !present('AWS_WEB_IDENTITY_TOKEN_FILE').nil? || @github.available?
          end

          # @return [String, nil] the token, or nil when this job has none
          # @raise [Domain::SecretUnavailable] when the token file can't be read, or GitHub refuses one
          def fetch
            present(VARIABLE) || from_file || (@github.available? ? @github.fetch(audience: AUDIENCE) : nil)
          end

          # Where the token comes from, for messages
          def origin
            return VARIABLE if present(VARIABLE)
            return 'AWS_WEB_IDENTITY_TOKEN_FILE' if present('AWS_WEB_IDENTITY_TOKEN_FILE')

            'GitHub Actions OIDC'
          end

          private

          def present(name)
            value = @env.fetch(name, '').to_s.strip
            value.empty? ? nil : value
          end

          def from_file
            path = present('AWS_WEB_IDENTITY_TOKEN_FILE')
            return unless path

            File.read(path).strip
          rescue SystemCallError => e
            raise Domain::SecretUnavailable, "AWS_WEB_IDENTITY_TOKEN_FILE can't be read (#{e.class.name.split('::').last})"
          end
        end
      end
    end
  end
end
