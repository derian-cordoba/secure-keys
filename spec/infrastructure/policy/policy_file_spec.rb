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

  it("should read exceptions' dates, and check them against today in UTC") do
    write('.secure-keys-policy.yml', <<~YAML)
      version: 1
      secrets:
        forbidden: [legacy*]
      exceptions:
        - rule: secrets.forbidden
          names: [legacyKey]
          reason: Moving it to the backend
          ticket: SEC-1
          owner: payments
          expires: 2027-03-31
    YAML
    facts = SecureKeys::Domain::Policy::Facts.new(names: %w[legacyKey])

    # 23:30 on March 31 in UTC-5 is already April 1 in UTC
    late = described_class.new(directory: dir, clock: -> { Time.new(2027, 3, 31, 23, 30, 0, '-05:00') }).load
    on_time = described_class.new(directory: dir, clock: -> { Time.utc(2027, 3, 31, 12) }).load

    expect([on_time.today, on_time.violations(facts)]).to(eq([Date.new(2027, 3, 31), []]))
    expect(late.violations(facts).map(&:id)).to(eq(%w[secrets.forbidden]))
  end

  describe('that extends a central policy') do
    it('should merge a base read from a path relative to the file, and list it as a phase input') do
      FileUtils.mkdir_p(File.join(dir, 'org'))
      write('org/base.yml', "version: 1\nsecrets:\n  forbidden: [stripe*]\n")
      write('.secure-keys-policy.yml', "version: 1\nextends:\n  path: org/base.yml\nsecrets:\n  forbidden: [legacy*]\n")
      file = described_class.new(directory: dir)

      policy = file.load

      expect(policy.origin).to(eq('.secure-keys-policy.yml (extends org/base.yml)'))
      expect(policy.settings).to(eq('secrets.forbidden' => %w[stripe* legacy*]))
      expect(file.base_policy_inputs).to(eq(['org/base.yml']))
    end

    it('should list a base outside the project folder by its relative path') do
      outside = Dir.mktmpdir('secure_keys_org_policy')
      File.write(File.join(outside, 'base.yml'), "version: 1\n")
      write('.secure-keys-policy.yml', "version: 1\nextends:\n  path: #{File.join(outside, 'base.yml')}\n")

      expect(described_class.new(directory: dir).base_policy_inputs.first).to(start_with('../').and(end_with('/base.yml')))
    ensure
      FileUtils.rm_rf(outside)
    end

    it('should fail when the base is missing, and name it') do
      write('.secure-keys-policy.yml', "version: 1\nextends:\n  path: org/base.yml\n")

      expect { described_class.new(directory: dir).load }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'The organization policy extends org/base.yml, which was not found'))
    end

    it('should read a base from a URL only from the pulled copy') do
      write('.secure-keys-policy.yml', "version: 1\nextends:\n  url: https://security.example.com/base.yml\n")
      file = described_class.new(directory: dir)

      expect { file.load }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /hasn't been fetched: run 'secure-keys policy pull'/))
      expect(file.base_policy_inputs).to(eq(%w[.secure-keys/policy/base.yml .secure-keys/policy/lock.json]))

      SecureKeys::Infrastructure::Policy::PolicyCache.new(directory: dir)
                                                     .write(reference: file.local_policy.base, content: "version: 1\nanalytics: required\n", fetched_at: Time.now)
      expect(file.load.settings).to(eq('analytics' => 'required'))
    end

    it("should explain the sandbox when a build can't read the pulled copy") do
      write('.secure-keys-policy.yml', "version: 1\nextends:\n  url: https://security.example.com/base.yml\n")
      cache = double('cache')
      allow(cache).to(receive(:read).and_raise(Errno::EPERM))

      expect { described_class.new(directory: dir, env: { 'SRCROOT' => dir }, cache:).load }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, %r{https://security.example.com/base.yml can't be read: Xcode's user script sandbox .* so the phase lists \.secure-keys/policy/base\.yml}))
    end

    it('should check a download against the pin and the repository file before it is kept') do
      write('.secure-keys-policy.yml', "version: 1\nextends:\n  url: https://security.example.com/base.yml\n  sha256: #{'b' * 64}\nanalytics: forbidden\n")
      file = described_class.new(directory: dir)
      reference = file.local_policy.base

      expect { file.verify_download(content: "version: 1\n", reference:, digest: 'c' * 64) }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /doesn't match extends.sha256 \(it is c{64}\); nothing was saved/))
      expect { file.verify_download(content: "version: 1\nanalytics: required\n", reference:, digest: 'b' * 64) }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /one policy forbids analytics and the other requires it/))
      expect { file.verify_download(content: "version: 1\nsources: [\n", reference:, digest: 'b' * 64) }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, %r{\Ahttps://security.example.com/base.yml: invalid YAML}))
      expect(file.verify_download(content: "version: 1\n", reference:, digest: 'b' * 64).settings).to(eq('analytics' => 'forbidden'))
    end
  end

  it('should report invalid YAML and invalid rules with the file name') do
    write('.secure-keys-policy.yml', "version: 1\nsources: [\n")
    expect { described_class.new(directory: dir).load }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, '.secure-keys-policy.yml: invalid YAML (did not find expected node content, line 3 column 1)'))

    write('.secure-keys-policy.yml', "version: 1\nanalytics: maybe\n")
    expect { described_class.new(directory: dir).load }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /\A.secure-keys-policy.yml: analytics: must be/))
  end

  describe('a policy that exists but cannot be read') do
    let(:denied) { Errno::EPERM.new('Operation not permitted') }

    before(:each) do
      write('.secure-keys-policy.yml', "version: 1\n")
      allow(File).to(receive(:read).and_wrap_original { |original, path, *rest| path.to_s.end_with?('.yml') ? raise(denied) : original.call(path, *rest) })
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
