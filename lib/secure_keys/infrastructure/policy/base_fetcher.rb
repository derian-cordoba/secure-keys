require_relative '../../domain/policy/errors'
require_relative '../http/client'

module SecureKeys
  module Infrastructure
    module Policy
      # Downloads the central policy a repository's file extends (`secure-keys policy pull`). It
      # follows no redirect, accepts at most MAX_BYTES, and names only the host in its messages,
      # never the token or the response.
      class BaseFetcher
        MAX_BYTES = 64 * 1024
        # GitHub's API answers with the file itself only for its raw media type; other hosts ignore it
        ACCEPT = 'application/yaml, text/yaml, text/plain, application/vnd.github.raw'.freeze
        WEB_PAGE = "answered with a web page, not a policy file: use the file's raw URL (on GitHub, raw.githubusercontent.com)".freeze

        # @param http [Http::Client]
        # @param env [Hash] where extends.token_env is read
        def initialize(http: Http::Client.new, env: ENV)
          @http = http
          @env = env
        end

        # @param reference [Domain::Policy::BaseReference] a remote one
        # @return [String] the policy's YAML
        # @raise [Domain::Policy::InvalidPolicy]
        def call(reference:)
          response = @http.call(url: reference.url, headers: headers(reference:), max_body: MAX_BYTES)
          refuse!(reference:, status: response.status, content_type: response.headers['content-type'])

          response.body.dup.force_encoding(Encoding::UTF_8)
        rescue Http::Client::TooLarge => e
          refuse!(reference:, status: e.status, content_type: e.content_type)
          raise invalid(reference:, problem: "is larger than #{MAX_BYTES / 1024} KiB, the most a policy may be")
        rescue Http::Client::Failed => e
          raise invalid(reference:, problem: "couldn't be reached (#{e.message})")
        end

        private

        # Raises for anything but a policy file: an error status, a redirect, or a web page (a
        # file's page on GitHub instead of its raw URL)
        def refuse!(reference:, status:, content_type:)
          if status.between?(200, 299)
            raise invalid(reference:, problem: WEB_PAGE) if content_type.to_s.downcase.start_with?('text/html')

            return
          end
          raise invalid(reference:, problem: 'redirects to another address: put the final URL in extends.url') if status.between?(300, 399)

          raise invalid(reference:, problem: "answered HTTP #{status}#{hint(status:, reference:)}")
        end

        # Hosts like GitHub answer 404, not 403, for a private file the request may not read
        def hint(status:, reference:)
          return ' (is the token in extends.token_env allowed to read it?)' if [401, 403].include?(status)
          return '' unless status == 404
          return ' (is the path right? If the file is private, set extends.token_env)' if reference.token_env.nil?

          ' (is the path right, and may the token in extends.token_env read it? A private file answers 404 on hosts like GitHub)'
        end

        def headers(reference:)
          headers = { 'Accept' => ACCEPT }
          return headers if reference.token_env.nil?

          token = @env[reference.token_env].to_s
          raise invalid(reference:, problem: "needs a token in #{reference.token_env} (extends.token_env), which is not set") if token.empty?

          headers.merge('Authorization' => "Bearer #{token}")
        end

        def invalid(reference:, problem:)
          Domain::Policy::InvalidPolicy.new("The organization policy #{reference.label} #{problem}")
        end
      end
    end
  end
end
