module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # A set of AWS credentials. +session_token+ is nil for long-lived keys. +origin+ says where
        # they came from, for messages. #inspect never shows the secret parts.
        Credentials = Data.define(:access_key_id, :secret_access_key, :session_token, :origin)

        # In a class body, so #inspect overrides Data's
        class Credentials
          def initialize(access_key_id:, secret_access_key:, session_token: nil, origin: 'unknown')
            blank = ->(value) { value.to_s.empty? ? nil : value.to_s.freeze }
            super(
              access_key_id: blank.call(access_key_id),
              secret_access_key: blank.call(secret_access_key),
              session_token: blank.call(session_token),
              origin:
            )
          end

          def complete?
            !access_key_id.nil? && !secret_access_key.nil?
          end

          def inspect
            "#<#{self.class.name} origin=#{origin}>"
          end
          alias to_s inspect
        end
      end
    end
  end
end
