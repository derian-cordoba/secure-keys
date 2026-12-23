require 'json'
require 'yaml'
require 'secure_keys/infrastructure/generation/phase_definition'
require 'secure_keys/interfaces/cli/presenters/build_phase'

describe(SecureKeys::CLI::Presenters::BuildPhase) do
  let(:definition) do
    SecureKeys::Infrastructure::Generation::PhaseDefinition.new(
      output: '.secure-keys/Generated/SecureKeys.swift',
      config_file: true,
      strict: true,
      disable_sandboxing: true,
      environments: { 'Debug' => 'development', 'Release' => 'production' }
    )
  end

  def render(format, **)
    described_class.render(definition, format:, **)
  end

  it('should print the bare script') do
    expect(render('script')).to(eq(definition.script))
  end

  it('should print JSON for other tools') do
    json = JSON.parse(render('json'))

    expect(json.slice('name', 'input_paths', 'output_paths', 'compiled_file', 'based_on_dependency_analysis')).to(
      eq(
        'name' => '[secure-keys] Generate secrets',
        'input_paths' => ['.secure-keys.yml'],
        'output_paths' => ['.secure-keys/Generated/SecureKeys.swift', '.secure-keys/.gitignore'],
        'compiled_file' => '.secure-keys/Generated/SecureKeys.swift',
        'based_on_dependency_analysis' => false
      )
    )
    expect(json['script']).to(eq(definition.script))
    expect(json.dig('settings', 'configurations', 'Release')).to(eq('SECURE_KEYS_ENV' => 'production'))
  end

  it('should print valid XcodeGen YAML for the target, with $(SRCROOT) paths and the script as written') do
    target = YAML.safe_load(render('xcodegen', target: 'My App')).dig('targets', 'My App')
    script = target['preBuildScripts'].first

    expect(target['sources']).to(eq([{ 'path' => '.secure-keys/Generated/SecureKeys.swift', 'optional' => true }]))
    expect(script.slice('name', 'basedOnDependencyAnalysis', 'inputFiles', 'outputFiles')).to(
      eq(
        'name' => '[secure-keys] Generate secrets',
        'basedOnDependencyAnalysis' => false,
        'inputFiles' => ['$(SRCROOT)/.secure-keys.yml'],
        'outputFiles' => ['$(SRCROOT)/.secure-keys/Generated/SecureKeys.swift', '$(SRCROOT)/.secure-keys/.gitignore']
      )
    )
    expect(script['script']).to(eq(definition.script))
    expect(target['settings']).to(
      eq(
        'base' => { 'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO', 'OTHER_SWIFT_FLAGS' => '$(inherited) -Werror DeprecatedDeclaration' },
        'configs' => { 'Debug' => { 'SECURE_KEYS_ENV' => 'development' }, 'Release' => { 'SECURE_KEYS_ENV' => 'production' } }
      )
    )
  end

  it('should print a Tuist .pre script, the source to add, and the settings') do
    tuist = render('tuist')

    expect(tuist).to(include('".secure-keys/Generated/SecureKeys.swift",', '.pre(', 'name: "[secure-keys] Generate secrets",'))
    expect(tuist).to(include('inputPaths: [".secure-keys.yml"],', 'outputPaths: [".secure-keys/Generated/SecureKeys.swift", ".secure-keys/.gitignore"],'))
    expect(tuist).to(include('base: ["ENABLE_USER_SCRIPT_SANDBOXING": "NO", "OTHER_SWIFT_FLAGS": "$(inherited) -Werror DeprecatedDeclaration"],'))
    expect(tuist).to(include('.debug(name: "Debug", settings: ["SECURE_KEYS_ENV": "development"]),', '.release(name: "Release", settings: ["SECURE_KEYS_ENV": "production"]),'))
    # The multi-line string holds the script line by line, indented under `script: """`
    body = tuist[/script: """\n(.*?)\n    """/m, 1]
    expect(body.lines.map { |line| line.delete_prefix('    ') }.join).to(eq(definition.script.chomp))
  end

  it('should escape backslashes in the Tuist string, and leave out empty settings') do
    plain = SecureKeys::Infrastructure::Generation::PhaseDefinition.new(output: 'Gen/S.swift', command: 'tools\\secure-keys')

    tuist = described_class.render(plain, format: 'tuist')
    expect(tuist).to(include('${SECURE_KEYS_COMMAND:-tools\\\\secure-keys}'))
    expect(tuist).not_to(include('.settings(', 'inputPaths'))
    expect(YAML.safe_load(described_class.render(plain, format: 'xcodegen')).dig('targets', 'MyApp')).not_to(have_key('settings'))
  end
end
