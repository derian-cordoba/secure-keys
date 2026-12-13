require 'io/console'
require_relative 'handler'
require_relative '../logger'
require_relative '../runtime_configuration'
require_relative '../../../application/environment_catalog'
require_relative '../../../application/manage_keychain_secrets'
require_relative '../../../infrastructure/environments/yaml_repository'
require_relative '../../../infrastructure/generation/source_renderer'
require_relative '../../../infrastructure/secrets/keychain_store'

module SecureKeys
  module Keys
    module Actions
      # Shared wiring for the `keys` subcommands. Errors are reported without values.
      class Base
        ERRORS = [
          Domain::SecretUnavailable,
          Domain::SecretRejected,
          Domain::SecretConflict,
          Domain::InvalidSecretName,
          Environment::Error
        ].freeze

        def initialize(store: nil)
          @store = store
        end

        def run
          perform
          exit(0)
        rescue *ERRORS => e
          Core::Console::Logger.error(message: e.message)
          exit(1)
        end

        private

        def use_case
          @use_case ||= Application::ManageKeychainSecrets.new(
            store: @store || Infrastructure::KeychainStore.new,
            scope:,
            name_validator: Swift::SourceRenderer.new
          )
        end

        def scope
          @scope ||= build_scope
        end

        def build_scope
          return Application::KeychainScope.new(identifier: Globals.key_access_identifier, delimiter: Globals.key_delimiter, names: nil) unless environment

          if environment.ci_mode?
            raise Environment::Error,
                  "Environment '#{environment_name}' reads secrets from environment variables; `secure-keys keys` manages the Keychain only"
          end

          Application::KeychainScope.new(
            identifier: environment.identifier,
            delimiter: environment.delimiter,
            names: environment.keys.empty? ? nil : environment.keys
          )
        end

        def identifier
          scope.identifier
        end

        # --env, else SECURE_KEYS_ENV (the same default as `secure-keys source`)
        def environment_name
          value = Console::Argument::Handler.arguments[:env]
          value = ENV.fetch('SECURE_KEYS_ENV', nil) if value.to_s.empty?
          value.to_s
        end

        def environment
          return if environment_name.empty?

          @environment ||= Environment::EnvironmentCatalog.new(repository: Environment::Config.new).fetch(name: environment_name)
        end
      end

      # `secure-keys keys add <name> [--update]`
      class Add < Base
        # @param input [IO] where the value is read from: a hidden prompt on a TTY, else read to EOF
        def initialize(name:, input: $stdin, store: nil)
          super(store:)
          @name = name
          @input = input
        end

        private

        def perform
          update = Console::Argument::Handler.arguments[:update].to_s.to_bool
          result = use_case.add(name: @name, value: read_value, update:)
          verb = result == :updated ? 'Updated' : 'Added'
          Core::Console::Logger.success(message: "#{verb} '#{@name}' in the Keychain (identifier: #{identifier})")
          return if use_case.listed?(name: @name)

          Core::Console::Logger.warning(message: "'#{@name}' is not listed under keys: in .secure-keys.yml, so `secure-keys source` won't include it")
        end

        # Never accepted as an argument, so a value can't end up in shell history or `ps` output.
        # Only the line break a terminal or `echo` adds is stripped.
        def read_value
          value = if @input.respond_to?(:tty?) && @input.tty?
                    $stderr.print("Value for '#{@name}': ")
                    line = @input.noecho(&:gets)
                    warn('')
                    line
                  else
                    @input.read
                  end
          value.to_s.chomp
        end
      end

      # `secure-keys keys list`
      class List < Base
        private

        def perform
          entries = use_case.list
          if entries.empty?
            Core::Console::Logger.message(message: "No secrets listed under '#{identifier}'. Add one with `secure-keys keys add <name>`")
            return
          end

          entries.each do |entry|
            puts entry.stored ? entry.name : "#{entry.name} (no value stored)"
          end
        end
      end

      # `secure-keys keys remove <name>`
      class Remove < Base
        def initialize(name:, store: nil)
          super(store:)
          @name = name
        end

        private

        def perform
          use_case.remove(name: @name)
          Core::Console::Logger.success(message: "Removed '#{@name}' from the Keychain (identifier: #{identifier})")
          return unless use_case.fixed_names? && use_case.listed?(name: @name)

          Core::Console::Logger.warning(message: "'#{@name}' is still listed under keys: in .secure-keys.yml; remove it there too")
        end
      end
    end
  end
end
