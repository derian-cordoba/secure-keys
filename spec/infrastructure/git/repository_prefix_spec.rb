require 'tmpdir'
require 'fileutils'
require 'secure_keys/infrastructure/git/repository_prefix'

describe(SecureKeys::Infrastructure::Git::RepositoryPrefix) do
  around do |example|
    Dir.mktmpdir { |dir| (@dir = File.realpath(dir)) && example.run }
  end

  it('should name the folder from the repository root') do
    system('git', 'init', '-q', @dir, exception: true)
    FileUtils.mkdir_p(File.join(@dir, 'apps', 'ios'))

    expect(described_class.new.call(directory: File.join(@dir, 'apps', 'ios'))).to(eq('apps/ios/'))
    expect(described_class.new.call(directory: @dir)).to(eq(''))
  end

  it('should take the folder as the root outside a repository, or without git') do
    runner = instance_double(SecureKeys::Infrastructure::ProcessRunner)
    allow(runner).to(receive(:capture).and_raise(Errno::ENOENT))

    expect(described_class.new(runner:).call(directory: @dir)).to(eq(''))
  end
end
