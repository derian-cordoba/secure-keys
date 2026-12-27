require_relative '../../domain/policy/organization_policy'
require_relative 'base_policy_source'
require_relative 'policy_cache'
require_relative 'policy_reader'

module SecureKeys
  module Infrastructure
    module Policy
      # Reads the organization policy: the file passed with --policy (or SECURE_KEYS_POLICY), else
      # .secure-keys-policy.yml in the current folder, which is $SRCROOT in the build phase. When it
      # extends a central policy, that one is read too (BasePolicySource), and the two are merged.
      class PolicyFile
        DEFAULT_PATH = PolicyReader::DEFAULT_PATH

        # @param path [String, nil] an explicit file, which must exist
        # @param directory [String] where the default file is looked up
        # @param env [Hash] tells whether this runs in an Xcode build (SRCROOT), for messages
        # @param clock [#call] the current time, for exceptions' expiry dates (compared in UTC)
        # @param cache [PolicyCache] where a central policy from a URL is kept
        def initialize(path: nil, directory: Dir.pwd, env: ENV, clock: -> { Time.now }, cache: PolicyCache.new(directory:))
          @path = path
          @local_path = path || File.join(directory, DEFAULT_PATH)
          @reader = PolicyReader.new(env:, clock:)
          @base_source = BasePolicySource.new(local_path: @local_path, directory:, cache:)
        end

        # @return [Domain::Policy::OrganizationPolicy, nil] nil when there is no policy
        # @raise [Domain::Policy::InvalidPolicy] for a missing explicit file, bad YAML or bad rules,
        #   or a central policy that is missing, unreadable or doesn't match its pin
        def load
          local = local_policy
          return local if local.nil? || local.base.nil?

          Domain::Policy::OrganizationPolicy.merge(base: base_policy(reference: local.base), local:)
        end

        # The repository's own file, without the policy it extends
        # @return [Domain::Policy::OrganizationPolicy, nil]
        def local_policy
          unless File.file?(@local_path)
            raise Domain::Policy::InvalidPolicy, "The organization policy #{@path} was not found" if @path

            return
          end

          @reader.read(origin: @path || DEFAULT_PATH, input: (DEFAULT_PATH unless @path)) { File.read(@local_path) }
        end

        # Checks a central policy just downloaded for the repository's file, before it is kept: its
        # pin, its rules, and that it merges with the file. Nothing is written.
        # @param content [String] the downloaded YAML
        # @param reference [Domain::Policy::BaseReference]
        # @param digest [String] the SHA-256 of +content+
        # @return [Domain::Policy::OrganizationPolicy] the merged policy
        # @raise [Domain::Policy::InvalidPolicy]
        def verify_download(content:, reference:, digest:)
          unless reference.pin_matches?(digest:)
            raise Domain::Policy::InvalidPolicy,
                  "The organization policy #{reference.label} doesn't match extends.sha256 (it is #{digest}); nothing was saved. Check the pin with whoever owns the policy"
          end

          base = @reader.read(origin: reference.label, input: nil) { content }
          Domain::Policy::OrganizationPolicy.merge(base:, local: local_policy)
        end

        # The files the build phase reads to load the central policy, besides .secure-keys-policy.yml
        # itself, relative to the project folder. An unreadable or invalid file declares none;
        # loading it reports why.
        # @return [Array<String>]
        def base_policy_inputs
          reference = local_policy&.base
          reference ? @base_source.inputs(reference:) : []
        rescue Domain::Policy::InvalidPolicy
          []
        end

        private

        def base_policy(reference:)
          @reader.read(origin: reference.label, input: @base_source.input(reference:)) { @base_source.content(reference:) }
        end
      end
    end
  end
end
