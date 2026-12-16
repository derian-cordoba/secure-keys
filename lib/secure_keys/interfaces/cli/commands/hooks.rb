require_relative '../command'
require_relative '../../../infrastructure/git/hook_installer'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys hooks <install|uninstall>`: the pre-commit hook that runs `validate scan
      # --staged` and `validate lint --staged`.
      class Hooks < Command
        def call(argv)
          option_parser, options = parser('Usage: secure-keys hooks <install|uninstall> [--options]') { |parser, values| define(parser, values) }
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          case (subcommand = argv.shift)
          when 'install' then install(options)
          when 'uninstall' then uninstall
          when nil then help(option_parser)
          else raise UsageError, "Unknown hooks subcommand: '#{subcommand}'"
          end
        end

        private

        def install(options)
          result = container.hook_installer.install(
            command: options[:command] || Infrastructure::HookInstaller::DEFAULT_COMMAND,
            force: options.given?(:force)
          )
          verb = { installed: 'Installed', updated: 'Updated', replaced: 'Replaced' }.fetch(result.status)
          logger.success(message: "#{verb} the pre-commit hook: #{result.path}")
          logger.warning(message: "Your previous hook was saved as #{result.backup}") if result.backup
          logger.message(message: 'Each commit now runs `validate scan --staged` and `validate lint --staged`. Skip once with `git commit --no-verify`.')
          0
        end

        def uninstall
          result = container.hook_installer.uninstall
          if result.status == :removed
            logger.success(message: "Removed the pre-commit hook: #{result.path}")
          else
            logger.message(message: "Nothing to remove: there is no pre-commit hook at #{result.path}")
          end
          0
        end

        def define(parser, values)
          parser.on('-h', '--help', 'Show help for the hooks command') { values[:help] = true }
          parser.on('--command COMMAND', String, 'Command the hook runs (default: secure-keys; e.g. "bundle exec secure-keys")') { |value| values[:command] = value }
          parser.on('--force', 'Replace a pre-commit hook secure-keys did not write (it is backed up first)') do
            values[:force] = true
          end

          parser.separator('')
          parser.separator('Subcommands:')
          parser.separator("\tinstall           Add a pre-commit hook that runs validate scan and validate lint on staged changes")
          parser.separator("\tuninstall         Remove that hook (only if secure-keys wrote it)")
          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys hooks install")
          parser.separator("\tsecure-keys hooks install --command \"bundle exec secure-keys\"")
          parser.separator("\tsecure-keys hooks uninstall")
        end
      end
    end
  end
end
