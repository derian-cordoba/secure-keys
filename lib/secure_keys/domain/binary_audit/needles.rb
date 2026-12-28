require 'base64'
require_relative 'needle'

module SecureKeys
  module Domain
    module BinaryAudit
      # Turns what the build embedded into the needles an audit looks for, and says which values are
      # too short to look for: a few bytes match by chance in any large binary.
      class Needles
        # B1: a value shorter than this isn't searched for, and is reported as too short to check
        MINIMUM_VALUE_BYTES = 8
        # Base64 of a short value is short too, and matches by chance
        MINIMUM_BASE64_BYTES = 12
        KEY_BYTES = 32

        PLAINTEXT_VALUE = :plaintext_value
        CONTIGUOUS_KEY = :contiguous_key
        ANALYTICS_SALT = :analytics_salt

        # needles: [Needle]; too_short: the names whose value is too short to search for
        Set = Data.define(:needles, :too_short) do
          def inspect
            "#<#{self.class.name} needles=#{needles.length} too_short=#{too_short.inspect}>"
          end
        end

        # @param values [Hash{String => String}] each secret's value, by name
        # @param keys [Hash{String => Array<Integer>}] each secret's whole AES key, by Swift name
        # @param salt [String, nil] the analytics salt, when analytics is on
        # @return [Set]
        def build(values: {}, keys: {}, salt: nil)
          too_short = values.select { |_, value| value.to_s.bytesize < MINIMUM_VALUE_BYTES }.keys
          needles = values.except(*too_short).flat_map { |name, value| value_needles(name:, value: value.to_s) } +
                    keys.filter_map { |name, key| key_needle(name:, key:) } +
                    salt_needles(salt:)

          Set.new(
            needles: needles.uniq { |needle| [needle.kind, needle.name, needle.bytes] },
            too_short:
          )
        end

        private

        # UTF-8, UTF-16LE (Objective-C and Swift bridged strings, .strings files) and Base64 without
        # its padding, which depends on what follows it in a longer encoded string
        def value_needles(name:, value:)
          utf8 = value.dup.force_encoding(Encoding::UTF_8)
          needles = [
            Needle.new(kind: PLAINTEXT_VALUE, name:, encoding: :utf8, bytes: utf8),
            Needle.new(kind: PLAINTEXT_VALUE, name:, encoding: :utf16le, bytes: utf16le(utf8))
          ]
          return needles if value.bytesize < MINIMUM_BASE64_BYTES

          needles << Needle.new(kind: PLAINTEXT_VALUE, name:, encoding: :base64, bytes: Base64.strict_encode64(value).delete('='))
        end

        def utf16le(value)
          value.valid_encoding? ? value.encode(Encoding::UTF_16LE) : value.b.chars.map { |char| "#{char}\0" }.join
        end

        def key_needle(name:, key:)
          return unless key.length == KEY_BYTES

          Needle.new(kind: CONTIGUOUS_KEY, name:, encoding: :raw, bytes: key.pack('C*'))
        end

        def salt_needles(salt:)
          return [] if salt.nil? || salt.empty?

          [
            Needle.new(kind: ANALYTICS_SALT, name: nil, encoding: :utf8, bytes: salt),
            Needle.new(kind: ANALYTICS_SALT, name: nil, encoding: :hex, bytes: salt.unpack1('H*'))
          ]
        end
      end
    end
  end
end
