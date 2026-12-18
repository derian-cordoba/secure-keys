require 'rbconfig'
require 'shellwords'
require 'secure_keys/infrastructure/secrets/command_secret_source'

describe(SecureKeys::Infrastructure::Secrets::CommandSource) do
  let(:runner) { double('runner') }
  let(:ruby) { Shellwords.escape(RbConfig.ruby) }

  def result(**)
    SecureKeys::Infrastructure::Secrets::CommandRunner::Result.new(**)
  end

  def source(command = 'op read "op://Mobile/iOS App/{name}"', runner: self.runner, timeout: 30)
    described_class.new(command:, runner:, timeout:)
  end

  # MARK: with a fake runner

  describe('with a fake runner') do
    it('should run the command without a shell, with {name} replaced in each argument') do
      allow(runner).to(receive(:call).and_return(result(status: 0, out: "api-value\n", err: '')))

      expect(source.fetch(key: 'apiKey')).to(eq('api-value'))
      expect(runner).to(have_received(:call).with(argv: ['op', 'read', 'op://Mobile/iOS App/apiKey'], timeout: 30))
    end

    it('should remove only the final newline') do
      allow(runner).to(receive(:call).and_return(result(status: 0, out: "line one\nline two \n", err: '')))

      expect(source.fetch(key: 'cert')).to(eq("line one\nline two "))
    end

    it('should return nil when the command prints nothing') do
      allow(runner).to(receive(:call).and_return(result(status: 0, out: "\n", err: '')))

      expect(source.fetch(key: 'apiKey')).to(be_nil)
    end

    it('should run the command once per name') do
      allow(runner).to(receive(:call).and_return(result(status: 0, out: 'v', err: '')))
      store = source

      store.locate(name: 'apiKey')
      store.fetch(key: 'apiKey')

      expect(runner).to(have_received(:call).once)
    end

    it('should fail with the exit status and the first line of the error, never the command') do
      allow(runner).to(receive(:call).and_return(result(status: 1, out: '', err: "[ERROR] not signed in\nmore detail\n")))
      store = source('op read --session TOKEN123 "op://Mobile/iOS/{name}"')

      expect { store.fetch(key: 'apiKey') }.to(
        raise_error(SecureKeys::Domain::SecretUnavailable) do |error|
          expect(error.message).to(eq("Reading 'apiKey' with op failed (exit 1: [ERROR] not signed in)"))
        end
      )
    end

    it('should report a missing program with a hint about the PATH of Xcode build phases') do
      allow(runner).to(receive(:call).and_raise(SecureKeys::Infrastructure::Secrets::CommandRunner::NotFound))

      expect { source.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /op not found.*absolute path.*minimal PATH/))
    end

    it('should locate a secret by running the command, without putting the value in the location') do
      allow(runner).to(receive(:call).and_return(result(status: 0, out: 'api-value', err: '')))

      location = source.locate(name: 'apiKey')

      expect(location.to_h).to(eq(found: true, where: 'command op', tried: []))
      expect(location.to_h.to_s).not_to(include('api-value'))
    end

    it('should locate a failing secret as not found, with the reason') do
      allow(runner).to(receive(:call).and_return(result(status: 2, out: '', err: 'no item')))

      expect(source.locate(name: 'apiKey').to_h).to(eq(found: false, where: nil, tried: ["Reading 'apiKey' with op failed (exit 2: no item)"]))
    end

    it('should refuse a command that cannot be split into arguments') do
      expect { source('op read "op://unbalanced/{name}') }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /can't be split/))
    end
  end

  # MARK: with real processes

  describe('with real processes') do
    let(:real) { SecureKeys::Infrastructure::Secrets::CommandRunner.new }

    it('should pass names and arguments literally, so nothing is interpreted by a shell') do
      store = source(%(#{ruby} -e "print ARGV.join('|')" -- "{name}; echo pwned" '$(id)'), runner: real)

      expect(store.fetch(key: 'apiKey')).to(eq('apiKey; echo pwned|$(id)'))
    end

    it('should read what the program prints') do
      store = source(%(#{ruby} -e "puts 'value-of-' + ARGV[0]" {name}), runner: real)

      expect(store.fetch(key: 'mapsKey')).to(eq('value-of-mapsKey'))
    end

    it('should fail when the program exits with an error') do
      store = source(%(#{ruby} -e "warn 'denied'; exit 3" {name}), runner: real)

      expect { store.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /exit 3: denied/))
    end

    it('should fail when the program is not installed') do
      store = source('secure-keys-no-such-cli {name}', runner: real)

      expect { store.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /secure-keys-no-such-cli not found/))
    end

    it('should stop a program that takes too long, and not wait for input') do
      slow = source(%(#{ruby} -e "sleep 10" {name}), runner: real, timeout: 0.5)
      reads_stdin = source(%(#{ruby} -e "print STDIN.read" {name}), runner: real)

      started = Time.now
      expect { slow.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /didn't finish within 0.5s/))
      expect(Time.now - started).to(be < 5)
      expect(reads_stdin.fetch(key: 'apiKey')).to(be_nil)
    end
  end
end
