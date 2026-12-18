require 'securerandom'
require_relative '../../version'
require_relative '../../domain/secrets/secret_name'
require_relative '../../domain/secrets/encrypted_secret'

module SecureKeys
  module Infrastructure
    module Generation
      # Renders a single self-contained Swift file that is compiled directly into the
      # consuming target (build-phase mode).
      #
      # Hardening, verified by spec/generation/binary_leak_spec.rb:
      # - Secrets are exposed as static properties of a caseless enum. Enum *cases*
      #   keep their names in Swift reflection metadata even after stripping; static
      #   properties do not.
      # - Every secret has its own AES-256-GCM key, stored as two XOR shares that are
      #   combined at runtime by a non-inlined function, so the full key never appears
      #   as a contiguous byte run in the binary.
      # - Failure paths carry no descriptive strings.
      #
      # With redacted: true, values are wrapped in `<TypeName>.Secret`, which prints as
      # `<redacted>`, and deprecated overloads flag printing, logging and interpolating a
      # secret at compile time (see spec/generation/redaction_spec.rb).
      class SourceRenderer
        ACCESS_LEVELS = %w[internal public].freeze
        IDENTIFIER = /\A(?:[a-zA-Z_]|[^\x00-\x7f])(?:[a-zA-Z0-9_]|[^\x00-\x7f])*\z/
        # Identifiers that cannot name a static property, even with backticks
        RESERVED = %w[self Self Type Protocol init deinit _].freeze
        # Names that would clash with the nested `Secret` type in redacted mode
        REDACTED_RESERVED = %w[Secret].freeze
        IMPORTS = %w[CryptoKit Foundation].freeze
        BYTES_PER_LINE = 16
        TEMPLATES = File.expand_path('templates/build_phase', __dir__)

        # @param access_level [String] Swift access level of the generated API ("internal" or "public")
        # @param type_name [String] Name of the generated namespace enum
        # @param redacted [Boolean] Expose values as `<TypeName>.Secret` instead of `String`
        def initialize(access_level: 'internal', type_name: 'SecureKeys', redacted: false, random: SecureRandom)
          @redacted = redacted
          raise Domain::InvalidSecretName, "Unsupported access level '#{access_level}' (use #{ACCESS_LEVELS.join(' or ')})" unless ACCESS_LEVELS.include?(access_level)
          raise Domain::InvalidSecretName, "Invalid Swift type name '#{type_name}'" unless valid_identifier?(type_name)

          @access_level = access_level
          @type_name = type_name
          @random = random
        end

        # @param secrets [Array<Domain::EncryptedSecret>] with Swift names; +shares+, when set, reproduces a
        #   previous file instead of splitting +key+ anew
        # @return [String] the Swift source
        # @param analytics [Domain::Analytics::Hook, nil] include the access hook; every secret then
        #   needs an access_id. Without it the output is exactly what 3.0 produced.
        def render(secrets:, analytics: nil)
          validate_names!(secrets.map(&:name))
          raise ArgumentError, 'Every secret needs an access_id when analytics is on' if analytics&.active && secrets.any? { |secret| secret.access_id.to_s.empty? }

          @analytics = analytics
          shares = secrets.map { |secret| secret.shares || split(secret.key) }
          main = template('SecureKeys.swift')
          main = main.sub("<#analytics#>\n", '') unless analytics

          fill(
            main,
            version: VERSION,
            imports: (IMPORTS + (@redacted || analytics ? %w[os] : [])).map { |name| "import #{name}" }.join("\n"),
            accessLevel: @access_level,
            typeName: @type_name,
            accessors: fill(
              template(@redacted ? 'RedactedAccessors.swift' : 'Accessors.swift'),
              accessLevel: @access_level,
              typeName: @type_name
            ).chomp,
            properties: secrets.each_with_index.map { |secret, index| property(secret:, index:) }.join("\n\n"),
            firstShares: key_shares(shares:, half: 'a'),
            secondShares: key_shares(shares:, half: 'b'),
            analytics: analytics ? "\n#{access_hook(analytics).chomp}" : ''
          )
        end

        # Raise InvalidSecretName unless every name is a usable, unique Swift property name.
        # Public so callers can fail before fetching any secret value.
        def validate_names!(names)
          invalid = names.reject { |name| valid_identifier?(name) }
          raise Domain::InvalidSecretName, "Secret names are not valid Swift identifiers: #{invalid.join(', ')}" unless invalid.empty?

          duplicates = names.tally.select { |_, count| count > 1 }.keys
          return if duplicates.empty?

          raise Domain::InvalidSecretName, "Secret names map to the same Swift property: #{duplicates.join(', ')}"
        end

        private

        def valid_identifier?(name)
          name.match?(IDENTIFIER) && !RESERVED.include?(name) && !(@redacted && REDACTED_RESERVED.include?(name))
        end

        # Split a key into a random mask and the key XOR mask
        def split(key)
          mask = @random.random_bytes(key.length).bytes
          [mask, key.zip(mask).map { |byte, mask_byte| byte ^ mask_byte }]
        end

        def property(secret:, index:)
          fill(
            template(property_template),
            accessLevel: @access_level,
            name: secret.name,
            value: bytes(secret.ciphertext),
            iv: bytes(secret.nonce),
            tag: bytes(secret.tag),
            index:,
            accessID: secret.access_id.to_s.dump
          ).chomp
        end

        def property_template
          return @redacted ? 'RedactedKey.swift' : 'Key.swift' unless @analytics&.active

          @redacted ? 'AnalyticsRedactedKey.swift' : 'AnalyticsKey.swift'
        end

        def access_hook(analytics)
          fill(
            template('Analytics.swift'),
            accessLevel: @access_level,
            typeName: @type_name,
            eventName: analytics.event_name,
            # Only plain words go into the Swift string literal
            configuration: analytics.configuration.gsub(/[^A-Za-z0-9 _.-]/, ''),
            isActive: analytics.active.to_s,
            defaultPolicy: default_policy(analytics),
            cadenceDescription: cadence_description(analytics)
          )
        end

        # The policy `Analytics.defaultPolicy()` returns, from .secure-keys.yml
        def default_policy(analytics)
          return 'FirstReadPolicy()' if analytics.report == :first_per_launch

          analytics.sample_rate >= 1 ? 'EveryReadPolicy()' : "EveryReadPolicy(sampleRate: #{analytics.sample_rate})"
        end

        def cadence_description(analytics)
          return 'each secret is reported once per launch' if analytics.report == :first_per_launch
          return 'every read is reported' if analytics.sample_rate >= 1

          "#{(analytics.sample_rate * 100).round}% of reads are reported"
        end

        # The two halves of every key are written in separate blocks, apart from each other
        def key_shares(shares:, half:)
          position = half == 'a' ? 0 : 1
          shares.each_with_index.map do |pair, index|
            fill(
              template('KeyShare.swift'),
              index:,
              half:,
              bytes: bytes(pair[position])
            )
          end.join.chomp
        end

        def template(filename)
          File.read(File.join(TEMPLATES, filename), encoding: 'UTF-8')
        end

        # Replace each <#placeholder#> in a single pass, so substituted text is never
        # re-expanded. Continuation lines of a multi-line value are indented like the
        # line holding the placeholder, which keeps the layout in the templates.
        def fill(source, **values)
          source.each_line.map do |line|
            indent = line[/\A[ \t]*/]
            line.gsub(/<#(\w+)#>/) do
              values.fetch(Regexp.last_match(1).to_sym).to_s.gsub("\n") { "\n#{indent}" }
            end
          end.join
        end

        # A Swift [UInt8] literal; inner lines are indented relative to the placeholder line
        def bytes(values)
          return '[]' if values.empty?

          lines = values.each_slice(BYTES_PER_LINE).map do |slice|
            "    #{slice.map { |byte| format('0x%02x', byte) }.join(', ')}"
          end

          "[\n#{lines.join(",\n")}\n]"
        end
      end
    end
  end
end
