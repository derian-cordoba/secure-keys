module SecureKeys
  module Swift
    module_function

    # Constants

    # The name of the directory that contains the keys
    KEYS_DIRECTORY = '.secure-keys'.freeze

    # The name of the directory that contains the generated build
    BUILD_DIRECTORY = 'Build'.freeze

    # The name of the Swift Package
    SWIFT_PACKAGE_NAME = 'SecureKeys'.freeze

    # The name of the directory that contains the generated Swift package
    SWIFT_PACKAGE_DIRECTORY = "#{KEYS_DIRECTORY}/Package".freeze

    # The name of the directory that contains the generated xcframework
    XCFRAMEWORK_DIRECTORY = "#{SWIFT_PACKAGE_NAME}.xcframework".freeze

    # Returns the XCFramework directory name for a given configuration
    # @param configuration [String] e.g. 'Debug', 'Release'
    # @return [String] e.g. 'SecureKeys-Debug.xcframework'
    def xcframework_directory_for(configuration:)
      raise ArgumentError, 'Invalid configuration name' unless configuration.match?(/\A[[:alnum:]_][[:alnum:] _.()-]*\z/)

      "#{SWIFT_PACKAGE_NAME}-#{configuration}.xcframework".freeze
    end
  end
end
