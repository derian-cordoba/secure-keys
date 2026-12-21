require 'fileutils'
require 'json'
require_relative '../../../../errors'

module SecureKeys
  module Infrastructure
    module Generation
      module Projects
        class JSONProject
          # The project.xcproj file: JSON with trailing commas, as Xcode 27 writes it. Knows whether
          # the parsed content changed, and replaces the file atomically.
          class Document
            FILE_NAME = 'project.xcproj'.freeze

            # @return [Hash] the parsed document, edited in place by the other JSONProject parts
            attr_reader :root

            # @param path [String] the .xcodeproj folder
            # @raise [SecureKeys::UsageError] when the file can't be read or isn't valid JSON
            def self.read(path)
              file = File.join(path.to_s, FILE_NAME)
              new(path: path.to_s, root: JSON.parse(File.read(file), allow_trailing_comma: true))
            rescue SystemCallError => e
              raise SecureKeys::UsageError, "Can't open #{File.basename(path.to_s)}: #{e.message}"
            rescue JSON::ParserError
              # The parser's message quotes the file; one line is enough
              raise SecureKeys::UsageError, "Can't open #{File.basename(path.to_s)}: #{FILE_NAME} isn't valid JSON"
            end

            def initialize(path:, root:)
              @path = path
              @root = root
              @saved = copy(root)
            end

            # @return [String] the .xcodeproj folder's name
            def name
              File.basename(@path)
            end

            # @return [String] the folder that holds the .xcodeproj
            def directory
              File.dirname(File.expand_path(@path))
            end

            def changed?
              @root != @saved
            end

            # Writes the document when it changed
            # @param formatter [#call] formats it the way Xcode does, or returns nil
            # @return [Symbol] :unchanged, :formatted or :unformatted (valid JSON that Xcode reformats on its next save)
            def save(formatter)
              return :unchanged unless changed?

              content = "#{JSON.pretty_generate(@root)}\n"
              formatted = formatter.call(content, directory:)
              write(formatted || content)
              @saved = copy(@root)
              formatted ? :formatted : :unformatted
            end

            private

            def file
              File.join(@path, FILE_NAME)
            end

            # Replaces project.xcproj atomically, keeping its permissions, so Xcode never sees half a file
            def write(content)
              temporary = File.join(@path, ".#{FILE_NAME}.#{Process.pid}.tmp")
              File.write(temporary, content)
              File.chmod(File.stat(file).mode & 0o777, temporary)
              File.rename(temporary, file)
            ensure
              FileUtils.rm_f(temporary) if temporary
            end

            def copy(value)
              Marshal.load(Marshal.dump(value))
            end
          end
        end
      end
    end
  end
end
