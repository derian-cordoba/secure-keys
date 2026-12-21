require 'pathname'
require_relative 'paths'

module SecureKeys
  module Infrastructure
    module Generation
      # Keeps the .secure-keys/ folder out of git with its own .gitignore, even when the project's
      # .gitignore doesn't list it. The file ignores itself too, so it's never committed, and each
      # clone writes it again on its first build.
      module KeysDirectory
        IGNORE = "*\n".freeze

        module_function

        # Writes .secure-keys/.gitignore when +path+ is inside a .secure-keys/ folder and the file is
        # missing. Inside Xcode's user script sandbox, a Run Script phase can create only the files it
        # declares as outputs, and any other write fails the build, so the file is written there only
        # when the phase declares it (`source install` does, since 3.3).
        # @param path [String] a file secure-keys writes
        # @param env [Hash] the phase's environment
        # @return [Symbol] :ignored (already there, or written), :outside (not in .secure-keys/) or
        #   :blocked (missing, and the sandbox wouldn't let the phase write it)
        def ignore(path, env: ENV)
          directory = Pathname.new(File.expand_path(path)).ascend.find { |candidate| candidate.basename.to_s == KEYS_DIRECTORY }
          return :outside unless directory

          ignore = directory.join('.gitignore')
          return :ignored if ignore.exist?
          return :blocked if sandboxed?(env) && !declared?(ignore, env)

          directory.mkpath
          ignore.write(IGNORE)
          :ignored
        end

        def sandboxed?(env)
          env['ENABLE_USER_SCRIPT_SANDBOXING'].to_s.casecmp?('YES')
        end

        # Xcode exports a phase's outputs as SCRIPT_OUTPUT_FILE_0 … SCRIPT_OUTPUT_FILE_<count - 1>
        def declared?(file, env)
          env['SCRIPT_OUTPUT_FILE_COUNT'].to_i.times.any? { |index| File.expand_path(env["SCRIPT_OUTPUT_FILE_#{index}"].to_s) == file.to_s }
        end
      end
    end
  end
end
