require_relative '../../errors'
require 'fileutils'
require_relative '../process/runner'

module SecureKeys
  module Infrastructure
    # Installs and removes the pre-commit hook that runs `validate scan --staged` and
    # `validate lint --staged`. A hook secure-keys didn't write is never overwritten
    # without force, and is backed up first even then.
    class HookInstaller
      MARKER = '# secure-keys pre-commit hook'.freeze
      DEFAULT_COMMAND = 'secure-keys'.freeze
      # The command is placed inside ${SECURE_KEYS_COMMAND:-...}; keep it to plain words and paths
      COMMAND = %r{\A[\w./:@+=-]+(?: [\w./:@+=-]+)*\z}

      class Error < SecureKeys::Error; end

      # path: the hook file; status: :installed, :updated, :replaced, :removed or :absent;
      # backup: where a replaced hook was saved
      Result = Data.define(:path, :status, :backup)

      # @param hooks_directory [String, nil] defaults to `git rev-parse --git-path hooks`, which
      #   honours core.hooksPath and worktrees
      def initialize(directory: '.', hooks_directory: nil, runner: ProcessRunner.new)
        @directory = directory
        @hooks_directory = hooks_directory
        @runner = runner
      end

      # @raise [Error] outside a git repository, for an unsafe command, or when another hook exists without force
      def install(command: DEFAULT_COMMAND, force: false)
        raise Error, "Unsupported --command '#{command}': use plain words and paths, e.g. \"bundle exec secure-keys\"" unless command.match?(COMMAND)

        existing = File.exist?(path) ? File.read(path) : nil
        ours = existing&.include?(MARKER)
        if existing && !ours && !force
          raise Error,
                "#{path} already exists and wasn't written by secure-keys. " \
                'Add `secure-keys validate scan --staged && secure-keys validate lint --staged` to it, or pass --force to replace it (it is backed up first)'
        end

        backup = back_up if existing && !ours
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, script(command:))
        File.chmod(0o755, path)
        Result.new(path:, status: status_for(existing:, ours:), backup:)
      end

      # Removes the hook only when secure-keys wrote it
      # @raise [Error] when the hook exists but isn't ours
      def uninstall
        return Result.new(path:, status: :absent, backup: nil) unless File.exist?(path)
        raise Error, "#{path} wasn't written by secure-keys; leaving it alone" unless File.read(path).include?(MARKER)

        File.delete(path)
        Result.new(path:, status: :removed, backup: nil)
      end

      def path
        @path ||= File.join(hooks_directory, 'pre-commit')
      end

      private

      def hooks_directory
        @hooks_directory ||= begin
          relative = @runner.capture(argv: %w[git rev-parse --git-path hooks], directory: @directory).strip
          File.expand_path(relative, @directory)
        rescue ProcessFailure, SystemCallError
          raise Error, 'Not a git repository (run this inside one)'
        end
      end

      def status_for(existing:, ours:)
        return :installed unless existing

        ours ? :updated : :replaced
      end

      # pre-commit.secure-keys-backup, or .1, .2… so an earlier backup is never overwritten
      def back_up
        candidate = "#{path}.secure-keys-backup"
        index = 0
        candidate = "#{path}.secure-keys-backup.#{index += 1}" while File.exist?(candidate)
        FileUtils.cp(path, candidate, preserve: true)
        candidate
      end

      def script(command:)
        <<~SH
          #!/bin/sh
          #{MARKER} (installed by `secure-keys hooks install`).
          # Remove it with `secure-keys hooks uninstall`; skip it once with `git commit --no-verify`.
          # Set SECURE_KEYS_COMMAND to run another secure-keys, e.g. "bundle exec secure-keys".
          SECURE_KEYS="${SECURE_KEYS_COMMAND:-#{command}}"
          $SECURE_KEYS validate scan --staged --no-env-file || exit 1
          $SECURE_KEYS validate lint --staged --no-env-file || exit 1
        SH
      end
    end
  end
end
