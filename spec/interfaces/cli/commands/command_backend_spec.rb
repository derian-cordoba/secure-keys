require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# `source: command` end to end, with a fake secret manager CLI standing in for op, aws, vault…
describe('secure-keys with a command source') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_command_backend_spec') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:manager) { File.join(dir, 'fake-manager') }
  let(:secrets) { { 'apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456' } }
  # No CI variables, so a fallback to the environment or Keychain backends would show
  let(:env) do
    {
      'PATH' => "#{File.dirname(bin)}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH', '')}",
      'CI' => 'false',
      'GITHUB_ACTIONS' => nil,
      'SECURE_KEYS_CI' => nil,
    }
  end

  before(:each) do
    File.write(File.join(dir, 'secrets.json'), JSON.generate(secrets))
    # Prints the secret named by its last argument, like `op read` or `doppler secrets get --plain`
    File.write(manager, <<~RUBY)
      #!#{RbConfig.ruby}
      require 'json'
      values = JSON.parse(File.read(File.join(__dir__, 'secrets.json')))
      name = ARGV.last
      abort("[ERROR] no item named \#{name}") unless values.key?(name)
      puts values[name]
    RUBY
    File.chmod(0o755, manager)
    write_config(keys: %w[apiKey mapsKey])
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def write_config(keys:, source: 'command', command: "#{manager} read --vault Mobile {name}")
    File.write(File.join(dir, '.secure-keys.yml'), <<~YAML)
      environments:
        production:
          source: #{source}
          command: #{command.inspect}
          keys: #{keys.inspect}
    YAML
  end

  def run(*args)
    stdout, stderr, status = Open3.capture3(env, bin, *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  it('should generate the Swift source from the values the command prints, without logging them') do
    log, code = run('source', '--env', 'production')

    expect(code).to(eq(0), log)
    expect(log).to(include('Generated 2 secret(s)'))
    expect(log).not_to(include('api-value-123', 'maps-value-456'))
    expect(File.read(output)).to(include('static var `apiKey`: String', 'static var `mapsKey`: String'))
    expect(File.read(output)).not_to(include('api-value-123'))
  end

  it("should fail with the manager's error when a secret can't be read, and leave the file alone") do
    write_config(keys: %w[apiKey missingKey])

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("Reading 'missingKey' with fake-manager failed (exit 1: [ERROR] no item named missingKey)"))
    expect(File.exist?(output)).to(be(false))
  end

  it('should report each secret in doctor, with a fix for the one that fails, without printing values') do
    write_config(keys: %w[apiKey missingKey])

    log, code = run('doctor', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("environment 'production', command fake-manager", '✓ apiKey', 'command fake-manager', '✗ missingKey'))
    expect(log).to(include("Run the environment's command: from .secure-keys.yml"))
    expect(log).not_to(include('api-value-123'))
  end

  it('should refuse to manage Keychain entries for a command environment') do
    log, code = Open3.capture3(env, bin, 'keys', 'add', 'apiKey', '--env', 'production', stdin_data: 'value', chdir: dir)
                     .then { |out, err, status| [out + err, status.exitstatus] }

    expect(code).to(eq(1))
    expect(log).to(include("Environment 'production' reads secrets with a command; `secure-keys keys` manages the Keychain only"))
  end

  it('should run a wrapper script by its path relative to the project folder (docs/secret-managers.md)') do
    FileUtils.mkdir_p(File.join(dir, 'scripts'))
    wrapper = File.join(dir, 'scripts/read-secret')
    File.write(wrapper, <<~SH)
      #!/bin/sh
      set -eu
      exec "$(dirname "$0")/../fake-manager" read "$1"
    SH
    File.chmod(0o755, wrapper)
    write_config(keys: %w[apiKey mapsKey], command: 'scripts/read-secret {name}')

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(0), log)
    expect(File.read(output)).to(include('static var `apiKey`: String', 'static var `mapsKey`: String'))
  end

  it('should show the command in env list') do
    log, code = run('env', 'list')

    expect(code).to(eq(0), log)
    expect(log).to(include('Source     : command', "Command    : #{manager} read --vault Mobile {name}"))
  end

  it('should fail on an unknown source instead of reading the Keychain') do
    write_config(keys: %w[apiKey], source: 'doppler')

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("Environment 'production' has an unknown source 'doppler' (expected keychain, environment, command, 1password, aws, vault)"))
  end
end
