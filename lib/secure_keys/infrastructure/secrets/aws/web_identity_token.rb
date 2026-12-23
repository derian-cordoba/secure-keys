require 'json'
require 'uri'
require_relative '../../http/client'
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
          # @param http [#call] Http::Client
          def initialize(env: ENV, http: Http::Client.new)
            @env = env
            @http = http
          end

          # True when a token can be had, without asking GitHub for it yet
          def available?
            !present(VARIABLE).nil? || !present('AWS_WEB_IDENTITY_TOKEN_FILE').nil? || github?
          end

          # @return [String, nil] the token, or nil when this job has none
          # @raise [Domain::SecretUnavailable] when the token file can't be read, or GitHub refuses one
          def fetch
            present(VARIABLE) || from_file || (github? ? from_github : nil)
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

          def github?
            !present('ACTIONS_ID_TOKEN_REQUEST_URL').nil? && !present('ACTIONS_ID_TOKEN_REQUEST_TOKEN').nil?
          end

          def from_github
            uri = URI(present('ACTIONS_ID_TOKEN_REQUEST_URL'))
            uri.query = URI.encode_www_form(URI.decode_www_form(uri.query.to_s) + [['audience', AUDIENCE]])
            response = @http.call(
              url: uri.to_s,
              headers: {
                'Authorization' => "bearer #{present('ACTIONS_ID_TOKEN_REQUEST_TOKEN')}",
                'Accept' => 'application/json'
              }
            )
            raise Domain::SecretUnavailable, "GitHub Actions refused an OIDC token (HTTP #{response.status})" unless response.success?

            token = JSON.parse(response.body)['value'].to_s
            raise Domain::SecretUnavailable, 'GitHub Actions returned an empty OIDC token' if token.empty?

            token
          rescue JSON::ParserError
            raise Domain::SecretUnavailable, 'GitHub Actions returned something other than an OIDC token'
          rescue Http::Client::Failed => e
            raise Domain::SecretUnavailable, "Asking GitHub Actions for an OIDC token failed (#{e.message})"
          end
        end
      end
    end
  end
end
