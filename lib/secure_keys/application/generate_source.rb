require_relative '../domain/secrets/secret_name'
require_relative '../domain/secrets/encrypted_secret'
require_relative '../domain/policy/facts'

module SecureKeys
  module Application
    # names: explicit secret names, or nil to read the list from +identifier+ split by +delimiter+
    # server_only: names that must never be embedded in an app
    # allow_production: embed values that match a critical (live credential) pattern
    # policy: the organization policy (Domain::Policy::OrganizationPolicy), whose name rules need
    #   the resolved names; nil without one
    SourceRequest = Data.define(:identifier, :delimiter, :names, :server_only, :allow_production, :policy) do
      def initialize(policy: nil, **)
        super
      end
    end

    # names: the Swift property names; written: false when the file on disk was already up to date
    SourceResult = Data.define(:names, :written)

    # The access hook of an analytics build.
    # hook: Domain::Analytics::Hook; ids: [#assign] names => opaque IDs; map: [#write] the ID map
    AnalyticsRequest = Data.define(:hook, :ids, :map)

    # Encrypts every requested secret with its own key and writes a Swift source file
    # that is compiled directly into the app target (build-phase mode).
    class GenerateSource
      # @param source [#fetch] secret source port
      # @param cipher_factory [#call] returns a new encryptor (one key per secret)
      # @param renderer [#render] Swift renderer
      # @param writer [#write] persists the rendered file
      # @param inspector [#detect_type] returns pattern metadata for a value, or nil
      # @param previous [#read, nil] reads the file at +output+ back (keys, nonces, shares), so an
      #   unchanged build leaves it untouched; cipher_factory must then accept `key:`
      def initialize(
        source:,
        cipher_factory:,
        renderer:,
        writer:,
        inspector:,
        previous: nil
      )
        @source = source
        @cipher_factory = cipher_factory
        @renderer = renderer
        @writer = writer
        @inspector = inspector
        @previous = previous
      end

      # @return [SourceResult]
      # @param analytics [AnalyticsRequest, nil] include the access hook (nil: no analytics code at all)
      def call(request:, output:, analytics: nil)
        names = resolve_names(request:)
        request.policy&.enforce!(Domain::Policy::Facts.new(names: names.map(&:value)))
        reject_server_only!(names:, request:)
        # Fail on bad names before touching the Keychain (which may prompt the user)
        @renderer.validate_names!(names.map(&:swift_name))

        values = names.map do |name|
          value = @source.fetch(key: name.value)
          raise Domain::SecretUnavailable, "Missing secret: #{name.value}" if value.nil?

          reject_production!(name:, value:, request:)
          [name, value.to_s]
        end

        access_ids = assign_access_ids(names:, analytics:)
        swift_names = names.map(&:swift_name)
        return SourceResult.new(names: swift_names, written: false) if unchanged?(values:, output:, access_ids:, hook: analytics&.hook)

        secrets = values.map { |name, value| encrypt(name:, value:, access_id: access_ids[name.value]) }
        @writer.write(path: output, content: @renderer.render(secrets:, analytics: analytics&.hook))

        SourceResult.new(names: swift_names, written: true)
      end

      private

      # An empty list would write an empty namespace, and the app would only fail later
      # with "missing property" errors far from the cause
      def resolve_names(request:)
        raw = request.names || @source.fetch(key: request.identifier).to_s.split(request.delimiter)
        names = raw.map { |name| Domain::SecretName.new(value: name) }.reject { |name| name.value.empty? }
        return names unless names.empty?

        raise Domain::SecretUnavailable,
              "No secret names found under '#{request.identifier}'. Add them with `secure-keys keys add <name>`, " \
              'set SECURE_KEYS_IDENTIFIER in CI, or list keys: in .secure-keys.yml (`secure-keys doctor` shows where it looked)'
      end

      def reject_server_only!(names:, request:)
        blocked = names.map(&:value) & Array(request.server_only)
        return if blocked.empty?

        raise Domain::SecretRejected, "Server-only secrets cannot be embedded in the app: #{blocked.join(', ')}"
      end

      def reject_production!(name:, value:, request:)
        return if request.allow_production

        detected = @inspector.detect_type(value:)
        return unless detected && detected[:severity] == :critical

        raise Domain::SecretRejected,
              "Secret '#{name.value}' looks like a #{detected[:description]}. Keep it on a server " \
              '(see App Attest / App Check), or pass --allow-production to embed it anyway.'
      end

      # Xcode recompiles the file, and relinks the app, whenever it changes, and a fresh render always
      # changes (new random keys). So render the current values with the previous file's keys, nonces
      # and key shares: identical output means the values, names, options and templates are all
      # unchanged. That render reuses nonces, so it is only compared, never written.
      def unchanged?(values:, output:, access_ids:, hook:)
        previous = @previous&.read(path: output)
        return false unless previous && previous.entries.map(&:name) == values.map { |name, _| name.swift_name }

        replay = values.zip(previous.entries).map do |(name, value), entry|
          encryption = @cipher_factory.call(key: entry.key).encrypt(value:, iv: entry.nonce)
          Domain::EncryptedSecret.from_encryption(
            name: name.swift_name,
            encryption:,
            key: entry.key,
            shares: entry.shares,
            access_id: access_ids[name.value]
          )
        end
        @renderer.render(secrets: replay, analytics: hook) == previous.content
      end

      # Opaque IDs for an analytics build (and the map back to names); none otherwise
      def assign_access_ids(names:, analytics:)
        return {} unless analytics&.hook&.active

        ids = analytics.ids.assign(names.map(&:value))
        analytics.map.write(ids:)
        ids
      end

      def encrypt(name:, value:, access_id: nil)
        cipher = @cipher_factory.call
        Domain::EncryptedSecret.from_encryption(name: name.swift_name, encryption: cipher.encrypt(value:), key: cipher.secure_key_bytes, access_id:)
      end
    end
  end
end
