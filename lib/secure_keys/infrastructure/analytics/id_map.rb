require 'json'
require_relative '../files/atomic_file'
require_relative '../generation/keys_directory'
require_relative '../generation/paths'

module SecureKeys
  module Infrastructure
    module Analytics
      # The map from analytics IDs back to secret names, so dashboards can be read. It lives in
      # the git-ignored .secure-keys/ folder, is written atomically with 0600 permissions, and is
      # never compiled into the app.
      class IdMap
        DEFAULT_PATH = File.join(Generation::KEYS_DIRECTORY, 'access-ids.json').freeze
        VERSION = 1

        def initialize(path: DEFAULT_PATH)
          @path = path
        end

        attr_reader :path

        # @param ids [Hash{String => String}] name => ID
        # @param env [Hash] the build phase's environment, to know whether it runs sandboxed
        def write(ids:, env: ENV)
          Generation::KeysDirectory.ignore(@path, env:)
          content = "#{JSON.pretty_generate(version: VERSION, ids: ids.invert.sort.to_h)}\n"
          Files::AtomicFile.write(path: @path, content:, mode: 0o600)
        end

        # @return [Hash{String => String}, nil] ID => name, or nil when there is no map yet
        def read
          return unless File.file?(@path)

          JSON.parse(File.read(@path)).fetch('ids')
        rescue JSON::ParserError, KeyError
          nil
        end
      end
    end
  end
end
