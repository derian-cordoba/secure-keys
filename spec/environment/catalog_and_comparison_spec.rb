require 'environment/config'
require 'environment/models/environment_config'
require 'secure_keys/domain/environments/comparison'

describe(SecureKeys::Environment::Comparison) do
  def env(**overrides)
    SecureKeys::Environment::EnvironmentConfig.new(name: 'env', identifier: 'id', keys: %w[a b], **overrides)
  end

  it('should report no differences for identical environments') do
    comparison = described_class.between(left: env, right: env)

    expect(comparison.changed).to(be_empty)
    expect(comparison.removed).to(be_empty)
    expect(comparison.added).to(be_empty)
    expect(comparison.shared).to(eq(%w[a b]))
  end

  it('should report each changed field independently') do
    right = env(identifier: 'other', source: 'environment', delimiter: '|', output: 'out')

    expect(described_class.between(left: env, right:).changed).to(eq(%i[identifier source delimiter output]))
  end

  it('should report added and removed keys when nothing is shared') do
    comparison = described_class.between(left: env(keys: %w[a]), right: env(keys: %w[b]))

    expect([comparison.shared, comparison.removed, comparison.added]).to(eq([[], ['a'], ['b']]))
  end

  it('should not report duplicated keys twice') do
    comparison = described_class.between(left: env(keys: %w[a a]), right: env(keys: %w[a]))

    expect(comparison.shared).to(eq(['a']))
  end

  it('should treat key names case-sensitively') do
    comparison = described_class.between(left: env(keys: ['apiKey']), right: env(keys: ['APIKEY']))

    expect(comparison.removed).to(eq(['apiKey']))
    expect(comparison.added).to(eq(['APIKEY']))
  end
end

describe(SecureKeys::Environment::EnvironmentCatalog) do
  let(:temp_dir) { Dir.mktmpdir('secure_keys_catalog_spec') }
  let(:config_path) { File.join(temp_dir, '.secure-keys.yml') }

  after(:each) do
    FileUtils.rm_rf(temp_dir)
  end

  def catalog
    described_class.new(repository: SecureKeys::Environment::Config.new(path: config_path))
  end

  it('should explain how to create the config when the file is missing') do
    expect { catalog.all }.to(raise_error(SecureKeys::Environment::Error, /secure-keys env init/))
  end

  it('should list the available environments when a name is unknown') do
    SecureKeys::Environment::Config.create_default(path: config_path)

    expect { catalog.fetch(name: 'qa') }.to(
      raise_error(SecureKeys::Environment::Error, /Available environments: development, staging, production/)
    )
  end

  it('should return all environments in file order') do
    SecureKeys::Environment::Config.create_default(path: config_path)

    expect(catalog.all.map(&:name)).to(eq(%w[development staging production]))
  end
end
