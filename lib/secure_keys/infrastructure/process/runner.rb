require 'open3'
require 'shellwords'
require_relative '../../interfaces/cli/logger'

module SecureKeys
  module Infrastructure
    class ProcessFailure < StandardError; end

    class ProcessRunner
      # Build diagnostics may be streamed. Capture for git diff stays private.
      def build(argv:, directory:)
        Core::Console::Logger.command(command: argv.shelljoin)
        output = +''
        Open3.popen2e(*argv, chdir: directory) do |stdin, stream, process|
          stdin.close
          stream.each_line do |line|
            output << line
            Core::Console::Logger.command_output(command: line.chomp) if Globals.verbose?
          end
          status = process.value
          raise ProcessFailure, "#{argv.first} failed (#{status.exitstatus}): #{output}" unless status.success?
        end
        output
      end

      def capture(argv:, directory: '.')
        stdout, stderr, status = Open3.capture3(*argv, chdir: directory)
        raise ProcessFailure, "#{argv.first} failed (#{status.exitstatus}): #{stderr}" unless status.success?

        stdout
      end
    end
  end
end
