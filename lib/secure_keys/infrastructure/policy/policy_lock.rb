require 'json'
require 'time'

module SecureKeys
  module Infrastructure
    module Policy
      # What `secure-keys policy pull` recorded about the central policy it kept: where it came from
      # (+url+, the reference's label), the SHA-256 of what it saved, and when (+fetched_at+, a Time).
      PolicyLock = Data.define(:url, :sha256, :fetched_at)

      class PolicyLock
        # @param json [String] lock.json
        # @return [PolicyLock, nil] nil for anything but a lock with a url and a sha256
        def self.parse(json:)
          data = JSON.parse(json)
          return unless data.is_a?(Hash) && data['url'] && data['sha256']

          new(
            url: data['url'],
            sha256: data['sha256'],
            fetched_at: time(value: data['fetched_at'])
          )
        rescue JSON::ParserError
          nil
        end

        def self.time(value:)
          Time.iso8601(value.to_s)
        rescue ArgumentError
          nil
        end
        private_class_method :time

        # Whether it records a copy of +reference+
        # @param reference [Domain::Policy::BaseReference]
        def for?(reference:)
          url == reference.label
        end

        # @return [String] the contents of lock.json
        def serialize
          "#{JSON.pretty_generate(url:, sha256:, fetched_at: fetched_at&.utc&.iso8601)}\n"
        end
      end
    end
  end
end
