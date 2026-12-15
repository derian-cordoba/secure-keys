require 'tmpdir'
require 'secure_keys/interfaces/cli/env_file'

describe(SecureKeys::CLI::EnvFile) do
  let(:variables) { {} }
  let(:loads) { [] }
  let(:loader) { ->(path, ignore:) { loads << [path, ignore] } }
  let(:env_file) { described_class.new(variables:, loader:) }

  around(:each) do |example|
    Dir.mktmpdir('secure_keys_env_file_spec') { |dir| Dir.chdir(dir) { example.run } }
  end

  def prepare(*argv)
    argv = argv.dup
    [env_file.prepare!(argv:), argv]
  end

  it('should load an explicit file, remove the option from argv and record it') do
    loaded, argv = prepare('source', '--env-file', 'ci.env', '--ci')

    expect(loaded.to_h).to(eq(path: 'ci.env', mode: :explicit))
    expect(argv).to(eq(%w[source --ci]))
    expect(loads).to(eq([['ci.env', false]]))
    expect(described_class.loaded).to(eq(loaded))
  end

  it('should accept --env-file=PATH') do
    loaded, argv = prepare('doctor', '--env-file=ci.env')

    expect([loaded.path, argv]).to(eq(['ci.env', %w[doctor]]))
  end

  it('should fall back to SECURE_KEYS_ENV_FILE, and let the option win over it') do
    variables['SECURE_KEYS_ENV_FILE'] = 'from-variable.env'

    expect(prepare('source').first.path).to(eq('from-variable.env'))
    expect(prepare('source', '--env-file', 'flag.env').first.path).to(eq('flag.env'))
  end

  it('should raise when --env-file has no path') do
    expect { prepare('source', '--env-file') }.to(raise_error(described_class::Error, /needs a path/))
    expect { prepare('source', '--env-file', '--ci') }.to(raise_error(described_class::Error, /needs a path/))
    expect { prepare('source', '--env-file=') }.to(raise_error(described_class::Error, /needs a path/))
  end

  it('should raise when an explicit file cannot be read') do
    failing = described_class.new(variables:, loader: ->(_path, **) { raise Errno::ENOENT, 'nope.env' })

    expect { failing.prepare!(argv: ['--env-file', 'nope.env']) }
      .to(raise_error(described_class::Error, "Couldn't read the env file nope.env (ENOENT)"))
  end

  it('should still load ./.env implicitly, with a deprecation warning') do
    File.write('.env', "APIKEY=x\n")
    allow(SecureKeys::Core::Console::Logger).to(receive(:deprecated))

    loaded, = prepare('source')

    expect(loaded.to_h).to(eq(path: '.env', mode: :implicit))
    expect(loads).to(eq([['.env', true]]))
    expect(SecureKeys::Core::Console::Logger).to(have_received(:deprecated).with(message: /--env-file .env.*removed in 3.0/))
  end

  it('should load nothing without a .env, or with --no-env-file even when SECURE_KEYS_ENV_FILE is set') do
    expect(prepare('source').first.mode).to(eq(:none))

    File.write('.env', "APIKEY=x\n")
    variables['SECURE_KEYS_ENV_FILE'] = 'ci.env'
    loaded, argv = prepare('source', '--no-env-file')

    expect([loaded.mode, argv, loads]).to(eq([:none, %w[source], []]))
  end

  it('should skip an implicit .env that cannot be read, as inside a sandboxed build phase') do
    File.write('.env', "APIKEY=x\n")
    sandboxed = described_class.new(variables:, loader: ->(_path, **) { raise Errno::EPERM })

    expect(sandboxed.prepare!(argv: []).mode).to(eq(:none))
  end
end
