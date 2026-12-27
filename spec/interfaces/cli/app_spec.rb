require 'English'
require 'secure_keys/interfaces/cli/app'
require 'version'

describe(SecureKeys::CLI::App) do
  let(:expected_help) do
    [
      'Usage: secure-keys <command> [--options]',
      '',
      'Commands:',
      'source [install|uninstall|phase]   Generate the encrypted Swift source, or install / remove / print the build phase',
      'keys add|list|remove               Manage secrets in the Keychain',
      'doctor                             Check secrets, the Xcode integration and the toolchain',
      'validate scan|lint                 Find exposed credentials, or secrets passed to print/logging calls',
      'hooks install|uninstall            Add or remove the pre-commit hook',
      'env init|list|diff                 Manage .secure-keys.yml environments',
      'analytics init|salt|names          Set up secret-access analytics IDs',
      'policy pull|show                   Pull the central organization policy, or print the policy in effect',
      '',
      'Options:',
      '-h, --help                       Show this help',
      '-v, --version                    Show the secure-keys version',
      '',
      "Run `secure-keys <command> --help` for a command's options."
    ]
  end

  it('should print the version') do
    %w[-v --version].each do |option|
      expect(`./bin/secure-keys #{option}`.strip).to(eq("secure-keys version: v#{SecureKeys::VERSION}"))
    end
  end

  it('should list the commands for --help and when no command is given') do
    ['-h', '--help', ''].each do |option|
      expect(`./bin/secure-keys #{option}`.split("\n").map(&:strip)).to(eq(expected_help))
      expect($CHILD_STATUS.exitstatus).to(eq(0))
    end
  end

  it('should exit 1 for an unknown command, with the help on stderr') do
    output = `./bin/secure-keys bogus 2>&1 1>/dev/null`

    expect($CHILD_STATUS.exitstatus).to(eq(1))
    expect(output).to(include("Unknown command: 'bogus'", 'Usage: secure-keys <command>'))
  end

  it('should no longer generate an XCFramework (removed in 3.0)') do
    output = `./bin/secure-keys --xcframework 2>&1`

    expect($CHILD_STATUS.exitstatus).to(eq(1))
    expect(output).to(include('invalid option: --xcframework'))
  end
end
