require 'uri'
require_relative 'errors'
require_relative 'schema'

module SecureKeys
  module Domain
    module Policy
      # The central policy a repository's file extends, from its `extends:` section:
      #
      #   extends:
      #     url: https://security.example.com/secure-keys/base.yml
      #     sha256: 9f2c…                  # optional pin of the file's contents
      #     token_env: ORG_POLICY_TOKEN    # optional: a variable holding a bearer token
      #
      #   extends:
      #     path: ../org-policy/base.yml   # relative to the file that extends it
      #
      # A URL is fetched once with `secure-keys policy pull` and read from that copy afterwards, so
      # builds never touch the network.
      BaseReference = Data.define(:url, :path, :sha256, :token_env)

      class BaseReference
        KEYS = %w[url path sha256 token_env].freeze
        # Plain HTTP only reaches this machine, for local tests and stand-ins
        LOOPBACK = %w[localhost 127.0.0.1 ::1 [::1]].freeze
        TOKEN_ENV = /\A[A-Za-z_][A-Za-z0-9_]*\z/
        SHA256 = /\A[0-9a-f]{64}\z/

        # @param data [Hash, nil] the `extends:` section
        # @return [BaseReference, nil] nil when the policy extends none
        # @raise [InvalidPolicy]
        def self.parse(data:)
          return if data.nil?

          section = Schema.mapping(data, section: 'extends', keys: KEYS)
          url = text(value: section['url'])
          path = text(value: section['path'])
          raise InvalidPolicy, 'extends: needs a url: or a path:, not both' unless url.nil? ^ path.nil?

          new(
            url: url && checked_url(url:),
            path:,
            sha256: checked_sha256(sha256: text(value: section['sha256'])&.downcase),
            token_env: checked_token_env(token_env: text(value: section['token_env']), path:)
          )
        end

        def self.checked_url(url:)
          uri = URI(url)
          secure = uri.scheme == 'https' || (uri.scheme == 'http' && LOOPBACK.include?(uri.host))
          raise InvalidPolicy, "extends.url: must be an https:// URL, not '#{uri.scheme}://#{uri.host}'" unless secure && uri.host && !uri.host.empty?
          raise InvalidPolicy, 'extends.url: must not carry credentials; use token_env:' if uri.userinfo

          url
        rescue URI::InvalidURIError
          raise InvalidPolicy, 'extends.url: is not a valid URL'
        end

        def self.checked_sha256(sha256:)
          return sha256 if sha256.nil? || sha256.match?(SHA256)

          raise InvalidPolicy, 'extends.sha256: must be the 64 hexadecimal characters of a SHA-256'
        end

        def self.checked_token_env(token_env:, path:)
          return if token_env.nil?
          raise InvalidPolicy, 'extends.token_env: goes with url:, not path:' if path
          raise InvalidPolicy, "extends.token_env: '#{token_env}' is not an environment variable name" unless token_env.match?(TOKEN_ENV)

          token_env
        end

        def self.text(value:)
          string = value&.to_s&.strip
          string.nil? || string.empty? ? nil : string
        end
        private_class_method :checked_url, :checked_sha256, :checked_token_env, :text

        def initialize(url: nil, path: nil, sha256: nil, token_env: nil)
          super
        end

        def remote?
          !url.nil?
        end

        def pinned?
          !sha256.nil?
        end

        # Whether +digest+ is what extends.sha256 pins; true when nothing is pinned
        # @param digest [String] the SHA-256 of the central policy's contents
        def pin_matches?(digest:)
          !pinned? || digest == sha256
        end

        # Where it is, for messages: a URL without its query or credentials, or the path
        def label
          return path unless remote?

          uri = URI(url)
          "#{uri.scheme}://#{uri.host}#{":#{uri.port}" unless uri.port == uri.default_port}#{uri.path}"
        end
      end
    end
  end
end
