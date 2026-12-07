require 'core/utils/swift/swift'

describe(SecureKeys::Swift) do
  it('should generate the xcframework directory name for Debug') do
    # given
    expected_name = 'SecureKeys-Debug.xcframework'

    # when / then
    expect(SecureKeys::Swift.xcframework_directory_for(configuration: 'Debug')).to(eq(expected_name))
  end

  it('should generate the xcframework directory name for Release') do
    # given
    expected_name = 'SecureKeys-Release.xcframework'

    # when / then
    expect(SecureKeys::Swift.xcframework_directory_for(configuration: 'Release')).to(eq(expected_name))
  end

  it('should generate the xcframework directory name for any custom configuration') do
    # given
    expected_name = 'SecureKeys-Staging.xcframework'

    # when / then
    expect(SecureKeys::Swift.xcframework_directory_for(configuration: 'Staging')).to(eq(expected_name))
  end

  it('should always prefix the xcframework directory name with the package name') do
    # when / then
    %w[Debug Release AdHoc Staging].each do |configuration|
      result = SecureKeys::Swift.xcframework_directory_for(configuration:)
      expect(result).to(start_with("#{SecureKeys::Swift::SWIFT_PACKAGE_NAME}-"))
      expect(result).to(end_with('.xcframework'))
    end
  end
end
