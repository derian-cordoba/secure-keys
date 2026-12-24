require 'English'

describe('secure-keys keys') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }

  it('should print the keys help') do
    expected_help = [
      'Usage: secure-keys keys <add|list|rotate|remove> [name] [--options]',
      '',
      '-h, --help                       Show help for the keys command',
      '-e, --env NAME                   Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)',
      '-i, --identifier IDENTIFIER      Keychain identifier (default: "secure-keys")',
      '-d, --delimiter DELIMITER        Name list delimiter (default: ",")',
      '--update                     Replace the value of an existing secret (add)',
      '',
      'Subcommands:',
      'add <name>        Store a secret; the value is read from a hidden prompt or stdin',
      'list              List secret names, and when each value last changed',
      'rotate <name>     Replace a value with a new one; for a secret manager, show where to change it',
      'remove <name>     Delete a secret and drop it from the name list',
      '',
      'Examples:',
      'secure-keys keys add apiKey',
      'pbpaste | secure-keys keys add apiKey --update',
      'secure-keys keys list --env development',
      'secure-keys keys rotate apiKey --env development',
      'secure-keys keys remove apiKey'
    ]

    ['', '-h', '--help'].each do |option|
      output_lines = `#{bin} keys #{option}`.split("\n").map(&:strip)

      expect(output_lines).to(eq(expected_help))
      expect($CHILD_STATUS.exitstatus).to(eq(0))
    end
  end

  it('should exit 1 for an unknown subcommand') do
    `#{bin} keys unknown 2>&1`

    expect($CHILD_STATUS.exitstatus).to(eq(1))
  end

  it('should exit 1 when add or remove has no name') do
    %w[add remove].each do |subcommand|
      log = `#{bin} keys #{subcommand} 2>&1`

      expect($CHILD_STATUS.exitstatus).to(eq(1))
      expect(log).to(include("Usage: secure-keys keys #{subcommand} <name>"))
    end
  end
end
