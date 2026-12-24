require 'json'
require 'tmpdir'
require 'secure_keys/domain/environments/one_password_settings'
require 'secure_keys/infrastructure/secrets/one_password_source'

describe(SecureKeys::Infrastructure::Secrets::OnePasswordSource) do
  let(:runner) { double('runner') }
  let(:item) do
    {
      'title' => 'iOS Production',
      'fields' => [
        { 'id' => 'username', 'type' => 'STRING', 'label' => 'username', 'value' => 'ci-bot' },
        { 'id' => 'a1', 'type' => 'CONCEALED', 'label' => 'apiKey', 'value' => 'api-value-123', 'section' => { 'id' => 's1', 'label' => 'Keys' } },
        { 'id' => 'a2', 'type' => 'CONCEALED', 'label' => 'mapsKey', 'value' => 'maps-value-456', 'section' => { 'id' => 's1', 'label' => 'Keys' } },
        { 'id' => 'a3', 'type' => 'CONCEALED', 'label' => 'emptyKey', 'value' => '' },
        { 'id' => 'a4', 'type' => 'CONCEALED', 'label' => 'apiKey', 'value' => 'staging-api', 'section' => { 'id' => 's2', 'label' => 'Staging' } }
      ],
    }
  end

  def settings(**overrides)
    SecureKeys::Domain::Environments::OnePasswordSettings.new(vault: 'Mobile', item: 'iOS Production', **overrides)
  end

  def source(env: { 'PATH' => '' }, search_path: [], **overrides)
    described_class.new(settings: settings(**overrides), runner:, env:, search_path:)
  end

  def result(status: 0, out: JSON.generate(item), err: '')
    SecureKeys::Infrastructure::Secrets::CommandRunner::Result.new(status:, out:, err:)
  end

  before(:each) do
    allow(runner).to(receive(:call).and_return(result))
  end

  # MARK: reading

  it('should read every secret with a single op item get call, with values revealed') do
    store = source(section: 'Keys')

    expect(store.fetch(key: 'apiKey')).to(eq('api-value-123'))
    expect(store.fetch(key: 'mapsKey')).to(eq('maps-value-456'))
    expect(runner).to(
      have_received(:call).once.with(
        argv: ['op', 'item', 'get', 'iOS Production', '--vault', 'Mobile', '--format', 'json', '--reveal'],
        timeout: 30
      )
    )
  end

  it('should pass --account when one is set') do
    source(account: 'my.1password.com', section: 'Keys').fetch(key: 'apiKey')

    expect(runner).to(have_received(:call).with(argv: include('--account', 'my.1password.com'), timeout: 30))
  end

  it('should read a field outside any section when no section is set') do
    expect(source.fetch(key: 'username')).to(eq('ci-bot'))
  end

  it('should return nil for an empty field') do
    expect(source.fetch(key: 'emptyKey')).to(be_nil)
  end

  it('should fail for a missing field, naming the item but no value') do
    expect { source.fetch(key: 'stripeKey') }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable) do |error|
        expect(error.message).to(eq("1Password item 'iOS Production' (vault Mobile) has no field labeled 'stripeKey'"))
      end
    )
  end

  it('should only look in the section when one is set') do
    expect(source(section: 'Staging').fetch(key: 'apiKey')).to(eq('staging-api'))
    expect { source(section: 'Staging').fetch(key: 'mapsKey') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, /\(vault Mobile, section Staging\) has no field labeled 'mapsKey'/))
  end

  it('should refuse a label used in several sections when no section is set') do
    expect { source.fetch(key: 'apiKey') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, /has 2 fields labeled 'apiKey' \(Keys, Staging\); set section: under 1password:/))
  end

  # MARK: failures

  it("should fail with op's exit status and first error line") do
    allow(runner).to(receive(:call).and_return(result(status: 1, out: '', err: %([ERROR] "iOS Production" isn't an item in the "Mobile" vault.\nmore))))

    expect { source.fetch(key: 'apiKey') }.to(
      raise_error(
        SecureKeys::Domain::SecretUnavailable,
        %(Reading 1Password item 'iOS Production' (vault Mobile) failed (exit 1: [ERROR] "iOS Production" isn't an item in the "Mobile" vault.))
      )
    )
  end

  it('should not quote the output when it is not JSON, because it would hold the values') do
    allow(runner).to(receive(:call).and_return(result(out: '{"fields": [{"label": "apiKey", "value": "api-value-123"')))

    expect { source.fetch(key: 'apiKey') }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable) do |error|
        expect(error.message).to(include('op printed something other than an item in JSON'))
        expect(error.message).not_to(include('api-value-123'))
      end
    )
  end

  it('should explain how to install op when it is missing') do
    allow(runner).to(receive(:call).and_raise(SecureKeys::Infrastructure::Secrets::CommandRunner::NotFound))

    expect { source.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /op not found. Install the 1Password CLI.*cli: under 1password:/))
  end

  it('should mention Touch ID or a sign-in when op times out') do
    allow(runner).to(receive(:call).and_raise(SecureKeys::Infrastructure::Secrets::CommandRunner::TimedOut, "op didn't finish within 30s"))

    expect { source.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /didn't finish within 30s \(waiting for Touch ID or a sign-in\?\)/))
  end

  # MARK: locate

  it('should locate secrets from the same single read, without values in the location') do
    store = source(section: 'Keys')

    found = store.locate(name: 'apiKey')
    missing = store.locate(name: 'stripeKey')

    expect(found.to_h).to(eq(found: true, where: "1Password item 'iOS Production' (vault Mobile, section Keys)", tried: []))
    expect(missing.found).to(be(false))
    expect(missing.tried.first).to(include("has no field labeled 'stripeKey'"))
    expect([found, missing].map(&:to_h).to_s).not_to(include('api-value-123'))
    expect(runner).to(have_received(:call).once)
  end

  # MARK: finding op

  describe('finding op') do
    let(:dir) { Dir.mktmpdir('secure_keys_op_lookup') }

    after(:each) { FileUtils.rm_rf(dir) }

    def install_op(folder)
      FileUtils.mkdir_p(folder)
      File.join(folder, 'op').tap do |path|
        File.write(path, "#!/bin/sh\n")
        File.chmod(0o755, path)
      end
    end

    def argv_for(store)
      store.fetch(key: 'username')
      program = nil
      expect(runner).to(have_received(:call)) { |argv:, **| program = argv.first }
      program
    end

    it('should use the op on PATH') do
      op = install_op(File.join(dir, 'bin'))

      expect(argv_for(source(env: { 'PATH' => File.join(dir, 'bin') }))).to(eq(op))
    end

    it('should fall back to the Homebrew folders, which a build started from Xcode lacks on PATH') do
      op = install_op(File.join(dir, 'homebrew/bin'))

      expect(argv_for(source(env: { 'PATH' => '/usr/bin:/bin' }, search_path: [File.join(dir, 'homebrew/bin')]))).to(eq(op))
    end

    it('should use a cli: path as is') do
      expect(argv_for(source(cli: '/custom/op'))).to(eq('/custom/op'))
    end
  end

  it('should give every field the date the item last changed, from the same op call') do
    allow(runner).to(receive(:call).and_return(result(out: JSON.generate(item.merge('updated_at' => '2026-09-01T08:00:00Z')))))
    store = source(section: 'Keys')

    expect(store.changed_at(name: 'apiKey')).to(eq(Time.utc(2026, 9, 1, 8)))
    expect(store.fetch(key: 'apiKey')).to(eq('api-value-123'))
    expect(runner).to(have_received(:call).once)
  end

  it('should have no date for an item without one, or one that cannot be read') do
    expect(source.changed_at(name: 'apiKey')).to(be_nil)

    allow(runner).to(receive(:call).and_return(result(status: 1, out: '', err: 'not signed in')))
    expect(source.changed_at(name: 'apiKey')).to(be_nil)
  end
end
