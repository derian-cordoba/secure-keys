require 'open3'
require 'shellwords'
require_relative '../generation/build_phase_installer'

module SecureKeys
  module Infrastructure
    module Diagnostics
      # program: the executable the phase command starts with ("bundle" for "bundle exec secure-keys")
      # phase_path: where the build phase finds it, or nil
      # shell_path: where the current shell finds it, or nil
      CommandResolution = Data.define(:program, :phase_path, :shell_path)

      # Looks up the toolchain the build phase depends on.
      class ToolchainInspector
        # Xcode starts script phases with a minimal PATH, not the user's shell profile
        XCODE_PATH = %w[/usr/bin /bin /usr/sbin /sbin].freeze

        # @param run [#call] runs an argv, returns [output, success]
        def initialize(variables: ENV, run: nil)
          @variables = variables
          @run = run || lambda do |argv|
            output, status = Open3.capture2e(*argv)
            [output, status.success?]
          rescue SystemCallError
            ['', false]
          end
        end

        # @return [String, nil] e.g. "6.1.2"
        def swift_version
          [%w[xcrun swift --version], %w[swift --version]].each do |argv|
            output, success = @run.call(argv)
            version = output[/Swift version (\d+(?:\.\d+)+)/, 1] if success
            return version if version
          end
          nil
        end

        # @param ci_mode [Boolean] in CI, xcodebuild passes the job's PATH through to the phase
        def resolve(command:, ci_mode: false)
          program = Shellwords.split(command.to_s).first.to_s
          CommandResolution.new(
            program:,
            phase_path: find(program, phase_directories(ci_mode:)),
            shell_path: find(program, @variables['PATH'].to_s.split(File::PATH_SEPARATOR))
          )
        end

        private

        def phase_directories(ci_mode:)
          base = ci_mode ? @variables['PATH'].to_s.split(File::PATH_SEPARATOR) : XCODE_PATH
          base + Infrastructure::Generation::BuildPhaseInstaller::PHASE_PATH_ENTRIES.map { |entry| entry.sub('$HOME', @variables['HOME'].to_s) }
        end

        def find(program, directories)
          return if program.empty?
          return (executable?(program) ? program : nil) if program.include?('/')

          directories.reject(&:empty?).map { |directory| File.join(directory, program) }.find { |path| executable?(path) }
        end

        def executable?(path)
          File.file?(path) && File.executable?(path)
        end
      end
    end
  end
end
