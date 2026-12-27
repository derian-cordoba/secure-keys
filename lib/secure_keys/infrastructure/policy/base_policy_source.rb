require 'pathname'
require_relative '../../domain/policy/errors'
require_relative 'policy_cache'

module SecureKeys
  module Infrastructure
    module Policy
      # Where the central policy a repository's file extends is read from: the file at its path
      # (relative to the file that extends it), or the copy `secure-keys policy pull` keeps for a URL.
      class BasePolicySource
        # @param local_path [String] the repository's policy file
        # @param directory [String] the project folder, which the build phase's paths are relative to
        # @param cache [PolicyCache]
        def initialize(local_path:, directory:, cache:)
          @local_path = local_path
          @directory = directory
          @cache = cache
        end

        # @param reference [Domain::Policy::BaseReference]
        # @return [String] the central policy's YAML
        # @raise [Domain::Policy::InvalidPolicy] when it is missing, or the copy doesn't check out
        def content(reference:)
          return @cache.read(reference:) if reference.remote?

          path = absolute_path(reference:)
          raise Domain::Policy::InvalidPolicy, "The organization policy extends #{reference.path}, which was not found" unless File.file?(path)

          File.read(path)
        end

        # The file the build phase declares to read it
        # @return [String] relative to the project folder
        def input(reference:)
          inputs(reference:).first
        end

        # Every file the build phase reads for it: Xcode's user script sandbox denies any it doesn't
        # declare. A URL's copy comes with its lock, which each read checks.
        # @return [Array<String>] relative to the project folder
        def inputs(reference:)
          return [PolicyCache::BASE_PATH, PolicyCache::LOCK_PATH] if reference.remote?

          [Pathname.new(absolute_path(reference:)).relative_path_from(Pathname.new(File.expand_path(@directory))).to_s]
        end

        private

        def absolute_path(reference:)
          File.expand_path(reference.path, File.dirname(File.expand_path(@local_path)))
        end
      end
    end
  end
end
