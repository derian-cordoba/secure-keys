require 'stringio'
require 'tmpdir'
require 'secure_keys/interfaces/cli/keys/actions'
require_relative '../helpers/fake_keychain_store'

describe(SecureKeys::Keys::Actions) do
  let(:store) { FakeKeychainStore.new }
  let(:logger) { SecureKeys::Core::Console::Logger }

  # Runs the block as one CLI invocation and returns its exit status
  def invoke(**options)
    SecureKeys::CLI::Invocation.new(argv: []).run do
      options.each { |key, value| SecureKeys::Keys::Console::Argument::Handler.set(key:, value:) }
      yield
    end
  end

  def add(name, input, **options)
    invoke(**options) { described_class::Add.new(name:, input: StringIO.new(input), store:).run }
  end

  # MARK: add

  it('should store a piped value without its trailing newline') do
    expect(add('apiKey', "api-value\n")).to(eq(0))

    expect(store.items[%w[apiKey secure-keys]]).to(eq('api-value'))
    expect(store.items[%w[secure-keys secure-keys]]).to(eq('apiKey'))
  end

  it('should exit 1 when the secret exists, and replace it with --update') do
    add('apiKey', 'old-value')

    expect(add('apiKey', 'new-value')).to(eq(1))
    expect(store.items[%w[apiKey secure-keys]]).to(eq('old-value'))

    expect(add('apiKey', 'new-value', update: true)).to(eq(0))
    expect(store.items[%w[apiKey secure-keys]]).to(eq('new-value'))
  end

  it('should exit 1 for an empty value') do
    expect(add('apiKey', "\n")).to(eq(1))
    expect(store.items).to(be_empty)
  end

  it('should never log the value') do
    messages = []
    %i[success error warning message].each do |level|
      allow(logger).to(receive(level)) { |message:| messages << message }
    end

    add('apiKey', 'api-value')
    add('apiKey', 'api-value')

    expect(messages).not_to(be_empty)
    expect(messages.join).not_to(include('api-value'))
  end

  # MARK: list and remove

  it('should print names and flag missing values') do
    store.write(service: 'secure-keys', account: 'secure-keys', value: 'apiKey,githubToken')
    store.write(service: 'apiKey', account: 'secure-keys', value: 'v')

    expect { invoke { described_class::List.new(store:).run } }
      .to(output("apiKey\ngithubToken (no value stored)\n").to_stdout)
  end

  it('should remove a secret and exit 1 for an unknown one') do
    add('apiKey', 'v')

    expect(invoke { described_class::Remove.new(name: 'apiKey', store:).run }).to(eq(0))
    expect(store.items).to(be_empty)
    expect(invoke { described_class::Remove.new(name: 'apiKey', store:).run }).to(eq(1))
  end

  # MARK: environments

  context('with .secure-keys.yml') do
    around(:each) do |example|
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, '.secure-keys.yml'), <<~YAML)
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
        Dir.chdir(dir) { example.run }
      end
    end

    it('should use the environment identifier and delimiter') do
      add('apiKey', 'a', env: 'development')
      add('githubToken', 'g', env: 'development')

      expect(store.items[%w[apiKey my-app-dev]]).to(eq('a'))
      expect(store.items[%w[my-app-dev my-app-dev]]).to(eq('apiKey|githubToken'))
    end

    it('should warn when the name is not under keys:') do
      allow(logger).to(receive(:warning))

      expect(add('debugToken', 'd', env: 'staging')).to(eq(0))
      expect(logger).to(have_received(:warning).with(message: /not listed under keys:/))
      expect(store.items).to(eq({ %w[debugToken my-app-staging] => 'd' }))
    end

    it('should refuse an environment that reads from environment variables') do
      allow(logger).to(receive(:error))

      expect(add('apiKey', 'a', env: 'production')).to(eq(1))
      expect(logger).to(have_received(:error).with(message: /manages the Keychain only/))
      expect(store.items).to(be_empty)
    end

    it('should exit 1 for an unknown environment') do
      expect(add('apiKey', 'a', env: 'qa')).to(eq(1))
    end
  end
end
