require 'open3'

module SecureKeys
  module Infrastructure
    module Secrets
      # Runs a program without a shell and captures what it prints.
      class CommandRunner
        # status: the exit status (nil when it was killed); out / err: what it printed
        Result = Data.define(:status, :out, :err) do
          def success?
            status&.zero? || false
          end
        end

        # Seconds a stopped program gets to exit after TERM, before KILL
        GRACE = 2

        # The program isn't installed, or isn't on PATH
        class NotFound < StandardError; end

        # The program didn't finish in time and was stopped
        class TimedOut < StandardError; end

        # @param argv [Array<String>] the program and its arguments; never passed through a shell
        # @param timeout [Numeric] seconds before the program is stopped
        # @return [Result]
        # @raise [NotFound, TimedOut]
        def call(argv:, timeout:)
          Open3.popen3(*argv, pgroup: true) do |stdin, stdout, stderr, wait|
            # Nothing may wait for input: a build phase has no one to answer
            stdin.close
            out = reader(stdout)
            err = reader(stderr)

            unless wait.join(timeout)
              stop(wait)
              [out, err].each { |thread| thread.join(GRACE) }
              raise TimedOut, "#{File.basename(argv.first)} didn't finish within #{timeout}s"
            end

            Result.new(status: wait.value.exitstatus, out: out.value.to_s, err: err.value.to_s)
          end
        rescue Errno::ENOENT, Errno::EACCES
          raise NotFound, "#{argv.first} not found"
        end

        private

        def reader(io)
          Thread.new do
            Thread.current.report_on_exception = false
            io.read
          rescue IOError
            ''
          end
        end

        # The program runs in its own process group, so whatever it started is stopped too
        def stop(wait)
          signal('TERM', wait.pid)
          signal('KILL', wait.pid) unless wait.join(GRACE)
        end

        def signal(name, pid)
          Process.kill(name, -pid)
        rescue Errno::ESRCH, Errno::EPERM
          nil
        end
      end
    end
  end
end
