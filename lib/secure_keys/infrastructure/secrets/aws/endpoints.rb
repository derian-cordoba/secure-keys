module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # The endpoints the AWS SDKs let you replace with variables, such as a VPC endpoint or LocalStack:
        # AWS_ENDPOINT_URL_<SERVICE>, then AWS_ENDPOINT_URL for every service.
        # https://docs.aws.amazon.com/sdkref/latest/guide/feature-ss-endpoints.html
        class Endpoints
          VARIABLES = {
            secrets_manager: 'AWS_ENDPOINT_URL_SECRETS_MANAGER',
            sts: 'AWS_ENDPOINT_URL_STS'
          }.freeze

          def initialize(env: ENV)
            @env = env
          end

          # @param service [Symbol] :secrets_manager or :sts
          # @return [String, nil] the endpoint to use, or nil for AWS's own
          def url(service)
            [VARIABLES.fetch(service), 'AWS_ENDPOINT_URL']
              .lazy
              .map { |name| @env.fetch(name, '').to_s.strip }
              .find { |value| !value.empty? }
          end
        end
      end
    end
  end
end
