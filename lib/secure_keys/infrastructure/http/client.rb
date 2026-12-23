require 'net/http'
require 'openssl'
require 'uri'

module SecureKeys
  module Infrastructure
    module Http
      # A small HTTPS client over Net::HTTP, so the secret manager sources need no gem. It honours
      # the usual proxy variables (https_proxy, no_proxy), as Net::HTTP does.
      class Client
        # status: the HTTP status; body: the response body; headers: lowercased names
        Response = Data.define(:status, :body, :headers) do
          def success?
            status.between?(200, 299)
          end
        end

        # The server couldn't be reached, or didn't answer in time. The message names the host only.
        class Failed < StandardError; end

        OPEN_TIMEOUT = 10
        READ_TIMEOUT = 30

        # @param ca_file [String, nil] a PEM file of certificate authorities to trust instead of the
        #   system's, for a server with a private CA (such as VAULT_CACERT)
        def initialize(ca_file: nil)
          @ca_file = ca_file
        end

        # @param url [String]
        # @param headers [Hash{String => String}]
        # @param body [String, nil] nil sends a GET, anything else a POST
        # @return [Response]
        # @raise [Failed]
        def call(url:, headers: {}, body: nil)
          uri = URI(url)
          request = body.nil? ? Net::HTTP::Get.new(uri) : Net::HTTP::Post.new(uri)
          headers.each { |name, value| request[name] = value }
          request.body = body unless body.nil?

          options = { use_ssl: uri.scheme == 'https', open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT }
          options[:ca_file] = @ca_file if @ca_file
          response = Net::HTTP.start(uri.host, uri.port, **options) do |http|
            http.request(request)
          end
          Response.new(status: response.code.to_i, body: response.body.to_s, headers: response.each_header.to_h)
        rescue Timeout::Error, SystemCallError, SocketError, OpenSSL::SSL::SSLError, IOError, Net::HTTPBadResponse => e
          raise Failed, "#{uri&.host || url}: #{e.class.name.split('::').last}"
        end
      end
    end
  end
end
