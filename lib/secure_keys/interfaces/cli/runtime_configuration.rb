require_relative 'generation/handler'
require_relative '../../infrastructure/generation/swift'

module SecureKeys
  module Globals
    module_function

    # Source: https://github.com/fastlane/fastlane/blob/b626fb18597eee88de0e08beba77070e2fecc299/fastlane_core/lib/fastlane_core/helper.rb#L73
    # Check if the current build is running on a CI
    # @return [Bool] true if the current build is running on a CI
    def ci?
      return true if circle_ci?

      CI_VARIABLES.any? do |name|
        ci_variable_set?(ENV.fetch(name, nil))
      end || Core::Console::Argument::Handler.fetch(key: :ci).to_s.to_boolean
    end

    # Jenkins, Travis CI, GitLab, GitHub Actions, … (the list fastlane uses)
    CI_VARIABLES = %w[
      JENKINS_HOME JENKINS_URL TRAVIS CI APPCENTER_BUILD_ID TEAMCITY_VERSION GO_PIPELINE_NAME bamboo_buildKey
      GITLAB_CI XCS TF_BUILD GITHUB_ACTION GITHUB_ACTIONS BITRISE_IO BUDDY CODEBUILD_BUILD_ARN
    ].freeze

    # Many CI systems put a URL, path, version or ID in their variable rather than "true",
    # so any value counts unless it is empty or explicitly false (CI=false, CI=0)
    def ci_variable_set?(value)
      !value.to_s.strip.empty? && !value.to_s.strip.match?(/\A(false|f|no|n|0)\z/i)
    end

    # Check if the current build is running on CircleCI
    # @return [Bool] true if the current build is running on CircleCI
    def circle_ci?
      ENV.key?('CIRCLECI')
    end

    # Check if the current instance is verbose
    # @return [Bool] true if the current instance is verbose
    def verbose?
      Core::Console::Argument::Handler.fetch(key: :verbose)
                                      .to_s
                                      .to_boolean
    end

    # Check if the SecureKeys XCFramework should be generated
    # @return [Bool] true if the SecureKeys XCFramework should be generated
    def generate_xcframework?
      Core::Console::Argument::Handler.fetch(key: :generate)
                                      .to_s
                                      .to_boolean
    end

    # Check if the SecureKeys XCFramework should be replaced
    # @return [Bool] true if the SecureKeys XCFramework should be replaced
    def replace_xcframework?
      Core::Console::Argument::Handler.fetch(key: %i[xcframework replace])
                                      .to_s
                                      .to_boolean
    end

    # Check if the SecureKeys XCFramework should be added
    # @return [Bool] true if the SecureKeys XCFramework should be added
    def add_xcframework?
      Core::Console::Argument::Handler.fetch(key: %i[xcframework add])
                                      .to_s
                                      .to_boolean
    end

    # Returns the Xcode project path
    # @return [String] Xcode project path
    def xcodeproj_path
      Core::Console::Argument::Handler.fetch(
        key: %i[xcframework xcodeproj],
        default: Dir.glob('**/*.xcodeproj').first
      )
    end

    # Returns the secure keys XCFramework path
    # @return [String] secure keys XCFramework path
    def secure_keys_xcframework_path
      Dir.glob("**/#{Swift::KEYS_DIRECTORY}/#{Swift::XCFRAMEWORK_DIRECTORY}").first
    end

    # Determine the secret keys source based on the environment
    # @return [Object] secret keys source
    def secret_keys_source
      return SecureKeys::Core::Environment::CI.new if ci?

      SecureKeys::Core::Environment::Keychain.new
    end

    # Returns the build configuration to use for the XCFramework
    # @return [String] build configuration (e.g. 'Debug', 'Release')
    def xcframework_configuration
      Core::Console::Argument::Handler.fetch(
        key: %i[xcframework configuration],
        default: 'Release'
      )
    end

    # Returns the supported iOS platforms
    # @return [Array] supported iOS platforms
    def ios_platforms
      [
        {
          name: 'iOS Simulator',
          path: 'iphonesimulator'
        },
        {
          name: 'iOS',
          path: 'iphoneos'
        }
      ]
    end

    # Returns the identifier to get all the key names
    # @return [String] key access identifier
    def key_access_identifier
      Core::Console::Argument::Handler.fetch(
        key: :identifier,
        default: default_key_access_identifier
      )
    end

    # Returns the keys delimiter
    # @return [String] keys delimiter
    def key_delimiter
      Core::Console::Argument::Handler.fetch(
        key: :delimiter,
        default: default_key_delimiter
      )
    end

    # Returns the default key access identifier
    # @return [String] default key access identifier
    def default_key_access_identifier
      'secure-keys'
    end

    # Returns the default keys delimiter
    # @return [String] default keys delimiter
    def default_key_delimiter
      ','
    end
  end
end
