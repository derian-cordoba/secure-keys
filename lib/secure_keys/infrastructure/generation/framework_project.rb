require 'xcodeproj'
require_relative 'package'

module SecureKeys
  module Swift
    class FrameworkProject
      NAME = "#{SWIFT_PACKAGE_NAME}.xcodeproj".freeze

      def write(configuration:)
        project = ::Xcodeproj::Project.new(File.join(SWIFT_PACKAGE_DIRECTORY, NAME))
        target = project.new_target(:framework, SWIFT_PACKAGE_NAME, :ios, '13.0')
        type = configuration.casecmp?('Debug') ? :debug : :release
        project.add_build_configuration(configuration, type)
        target.add_build_configuration(configuration, type)

        target.build_configurations.each do |config|
          config.build_settings.merge!(
            'MACH_O_TYPE' => 'staticlib',
            'SWIFT_VERSION' => '5.0',
            'BUILD_LIBRARY_FOR_DISTRIBUTION' => 'YES',
            'DEFINES_MODULE' => 'YES',
            'PRODUCT_BUNDLE_IDENTIFIER' => 'org.securekeys.framework',
            'GENERATE_INFOPLIST_FILE' => 'YES',
            'CODE_SIGNING_ALLOWED' => 'NO',
            'ONLY_ACTIVE_ARCH' => 'NO'
          )
        end

        sources = project.main_group.new_group('Sources', "Sources/#{SWIFT_PACKAGE_NAME}")

        Dir.children(Package::SOURCES).grep(/\.swift\z/).sort.each do |file|
          target.add_file_references([sources.new_file(file)])
        end

        project.save
      end
    end
  end
end
