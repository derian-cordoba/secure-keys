require 'json'
require 'uri'
require_relative '../../http/client'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Oidc
        # Asks GitHub Actions for the job's OIDC token, for a given audience. GitHub hands one out to
        # jobs with `permissions: id-token: write`, through two variables it sets for them.
        # https://docs.github.com/actions/security-for-github-actions/security-hardening-your-deployments/about-security-hardening-with-openid-connect
        class GithubActionsToken
          URL_VARIABLE = 'ACTIONS_ID_TOKEN_REQUEST_URL'.freeze
          TOKEN_VARIABLE = 'ACTIONS_ID_TOKEN_REQUEST_TOKEN'.freeze

          # @param env [Hash]
          # @param http [#call] Http::Client
          def initialize(env: ENV, http: Http::Client.new)
            @env = env
            @http = http
          end

          # True when this is a GitHub Actions job allowed to ask for a token
          def available?
            !present(URL_VARIABLE).nil? && !present(TOKEN_VARIABLE).nil?
          end

          # @param audience [String] the `aud` claim the receiver expects
          # @return [String] the token
          # @raise [Domain::SecretUnavailable] when GitHub refuses one
          def fetch(audience:)
            uri = URI(present(URL_VARIABLE))
            uri.query = URI.encode_www_form(URI.decode_www_form(uri.query.to_s) + [['audience', audience]])
            response = @http.call(url: uri.to_s, headers: { 'Authorization' => "bearer #{present(TOKEN_VARIABLE)}", 'Accept' => 'application/json' })
            raise Domain::SecretUnavailable, "GitHub Actions refused an OIDC token (HTTP #{response.status})" unless response.success?

            token = JSON.parse(response.body)['value'].to_s
            raise Domain::SecretUnavailable, 'GitHub Actions returned an empty OIDC token' if token.empty?

            token
          rescue JSON::ParserError
            raise Domain::SecretUnavailable, 'GitHub Actions returned something other than an OIDC token'
          rescue Http::Client::Failed => e
            raise Domain::SecretUnavailable, "Asking GitHub Actions for an OIDC token failed (#{e.message})"
          end

          private

          def present(name)
            value = @env.fetch(name, '').to_s.strip
            value.empty? ? nil : value
          end
        end
      end
    end
  end
end
