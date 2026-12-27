module SecureKeys
  module Application
    # reference: the central policy pulled; lock: what was saved (Infrastructure::Policy::PolicyLock),
    # nil when the reference is a path, which is read from there and has nothing to pull
    PullResult = Data.define(:reference, :lock) do
      def pulled?
        !lock.nil?
      end
    end

    # What `secure-keys policy pull` runs: downloads the central policy a repository's file extends,
    # checks it (its pin, its rules, and that it merges with the file), and keeps it, so builds read
    # it without the network. Performs no I/O itself: every step goes through a port.
    class PullCentralPolicy
      # @param policy_file [#verify_download] checks the download against the repository's file
      # @param fetcher [#call] downloads it
      # @param cache [#digest, #write] keeps it
      # @param clock [#call] the current time, recorded as when it was pulled
      def initialize(policy_file:, fetcher:, cache:, clock: -> { Time.now })
        @policy_file = policy_file
        @fetcher = fetcher
        @cache = cache
        @clock = clock
      end

      # @param reference [Domain::Policy::BaseReference] the repository file's `extends:`
      # @return [PullResult]
      # @raise [Domain::Policy::InvalidPolicy] when it can't be fetched, doesn't match its pin, or
      #   isn't a valid policy; nothing is saved then
      def call(reference:)
        return PullResult.new(reference:, lock: nil) unless reference.remote?

        content = @fetcher.call(reference:)
        @policy_file.verify_download(content:, reference:, digest: @cache.digest(content:))
        PullResult.new(reference:, lock: @cache.write(reference:, content:, fetched_at: @clock.call))
      end
    end
  end
end
