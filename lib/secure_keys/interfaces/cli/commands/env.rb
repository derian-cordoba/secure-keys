require_relative '../command'
require_relative '../../../domain/environments/comparison'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys env init|list|diff`: manage the environments in .secure-keys.yml
      class Env < Command
        SEPARATOR = ('-' * 70).freeze

        def call(argv)
          option_parser, options = parser('Usage: secure-keys env [subcommand] [--options]') { |parser, values| define(parser, values) }
          subcommand = argv.shift
          return help(option_parser) if subcommand.nil? || %w[-h --help].include?(subcommand)

          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          case subcommand
          when 'init' then init
          when 'list' then list
          when 'diff' then diff(*argv.first(2))
          else raise UsageError, "Unknown env subcommand: '#{subcommand}'"
          end
        end

        private

        def init
          repository = container.environment_repository
          path = repository.path
          raise UsageError, "#{path} already exists — remove it first or edit it manually" if File.exist?(path)

          Infrastructure::Environments::YamlRepository.create_default(path:)
          logger.success(message: "Created #{path}")
          logger.message(message: '')
          logger.message(message: 'Next steps:')
          logger.message(message: "\t1. Edit #{path} to configure your environments")
          logger.message(message: "\t2. Run 'secure-keys env list' to verify the configuration")
          logger.message(message: "\t3. Run 'secure-keys source install --target <App> --environments Debug=development,Release=production'")
          0
        end

        def list
          environments = container.environment_catalog.all
          line('')
          line('Configured environments:')
          line(SEPARATOR)
          environments.each do |environment|
            line('')
            line(paint("\t#{environment.name}", :blue))
            line("\t  Identifier : #{environment.identifier}")
            line("\t  Source     : #{environment.source}")
            line("\t  Command    : #{environment.command}") if environment.command_mode?
            line("\t  1Password  : #{environment.onepassword.path}") if environment.onepassword_mode?
            line("\t  AWS secret : #{environment.aws.secret}") if environment.aws_mode?
            line("\t  Vault      : #{environment.vault.location}") if environment.vault_mode?
            line("\t  Delimiter  : #{environment.delimiter}")
            line("\t  Keys       : #{environment.keys.join(', ')}")
          end
          line(SEPARATOR)
          0
        end

        def diff(name_a = nil, name_b = nil)
          raise UsageError, 'Usage: secure-keys env diff <environment1> <environment2>' unless name_a && name_b

          catalog = container.environment_catalog
          left = catalog.fetch(name: name_a)
          right = catalog.fetch(name: name_b)
          comparison = Domain::Environments::Comparison.between(left:, right:)

          line('')
          line("Comparing: #{left.name} → #{right.name}")
          line(SEPARATOR)
          configuration_diff(left:, right:, comparison:)
          key_diff(left:, right:, comparison:)
          line(SEPARATOR)
          0
        end

        def configuration_diff(left:, right:, comparison:)
          if comparison.changed.empty?
            line(paint("\tConfiguration: identical", :green))
          else
            line("\tConfiguration differences:")
            comparison.changed.each do |field|
              line(paint("\t  #{field}:", :yellow))
              line("\t    #{left.name}: #{left.public_send(field)}")
              line("\t    #{right.name}: #{right.public_send(field)}")
            end
          end
          line('')
        end

        def key_diff(left:, right:, comparison:)
          line("\tKeys (#{left.name}: #{left.keys.length}, #{right.name}: #{right.keys.length}):")
          comparison.shared.each { |key| line(paint("\t\t✓ #{key}", :green)) }
          comparison.removed.each { |key| line(paint("\t\t− #{key} (only in #{left.name})", :yellow)) }
          comparison.added.each { |key| line(paint("\t\t+ #{key} (only in #{right.name})", :blue)) }
        end

        # Report lines: stdout through the logger, colored only on a terminal
        def line(text)
          logger.message(message: text)
        end

        def paint(text, color)
          Support::Logger.paint(text, color, $stdout)
        end

        def define(parser, values)
          parser.on('-h', '--help', 'Show help for the env command') { values[:help] = true }
          parser.separator('')
          parser.separator('Subcommands:')
          parser.separator("\tinit              Create a default .secure-keys.yml configuration file")
          parser.separator("\tlist              List all configured environments")
          parser.separator("\tdiff <a> <b>      Compare two configured environments")
          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys env init")
          parser.separator("\tsecure-keys env list")
          parser.separator("\tsecure-keys env diff development production")
        end
      end
    end
  end
end
