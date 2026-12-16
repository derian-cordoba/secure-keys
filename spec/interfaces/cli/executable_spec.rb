require 'version'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# The installed gem has no Gemfile next to bin/. It must not load the Gemfile of the
# directory it runs from (an iOS project's fastlane/CocoaPods Gemfile, for example).
describe('bin/secure-keys') do
  root = File.expand_path('../../..', __dir__)

  around do |example|
    Dir.mktmpdir do |directory|
      @directory = directory
      example.run
    end
  end

  def install_copy(root:, directory:)
    gem_root = File.join(directory, 'gem')
    FileUtils.mkdir_p(gem_root)
    FileUtils.cp_r(File.join(root, 'bin'), gem_root)
    FileUtils.cp_r(File.join(root, 'lib'), gem_root)
    File.join(gem_root, 'bin', 'secure-keys')
  end

  it('should ignore the Gemfile of the current directory when installed as a gem') do
    executable = install_copy(root:, directory: @directory)
    project = File.join(@directory, 'project')
    FileUtils.mkdir_p(project)
    File.write(File.join(project, 'Gemfile'), "source 'https://rubygems.org'\ngem 'a-gem-that-is-not-installed'\n")

    # Load the gem's dependencies the way RubyGems would, without Bundler in the process
    load_path = Gem.loaded_specs.values.flat_map(&:full_require_paths).flat_map { |path| ['-I', path] }
    output, status = Bundler.with_unbundled_env do
      Open3.capture2e(RbConfig.ruby, *load_path, executable, '--version', chdir: project)
    end

    expect(output).to(include("secure-keys version: v#{SecureKeys::VERSION}"))
    expect(status.success?).to(be(true))
  end
end
