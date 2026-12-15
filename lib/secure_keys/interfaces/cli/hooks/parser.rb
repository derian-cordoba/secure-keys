require_relative '../invocation'

require 'optparse'
require_relative 'handler'
require_relative '../logger'
require_relative '../../../infrastructure/git/hook_installer'

module SecureKeys
  module Hooks
    module Console
      module Argument
        # `secure-keys hooks <install|uninstall> [--options]`
        class Parser < OptionParser
          def initialize
            super('Usage: secure-keys hooks <install|uninstall> [--options]')
            separator('')
            configure!
            parse!(SecureKeys::CLI::Invocation.argv, into: Handler.arguments)
            @subcommand = SecureKeys::CLI::Invocation.argv.shift
          end

          def execute
            case @subcommand
            when 'install' then install
            when 'uninstall' then uninstall
            when nil
              puts self
              exit(0)
            else
              Core::Console::Logger.error(message: "Unknown hooks subcommand: '#{@subcommand}'")
              puts self
              exit(1)
            end
          rescue Infrastructure::HookInstaller::Error => e
            Core::Console::Logger.error(message: e.message)
            exit(1)
          end

          private

          def install
            result = Infrastructure::HookInstaller.new.install(
              command: Handler.arguments[:command] || Infrastructure::HookInstaller::DEFAULT_COMMAND,
              force: Handler.arguments[:force] == true
            )
            verb = { installed: 'Installed', updated: 'Updated', replaced: 'Replaced' }.fetch(result.status)
            Core::Console::Logger.success(message: "#{verb} the pre-commit hook: #{result.path}")
            Core::Console::Logger.warning(message: "Your previous hook was saved as #{result.backup}") if result.backup
            Core::Console::Logger.message(message: 'Each commit now runs `validate scan --staged` and `validate lint --staged`. Skip once with `git commit --no-verify`.')
            exit(0)
          end

          def uninstall
            result = Infrastructure::HookInstaller.new.uninstall

            if result.status == :removed
              Core::Console::Logger.success(message: "Removed the pre-commit hook: #{result.path}")
            else
              Core::Console::Logger.message(message: "Nothing to remove: there is no pre-commit hook at #{result.path}")
            end

            exit(0)
          end

          def configure!
            on('-h', '--help', 'Show help for the hooks command') do
              puts self
              exit(0)
            end
            on('--command COMMAND', String, 'Command the hook runs (default: secure-keys; e.g. "bundle exec secure-keys")')
            on('--force', 'Replace a pre-commit hook secure-keys did not write (it is backed up first)') do
              Handler.set(key: :force, value: true)
            end

            separator('')
            separator('Subcommands:')
            separator("\tinstall           Add a pre-commit hook that runs validate scan and validate lint on staged changes")
            separator("\tuninstall         Remove that hook (only if secure-keys wrote it)")
            separator('')
            separator('Examples:')
            separator("\tsecure-keys hooks install")
            separator("\tsecure-keys hooks install --command \"bundle exec secure-keys\"")
            separator("\tsecure-keys hooks uninstall")
          end
        end
      end
    end
  end
end
