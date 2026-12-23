require_relative 'errors'

module SecureKeys
  module Domain
    module Environments
      # Where an `aws` source reads: one AWS Secrets Manager secret whose value is a JSON object, with
      # one entry per secret name. +region+ defaults to the one in the secret's ARN, then AWS_REGION.
      # +role+ is the IAM role assumed with the CI job's OIDC token, so CI needs no long-lived keys.
      # +profile+ is the AWS CLI profile used for credentials on a Mac (SSO or keys).
      AwsSettings = Data.define(:secret, :region, :role, :profile)

      # In a class body rather than Data.define's block, so the constants belong to the class
      class AwsSettings
        # An ARN carries its region: arn:aws:secretsmanager:<region>:<account>:secret:<name>
        ARN = /\Aarn:aws[\w-]*:secretsmanager:(?<region>[a-z0-9-]+):/
        # A role ARN: arn:aws:iam::<account>:role/<name>
        ROLE_ARN = %r{\Aarn:aws[\w-]*:iam::\d{12}:role/\S+\z}

        # @param environment [String] the environment's name, for messages
        # @param data [Hash, nil] the `aws:` mapping of .secure-keys.yml
        # @return [AwsSettings]
        # @raise [ConfigurationError] without secret:, or with a role: that isn't a role ARN
        def self.from_hash(environment:, data:)
          data = {} if data.nil?
          raise ConfigurationError, "Environment '#{environment}': aws: must be a mapping with secret:" unless data.is_a?(Hash)

          settings = new(secret: data['secret'], region: data['region'], role: data['role'], profile: data['profile'])
          if settings.secret.nil?
            raise ConfigurationError,
                  "Environment '#{environment}' reads secrets from AWS Secrets Manager, so aws: needs secret: " \
                  '(its name or ARN, e.g. secret: mobile/ios/production)'
          end
          if settings.role && !settings.role.match?(ROLE_ARN)
            raise ConfigurationError,
                  "Environment '#{environment}': aws: role: must be an IAM role ARN (arn:aws:iam::123456789012:role/name)"
          end

          settings
        end

        def initialize(secret:, region: nil, role: nil, profile: nil)
          blank = ->(value) { value.to_s.strip.empty? ? nil : value.to_s.strip.freeze }
          super(
            secret: blank.call(secret),
            region: blank.call(region),
            role: blank.call(role),
            profile: blank.call(profile)
          )
        end

        # The region set in .secure-keys.yml, else the one in the secret's ARN
        # @return [String, nil]
        def configured_region
          region || secret.to_s[ARN, :region]
        end
      end
    end
  end
end
