require_relative 'credentials'
require_relative 'cli_credentials'
require_relative 'endpoints'
require_relative 'sts_client'
require_relative 'web_identity_token'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # Finds AWS credentials the way a CI job and a Mac each have them, first match wins:
        # 1. a role (aws: role:, or AWS_ROLE_ARN) and the job's OIDC token: assumed with STS, so CI
        #    keeps no long-lived keys;
        # 2. AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY (and AWS_SESSION_TOKEN), as set by
        #    aws-actions/configure-aws-credentials or any CI;
        # 3. the AWS CLI's profile (aws: profile:, or AWS_PROFILE), for SSO on a Mac.
        class CredentialChain
          # @param role [String, nil] from aws: role:
          # @param profile [String, nil] from aws: profile:
          # @param region [String] where STS is called
          def initialize(
            role:,
            profile:,
            region:,
            env: ENV,
            token: WebIdentityToken.new(env:),
            sts: StsClient.new(endpoint: Endpoints.new(env:).url(:sts)),
            cli: CliCredentials.new(profile:, env:)
          )
            @role = role
            @region = region
            @env = env
            @token = token
            @sts = sts
            @cli = cli
          end

          # @return [Credentials]
          # @raise [Domain::SecretUnavailable]
          def fetch
            @fetch ||= resolve
          end

          private

          def resolve
            role = @role || present('AWS_ROLE_ARN')
            return @sts.assume_role(role:, token: @token.fetch, region: @region) if role && @token.available?

            from_variables || from_cli(role)
          end

          def from_variables
            credentials = Credentials.new(
              access_key_id: present('AWS_ACCESS_KEY_ID'),
              secret_access_key: present('AWS_SECRET_ACCESS_KEY'),
              session_token: present('AWS_SESSION_TOKEN'),
              origin: 'AWS_ACCESS_KEY_ID'
            )
            credentials if credentials.complete?
          end

          # On CI, the CLI is rarely signed in, so say what CI needed instead
          def from_cli(role)
            @cli.fetch
          rescue Domain::SecretUnavailable => e
            raise unless ci?

            hint = role ? "no OIDC token for #{role} (GitHub Actions needs permissions: id-token: write)" : 'no aws: role: for OIDC'
            raise Domain::SecretUnavailable, "No AWS credentials: #{hint}, no AWS_ACCESS_KEY_ID, and #{e.message}"
          end

          def ci?
            value = present('CI') || present('SECURE_KEYS_CI')
            !value.nil? && !%w[false 0 no].include?(value.downcase)
          end

          def present(name)
            value = @env.fetch(name, '').to_s.strip
            value.empty? ? nil : value
          end
        end
      end
    end
  end
end
