require_relative '../../errors'
require 'open3'

module SecureKeys
  module Infrastructure
    class ProcessFailure < SecureKeys::Error; end

    class ProcessRunner
      def capture(argv:, directory: '.')
        stdout, stderr, status = Open3.capture3(*argv, chdir: directory)
        raise ProcessFailure, "#{argv.first} failed (#{status.exitstatus}): #{stderr}" unless status.success?

        stdout
      end
    end
  end
end
