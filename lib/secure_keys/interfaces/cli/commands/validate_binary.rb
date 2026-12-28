require_relative '../command'
require_relative '../presenters/binary_report'
require_relative '../../../infrastructure/generation/source_file'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys validate binary <path>`: audits a built app for what secure-keys keeps out of
      # it, with the values of the environment it was built with. Exits 1 on a finding. Reached
      # through `secure-keys validate binary`.
      class ValidateBinary < Command
        BANNER = 'Usage: secure-keys validate binary <app|ipa|xcarchive|xcframework> [--options]'.freeze

        # The checks, as the report names them when one can't run
        VALUES_CHECK = 'B1 (values)'.freeze
        KEYS_CHECK = 'B2 (AES keys)'.freeze
        SALT_CHECK = 'B3 (analytics salt)'.freeze

        def call(argv)
          option_parser, options = parser(BANNER) { |parser, values| define(parser, values) }
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          path = argv.shift
          raise UsageError, 'Name what to audit: secure-keys validate binary <.app, .ipa, .xcarchive or .xcframework>' if path.nil?
          raise UsageError, "Unexpected argument: '#{argv.first}'" unless argv.empty?

          files = container.binary_bundle(path:, include_dsyms: options.flag?(:include_dsyms))
          skipped = []
          source, names = values(options:, skipped:)
          result = container.audit_binary.call(
            files:,
            source:,
            names:,
            keys: keys(options:, skipped:),
            salt: salt(options:, skipped:),
            skipped:
          )
          Presenters::BinaryReport.new(out:).render(path:, result:)
          result.clean? ? 0 : 1
        end

        private

        # The source the build read its values from, and the names to read; none with --no-values,
        # or when there are no names to read
        def values(options:, skipped:)
          if options.flag?(:no_values)
            skipped << "#{VALUES_CHECK}: --no-values"
            return [nil, []]
          end

          selection = selection(options)
          names = selection.names || selection.source.fetch(key: selection.identifier).to_s.split(selection.delimiter).reject(&:empty?)
          if names.empty?
            skipped << "#{VALUES_CHECK}: no secret names under '#{selection.identifier}'"
            return [nil, []]
          end

          [selection.source, names]
        rescue Domain::SecretUnavailable => e
          skipped << "#{VALUES_CHECK}: #{e.message}"
          [nil, []]
        end

        # Each secret's whole key, from the generated file the app was built with
        # @return [Hash{String => Array<Integer>}, nil]
        def keys(options:, skipped:)
          path = options[:generated] || Infrastructure::Generation::SourceFile::DEFAULT_PATH
          raise UsageError, "No generated file at #{path}" if options[:generated] && !File.file?(path)

          previous = Infrastructure::Generation::SourceFile.new.read(path:)
          return previous.entries.to_h { |entry| [entry.name, entry.key] } if previous

          skipped << "#{KEYS_CHECK}: no generated file at #{path} (pass the one that built the app with --generated)"
          nil
        end

        # The analytics salt, when .secure-keys.yml turns analytics on. It is a secret too, so
        # --no-values skips it.
        def salt(options:, skipped:)
          return unless container.environment_repository.analytics.enabled

          if options.flag?(:no_values)
            skipped << "#{SALT_CHECK}: --no-values"
            return
          end

          salt = container.analytics_salt_store(env: @context.env).fetch
          skipped << "#{SALT_CHECK}: analytics is on, but there's no salt to look for" if salt.nil?
          salt
        end

        def define(parser, values)
          parser.separator('Look through a built app for what must not ship: each secret\'s value (UTF-8,')
          parser.separator('UTF-16LE, Base64), each whole AES key, the analytics salt, and configuration')
          parser.separator('files. Values are read as the build reads them, and never printed. Exits 1 on')
          parser.separator('a finding.')
          parser.separator('')
          parser.on('-h', '--help', 'Show help for the binary subcommand') { values[:help] = true }
          parser.on('-e', '--env NAME', String, 'Environment the app was built with (default: $SECURE_KEYS_ENV)') { |value| values[:env] = value }
          parser.on('--ci', 'Read values from environment variables instead of the Keychain (default: auto-detected)') { values[:ci] = true }
          parser.on('-i', '--identifier IDENTIFIER', String, 'Key list identifier (default: "secure-keys")') { |value| values[:identifier] = value }
          parser.on('-d', '--delimiter DELIMITER', String, 'Key list delimiter (default: ",")') { |value| values[:delimiter] = value }
          parser.on('--generated PATH', String, "The generated file that built the app (default: #{Infrastructure::Generation::SourceFile::DEFAULT_PATH})") do |value|
            values[:generated] = value
          end
          parser.on('--include-dsyms', "Audit an .xcarchive's dSYMs too (they never ship, so not by default)") { values[:include_dsyms] = true }
          parser.on('--no-values', "Read no secret value or salt (a fork's pull request has none): check the keys and the files") { values[:no_values] = true }
          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys validate binary build/Build/Products/Release-iphoneos/MyApp.app --env production")
          parser.separator("\tsecure-keys validate binary build/MyApp.xcarchive --env production")
          parser.separator("\tsecure-keys validate binary MyApp.ipa --no-values")
        end
      end
    end
  end
end
