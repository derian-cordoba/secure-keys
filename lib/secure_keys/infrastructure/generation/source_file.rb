require 'fileutils'
require 'tempfile'
require_relative 'swift'

module SecureKeys
  module Swift
    # Writes the generated Swift source atomically, so Xcode never compiles a
    # half-written file, and keeps the default output folder out of git.
    class SourceFile
      DEFAULT_PATH = File.join(KEYS_DIRECTORY, 'Generated', 'SecureKeys.swift').freeze

      def write(path:, content:)
        directory = File.dirname(File.expand_path(path))
        FileUtils.mkdir_p(directory)
        ignore_keys_directory(path:)

        Tempfile.create(['.SecureKeys', '.swift'], directory) do |file|
          file.write(content)
          file.close
          File.chmod(0o600, file.path)
          File.rename(file.path, path)
        end
        path
      end

      private

      # When writing inside .secure-keys/, make sure git ignores it even if the
      # project's own .gitignore does not list it.
      def ignore_keys_directory(path:)
        expanded = File.expand_path(path)
        keys_directory = File.expand_path(KEYS_DIRECTORY)
        return unless expanded.start_with?("#{keys_directory}#{File::SEPARATOR}")

        ignore = File.join(keys_directory, '.gitignore')
        File.write(ignore, "*\n") unless File.exist?(ignore)
      end
    end
  end
end
