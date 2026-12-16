require 'stringio'
require 'tmpdir'
require 'secure_keys/interfaces/cli/app'
require_relative '../../../helpers/fake_keychain_store'

# Runs `secure-keys keys …` in process, with an in-memory Keychain
describe(SecureKeys::CLI::Commands::Keys) do
  let(:store) { FakeKeychainStore.new }
  let(:container) do
    keychain = store
    Class.new(SecureKeys::Bootstrap::Container) { define_method(:keychain) { keychain } }.new
  end
  let(:logger) { SecureKeys::Support::Logger }
  let(:out) { StringIO.new }

  around(:each) do |example|
    Dir.mktmpdir('secure_keys_keys_spec') { |dir| Dir.chdir(dir) { example.run } }
  end

  def keys(*argv, input: '')
    SecureKeys::CLI::App.new(container:, input: StringIO.new(input), out:, err: StringIO.new, env: {})
                        .call(['keys', '--no-env-file', *argv])
  end

  # MARK: add

  it('should store a piped value without its trailing newline') do
    expect(keys('add', 'apiKey', input: "api-value\n")).to(eq(0))

    expect(store.items[%w[apiKey secure-keys]]).to(eq('api-value'))
    expect(store.items[%w[secure-keys secure-keys]]).to(eq('apiKey'))
  end

  it('should exit 1 when the secret exists, and replace it with --update') do
    keys('add', 'apiKey', input: 'old-value')

    expect(keys('add', 'apiKey', input: 'new-value')).to(eq(1))
    expect(store.items[%w[apiKey secure-keys]]).to(eq('old-value'))

    expect(keys('add', 'apiKey', '--update', input: 'new-value')).to(eq(0))
    expect(store.items[%w[apiKey secure-keys]]).to(eq('new-value'))
  end

  it('should exit 1 for an empty value or a missing name') do
    expect(keys('add', 'apiKey', input: "\n")).to(eq(1))
    expect(keys('add')).to(eq(1))
    expect(store.items).to(be_empty)
  end

  it('should never log the value') do
    messages = []
    %i[success error warning message].each do |level|
      allow(logger).to(receive(level)) { |message:| messages << message }
    end

    keys('add', 'apiKey', input: 'api-value')
    keys('add', 'apiKey', input: 'api-value')

    expect(messages).not_to(be_empty)
    expect((messages + [out.string]).join).not_to(include('api-value'))
  end

  # MARK: list and remove

  it('should print names to stdout and flag missing values') do
    store.write(service: 'secure-keys', account: 'secure-keys', value: 'apiKey,githubToken')
    store.write(service: 'apiKey', account: 'secure-keys', value: 'v')

    expect(keys('list')).to(eq(0))
    expect(out.string).to(eq("apiKey\ngithubToken (no value stored)\n"))
  end

  it('should remove a secret and exit 1 for an unknown one') do
    keys('add', 'apiKey', input: 'v')

    expect(keys('remove', 'apiKey')).to(eq(0))
    expect(store.items).to(be_empty)
    expect(keys('remove', 'apiKey')).to(eq(1))
  end

  it('should print help without a subcommand, and exit 1 for an unknown one') do
    expect(keys).to(eq(0))
    expect(out.string).to(include('Usage: secure-keys keys <add|list|remove>'))
    expect(keys('nope')).to(eq(1))
  end

  # MARK: environments

  context('with .secure-keys.yml') do
    before(:each) do
      File.write('.secure-keys.yml', <<~YAML)
        environments:
          development:
            identifier: my-app-dev
            delimiter: "|"
            source: keychain
          staging:
            identifier: my-app-staging
            source: keychain
            keys: [apiKey]
          production:
            identifier: my-app-prod
            source: environment
      YAML
    end

    it('should use the environment identifier and delimiter') do
      keys('add', 'apiKey', '--env', 'development', input: 'a')
      keys('add', 'githubToken', '--env', 'development', input: 'g')

      expect(store.items[%w[apiKey my-app-dev]]).to(eq('a'))
      expect(store.items[%w[my-app-dev my-app-dev]]).to(eq('apiKey|githubToken'))
    end

    it('should warn when the name is not under keys:') do
      allow(logger).to(receive(:warning))

      expect(keys('add', 'debugToken', '--env', 'staging', input: 'd')).to(eq(0))
      expect(logger).to(have_received(:warning).with(message: /not listed under keys:/))
      expect(store.items).to(eq({ %w[debugToken my-app-staging] => 'd' }))
    end

    it('should refuse an environment that reads from environment variables') do
      allow(logger).to(receive(:error))

      expect(keys('add', 'apiKey', '--env', 'production', input: 'a')).to(eq(1))
      expect(logger).to(have_received(:error).with(message: /manages the Keychain only/))
      expect(store.items).to(be_empty)
    end

    it('should exit 1 for an unknown environment') do
      expect(keys('add', 'apiKey', '--env', 'qa', input: 'a')).to(eq(1))
    end
  end
end
