require 'fileutils'
require 'tempfile'
require 'tmpdir'

module SecureKeys
  module Infrastructure
    module Files
      # Replaces a file atomically, so a reader (Xcode, git) never sees half of it.
      #
      # The temporary file is made in the system's temporary folder, not next to the file: Xcode's
      # user script sandbox (ENABLE_USER_SCRIPT_SANDBOXING, on by default) lets a Run Script phase
      # create only the files it declares as outputs, and the temporary folder. Renaming into a
      # declared output is allowed. When the two folders are on different volumes, where a rename
      # can't cross, the temporary file is made next to the file instead.
      module AtomicFile
        module_function

        # @param path [String]
        # @param content [String]
        # @param mode [Integer] permissions of the new file
        # @return [String] +path+
        def write(path:, content:, mode:)
          FileUtils.mkdir_p(File.dirname(File.expand_path(path)))
          replace(path:, content:, mode:, directory: Dir.tmpdir)
        rescue Errno::EXDEV
          replace(path:, content:, mode:, directory: File.dirname(File.expand_path(path)))
        end

        def replace(path:, content:, mode:, directory:)
          Tempfile.create([".#{File.basename(path)}", '.tmp'], directory) do |file|
            file.write(content)
            file.close
            File.chmod(mode, file.path)
            File.rename(file.path, path)
          end
          path
        end
      end
    end
  end
end
