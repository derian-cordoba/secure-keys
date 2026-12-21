require 'fileutils'
require 'pathname'
require_relative 'paths'

module SecureKeys
  module Infrastructure
    module Generation
      # Deletes the generated file for `source uninstall --clean`, with the folders it leaves empty.
      class OutputCleaner
        # @param directory [String] the folder that holds the .xcodeproj
        def initialize(directory:)
          @root = Pathname.new(directory).expand_path
        end

        # Deletes the file and the folders above it that become empty, up to the project folder,
        # then .secure-keys/ itself when only the .gitignore that generation wrote is left
        # @param output [String] the generated file, relative to the project folder
        # @return [Boolean] whether the file existed
        def delete(output)
          path = @root.join(output).expand_path
          return false unless path.file?

          path.delete
          directory = path.dirname
          while directory.to_s.start_with?("#{@root}/") && directory.empty?
            directory.rmdir
            directory = directory.dirname
          end
          remove_keys_directory(@root.join(KEYS_DIRECTORY))
          true
        end

        private

        def remove_keys_directory(keys)
          ignore = keys.join('.gitignore')
          return unless keys.directory? && keys.children == [ignore] && ignore.read == "*\n"

          FileUtils.rm_rf(keys)
        end
      end
    end
  end
end
