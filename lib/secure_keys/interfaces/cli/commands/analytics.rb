require_relative '../command'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys analytics init|salt|names`: set up the salt that turns secret names into
      # opaque analytics IDs, and turn those IDs back into names when reading a dashboard.
      class Analytics < Command
        SUBCOMMANDS = %w[init salt names].freeze

        def call(argv)
          option_parser, options = parser('Usage: secure-keys analytics <init|salt|names> [ID] [--options]') do |parser, values|
            define(parser, values)
          end
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          case (subcommand = argv.shift)
          when 'init' then init(options)
          when 'salt' then salt
          when 'names' then names(argv.shift)
          when nil then help(option_parser)
          else raise UsageError, "Unknown analytics subcommand: '#{subcommand}'"
          end
        end

        private

        def init(options)
          container.analytics_salt_store(env: @context.env).create(force: options.given?(:force))
          logger.success(message: 'Created the analytics salt in the Keychain')
          logger.message(message: 'Builds on this machine now derive analytics IDs from it. To get the same IDs in CI, store it there, e.g.:')
          logger.message(message: '  secure-keys analytics salt | gh secret set SECURE_KEYS_ANALYTICS_SALT')
          0
        end

        # Prints the salt for a CI secret store. It protects the secret names behind the IDs, so
        # say so when it is about to land on a screen.
        def salt
          value = container.analytics_salt_store(env: @context.env).fetch
          raise Domain::SecretUnavailable, 'No analytics salt; run `secure-keys analytics init`' if value.to_s.empty?

          logger.warning(message: 'Printing the analytics salt; pipe it into your CI secret store instead of copying it from the screen') if out.respond_to?(:tty?) && out.tty?
          out.puts(value)
          0
        end

        def names(id)
          map = container.analytics_id_map
          ids = map.read
          raise Domain::SecretUnavailable, "No analytics ID map at #{map.path}; build once (or run `secure-keys source`) with analytics on" if ids.nil?

          if id
            name = ids[id]
            raise UsageError, "Unknown analytics ID '#{id}' (the map has #{ids.length}; was the salt changed?)" unless name

            out.puts(name)
          else
            ids.each { |each_id, name| out.puts("#{each_id}  #{name}") }
          end
          0
        end

        def define(parser, values)
          parser.on('-h', '--help', 'Show help for the analytics command') { values[:help] = true }
          parser.on('--force', 'Replace an existing salt (init); every analytics ID changes') { values[:force] = true }
          # Handled by CLI::EnvFile before this parser runs; listed here for --help
          parser.on('--env-file PATH', String, 'Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)')
          parser.on('--no-env-file', 'Load no dotenv file, even if SECURE_KEYS_ENV_FILE is set')

          parser.separator('')
          parser.separator('Subcommands:')
          parser.separator("\tinit              Create the salt that turns secret names into opaque IDs (Keychain)")
          parser.separator("\tsalt              Print the salt, to store it as SECURE_KEYS_ANALYTICS_SALT in CI")
          parser.separator("\tnames [ID]        Show the secret name behind an ID, or every ID and name")
          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys analytics init")
          parser.separator("\tsecure-keys analytics salt | gh secret set SECURE_KEYS_ANALYTICS_SALT")
          parser.separator("\tsecure-keys analytics names sk_3f9a1c0e7b2d4a6f")
        end
      end
    end
  end
end
