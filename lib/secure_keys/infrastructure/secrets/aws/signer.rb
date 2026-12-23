require 'uri'
require_relative '../../encryption/sha256'

module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # Signs a request with AWS Signature Version 4, so AWS can be called without its SDK or CLI.
        # This class builds what is signed (the canonical request, the scope); the hashing is
        # Encryption::Sha256's.
        # https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_sigv-create-signed-request.html
        class Signer
          ALGORITHM = 'AWS4-HMAC-SHA256'.freeze

          # @param service [String] the signing name, such as "secretsmanager"
          # @param region [String]
          # @param clock [#call] returns the current Time
          # @param hash [Encryption::Sha256] SHA-256 and HMAC-SHA256
          def initialize(service:, region:, clock: -> { Time.now }, hash: Encryption::Sha256.new)
            @service = service
            @region = region
            @clock = clock
            @hash = hash
          end

          # @param method [String] GET or POST
          # @param url [String]
          # @param headers [Hash{String => String}] the headers to sign besides host and x-amz-date
          # @param body [String]
          # @param credentials [Credentials]
          # @return [Hash{String => String}] +headers+ plus x-amz-date, the session token and Authorization
          def sign(method:, url:, headers:, body:, credentials:)
            uri = URI(url)
            time = @clock.call.utc
            host = uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}"
            signed = headers.transform_keys(&:downcase).merge('host' => host, 'x-amz-date' => time.strftime('%Y%m%dT%H%M%SZ'))
            signed['x-amz-security-token'] = credentials.session_token if credentials.session_token

            names = signed.keys.sort
            scope = "#{time.strftime('%Y%m%d')}/#{@region}/#{@service}/aws4_request"
            canonical = [
              method,
              uri.path.empty? ? '/' : uri.path,
              canonical_query(uri.query),
              names.map { |name| "#{name}:#{signed[name].to_s.strip.squeeze(' ')}\n" }.join,
              names.join(';'),
              hex(body)
            ].join("\n")

            to_sign = [ALGORITHM, signed['x-amz-date'], scope, hex(canonical)].join("\n")
            signature = @hash.hmac_hexdigest(key: signing_key(credentials.secret_access_key, time), message: to_sign)

            signed.merge(
              'authorization' => "#{ALGORITHM} Credential=#{credentials.access_key_id}/#{scope}, SignedHeaders=#{names.join(';')}, Signature=#{signature}"
            )
          end

          private

          # The key is derived per day, region and service: each HMAC keys the next
          def signing_key(secret, time)
            [time.strftime('%Y%m%d'), @region, @service, 'aws4_request'].reduce("AWS4#{secret}") do |key, part|
              @hash.hmac(key:, message: part)
            end
          end

          def canonical_query(query)
            return '' if query.to_s.empty?

            URI.decode_www_form(query).map { |name, value| [encode(name), encode(value)] }.sort.map { |pair| pair.join('=') }.join('&')
          end

          # RFC 3986 unreserved characters stay; everything else is percent-encoded
          def encode(text)
            text.to_s.b.gsub(/[^A-Za-z0-9\-._~]/) { |char| format('%%%02X', char.ord) }
          end

          def hex(text)
            @hash.hexdigest(message: text)
          end
        end
      end
    end
  end
end
