require_relative '../interfaces/cli/runtime_configuration'
require_relative '../infrastructure/secrets/environment_secret_source'
require_relative '../infrastructure/secrets/keychain_secret_source'
require_relative '../infrastructure/generation/writer'
require_relative '../infrastructure/generation/package'
require_relative '../infrastructure/generation/swift'
require_relative '../infrastructure/generation/xcframework'
require_relative '../infrastructure/encryption/aes_gcm'
require_relative '../domain/secrets/encrypted_secret'

require_relative '../application/generate_framework'
require_relative '../infrastructure/generation/workspace'

module SecureKeys
  module Core
    class Generator
      def initialize(
        cipher: OpenSSL::Cipher.new,
        secrets_source: Globals.secret_keys_source,
        xcframework: nil,
        key_names: nil,
        key_identifier: Globals.key_access_identifier,
        delimiter: Globals.key_delimiter
      )
        @handler = Application::GenerateFramework.new(
          source: secrets_source,
          cipher:,
          framework: xcframework || Swift::XCFramework.new,
          integrator: xcframework || Swift::ProjectIntegration.new,
          workspace: Swift::Workspace.new
        )

        @request = Application::GenerationRequest.new(
          identifier: key_identifier,
          delimiter:,
          names: key_names,
          configurations: Globals.xcframework_configurations,
          build: Globals.generate_xcframework?
        )
      end

      XCFRAMEWORK_DEPRECATION = 'XCFramework generation is deprecated and will be removed in secure-keys 2.0. ' \
                                'A compiled framework does not hide its key or ciphertext from anyone with the app binary. ' \
                                "Switch to the build-phase mode: 'secure-keys source install --target <YourApp>'.".freeze

      def generate
        Console::Logger.deprecated(message: XCFRAMEWORK_DEPRECATION) if @request.build
        @handler.call(request: @request)
      end
    end
  end
end
