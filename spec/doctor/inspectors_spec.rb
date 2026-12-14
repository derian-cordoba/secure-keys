require 'tmpdir'
require 'xcodeproj'
require 'secure_keys/infrastructure/diagnostics/project_inspector'
require 'secure_keys/infrastructure/diagnostics/secret_locators'
require 'secure_keys/infrastructure/diagnostics/toolchain_inspector'
require 'secure_keys/infrastructure/secrets/environment_secret_source'
require_relative '../helpers/fake_keychain_store'

describe(SecureKeys::Infrastructure::Diagnostics::ProjectInspector) do
  let(:dir) { Dir.mktmpdir('secure_keys_doctor_spec') }
  let(:project_path) { File.join(dir, 'App.xcodeproj') }
  let(:git_status) { 1 }
  let(:inspector) { described_class.new(project_path:, variables: {}, git: ->(_path, _directory) { git_status }) }

  before(:each) do
    project = Xcodeproj::Project.new(project_path)
    project.new_target(:application, 'App', :ios, '16.0')
    project.new_target(:framework, 'Kit', :ios, '16.0')
    project.save
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def install(**options)
    SecureKeys::Swift::BuildPhaseInstaller.new(project_path:, target_name: 'App', **options).install
  end

  def edit
    project = Xcodeproj::Project.open(project_path)
    yield project.targets.find { |target| target.name == 'App' }
    project.save
  end

  it('should find no target before the phase is installed') do
    expect(inspector.targets).to(be_empty)
  end

  it('should describe an installed target') do
    install(environments: { 'Debug' => 'development' }, disable_sandboxing: false)
    edit { |target| target.build_configurations.each { |configuration| configuration.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'YES' } }

    facts = inspector.targets.first

    expect(facts.to_h).to(
      include(
        name: 'App',
        phase_position: 0,
        phase_before: nil,
        output: '.secure-keys/Generated/SecureKeys.swift',
        output_compiled: true,
        output_ignored: true,
        command: 'secure-keys',
        environments: { 'Debug' => 'development' }
      )
    )
    expect(facts.sandboxed_configurations).to(contain_exactly('Debug', 'Release'))
  end

  it('should report a phase that no longer runs first') do
    install
    edit do |target|
      phase = target.build_phases.shift
      target.build_phases.push(phase)
    end

    facts = inspector.targets.first

    expect(facts.phase_position).to(be > 0)
    expect(facts.phase_before).to(eq(Xcodeproj::Project.open(project_path).targets.first.build_phases.first.display_name))
  end

  it('should ask git about an output outside .secure-keys') do
    install(output: 'Generated/SecureKeys.swift')

    expect(inspector.targets.first.output_ignored).to(be(false))
    expect(described_class.new(project_path:, variables: {}, git: ->(*) { 128 }).targets.first.output_ignored).to(be_nil)
  end

  it('should prefer the SECURE_KEYS_COMMAND build setting, then the variable, then the installed command') do
    install(command: 'bundle exec secure-keys')
    expect(inspector.targets.first.command).to(eq('bundle exec secure-keys'))

    from_variable = described_class.new(project_path:, variables: { 'SECURE_KEYS_COMMAND' => '/usr/local/bin/secure-keys' }, git: ->(*) { 0 })
    expect(from_variable.targets.first.command).to(eq('/usr/local/bin/secure-keys'))

    edit { |target| target.build_configurations.each { |configuration| configuration.build_settings['SECURE_KEYS_COMMAND'] = '/opt/sk' } }
    expect(inspector.targets.first.command).to(eq('/opt/sk'))
  end

  it('should describe a named target without the phase, and raise for an unknown one') do
    expect(inspector.targets(target_name: 'Kit').first.phase_position).to(be_nil)
    expect { inspector.targets(target_name: 'Nope') }.to(raise_error(ArgumentError, /Nope/))
  end
end

describe(SecureKeys::Infrastructure::Diagnostics::ToolchainInspector) do
  let(:home) { Dir.mktmpdir('secure_keys_doctor_home') }
  let(:shell_bin) { Dir.mktmpdir('secure_keys_doctor_bin') }

  after(:each) do
    FileUtils.rm_rf([home, shell_bin])
  end

  def executable(directory, name)
    path = File.join(directory, name)
    File.write(path, "#!/bin/sh\n")
    File.chmod(0o755, path)
    path
  end

  def toolchain(run: ->(_argv) { ['', false] })
    described_class.new(variables: { 'HOME' => home, 'PATH' => shell_bin }, run:)
  end

  it('should find the command where the build phase looks, such as rbenv shims') do
    path = executable(FileUtils.mkdir_p(File.join(home, '.rbenv/shims')).first, 'secure-keys')

    expect(toolchain.resolve(command: 'secure-keys').phase_path).to(eq(path))
  end

  it('should tell apart a command only the shell can find, unless running in CI') do
    path = executable(shell_bin, 'sk-only-in-shell')

    local = toolchain.resolve(command: 'sk-only-in-shell --flag')
    ci = toolchain.resolve(command: 'sk-only-in-shell', ci_mode: true)

    expect([local.program, local.phase_path, local.shell_path]).to(eq(['sk-only-in-shell', nil, path]))
    expect(ci.phase_path).to(eq(path))
  end

  it('should check an absolute command directly') do
    path = executable(shell_bin, 'abs')

    expect(toolchain.resolve(command: "#{path} source").phase_path).to(eq(path))
    expect(toolchain.resolve(command: '/nope/secure-keys').phase_path).to(be_nil)
  end

  it('should read the Swift version from xcrun, then swift') do
    calls = []
    run = lambda do |argv|
      calls << argv.first
      argv.first == 'swift' ? ["swift-driver version: 1.120.5 Apple Swift version 6.1.2 (swiftlang-6.1.2)\n", true] : ['', false]
    end

    expect(toolchain(run:).swift_version).to(eq('6.1.2'))
    expect(calls).to(eq(%w[xcrun swift]))
    expect(toolchain.swift_version).to(be_nil)
  end
end

describe('secret locators') do
  it('should locate Keychain entries without reading values') do
    store = FakeKeychainStore.new({ %w[apiKey secure-keys] => 'v' })
    locator = SecureKeys::Infrastructure::Diagnostics::KeychainLocator.new(store:, identifier: 'secure-keys')

    expect(locator.locate(name: 'apiKey').to_h).to(eq(found: true, where: 'Keychain (service apiKey, account secure-keys)', tried: []))
    expect(locator.locate(name: 'mapsKey').found).to(be(false))
  end

  it('should name the environment variable that matched, skipping blank ones') do
    source = SecureKeys::Core::Environment::CI.new(variables: { 'apiKey' => '', 'APIKEY' => 'v' }, delimiter: ',')
    locator = SecureKeys::Infrastructure::Diagnostics::EnvironmentLocator.new(source:)

    expect(locator.locate(name: 'apiKey').where).to(eq('environment variable APIKEY'))
    expect(locator.locate(name: 'maps-key').tried).to(eq(%w[maps-key MAPS_KEY SECURE_KEYS_MAPS_KEY]))
  end
end
