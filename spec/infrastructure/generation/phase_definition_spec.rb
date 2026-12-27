require 'secure_keys/infrastructure/generation/phase_definition'
require 'secure_keys/infrastructure/generation/build_phase_installer'

describe(SecureKeys::Infrastructure::Generation::PhaseDefinition) do
  def definition(**options)
    described_class.new(output: '.secure-keys/Generated/SecureKeys.swift', **options)
  end

  it('should run secure-keys from the project folder into the first output, with the PATH line') do
    script = definition.script

    expect(script.lines.map(&:chomp)).to(
      eq(
        [
          'set -e',
          described_class::SCRIPT_PATH,
          'cd "$SRCROOT"',
          '# Set SECURE_KEYS_COMMAND (e.g. "bundle exec secure-keys") to override the command.',
          '# SECURE_KEYS_ENV selects an environment from .secure-keys.yml; set it per build configuration.',
          '${SECURE_KEYS_COMMAND:-secure-keys} source --output "$SCRIPT_OUTPUT_FILE_0"'
        ]
      )
    )
  end

  it('should use the given command, and --redacted for redacted and strict') do
    expect(definition(command: 'bundle exec secure-keys', redacted: true).script).to(include('${SECURE_KEYS_COMMAND:-bundle exec secure-keys} source --output "$SCRIPT_OUTPUT_FILE_0" --redacted'))
    expect(definition(strict: true).script).to(end_with("--redacted\n"))
  end

  it('should declare the generated file first, the .gitignore, and the ID map with analytics') do
    expect(definition.output_paths).to(eq(['.secure-keys/Generated/SecureKeys.swift', '.secure-keys/.gitignore']))
    expect(definition(analytics: true).output_paths.last).to(eq('.secure-keys/access-ids.json'))
  end

  it('should declare the inventory when a secret has a maximum age') do
    expect(definition(inventory: true).output_paths.last).to(eq('.secure-keys/inventory.json'))
    expect(definition(analytics: true, inventory: true).output_paths.last(2)).to(eq(%w[.secure-keys/access-ids.json .secure-keys/inventory.json]))
  end

  it('should read .secure-keys.yml as an input only when it exists') do
    expect(definition.input_paths).to(be_empty)
    expect(definition(config_file: true).input_paths).to(eq(['.secure-keys.yml']))
  end

  it('should read .secure-keys-policy.yml as an input only when it exists, for the script sandbox') do
    expect(definition(config_file: true, policy_file: true).input_paths).to(eq(['.secure-keys.yml', '.secure-keys-policy.yml']))
    expect(definition(policy_file: true).input_paths).to(eq(['.secure-keys-policy.yml']))
  end

  it('should also read the central policy the file extends, and only with the file') do
    base = %w[.secure-keys/policy/base.yml .secure-keys/policy/lock.json]

    expect(definition(policy_file: true, base_policy_inputs: base).input_paths).to(eq(['.secure-keys-policy.yml', *base]))
    expect(definition(base_policy_inputs: base).input_paths).to(be_empty)
  end

  it('should describe the settings install would make') do
    full = definition(strict: true, disable_sandboxing: true, environments: { 'Debug' => 'development', 'Release' => 'production' })

    expect(full.base_settings).to(eq('ENABLE_USER_SCRIPT_SANDBOXING' => 'NO', 'OTHER_SWIFT_FLAGS' => '$(inherited) -Werror DeprecatedDeclaration'))
    expect(full.configuration_settings).to(eq('Debug' => { 'SECURE_KEYS_ENV' => 'development' }, 'Release' => { 'SECURE_KEYS_ENV' => 'production' }))
    expect([definition.base_settings, definition.configuration_settings]).to(eq([{}, {}]))
  end

  it('should be the phase install writes') do
    installer = SecureKeys::Infrastructure::Generation::BuildPhaseInstaller
    expect([installer::PHASE_NAME, installer::SCRIPT_PATH, installer::LEGACY_SCRIPT_PATH]).to(
      eq([described_class::NAME, described_class::SCRIPT_PATH, described_class::LEGACY_SCRIPT_PATH])
    )
  end
end
