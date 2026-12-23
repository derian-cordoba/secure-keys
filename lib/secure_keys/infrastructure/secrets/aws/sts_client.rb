require 'uri'
require_relative 'credentials'
require_relative '../../http/client'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # Trades an OIDC token for short-lived credentials with STS AssumeRoleWithWebIdentity. The call
        # is not signed: the token is the proof. https://docs.aws.amazon.com/STS/latest/APIReference/API_AssumeRoleWithWebIdentity.html
        class StsClient
          SESSION_NAME = 'secure-keys'.freeze
          ERROR_LENGTH = 200

          # @param endpoint [String, nil] another endpoint, such as a VPC endpoint or LocalStack
          # @param http [#call] Http::Client
          def initialize(endpoint: nil, http: Http::Client.new)
            @endpoint = endpoint
            @http = http
          end

          # @param role [String] the role ARN
          # @param token [String] the OIDC token
          # @param region [String] the regional STS endpoint to call
          # @return [Credentials]
          # @raise [Domain::SecretUnavailable] when STS refuses, naming its error code
          def assume_role(role:, token:, region:)
            body = URI.encode_www_form(
              'Action' => 'AssumeRoleWithWebIdentity',
              'Version' => '2011-06-15',
              'RoleArn' => role,
              'RoleSessionName' => SESSION_NAME,
              'WebIdentityToken' => token
            )
            response = @http.call(
              url: @endpoint || "https://sts.#{region}.amazonaws.com/",
              headers: { 'Content-Type' => 'application/x-www-form-urlencoded' },
              body:
            )
            raise Domain::SecretUnavailable, "AWS STS refused to assume #{role} (#{error(response)})" unless response.success?

            credentials = Credentials.new(
              access_key_id: tag(response.body, 'AccessKeyId'),
              secret_access_key: tag(response.body, 'SecretAccessKey'),
              session_token: tag(response.body, 'SessionToken'),
              origin: "role #{role}"
            )
            raise Domain::SecretUnavailable, "AWS STS answered without credentials for #{role}" unless credentials.complete?

            credentials
          rescue Http::Client::Failed => e
            raise Domain::SecretUnavailable, "Calling AWS STS failed (#{e.message})"
          end

          private

          # The response is a small XML document with no attributes on these elements
          def tag(xml, name)
            xml[%r{<#{name}>([^<]*)</#{name}>}, 1]
          end

          def error(response)
            code = tag(response.body, 'Code')
            message = tag(response.body, 'Message').to_s[0, ERROR_LENGTH]
            [code || "HTTP #{response.status}", message].reject { |part| part.to_s.empty? }.join(': ')
          end
        end
      end
    end
  end
end
