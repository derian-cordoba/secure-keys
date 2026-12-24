require 'json'
require_relative 'signer'
require_relative '../../http/client'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # Calls AWS Secrets Manager's GetSecretValue over its JSON API, signed with SigV4.
        # https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html
        class SecretsManagerClient
          ERROR_LENGTH = 200

          # string: the SecretString, nil when the secret holds binary data;
          # created_at: when this version was created (its CreatedDate), nil when AWS sends none
          SecretValue = Data.define(:string, :created_at)

          # @param region [String]
          # @param endpoint [String, nil] another endpoint, such as a VPC endpoint or LocalStack
          # @param http [#call] Http::Client
          # @param clock [#call] for the signature's time
          def initialize(region:, endpoint: nil, http: Http::Client.new, clock: -> { Time.now })
            @url = endpoint || "https://secretsmanager.#{region}.amazonaws.com/"
            @http = http
            @signer = Signer.new(service: 'secretsmanager', region:, clock:)
          end

          # @param secret_id [String] the secret's name or ARN
          # @param credentials [Credentials]
          # @return [String, nil] the secret's SecretString; nil when it holds only binary data
          # @raise [Domain::SecretUnavailable] naming AWS's error type and message, never a value
          def secret_string(secret_id:, credentials:)
            secret_value(secret_id:, credentials:).string
          end

          # The current version's value and creation date, from the same GetSecretValue call
          # @return [SecretValue]
          # @raise [Domain::SecretUnavailable]
          def secret_value(secret_id:, credentials:)
            url = @url
            body = JSON.generate('SecretId' => secret_id)
            headers = @signer.sign(
              method: 'POST',
              url:,
              headers: {
                'content-type' => 'application/x-amz-json-1.1',
                'x-amz-target' => 'secretsmanager.GetSecretValue'
              },
              body:,
              credentials:
            )
            response = @http.call(url:, headers:, body:)
            raise Domain::SecretUnavailable, "AWS Secrets Manager refused #{secret_id} with #{credentials.origin} (#{error(response)})" unless response.success?

            data = JSON.parse(response.body)
            SecretValue.new(string: data['SecretString'], created_at: data['CreatedDate'].is_a?(Numeric) ? Time.at(data['CreatedDate']).utc : nil)
          rescue JSON::ParserError
            # The parser's message would quote the response, which holds the values
            raise Domain::SecretUnavailable, "AWS Secrets Manager answered #{secret_id} with something other than JSON"
          rescue Http::Client::Failed => e
            raise Domain::SecretUnavailable, "Calling AWS Secrets Manager failed (#{e.message})"
          end

          private

          # {"__type":"ResourceNotFoundException","Message":"Secrets Manager can't find the specified secret."}
          def error(response)
            data = JSON.parse(response.body)
            data = {} unless data.is_a?(Hash)
            type = data['__type'].to_s.split('#').last
            message = (data['Message'] || data['message']).to_s[0, ERROR_LENGTH]

            [type.to_s.empty? ? "HTTP #{response.status}" : type, message]
              .reject(&:empty?)
              .join(': ')
          rescue JSON::ParserError
            "HTTP #{response.status}"
          end
        end
      end
    end
  end
end
