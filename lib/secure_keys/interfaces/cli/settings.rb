module SecureKeys
  module CLI
    # Settings shared by the commands that read secrets: whether this is CI, and the default
    # name-list identifier and delimiter (each from its option, then SECURE_KEYS_<NAME>).
    class Settings
      DEFAULT_IDENTIFIER = 'secure-keys'.freeze
      DEFAULT_DELIMITER = ','.freeze

      # Jenkins, Travis CI, GitLab, GitHub Actions, … (the list fastlane uses)
      CI_VARIABLES = %w[
        JENKINS_HOME JENKINS_URL TRAVIS CI APPCENTER_BUILD_ID TEAMCITY_VERSION GO_PIPELINE_NAME bamboo_buildKey
        GITLAB_CI XCS TF_BUILD GITHUB_ACTION GITHUB_ACTIONS BITRISE_IO BUDDY CODEBUILD_BUILD_ARN
      ].freeze

      # @param options [Options]
      def initialize(options:, env: ENV)
        @options = options
        @env = env
      end

      def ci?
        @env.key?('CIRCLECI') || CI_VARIABLES.any? { |name| set?(@env.fetch(name, nil)) } || @options.flag?(:ci)
      end

      def identifier
        @options.fetch(:identifier, DEFAULT_IDENTIFIER)
      end

      def delimiter
        @options.fetch(:delimiter, DEFAULT_DELIMITER)
      end

      def verbose?
        @options.flag?(:verbose)
      end

      private

      # Many CI systems put a URL, path, version or ID in their variable rather than "true",
      # so any value counts unless it is empty or explicitly false (CI=false, CI=0)
      def set?(value)
        !value.to_s.strip.empty? && !value.to_s.strip.match?(/\A(false|f|no|n|0)\z/i)
      end
    end
  end
end
