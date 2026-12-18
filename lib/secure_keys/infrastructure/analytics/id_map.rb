require 'fileutils'
require 'json'
require 'tempfile'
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
        def write(ids:)
          directory = File.dirname(File.expand_path(@path))
          FileUtils.mkdir_p(directory)
          ignore_keys_directory
          content = "#{JSON.pretty_generate(version: VERSION, ids: ids.invert.sort.to_h)}\n"
          Tempfile.create(['.access-ids', '.json'], directory) do |file|
            file.write(content)
            file.close
            File.chmod(0o600, file.path)
            File.rename(file.path, @path)
          end
          @path
        end

        # @return [Hash{String => String}, nil] ID => name, or nil when there is no map yet
        def read
          return unless File.file?(@path)

          JSON.parse(File.read(@path)).fetch('ids')
        rescue JSON::ParserError, KeyError
          nil
        end

        private

        def ignore_keys_directory
          keys_directory = File.expand_path(Generation::KEYS_DIRECTORY)
          return unless File.expand_path(@path).start_with?("#{keys_directory}#{File::SEPARATOR}")

          ignore = File.join(keys_directory, '.gitignore')
          File.write(ignore, "*\n") unless File.exist?(ignore)
        end
      end
    end
  end
end
