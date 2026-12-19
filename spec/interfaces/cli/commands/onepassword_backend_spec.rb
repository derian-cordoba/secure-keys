require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# `source: 1password` end to end, with a fake `op` that checks its arguments and logs each call
describe('secure-keys with a 1password source') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_onepassword_backend_spec') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:op) { File.join(dir, 'fake-op') }
  let(:calls) { File.join(dir, 'calls.log') }
  let(:item) do
    {
      'title' => 'iOS Production',
      'fields' => [
        { 'label' => 'apiKey', 'type' => 'CONCEALED', 'value' => 'api-value-123', 'section' => { 'label' => 'Keys' } },
        { 'label' => 'mapsKey', 'type' => 'CONCEALED', 'value' => 'maps-value-456', 'section' => { 'label' => 'Keys' } },
        { 'label' => 'analyticsKey', 'type' => 'CONCEALED', 'value' => 'analytics-789', 'section' => { 'label' => 'Keys' } }
      ],
    }
  end
  let(:env) { { 'CI' => 'false', 'GITHUB_ACTIONS' => nil, 'SECURE_KEYS_CI' => nil } }

  before(:each) do
    File.write(File.join(dir, 'item.json'), JSON.generate(item))
    File.write(op, <<~RUBY)
      #!#{RbConfig.ruby}
      require 'json'
      File.open(File.join(__dir__, 'calls.log'), 'a') { |log| log.puts(ARGV.join(' ')) }
      expected = ['item', 'get', 'iOS Production', '--vault', 'Mobile', '--format', 'json', '--reveal']
      abort(%([ERROR] "\#{ARGV[2]}" isn't an item in the "\#{ARGV[4]}" vault.)) unless ARGV == expected
      print File.read(File.join(__dir__, 'item.json'))
    RUBY
    File.chmod(0o755, op)
    write_config
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def write_config(keys: %w[apiKey mapsKey analyticsKey], item: 'iOS Production')
    File.write(File.join(dir, '.secure-keys.yml'), <<~YAML)
      environments:
        production:
          source: 1password
          1password:
            vault: Mobile
            item: #{item}
            section: Keys
            cli: #{op}
          keys: #{keys.inspect}
    YAML
  end

  def run(*args)
    stdout, stderr, status = Open3.capture3(env, bin, *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  it('should generate every secret from a single op call, without logging values') do
    log, code = run('source', '--env', 'production')

    expect(code).to(eq(0), log)
    expect(File.readlines(calls).length).to(eq(1))
    expect(File.read(output)).to(include('static var `apiKey`: String', 'static var `mapsKey`: String', 'static var `analyticsKey`: String'))
    expect(log + File.read(output)).not_to(include('api-value-123', 'maps-value-456'))
  end

  it('should leave the file untouched on the next build, still with one call') do
    run('source', '--env', 'production')
    File.delete(calls)

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(0), log)
    expect(log).to(include('is up to date (3 secret(s) unchanged)'))
    expect(File.readlines(calls).length).to(eq(1))
  end

  it('should name the missing field, and leave the file alone') do
    write_config(keys: %w[apiKey stripeKey])

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("1Password item 'iOS Production' (vault Mobile, section Keys) has no field labeled 'stripeKey'"))
    expect(File.exist?(output)).to(be(false))
  end

  it("should report op's error for an unknown item") do
    write_config(item: 'iOS Prod')

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include(%(failed (exit 1: [ERROR] "iOS Prod" isn't an item in the "Mobile" vault.))))
  end

  it('should check every secret in doctor with one op call, with a fix for the missing one') do
    write_config(keys: %w[apiKey mapsKey stripeKey])

    log, code = run('doctor', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("environment 'production', 1Password Mobile/iOS Production/Keys", '✓ apiKey', '✓ mapsKey', '✗ stripeKey'))
    expect(log).to(include("Check the environment's 1password: item in a terminal"))
    expect(log).not_to(include('api-value-123'))
    expect(File.readlines(calls).length).to(eq(1))
  end

  it('should show the item in env list, and refuse keys for it') do
    list, list_code = run('env', 'list')
    keys, keys_code = Open3.capture3(env, bin, 'keys', 'add', 'apiKey', '--env', 'production', stdin_data: 'v', chdir: dir)
                           .then { |out, err, status| [out + err, status.exitstatus] }

    expect(list_code).to(eq(0), list)
    expect(list).to(include('Source     : 1password', '1Password  : Mobile/iOS Production/Keys'))
    expect(keys_code).to(eq(1))
    expect(keys).to(include("Environment 'production' reads secrets from 1Password; `secure-keys keys` manages the Keychain only"))
  end
end
