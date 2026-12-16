require 'tmpdir'
require 'xcodeproj'
require 'secure_keys/infrastructure/generation/build_phase_uninstaller'

describe(SecureKeys::Infrastructure::Generation::BuildPhaseUninstaller) do
  let(:dir) { Dir.mktmpdir('secure_keys_uninstall_spec') }
  let(:project_path) { File.join(dir, 'App.xcodeproj') }
  let(:pbxproj) { File.join(project_path, 'project.pbxproj') }

  before(:each) do
    project = Xcodeproj::Project.new(project_path)
    %w[App Widget].each { |name| project.new_target(:application, name, :ios, '16.0') }
    project.save
    # A second save settles Xcodeproj's own formatting, so round trips compare byte for byte
    Xcodeproj::Project.open(project_path).save
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def install(target_name: 'App', **options)
    SecureKeys::Infrastructure::Generation::BuildPhaseInstaller.new(project_path:, target_name:, **options).install
  end

  def uninstall(target_name: 'App', **options)
    described_class.new(project_path:, target_name:, **options).uninstall
  end

  def target(name = 'App')
    Xcodeproj::Project.open(project_path).targets.find { |candidate| candidate.name == name }
  end

  def settings(key, name = 'App')
    target(name).build_configurations.to_h { |configuration| [configuration.name, configuration.build_settings[key]] }
  end

  def compiled?(name = 'App')
    target(name).source_build_phase.files_references.compact.any? { |reference| reference.path.to_s.end_with?('SecureKeys.swift') }
  end

  it('should restore the project file exactly as it was before install') do
    before = File.read(pbxproj)
    install(redacted: true, strict: true, environments: { 'Debug' => 'development', 'Release' => 'production' })

    result = uninstall

    expect(File.read(pbxproj)).to(eq(before))
    expect(result.to_h).to(include(phase: true, source_removed: true, output: '.secure-keys/Generated/SecureKeys.swift'))
    expect(result.settings).to(contain_exactly('Debug: SECURE_KEYS_ENV', 'Release: SECURE_KEYS_ENV', 'Debug: OTHER_SWIFT_FLAGS', 'Release: OTHER_SWIFT_FLAGS'))
  end

  it('should keep Swift flags that were there before --strict') do
    project = Xcodeproj::Project.open(project_path)
    project.targets.first.build_configurations.each { |configuration| configuration.build_settings['OTHER_SWIFT_FLAGS'] = ['$(inherited)', '-DFEATURE'] }
    project.save
    install(redacted: true, strict: true)

    uninstall

    expect(settings('OTHER_SWIFT_FLAGS').values.uniq).to(eq(['$(inherited) -DFEATURE']))
  end

  it('should keep the file reference while another target still compiles it') do
    install
    install(target_name: 'Widget')

    uninstall

    expect(compiled?).to(be(false))
    expect(compiled?('Widget')).to(be(true))
    expect(target('Widget').shell_script_build_phases.map(&:name)).to(eq([SecureKeys::Infrastructure::Generation::BuildPhaseInstaller::PHASE_NAME]))
  end

  it('should use the output path recorded in the phase') do
    install(output: 'Generated/Secrets.swift')

    expect(uninstall.to_h).to(include(output: 'Generated/Secrets.swift', source_removed: true))
  end

  it('should leave script sandboxing alone and report where it is off') do
    install(disable_sandboxing: true)

    result = uninstall

    expect(result.sandboxing_disabled).to(contain_exactly('Debug', 'Release'))
    expect(settings('ENABLE_USER_SCRIPT_SANDBOXING').values.uniq).to(eq(['NO']))
  end

  it('should report no change for a target without the phase, and raise for an unknown one') do
    expect(uninstall.changed?).to(be(false))
    install
    uninstall
    expect(uninstall.changed?).to(be(false))
    expect { uninstall(target_name: 'Nope') }.to(raise_error(SecureKeys::UsageError, /Nope/))
  end

  # MARK: --clean

  context('with clean') do
    def generated(path)
      absolute = File.join(dir, path)
      FileUtils.mkdir_p(File.dirname(absolute))
      File.write(absolute, '// generated')
      absolute
    end

    it('should delete the generated file and the .secure-keys folder it leaves behind') do
      install
      generated('.secure-keys/Generated/SecureKeys.swift')
      File.write(File.join(dir, '.secure-keys/.gitignore'), "*\n")

      expect(uninstall(clean: true).cleaned).to(be(true))
      expect(File.exist?(File.join(dir, '.secure-keys'))).to(be(false))
    end

    it('should keep .secure-keys when something else is still in it') do
      install
      generated('.secure-keys/Generated/SecureKeys.swift')
      generated('.secure-keys/development/SecureKeys.xcframework/Info.plist')

      uninstall(clean: true)

      expect(Dir.exist?(File.join(dir, '.secure-keys/Generated'))).to(be(false))
      expect(File.exist?(File.join(dir, '.secure-keys/development/SecureKeys.xcframework/Info.plist'))).to(be(true))
    end

    it("should never delete a custom folder's own files, such as its .gitignore") do
      install(output: 'Generated/Secrets.swift')
      generated('Generated/Secrets.swift')
      File.write(File.join(dir, 'Generated/.gitignore'), "Secrets.swift\n")

      uninstall(clean: true)

      expect(File.exist?(File.join(dir, 'Generated/Secrets.swift'))).to(be(false))
      expect(File.read(File.join(dir, 'Generated/.gitignore'))).to(eq("Secrets.swift\n"))
    end

    it('should keep the generated file without clean') do
      install
      path = generated('.secure-keys/Generated/SecureKeys.swift')

      expect(uninstall.cleaned).to(be(false))
      expect(File.exist?(path)).to(be(true))
    end
  end
end
