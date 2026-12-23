require 'open3'
require 'shellwords'
require_relative '../generation/build_phase_installer'

module SecureKeys
  module Infrastructure
    module Diagnostics
      # An executable the phase could run, and the version of the Ruby it runs on in the build
      # phase, such as "2.6.10": known for ruby itself and for scripts with a ruby shebang
      # (RubyGems' wrappers, macOS's /usr/bin/bundle), nil when only running it would tell
      # (rbenv shims, Homebrew's wrapper), which choose their Ruby themselves.
      CommandCandidate = Data.define(:path, :ruby)

      # program: the executable the phase command starts with ("bundle" for "bundle exec secure-keys")
      # arguments: the rest of the command (["exec", "secure-keys"])
      # phase_path: where the build phase finds it, or nil
      # shell_path: where the current shell finds it, or nil
      # candidates: every executable with that name on the phase's PATH, in order, then the shell's
      CommandResolution = Data.define(:program, :arguments, :phase_path, :shell_path, :candidates) do
        def initialize(program:, phase_path:, shell_path:, arguments: [], candidates: [])
          super
        end

        # @return [String, nil] the Ruby the phase runs the command on, when known
        def phase_ruby
          candidates.find { |candidate| candidate.path == phase_path }&.ruby
        end
      end

      # Looks up the toolchain the build phase depends on.
      class ToolchainInspector
        # Xcode starts script phases with a minimal PATH, not the user's shell profile
        XCODE_PATH = %w[/usr/bin /bin /usr/sbin /sbin].freeze

        # macOS's own Ruby (2.6), which the phase's PATH line treats as no Ruby chosen
        SYSTEM_RUBY = '/usr/bin/ruby'.freeze

        # The probes run what the build phase would, and a build from Xcode doesn't have the
        # variables `bundle exec secure-keys doctor` sets. With RUBYOPT=-rbundler/setup, another
        # Ruby fails to start, and its version would go unreported.
        PROBE_ENVIRONMENT = { 'RUBYOPT' => nil, 'RUBYLIB' => nil, 'BUNDLER_SETUP' => nil }.freeze

        # @param run [#call] runs an argv, returns [output, success]
        # @param xcode_path [Array<String>] the PATH Xcode starts the phase with
        # @param phase_entries [Array<String>] what the phase adds to it, with $HOME unexpanded
        def initialize(variables: ENV, run: nil, xcode_path: XCODE_PATH, phase_entries: Infrastructure::Generation::BuildPhaseInstaller::PHASE_PATH_ENTRIES)
          @variables = variables
          @xcode_path = xcode_path
          @phase_entries = phase_entries
          @run = run || lambda do |argv|
            output, status = Open3.capture2e(PROBE_ENVIRONMENT, *argv)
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
          program, *arguments = Shellwords.split(command.to_s)
          # The phase's shell expands $HOME, as in --command "$HOME/.rbenv/shims/bundle exec secure-keys"
          program = expand_home(program.to_s)
          phase_directories = phase_directories(ci_mode:)
          shell_directories = @variables['PATH'].to_s.split(File::PATH_SEPARATOR)
          paths = find_all(program, phase_directories + shell_directories)

          CommandResolution.new(
            program:,
            arguments:,
            phase_path: find(program, phase_directories),
            shell_path: find(program, shell_directories),
            # Always with the phase's PATH: a `#!/usr/bin/env ruby` script runs whichever ruby
            # comes first there, not the one the shell would pick
            candidates: paths.map { |path| CommandCandidate.new(path:, ruby: ruby_version(path, phase_directories)) }
          )
        end

        private

        # The version of the Ruby that runs the executable at path, found in directories for a
        # `#!/usr/bin/env ruby` shebang
        def ruby_version(path, directories)
          interpreter = ruby_interpreter(path, directories)
          return if interpreter.nil?

          output, success = @run.call([interpreter, '-e', 'print RUBY_VERSION'])
          # Ruby may warn first (an insecure PATH entry, for one); the version is printed last
          output[/(\d+\.\d+(?:\.\d+)?)\s*\z/, 1] if success
        end

        def ruby_interpreter(path, directories)
          return if path.nil?
          return path if File.basename(path) == 'ruby'

          shebang = File.open(path, 'rb') { |file| file.readline.chomp if file.read(2) == '#!' }
          words = shebang.to_s.split
          if File.basename(words.first.to_s) == 'env'
            find('ruby', directories) if words[1] == 'ruby'
          elsif File.basename(words.first.to_s).start_with?('ruby')
            words.first
          end
        rescue SystemCallError, EOFError
          nil
        end

        # As the phase's PATH line orders them: the Ruby managers' folders first when the only Ruby
        # on the starting PATH is macOS's own (or none), last when the caller chose one
        def phase_directories(ci_mode:)
          base = ci_mode ? @variables['PATH'].to_s.split(File::PATH_SEPARATOR) : @xcode_path
          entries = @phase_entries.map { |entry| expand_home(entry) }
          ruby = find('ruby', base)
          ruby.nil? || ruby == SYSTEM_RUBY ? entries + base : base + entries
        end

        def expand_home(path)
          path.sub(%r{\A(?:\$HOME|\$\{HOME\})(?=/|\z)}) { @variables['HOME'].to_s }
        end

        def find(program, directories)
          find_all(program, directories).first
        end

        def find_all(program, directories)
          return [] if program.empty?
          return (executable?(program) ? [program] : []) if program.include?('/')

          directories.reject(&:empty?).map { |directory| File.join(directory, program) }.uniq.select { |path| executable?(path) }
        end

        def executable?(path)
          File.file?(path) && File.executable?(path)
        end
      end
    end
  end
end
