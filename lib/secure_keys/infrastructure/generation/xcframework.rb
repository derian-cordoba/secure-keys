require_relative 'project_integration'
require_relative 'framework_project'
require_relative '../process/runner'

module SecureKeys
  module Swift
    class XCFramework
      def initialize(runner: Infrastructure::ProcessRunner.new, project: FrameworkProject.new)
        @runner = runner
        @project = project
      end

      def generate
        build(configuration: Globals.xcframework_configuration, output: XCFRAMEWORK_DIRECTORY)
      end

      def generate_for(configuration:)
        build(configuration:, output: Swift.xcframework_directory_for(configuration:))
      end

      def configure_xcframework_to_xcodeproj
        ProjectIntegration.new.configure_xcframework_to_xcodeproj
      end

      private

      def build(configuration:, output:)
        @project.write(configuration:)
        root = File.expand_path(File.join(KEYS_DIRECTORY, BUILD_DIRECTORY))

        frameworks = Globals.ios_platforms.flat_map do |platform|
          sdk = platform.fetch(:path)
          products = File.join(root, sdk)
          @runner.build(
            argv: [
              'xcodebuild',
              '-project',
              FrameworkProject::NAME,
              '-target',
              SWIFT_PACKAGE_NAME,
              '-configuration',
              configuration,
              '-sdk',
              sdk,
              "CONFIGURATION_BUILD_DIR=#{products}",
              "OBJROOT=#{root}/Intermediates",
              'build'
            ],
            directory: SWIFT_PACKAGE_DIRECTORY
          )

          ['-framework', File.join(products, "#{SWIFT_PACKAGE_NAME}.framework")]
        end

        @runner.build(
          argv: ['xcodebuild', '-create-xcframework', *frameworks, '-output', output],
          directory: root
        )
        publish(root:, output:)
      end

      def publish(root:, output:)
        target = File.join(KEYS_DIRECTORY, output)
        previous = File.join(root, 'previous.xcframework')

        File.rename(target, previous) if File.exist?(target)

        begin
          File.rename(File.join(root, output), target)
        rescue SystemCallError
          File.rename(previous, target) if File.exist?(previous)
          raise
        end

        FileUtils.rm_rf(previous)
      end
    end
  end
end
