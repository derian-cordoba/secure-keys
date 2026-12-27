require 'date'
require 'yaml'
require_relative '../../domain/policy/organization_policy'

module SecureKeys
  module Infrastructure
    module Policy
      # Turns a policy file's YAML into an OrganizationPolicy dated today, and explains a file the
      # build can't read: inside Xcode's user script sandbox, an undeclared input is denied.
      class PolicyReader
        DEFAULT_PATH = '.secure-keys-policy.yml'.freeze

        # @param env [Hash] tells whether this runs in an Xcode build (SRCROOT), for messages
        # @param clock [#call] the current time, for exceptions' expiry dates (compared in UTC)
        def initialize(env: ENV, clock: -> { Time.now })
          @env = env
          @clock = clock
        end

        # @param origin [String] the file, for messages
        # @param input [String, nil] the path the build phase declares to read it; nil for a file it
        #   can't declare, such as one SECURE_KEYS_POLICY points at
        # @yieldreturn [String] the YAML
        # @return [Domain::Policy::OrganizationPolicy]
        # @raise [Domain::Policy::InvalidPolicy] for bad YAML, bad rules, or a file that can't be read
        def read(origin:, input:)
          # Dates are allowed for exceptions' `expires: 2027-03-31`
          data = YAML.safe_load(yield, permitted_classes: [Date], filename: origin)
          Domain::Policy::OrganizationPolicy.parse(data:, origin:, today: @clock.call.utc.to_date)
        rescue Psych::SyntaxError => e
          # Its message starts with the file name, which +origin+ already gives
          raise Domain::Policy::InvalidPolicy, "#{origin}: invalid YAML (#{e.problem}, line #{e.line} column #{e.column})"
        rescue Psych::Exception => e
          raise Domain::Policy::InvalidPolicy, "#{origin}: invalid YAML (#{e.message.lines.first.to_s.strip})"
        rescue Errno::EPERM, Errno::EACCES
          # The file exists but can't be read. Failing keeps the policy from being skipped.
          raise Domain::Policy::InvalidPolicy, unreadable(origin:, input:)
        end

        private

        def unreadable(origin:, input:)
          message = "The organization policy #{origin} can't be read"
          return "#{message} (permission denied)" if @env['SRCROOT'].to_s.empty?

          sandbox = "#{message}: Xcode's user script sandbox blocks files the build phase doesn't list as inputs"
          return "#{sandbox}. Run 'secure-keys source install' again (or print the phase again with 'secure-keys source phase'), so the phase lists #{input}" if input

          "#{sandbox}. Copy it over #{DEFAULT_PATH} in the project folder, which the phase lists, instead of pointing SECURE_KEYS_POLICY at it"
        end
      end
    end
  end
end
