require 'tmpdir'
require 'secure_keys/infrastructure/policy/policy_file'

describe(SecureKeys::Infrastructure::Policy::PolicyFile) do
  let(:dir) { Dir.mktmpdir('secure_keys_policy_file_spec') }

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def write(name, content)
    File.join(dir, name).tap { |path| File.write(path, content) }
  end

  it('should have no policy without a file') do
    expect(described_class.new(directory: dir).load).to(be_nil)
  end

  it('should read .secure-keys-policy.yml in the folder') do
    write('.secure-keys-policy.yml', "version: 1\nanalytics: forbidden\n")

    policy = described_class.new(directory: dir).load

    expect(policy.origin).to(eq('.secure-keys-policy.yml'))
    expect(policy.rules.map { |rule| rule.class.name.split('::').last }).to(include('AnalyticsRule'))
  end

  it('should prefer an explicit file, which must exist') do
    write('.secure-keys-policy.yml', "version: 1\n")
    path = write('org.yml', "version: 1\n")

    expect(described_class.new(path:, directory: dir).load.origin).to(eq(path))
    expect { described_class.new(path: File.join(dir, 'missing.yml'), directory: dir).load }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /The organization policy .*missing.yml was not found/))
  end

  it('should report invalid YAML and invalid rules with the file name') do
    write('.secure-keys-policy.yml', "version: 1\nsources: [\n")
    expect { described_class.new(directory: dir).load }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /\A.secure-keys-policy.yml: invalid YAML/))

    write('.secure-keys-policy.yml', "version: 1\nanalytics: maybe\n")
    expect { described_class.new(directory: dir).load }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /\A.secure-keys-policy.yml: analytics: must be/))
  end

  describe('a policy that exists but cannot be read') do
    let(:denied) { Errno::EPERM.new('Operation not permitted') }

    before(:each) do
      write('.secure-keys-policy.yml', "version: 1\n")
      allow(YAML).to(receive(:safe_load_file).and_raise(denied))
    end

    it('should fail, rather than build without the policy') do
      expect { described_class.new(directory: dir, env: {}).load }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'The organization policy .secure-keys-policy.yml can\'t be read (permission denied)'))
    end

    it('should explain Xcode\'s script sandbox in a build, and how to list the file as an input') do
      expect { described_class.new(directory: dir, env: { 'SRCROOT' => dir }).load }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /user script sandbox blocks files the build phase doesn't list as inputs\. Run 'secure-keys source install' again/))
    end

    it('should ask to copy a policy from outside the project over the one the phase lists') do
      path = write('org.yml', "version: 1\n")

      expect { described_class.new(path:, directory: dir, env: { 'SRCROOT' => dir }).load }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /Copy it over .secure-keys-policy.yml in the project folder/))
    end
  end
end
