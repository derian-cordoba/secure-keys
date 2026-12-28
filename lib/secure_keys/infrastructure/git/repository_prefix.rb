require_relative '../process/runner'

module SecureKeys
  module Infrastructure
    module Git
      # Where a folder sits inside its git repository (`git rev-parse --show-prefix`), so a report
      # run from an app's folder in a monorepo names files from the repository's root, as code
      # scanning expects. Outside a repository, or without git, the folder is taken as the root.
      class RepositoryPrefix
        # @param runner [ProcessRunner]
        def initialize(runner: ProcessRunner.new)
          @runner = runner
        end

        # @param directory [String]
        # @return [String] e.g. "apps/ios/", or "" at the root or outside a repository
        def call(directory: '.')
          @runner.capture(argv: %w[git rev-parse --show-prefix], directory:).strip
        rescue ProcessFailure, SystemCallError
          ''
        end
      end
    end
  end
end
