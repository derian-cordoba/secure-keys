require_relative '../../domain/policy/errors'
require_relative '../encryption/sha256'
require_relative '../files/atomic_file'
require_relative '../generation/keys_directory'
require_relative '../generation/paths'
require_relative 'policy_lock'

module SecureKeys
  module Infrastructure
    module Policy
      # The local copy of a central policy fetched from a URL (`secure-keys policy pull`), in the
      # git-ignored .secure-keys/policy/ folder. Every command reads this copy, so builds never touch
      # the network; lock.json (PolicyLock) records where it came from and its SHA-256, which each
      # read checks (against extends.sha256 when the policy pins one).
      class PolicyCache
        DIRECTORY = "#{Generation::KEYS_DIRECTORY}/policy".freeze
        BASE_PATH = "#{DIRECTORY}/base.yml".freeze
        LOCK_PATH = "#{DIRECTORY}/lock.json".freeze

        # @param directory [String] the project folder ($SRCROOT in a build)
        # @param digest [Encryption::Sha256]
        def initialize(directory: Dir.pwd, digest: Encryption::Sha256.new)
          @directory = directory
          @digest = digest
        end

        # @param reference [Domain::Policy::BaseReference]
        # @return [String] the cached policy's YAML
        # @raise [Domain::Policy::InvalidPolicy] when it is missing, from another URL, or changed
        def read(reference:)
          lock = self.lock
          raise invalid(message: "extends #{reference.label}, which hasn't been fetched: run 'secure-keys policy pull'") if lock.nil? || !File.file?(path(BASE_PATH))
          raise invalid(message: "#{BASE_PATH} was fetched from #{lock.url}, not #{reference.label}: run 'secure-keys policy pull'") unless lock.for?(reference:)

          content = File.binread(path(BASE_PATH))
          check_integrity!(content:, reference:, lock:)
          content.force_encoding(Encoding::UTF_8)
        end

        # @return [String] the SHA-256 of +content+, as extends.sha256 pins it
        def digest(content:)
          @digest.hexdigest(message: content)
        end

        # Saves a fetched policy and its lock
        # @param reference [Domain::Policy::BaseReference]
        # @param content [String] the YAML as fetched, already checked by the caller
        # @param fetched_at [Time]
        # @return [PolicyLock] what was recorded
        def write(reference:, content:, fetched_at:)
          Generation::KeysDirectory.ignore(path(BASE_PATH))
          Files::AtomicFile.write(path: path(BASE_PATH), content:, mode: 0o644)

          lock = PolicyLock.new(url: reference.label, sha256: digest(content:), fetched_at:)
          Files::AtomicFile.write(path: path(LOCK_PATH), content: lock.serialize, mode: 0o644)
          lock
        end

        # @return [PolicyLock, nil] nil without a readable lock
        def lock
          return unless File.file?(path(LOCK_PATH))

          PolicyLock.parse(json: File.read(path(LOCK_PATH)))
        end

        private

        # A pinned reference is checked against its pin; otherwise against what was pulled
        def check_integrity!(content:, reference:, lock:)
          actual = digest(content:)
          if reference.pinned?
            return if reference.pin_matches?(digest: actual)

            raise invalid(message: "#{BASE_PATH} doesn't match extends.sha256 (it is #{actual}): run 'secure-keys policy pull', and check the pin with whoever owns the policy")
          end

          raise invalid(message: "#{BASE_PATH} changed after it was fetched: run 'secure-keys policy pull'") unless actual == lock.sha256
        end

        def invalid(message:)
          Domain::Policy::InvalidPolicy.new("The organization policy #{message}")
        end

        def path(relative)
          File.join(@directory, relative)
        end
      end
    end
  end
end
