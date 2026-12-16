require 'English'
require 'open3'
require 'tmpdir'
require 'secure_keys/infrastructure/git/hook_installer'

describe(SecureKeys::Infrastructure::HookInstaller) do
  let(:repo) { Dir.mktmpdir('secure_keys_hooks_spec') }
  let(:installer) { described_class.new(directory: repo) }
  let(:hook) { File.join(repo, '.git/hooks/pre-commit') }

  before(:each) do
    Open3.capture2e('git', 'init', '-q', repo)
  end

  after(:each) do
    FileUtils.rm_rf(repo)
  end

  it('should write an executable hook that runs scan and lint on staged changes') do
    result = installer.install

    expect(result.to_h).to(include(status: :installed, backup: nil))
    expect(File.realpath(result.path)).to(eq(File.realpath(hook)))
    expect(File.stat(hook).mode & 0o777).to(eq(0o755))
    expect(File.read(hook)).to(
      include(
        described_class::MARKER,
        'SECURE_KEYS="${SECURE_KEYS_COMMAND:-secure-keys}"',
        'validate scan --staged',
        'validate lint --staged'
      )
    )
  end

  it('should update its own hook, for example with another command') do
    installer.install

    expect(installer.install(command: 'bundle exec secure-keys').status).to(eq(:updated))
    expect(File.read(hook)).to(include('${SECURE_KEYS_COMMAND:-bundle exec secure-keys}'))
  end

  it("should refuse to overwrite someone else's hook, and back it up with force") do
    FileUtils.mkdir_p(File.dirname(hook))
    File.write(hook, "#!/bin/sh\nnpm test\n")

    expect { installer.install }.to(raise_error(described_class::Error, /wasn't written by secure-keys.*--force/))
    expect(File.read(hook)).to(eq("#!/bin/sh\nnpm test\n"))

    first = installer.install(force: true)
    File.write(hook, "#!/bin/sh\nmake lint\n")
    second = described_class.new(directory: repo).install(force: true)

    expect([first.status, File.read(first.backup)]).to(eq([:replaced, "#!/bin/sh\nnpm test\n"]))
    expect(second.backup).to(eq("#{first.backup}.1"))
    expect(File.read(second.backup)).to(eq("#!/bin/sh\nmake lint\n"))
  end

  it('should honour core.hooksPath') do
    Open3.capture2e('git', '-C', repo, 'config', 'core.hooksPath', '.githooks')

    expect(File.realpath(installer.install.path)).to(eq(File.realpath(File.join(repo, '.githooks/pre-commit'))))
  end

  it('should reject commands that would not stay inside the shell default') do
    ['secure-keys; rm -rf ~', 'sk}', '$(evil)', "a\nb", 'x"y'].each do |command|
      expect { installer.install(command:) }.to(raise_error(described_class::Error, /Unsupported --command/), command)
    end
    expect(File.exist?(hook)).to(be(false))
  end

  it('should remove only its own hook') do
    expect(installer.uninstall.status).to(eq(:absent))

    installer.install
    expect(installer.uninstall.status).to(eq(:removed))
    expect(File.exist?(hook)).to(be(false))

    File.write(hook, "#!/bin/sh\nnpm test\n")
    expect { installer.uninstall }.to(raise_error(described_class::Error, /leaving it alone/))
    expect(File.exist?(hook)).to(be(true))
  end

  it('should explain when it runs outside a git repository') do
    Dir.mktmpdir do |outside|
      expect { described_class.new(directory: outside).install }.to(raise_error(described_class::Error, /Not a git repository/))
    end
  end

  it('should block a commit that adds a credential, and let a clean one through') do
    bin = File.expand_path('../../../bin/secure-keys', __dir__)
    installer.install(command: bin)
    git = ->(*args) { Open3.capture2e({ 'GIT_AUTHOR_NAME' => 't', 'GIT_AUTHOR_EMAIL' => 't@example.invalid', 'GIT_COMMITTER_NAME' => 't', 'GIT_COMMITTER_EMAIL' => 't@example.invalid' }, 'git', '-C', repo, *args) }

    File.write(File.join(repo, 'A.swift'), %(let token = "ghp_#{'a' * 36}"\n))
    git.call('add', 'A.swift')
    output, status = git.call('commit', '-qm', 'leak')
    expect(status.success?).to(be(false), output)
    expect(output).not_to(include("ghp_#{'a' * 36}"))

    File.write(File.join(repo, 'A.swift'), "let answer = 42\n")
    git.call('add', 'A.swift')
    output, status = git.call('commit', '-qm', 'clean')
    expect(status.success?).to(be(true), output)
  end
end

describe('secure-keys hooks') do
  let(:bin) { File.expand_path('../../../bin/secure-keys', __dir__) }

  it('should print the hooks help') do
    expected = [
      'Usage: secure-keys hooks <install|uninstall> [--options]',
      '',
      '-h, --help                       Show help for the hooks command',
      '--command COMMAND            Command the hook runs (default: secure-keys; e.g. "bundle exec secure-keys")',
      '--force                      Replace a pre-commit hook secure-keys did not write (it is backed up first)',
      '',
      'Subcommands:',
      'install           Add a pre-commit hook that runs validate scan and validate lint on staged changes',
      'uninstall         Remove that hook (only if secure-keys wrote it)',
      '',
      'Examples:',
      'secure-keys hooks install',
      'secure-keys hooks install --command "bundle exec secure-keys"',
      'secure-keys hooks uninstall'
    ]

    ['', '-h', '--help'].each do |option|
      expect(`#{bin} hooks #{option}`.split("\n").map(&:strip)).to(eq(expected))
    end
  end

  it('should exit 1 for an unknown subcommand or outside a git repository') do
    `#{bin} hooks nope 2>&1`
    expect($CHILD_STATUS.exitstatus).to(eq(1))

    Dir.mktmpdir do |outside|
      output = `cd #{outside} && #{bin} hooks install 2>&1`
      expect([$CHILD_STATUS.exitstatus, output]).to(match([1, include('Not a git repository')]))
    end
  end
end
