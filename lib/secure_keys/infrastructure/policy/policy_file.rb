require 'yaml'
require_relative '../../domain/policy/organization_policy'

module SecureKeys
  module Infrastructure
    module Policy
      # Reads the organization policy: the file passed with --policy (or SECURE_KEYS_POLICY), else
      # .secure-keys-policy.yml in the current folder, which is $SRCROOT in the build phase.
      class PolicyFile
        DEFAULT_PATH = '.secure-keys-policy.yml'.freeze

        # @param path [String, nil] an explicit file, which must exist
        # @param directory [String] where the default file is looked up
        # @param env [Hash] tells whether this runs in an Xcode build (SRCROOT), for messages
        def initialize(path: nil, directory: Dir.pwd, env: ENV)
          @path = path
          @directory = directory
          @env = env
        end

        # @return [Domain::Policy::OrganizationPolicy, nil] nil when there is no policy
        # @raise [Domain::Policy::InvalidPolicy] for a missing explicit file, bad YAML or bad rules
        def load
          path = @path || File.join(@directory, DEFAULT_PATH)
          unless File.file?(path)
            raise Domain::Policy::InvalidPolicy, "The organization policy #{@path} was not found" if @path

            return
          end

          origin = @path || DEFAULT_PATH
          Domain::Policy::OrganizationPolicy.parse(data: YAML.safe_load_file(path), origin:)
        rescue Psych::Exception => e
          raise Domain::Policy::InvalidPolicy, "#{origin}: invalid YAML (#{e.message.lines.first.to_s.strip})"
        rescue Errno::EPERM, Errno::EACCES
          # The file exists but can't be read: in a build, Xcode's user script sandbox denies a file
          # the phase doesn't declare as an input. Failing keeps the policy from being skipped.
          raise Domain::Policy::InvalidPolicy, unreadable(origin)
        end

        private

        def unreadable(origin)
          message = "The organization policy #{origin} can't be read"
          return "#{message} (permission denied)" if @env['SRCROOT'].to_s.empty?

          sandbox = "#{message}: Xcode's user script sandbox blocks files the build phase doesn't list as inputs"
          if @path
            "#{sandbox}. Copy it over #{DEFAULT_PATH} in the project folder, which the phase lists, " \
              'instead of pointing SECURE_KEYS_POLICY at it'
          else
            "#{sandbox}. Run 'secure-keys source install' again (or print the phase again with " \
              "'secure-keys source phase'), so the phase lists #{DEFAULT_PATH}"
          end
        end
      end
    end
  end
end
