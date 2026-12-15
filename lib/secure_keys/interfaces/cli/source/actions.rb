require_relative 'handler'
require_relative '../logger'
require_relative '../runtime_configuration'
require_relative '../secret_selection'
require_relative '../../../application/environment_catalog'
require_relative '../../../application/generate_source'
require_relative '../../../application/validate_secret'
require_relative '../../../infrastructure/configuration/min_length'
require_relative '../../../infrastructure/encryption/aes_gcm'
require_relative '../../../infrastructure/environments/yaml_repository'
require_relative '../../../infrastructure/generation/build_phase_installer'
require_relative '../../../infrastructure/generation/build_phase_uninstaller'
require_relative '../../../infrastructure/generation/source_file'
require_relative '../../../infrastructure/generation/source_renderer'
require_relative '../../../infrastructure/secrets/environment_secret_source'
require_relative '../../../infrastructure/secrets/keychain_secret_source'

module SecureKeys
  module Source
    module Actions
      # `secure-keys source`: write the encrypted Swift source compiled by the app target.
      class Generate
        def run
          result = use_case.call(request:, output:)

          if result.written
            Core::Console::Logger.success(message: "Generated #{result.names.length} secret(s) in #{output}")
          else
            Core::Console::Logger.success(message: "#{output} is up to date (#{result.names.length} secret(s) unchanged)")
          end
          exit(0)
        rescue Environment::Error => e
          Core::Console::Logger.error(message: e.message)
          exit(1)
        end

        private

        # CLI value, else SECURE_KEYS_<NAME> (no bare-name fallback: inside Xcode's /bin/sh,
        # names such as ENV or TARGET can already be set to unrelated values)
        def option(key, default: nil)
          value = Console::Argument::Handler.arguments[key]
          value = ENV.fetch("SECURE_KEYS_#{key.to_s.upcase}", nil) if value.nil? || value == ''
          value.nil? || value == '' ? default : value
        end

        def output
          option(:output, default: Swift::SourceFile::DEFAULT_PATH)
        end

        def selection
          @selection ||= CLI::SecretSelection.new(environment_name: option(:env))
        end

        def use_case
          Application::GenerateSource.new(
            source: selection.source,
            cipher_factory: ->(key: nil) { OpenSSL::Cipher.new(key:) },
            renderer: Swift::SourceRenderer.new(
              access_level: option(:access_level, default: 'internal'),
              type_name: option(:type_name, default: 'SecureKeys'),
              redacted: option(:redacted).to_s.to_bool
            ),
            writer: Swift::SourceFile.new,
            previous: Swift::SourceFile.new,
            inspector: Validation::ValidateSecret.new(
              minimum_lengths: Validation::MIN_LENGTHS,
              entropy_threshold: Validation::Globals.min_entropy_threshold
            )
          )
        end

        def request
          Application::SourceRequest.new(
            identifier: selection.identifier,
            delimiter: selection.delimiter,
            names: selection.names,
            server_only: selection.server_only,
            allow_production: option(:allow_production).to_s.to_bool
          )
        end
      end

      # `secure-keys source uninstall`: remove what `install` added to an Xcode target.
      class Uninstall
        def run
          target_name = option(:target).to_s
          if target_name.empty?
            Core::Console::Logger.error(message: 'Missing --target: the Xcode target to remove the build phase from')
            exit(1)
          end

          project_path = option(:xcodeproj, default: Dir.glob('*.xcodeproj').first)
          unless project_path && File.directory?(project_path)
            Core::Console::Logger.error(message: 'No .xcodeproj found; pass --xcodeproj PATH')
            exit(1)
          end

          result = Swift::BuildPhaseUninstaller.new(
            project_path:,
            target_name:,
            output: option(:output, default: Swift::SourceFile::DEFAULT_PATH),
            clean: option(:clean).to_s.to_bool
          ).uninstall

          report(result:, target_name:, project_path:)
          exit(0)
        rescue ArgumentError => e
          Core::Console::Logger.error(message: e.message)
          exit(1)
        end

        private

        # CLI value, else SECURE_KEYS_<NAME>
        def option(key, default: nil)
          value = Console::Argument::Handler.arguments[key]
          value = ENV.fetch("SECURE_KEYS_#{key.to_s.upcase}", nil) if value.nil? || value == ''
          value.nil? || value == '' ? default : value
        end

        def report(result:, target_name:, project_path:)
          logger = Core::Console::Logger
          unless result.changed?
            logger.message(message: "Nothing to remove: target '#{target_name}' has no secure-keys build phase (#{project_path})")
            return
          end

          logger.success(message: "Removed the secure-keys build phase from target '#{target_name}' (#{project_path})") if result.phase
          logger.message(message: "Removed #{result.output} from Compile Sources") if result.source_removed
          logger.message(message: "Removed build settings: #{result.settings.join(', ')}") unless result.settings.empty?
          logger.message(message: "Deleted #{result.output}") if result.cleaned
          unless result.sandboxing_disabled.empty?
            logger.warning(
              message: "ENABLE_USER_SCRIPT_SANDBOXING is still NO (#{result.sandboxing_disabled.join(', ')}). " \
                       'If secure-keys set it, set it back to YES in Build Settings'
            )
          end
          logger.message(message: 'Your Keychain entries and .secure-keys.yml are unchanged. Remove the code that reads SecureKeys before building.')
        end
      end

      # `secure-keys source install`: add the generation phase to an Xcode target.
      class Install
        def run
          target_name = option(:target).to_s
          if target_name.empty?
            Core::Console::Logger.error(message: 'Missing --target: the Xcode target that should compile the secrets')
            exit(1)
          end

          project_path = option(:xcodeproj, default: Dir.glob('*.xcodeproj').first)
          unless project_path && File.directory?(project_path)
            Core::Console::Logger.error(message: 'No .xcodeproj found; pass --xcodeproj PATH')
            exit(1)
          end

          removed = Swift::BuildPhaseInstaller.new(
            project_path:,
            target_name:,
            output: option(:output, default: Swift::SourceFile::DEFAULT_PATH),
            command: option(:command, default: Swift::BuildPhaseInstaller::DEFAULT_COMMAND),
            environments: environments,
            disable_sandboxing: option(:disable_script_sandboxing).to_s.to_bool,
            redacted: strict || option(:redacted).to_s.to_bool,
            strict:
          ).install

          Core::Console::Logger.success(message: "Installed the secure-keys build phase in target '#{target_name}' (#{project_path})")
          Core::Console::Logger.warning(message: "Unlinked legacy #{removed.join(', ')} from '#{target_name}'") unless removed.empty?
          Core::Console::Logger.message(message: next_step(redacted: strict || option(:redacted).to_s.to_bool))
          exit(0)
        rescue ArgumentError => e
          Core::Console::Logger.error(message: e.message)
          exit(1)
        end

        private

        # CLI value, else SECURE_KEYS_<NAME> (no bare-name fallback: inside Xcode's /bin/sh,
        # names such as ENV or TARGET can already be set to unrelated values)
        def option(key, default: nil)
          value = Console::Argument::Handler.arguments[key]
          value = ENV.fetch("SECURE_KEYS_#{key.to_s.upcase}", nil) if value.nil? || value == ''
          value.nil? || value == '' ? default : value
        end

        def strict
          option(:strict).to_s.to_bool
        end

        def next_step(redacted:)
          return 'Next: remove `import SecureKeys` and change `key(for: .name)` to `key(for: \\.name).reveal()`.' if redacted

          'Next: remove `import SecureKeys` and change `key(for: .name)` to `key(for: \\.name)` (or use `SecureKeys.name`).'
        end

        # "Debug=development,Release=production" => {"Debug" => "development", "Release" => "production"}
        def environments
          option(:environments).to_s.split(',').to_h do |pair|
            configuration, name = pair.split('=', 2).map(&:strip)
            raise ArgumentError, "Invalid --environments entry '#{pair}' (expected Configuration=environment)" if configuration.to_s.empty? || name.to_s.empty?

            [configuration, name]
          end
        end
      end
    end
  end
end
