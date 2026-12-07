require_relative '../domain/secrets/encrypted_secret'
require_relative '../domain/secrets/secret_name'

module SecureKeys
  module Application
    GenerationRequest = Data.define(:identifier, :delimiter, :names, :configurations, :build)

    class GenerateFramework
      def initialize(
        source:,
        cipher:,
        workspace:,
        framework:,
        integrator:
      )
        @source = source
        @cipher = cipher
        @workspace = workspace
        @framework = framework
        @integrator = integrator
      end

      def call(request:)
        build(request:) if request.build
        @integrator.configure_xcframework_to_xcodeproj
      end

      private

      def build(request:)
        names = request.names || @source.fetch(key: request.identifier).to_s.split(request.delimiter)
        secrets = names.map { |key| Domain::SecretName.new(value: key) }.reject { |key| key.value.empty? }.map do |name|
          value = @source.fetch(key: name.value)
          raise Domain::SecretUnavailable, "Missing secret: #{name.value}" if value.nil?

          payload = @cipher.encrypt(value:)
          Core::Models::EncryptedSecret.from_encryption(
            name: name.swift_name,
            encrypted_data: payload
          )
        end

        @workspace.prepare
        begin
          @workspace.write(secrets:, key_bytes: @cipher.secure_key_bytes)
          if request.configurations.empty?
            @framework.generate
          else
            request.configurations.each { |configuration| @framework.generate_for(configuration:) }
          end
        ensure
          @workspace.clean
        end
      end
    end
  end
end
