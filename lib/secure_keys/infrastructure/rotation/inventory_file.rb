require 'json'
require 'pathname'
require 'time'
require_relative '../files/atomic_file'
require_relative '../generation/keys_directory'
require_relative '../generation/paths'
require_relative '../../../version'

module SecureKeys
  module Infrastructure
    module Rotation
      # What one build embedded and how old each value was: names, change dates and limits, never a
      # value or a hash of one. It lives in the git-ignored .secure-keys/ folder; CI can keep it as
      # an artifact, to tell which build of the app carries a value that has since been rotated.
      class InventoryFile
        DEFAULT_PATH = File.join(Generation::KEYS_DIRECTORY, 'inventory.json').freeze
        SCHEMA_VERSION = 1

        # @param path [String]
        # @param env [Hash] the build phase's environment: the sandbox, the configuration and the app
        # @param clock [#call]
        def initialize(path: DEFAULT_PATH, env: ENV, clock: -> { Time.now })
          @path = path
          @env = env
          @clock = clock
        end

        attr_reader :path

        # @param statuses [Array<Domain::Rotation::Status>]
        # @param environment [String, nil] the environment from .secure-keys.yml
        # @param backend [String] where the values came from
        # @return [Symbol] :written, or :blocked when Xcode's user script sandbox wouldn't let the
        #   phase write it (a phase installed before rotation was configured doesn't declare it)
        def write(statuses:, environment:, backend:)
          return :blocked if blocked?

          Generation::KeysDirectory.ignore(@path, env: @env)
          content = "#{JSON.pretty_generate(document(statuses:, environment:, backend:))}\n"
          Files::AtomicFile.write(path: @path, content:, mode: 0o600)
          :written
        end

        # @return [Hash]
        def document(statuses:, environment:, backend:)
          {
            schema_version: SCHEMA_VERSION,
            generated_at: @clock.call.utc.iso8601,
            secure_keys: SecureKeys::VERSION,
            environment:,
            source: backend,
            configuration: setting('CONFIGURATION'),
            app: {
              bundle_id: setting('PRODUCT_BUNDLE_IDENTIFIER'),
              version: setting('MARKETING_VERSION'),
              build: setting('CURRENT_PROJECT_VERSION')
            },
            secrets: statuses.map { |status| secret(status) }
          }
        end

        private

        def blocked?
          Generation::KeysDirectory.sandboxed?(@env) &&
            !Generation::KeysDirectory.declared?(Pathname.new(File.expand_path(@path)), @env)
        end

        def secret(status)
          {
            name: status.name,
            changed_at: status.changed_at&.utc&.iso8601,
            age_seconds: status.age,
            max_age_seconds: status.max_age,
            status: status.state
          }
        end

        def setting(name)
          value = @env.fetch(name, '').to_s.strip
          value.empty? ? nil : value
        end
      end
    end
  end
end
