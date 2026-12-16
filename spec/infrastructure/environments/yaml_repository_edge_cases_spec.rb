require 'tmpdir'
require 'fileutils'
require 'secure_keys/infrastructure/environments/yaml_repository'
require 'secure_keys/domain/environments/environment_configuration'

describe(SecureKeys::Infrastructure::Environments::YamlRepository) do
  let(:temp_dir) { Dir.mktmpdir('secure_keys_config_edge_spec') }
  let(:config_path) { File.join(temp_dir, '.secure-keys.yml') }

  after(:each) do
    FileUtils.rm_rf(temp_dir)
  end

  def load(yaml)
    File.write(config_path, yaml)
    described_class.new(path: config_path)
  end

  it('should raise an Domain::Environments::ConfigurationError for malformed YAML') do
    expect { load("environments:\n  dev: [unclosed\n") }.to(
      raise_error(SecureKeys::Domain::Environments::ConfigurationError, /Invalid YAML/)
    )
  end

  it('should refuse YAML aliases') do
    yaml = <<~YAML
      base: &base
        source: environment
      environments:
        dev: *base
    YAML

    expect { load(yaml) }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /Invalid YAML/))
  end

  it('should raise an Domain::Environments::ConfigurationError when an environment is not a mapping') do
    expect { load("environments:\n  dev:\n    - apiKey\n") }.to(
      raise_error(SecureKeys::Domain::Environments::ConfigurationError, /'dev'.*mapping/)
    )
  end

  it('should apply defaults for an environment with an empty body') do
    config = load("environments:\n  dev:\n").get(name: 'dev')

    expect(config.identifier).to(eq('secure-keys-dev'))
    expect(config.keys).to(eq([]))
  end

  it('should load no environments when environments is a list') do
    expect(load("environments:\n  - dev\n").environment_names).to(eq([]))
  end

  it('should load no environments from an empty file') do
    expect(load('').environment_names).to(eq([]))
  end

  it('should stringify numeric environment names') do
    expect(load("environments:\n  2024:\n    source: environment\n").get(name: 2024).name).to(eq('2024'))
  end
end

describe(SecureKeys::Domain::Environments::EnvironmentConfig) do
  it('should fall back to "," when the delimiter is an empty string') do
    expect(described_class.from_hash(name: 'dev', data: { 'delimiter' => '' }).delimiter).to(eq(','))
  end

  it('should split keys given as a delimited string') do
    config = described_class.from_hash(name: 'dev', data: { 'keys' => 'apiKey, token,,' })

    expect(config.keys).to(eq(%w[apiKey token]))
  end

  it('should split a string of keys with a custom delimiter') do
    config = described_class.from_hash(name: 'dev', data: { 'delimiter' => '|', 'keys' => 'a|b' })

    expect(config.keys).to(eq(%w[a b]))
  end

  it('should stringify non-String keys from YAML') do
    expect(described_class.from_hash(name: 'dev', data: { 'keys' => [123, :sym] }).keys).to(eq(%w[123 sym]))
  end
end
