require 'json'
require_relative '../../http/client'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Vault
        # Calls Vault's HTTP API: GET and POST under /v1, with the token and namespace headers, and
        # Vault's error list turned into a one-line message. Never puts a token or a response body
        # with data in a message.
        class Client
          ERROR_LENGTH = 200

          # @param address [String] such as https://vault.example.com:8200
          # @param namespace [String, nil] Vault Enterprise or HCP Vault namespace
          # @param http [#call] Http::Client
          def initialize(address:, namespace: nil, http: Http::Client.new)
            @address = address
            @namespace = namespace
            @http = http
          end

          # @param path [String] under /v1, such as "secret/data/mobile/ios"
          # @param token [String]
          # @return [Hash] the response document
          # @raise [Domain::SecretUnavailable]
          def get(path:, token:)
            request(path:, headers: { 'X-Vault-Token' => token })
          end

          # @param body [Hash] sent as JSON
          # @return [Hash] the response document
          # @raise [Domain::SecretUnavailable]
          def post(path:, body:)
            request(
              path:,
              headers: { 'Content-Type' => 'application/json' },
              body: JSON.generate(body)
            )
          end

          private

          def request(path:, headers:, body: nil)
            headers = headers.merge('X-Vault-Request' => 'true')
            headers['X-Vault-Namespace'] = @namespace if @namespace
            response = @http.call(url: "#{@address}/v1/#{path}", headers:, body:)
            raise Failure.new(status: response.status, message: errors(response)) unless response.success?

            document = JSON.parse(response.body)
            raise JSON::ParserError unless document.is_a?(Hash)

            document
          rescue JSON::ParserError
            # The parser's message would quote the response, which holds the values
            raise Domain::SecretUnavailable, "Vault answered #{path} with something other than JSON"
          rescue Http::Client::Failed => e
            raise Domain::SecretUnavailable, "Calling Vault failed (#{e.message})"
          end

          # {"errors":["permission denied"]}, or Go's multi-line form:
          # {"errors":["1 error occurred:\n\t* permission denied\n\n"]}
          def errors(response)
            list = JSON.parse(response.body)
            list = list.is_a?(Hash) ? Array(list['errors']).map { |error| one_line(error) }.reject(&:empty?) : []
            list.empty? ? nil : list.join('; ')[0, ERROR_LENGTH]
          rescue JSON::ParserError
            nil
          end

          def one_line(error)
            error
              .to_s
              .sub(/\A\s*\d+ errors? occurred:/, '')
              .split(/\n\s*\*?\s*/)
              .map(&:strip)
              .reject(&:empty?)
              .join('; ')
          end
        end

        # Vault refused a request; the status says why (403 for a policy, 404 for a missing path)
        class Failure < Domain::SecretUnavailable
          attr_reader :status

          def initialize(status:, message:)
            @status = status
            super(["HTTP #{status}", message].compact.join(': '))
          end
        end
      end
    end
  end
end
