require 'tmpdir'
require 'fileutils'
require_relative '../generation/swift'

module SecureKeys
  module Environment
    class ArtifactStore
      def build(output:, &block)
        destination = File.expand_path(output)
        Dir.mktmpdir('secure-keys-build-') do |workspace|
          Dir.chdir(workspace, &block)
          name = Swift::XCFRAMEWORK_DIRECTORY
          artifact = File.join(workspace, Swift::KEYS_DIRECTORY, name)

          raise Error, "Build did not produce #{name}" unless File.directory?(artifact)

          FileUtils.mkdir_p(destination)

          Dir.mktmpdir('.secure-keys-install-', destination) do |staging|
            incoming = File.join(staging, name)
            previous = File.join(staging, 'previous')
            target = File.join(destination, name)

            FileUtils.mv(artifact, incoming)
            File.rename(target, previous) if File.exist?(target)

            begin
              File.rename(incoming, target)
            rescue SystemCallError
              File.rename(previous, target) if File.exist?(previous)
              raise
            end
          end
        end
      end
    end
  end
end
