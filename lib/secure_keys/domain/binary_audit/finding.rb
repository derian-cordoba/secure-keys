module SecureKeys
  module Domain
    module BinaryAudit
      # How each encoding is named in a report
      ENCODING_NAMES = {
        utf8: 'UTF-8',
        utf16le: 'UTF-16LE',
        base64: 'Base64',
        hex: 'hex',
        raw: 'raw bytes'
      }.freeze

      # Something in the audited app that shouldn't ship. It names the secret and the encoding,
      # never the value.
      #
      # type: :plaintext_value, :contiguous_key, :analytics_salt or :bundled_config_file
      # file: the path inside the audited bundle; offset: the first byte where it was found (nil for
      # a whole file); count: how many times; name: the secret; encoding: how its bytes were written
      Finding = Data.define(:type, :severity, :file, :offset, :count, :name, :encoding) do
        def initialize(type:, severity:, file:, offset: nil, count: 1, name: nil, encoding: nil)
          super
        end

        # What was found, for a person: e.g. "the value of stripeSecretKey (UTF-8)"
        # @return [String]
        def description
          case type
          when :plaintext_value then "the value of #{name} (#{ENCODING_NAMES.fetch(encoding, encoding)})"
          when :contiguous_key then "the whole AES key of #{name}"
          when :analytics_salt then "the analytics salt (#{ENCODING_NAMES.fetch(encoding, encoding)})"
          when :bundled_config_file then 'a configuration file that must not ship'
          else type.to_s
          end
        end

        # e.g. "App.app/App+0x1a2f30"
        # @return [String]
        def location
          offset ? format('%<file>s+0x%<offset>x', file:, offset:) : file
        end
      end
    end
  end
end
