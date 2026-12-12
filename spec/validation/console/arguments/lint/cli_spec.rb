require 'json'
require 'open3'
require 'tmpdir'

describe('secure-keys validate lint') do
  let(:bin) { File.expand_path('../../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_lint_spec') }

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def write(name, content)
    path = File.join(dir, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def lint(*args)
    stdout, stderr, status = Open3.capture3(bin, 'validate', 'lint', *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  it('should exit 0 for clean sources') do
    write('App/Client.swift', "let header = key(for: \\.apiKey).reveal()\n")

    log, code = lint('.')
    expect(code).to(eq(0), log)
  end

  it('should exit 1 and report a secret printed in Swift, ignoring other file types') do
    write('App/Debug.swift', "func dumpConfig() {\n    print(key(for: \\.apiKey))\n}\n")
    write('notes.rb', "print(key(for: \\.apiKey))\n")

    log, code = lint('.', '--output', 'report.json')

    expect(code).to(eq(1))
    expect(log).to(include('Debug.swift:2:4 [secret_logged]'))
    report = JSON.parse(File.read(File.join(dir, 'report.json')))
    expect(report['findings'].map { |finding| File.basename(finding['file']) }).to(eq(['Debug.swift']))
  end

  it('should honour --type-name') do
    write('App/Debug.swift', "print(AppSecrets.apiKey)\n")

    expect(lint('.').last).to(eq(0))
    expect(lint('.', '--type-name', 'AppSecrets').last).to(eq(1))
  end
end
