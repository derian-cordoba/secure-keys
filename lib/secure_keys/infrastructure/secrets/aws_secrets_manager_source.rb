require 'json'
require_relative 'aws/credential_chain'
require_relative 'aws/endpoints'
require_relative 'aws/secrets_manager_client'
require_relative '../../domain/errors'
require_relative '../../domain/secrets/secret_location'
require_relative '../../domain/secrets/secret_source'

module SecureKeys
  module Infrastructure
    module Secrets
      # Reads every secret from one AWS Secrets Manager secret, whose value is a JSON object of
      # names and values (the console's "key/value" secret). It calls AWS directly, without its CLI
      # or SDK, once per process: a build makes one GetSecretValue call however many secrets it
      # embeds. Credentials come from Aws::CredentialChain: OIDC on CI, the CLI's profile on a Mac.
      class AwsSecretsManagerSource
        include Domain::SecretSource

        # @param settings [Domain::Environments::AwsSettings]
        # @param env [Hash] for the region and credentials
        # @param credentials [#fetch] Aws::CredentialChain, built from the settings by default
        # @param client [#secret_value] Aws::SecretsManagerClient, built for the region by default
        def initialize(settings:, env: ENV, credentials: nil, client: nil)
          @settings = settings
          @env = env
          @credentials = credentials
          @client = client
        end

        # @param key [String] the secret's name, a key of the JSON object
        # @return [String, nil] its value; nil when it is empty
        # @raise [Domain::SecretUnavailable] when AWS can't be read, or the object has no such key
        def fetch(key:)
          raise Domain::SecretUnavailable, "#{describe} has no key '#{key}'" unless values.key?(key)

          value = values[key]
          raise Domain::SecretUnavailable, "#{describe}: '#{key}' is a JSON #{value.is_a?(Hash) ? 'object' : 'array'}, not a string" if value.is_a?(Hash) || value.is_a?(Array)

          value.to_s.empty? ? nil : value.to_s
        end

        # Whether +name+ can be read. The secret is read with its values (in memory only), so `doctor`
        # needs one call for every secret and the credential check.
        # @return [Domain::SecretLocation]
        def locate(name:)
          found = !fetch(key: name).nil?
          Domain::SecretLocation.new(
            found:,
            where: found ? describe : nil,
            tried: found ? [] : ["#{describe} (the key '#{name}' is empty)"]
          )
        rescue Domain::SecretUnavailable => e
          Domain::SecretLocation.new(found: false, where: nil, tried: [e.message])
        end

        # When the secret's current version was created: every name in it shares that date
        # @return [Time, nil] nil when the secret can't be read
        def changed_at(name: nil) # rubocop:disable Lint/UnusedMethodArgument -- one date for every name
          values
          @created_at
        rescue Domain::SecretUnavailable
          nil
        end

        # For headings: "AWS Secrets Manager mobile/ios/production"
        # @return [String]
        def label
          "AWS Secrets Manager #{@settings.secret}"
        end

        private

        def describe
          "AWS secret '#{@settings.secret}' (#{region || 'no region'})"
        end

        # Read once; a failure is kept too, so `doctor` doesn't call AWS again for every name
        def values
          raise @failure if @failure

          @values ||= read
        rescue Domain::SecretUnavailable => e
          @failure = e
          raise
        end

        def read
          secret = client.secret_value(secret_id: @settings.secret, credentials: credentials.fetch)
          @created_at = secret.created_at
          text = secret.string
          raise Domain::SecretUnavailable, "#{describe} holds binary data; store the secrets as a JSON object of names and values" if text.nil?

          parsed = JSON.parse(text)
          raise JSON::ParserError unless parsed.is_a?(Hash)

          parsed
        rescue JSON::ParserError
          # The parser's message would quote the value
          raise Domain::SecretUnavailable, "#{describe} isn't a JSON object of names and values (the console's key/value secret)"
        end

        def region
          @region ||= @settings.configured_region || present('AWS_REGION') || present('AWS_DEFAULT_REGION')
        end

        def required_region
          region || raise(Domain::SecretUnavailable, "#{describe}: set region: under aws:, use the secret's ARN, or export AWS_REGION")
        end

        def credentials
          @credentials ||= Aws::CredentialChain.new(
            role: @settings.role,
            profile: @settings.profile,
            region: required_region,
            env: @env
          )
        end

        def client
          @client ||= Aws::SecretsManagerClient.new(
            region: required_region,
            endpoint: Aws::Endpoints.new(env: @env).url(:secrets_manager)
          )
        end

        def present(name)
          value = @env.fetch(name, '').to_s.strip
          value.empty? ? nil : value
        end
      end
    end
  end
end
