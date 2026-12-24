require 'open3'
require 'tmpdir'
require 'xcodeproj'
require 'secure_keys/infrastructure/generation/build_phase_installer'

describe(SecureKeys::Infrastructure::Generation::BuildPhaseInstaller) do
  let(:dir) { Dir.mktmpdir('secure_keys_build_phase_spec') }
  let(:project_path) { File.join(dir, 'App.xcodeproj') }
  let(:phase_name) { described_class::PHASE_NAME }

  before(:each) do
    project = Xcodeproj::Project.new(project_path)
    target = project.new_target(:application, 'App', :ios, '16.0')
    target.source_build_phase.add_file_reference(project.main_group.new_file('App.swift'))
    project.save
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def install(**options)
    described_class.new(project_path:, target_name: 'App', **options).install
  end

  def target
    Xcodeproj::Project.open(project_path).targets.find { |candidate| candidate.name == 'App' }
  end

  def phase
    target.shell_script_build_phases.find { |candidate| candidate.name == phase_name }
  end

  it('should add the generation phase before every other build phase') do
    install

    expect(target.build_phases.first.display_name).to(eq(phase_name))
  end

  it('should declare the generated file as the first phase output, the .gitignore the sandboxed phase writes, and always run') do
    install

    expect(phase.output_paths).to(eq(['$(SRCROOT)/.secure-keys/Generated/SecureKeys.swift', '$(SRCROOT)/.secure-keys/.gitignore']))
    expect(phase.always_out_of_date).to(eq('1'))
    expect(phase.shell_script).to(include('source --output "$SCRIPT_OUTPUT_FILE_0"', '${SECURE_KEYS_COMMAND:-secure-keys}'))
  end

  it('should declare .secure-keys.yml as an input only when it exists') do
    install
    expect(phase.input_paths).to(eq([]))

    File.write(File.join(dir, '.secure-keys.yml'), "environments: {}\n")
    install
    expect(phase.input_paths).to(eq(['$(SRCROOT)/.secure-keys.yml']))
  end

  it('should declare the organization policy as an input when it exists, so the sandbox lets the build read it') do
    File.write(File.join(dir, '.secure-keys.yml'), "environments: {}\n")
    File.write(File.join(dir, '.secure-keys-policy.yml'), "version: 1\n")
    install

    expect(phase.input_paths).to(eq(['$(SRCROOT)/.secure-keys.yml', '$(SRCROOT)/.secure-keys-policy.yml']))
  end

  it('should compile the generated file in the target') do
    install

    paths = target.source_build_phase.files_references.map { |ref| ref.real_path.to_s }
    expect(paths).to(include(File.join(File.realpath(dir), '.secure-keys/Generated/SecureKeys.swift')).or(include(File.join(dir, '.secure-keys/Generated/SecureKeys.swift'))))
  end

  it('should be idempotent') do
    3.times { install }

    expect(target.shell_script_build_phases.count { |candidate| candidate.name == phase_name }).to(eq(1))
    expect(target.source_build_phase.files_references.count { |ref| ref.path.to_s.end_with?('SecureKeys.swift') }).to(eq(1))
  end

  it('should honour a custom output path and command') do
    install(output: 'Generated/Secrets.swift', command: 'bundle exec secure-keys')

    expect(phase.output_paths).to(eq(['$(SRCROOT)/Generated/Secrets.swift', '$(SRCROOT)/.secure-keys/.gitignore']))
    expect(phase.shell_script).to(include('${SECURE_KEYS_COMMAND:-bundle exec secure-keys}'))
  end

  it('should also declare the analytics ID map when analytics is on') do
    install(analytics: true)

    expect(phase.output_paths.last).to(eq('$(SRCROOT)/.secure-keys/access-ids.json'))
  end

  it('should write a placeholder for the generated file, git-ignored and 0600, so Xcode does not show it as missing') do
    install
    placeholder = File.join(dir, '.secure-keys/Generated/SecureKeys.swift')

    expect(File.read(placeholder)).to(eq(SecureKeys::Infrastructure::Generation::SourceFile::PLACEHOLDER))
    expect(File.stat(placeholder).mode & 0o777).to(eq(0o600))
    expect(File.read(File.join(dir, '.secure-keys/.gitignore'))).to(eq("*\n"))
    expect(SecureKeys::Infrastructure::Generation::SourceFile.new.read(path: placeholder)).to(be_nil)
  end

  it('should leave an existing generated file alone') do
    generated = File.join(dir, '.secure-keys/Generated/SecureKeys.swift')
    FileUtils.mkdir_p(File.dirname(generated))
    File.write(generated, '// real output')

    install

    expect(File.read(generated)).to(eq('// real output'))
  end

  it('should map build configurations to environments through SECURE_KEYS_ENV') do
    install(environments: { 'Debug' => 'development', 'Release' => 'production' })

    settings = target.build_configurations.to_h { |config| [config.name, config.build_settings['SECURE_KEYS_ENV']] }
    expect(settings).to(eq('Debug' => 'development', 'Release' => 'production'))
  end

  it('should only disable script sandboxing when asked') do
    install
    expect(target.build_configurations.map { |config| config.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] }.uniq).to(eq([nil]))

    install(disable_sandboxing: true)
    expect(target.build_configurations.map { |config| config.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] }.uniq).to(eq(['NO']))
  end

  it('should only pass --redacted to the generator when asked') do
    install
    expect(phase.shell_script).not_to(include('--redacted'))

    install(redacted: true)
    expect(phase.shell_script).to(include('source --output "$SCRIPT_OUTPUT_FILE_0" --redacted'))
  end

  it('should append the strict flags once and keep existing Swift flags') do
    project = Xcodeproj::Project.open(project_path)
    project.targets.first.build_configurations.each { |config| config.build_settings['OTHER_SWIFT_FLAGS'] = ['$(inherited)', '-DFEATURE'] }
    project.save

    install
    expect(target.build_configurations.map { |config| Array(config.build_settings['OTHER_SWIFT_FLAGS']).join(' ') }.uniq).to(eq(['$(inherited) -DFEATURE']))

    2.times { install(redacted: true, strict: true) }
    expect(target.build_configurations.map { |config| config.build_settings['OTHER_SWIFT_FLAGS'] }.uniq).to(eq(['$(inherited) -DFEATURE -Werror DeprecatedDeclaration']))
  end

  it('should raise when the target does not exist') do
    expect { described_class.new(project_path:, target_name: 'Missing').install }.to(raise_error(SecureKeys::UsageError, /Missing/))
  end

  it('should unlink legacy SecureKeys XCFrameworks from the target and report them') do
    project = Xcodeproj::Project.open(project_path)
    app = project.targets.first
    %w[SecureKeys.xcframework SecureKeys-Debug.xcframework Other.xcframework].each do |name|
      app.frameworks_build_phase.add_file_reference(project.frameworks_group.new_file(name))
    end
    project.save

    removed = install

    expect(removed).to(contain_exactly('SecureKeys.xcframework', 'SecureKeys-Debug.xcframework'))
    expect(target.frameworks_build_phase.files_references.map { |ref| File.basename(ref.path) }).to(contain_exactly('Foundation.framework', 'Other.xcframework'))
  end

  it('should also drop a legacy XCFramework from Embed Frameworks, and then its file reference') do
    project = Xcodeproj::Project.open(project_path)
    app = project.targets.first
    legacy = project.frameworks_group.new_file('../.secure-keys/SecureKeys.xcframework')
    other = project.frameworks_group.new_file('Other.xcframework')
    app.frameworks_build_phase.add_file_reference(legacy)
    # "Embed & Sign", Xcode's default for an XCFramework
    embed = app.new_copy_files_build_phase('Embed Frameworks')
    embed.symbol_dst_subfolder_spec = :frameworks
    [legacy, other].each { |reference| embed.add_file_reference(reference).settings = { 'ATTRIBUTES' => %w[CodeSignOnCopy RemoveHeadersOnCopy] } }
    project.save

    expect(install).to(eq(['SecureKeys.xcframework']))

    reopened = Xcodeproj::Project.open(project_path)
    embedded = reopened.targets.first.copy_files_build_phases.find { |phase| phase.name == 'Embed Frameworks' }
    expect(embedded.files_references.map { |reference| File.basename(reference.path) }).to(eq(['Other.xcframework']))
    expect(reopened.files.map { |reference| File.basename(reference.path.to_s) }).not_to(include('SecureKeys.xcframework'))
  end

  describe('the PATH line') do
    let(:bin) { Dir.mktmpdir('secure_keys_phase_path') }

    after(:each) { FileUtils.rm_rf(bin) }

    # Runs the installed PATH line with /bin/sh, as Xcode does, and prints the resulting PATH
    def phase_path(starting_path)
      install
      line = phase.shell_script.lines.find { |each| each.include?('export PATH') }
      output, status = Open3.capture2e({ 'HOME' => '/home/me', 'PATH' => starting_path }, '/bin/sh', '-c', "#{line}\nprintf %s \"$PATH\"")
      expect(status).to(be_success, output)
      output
    end

    it('should put the Ruby managers first when the phase would find no Ruby, as in a build from Xcode') do
      expect(phase_path(bin)).to(start_with('/home/me/.rbenv/shims:/home/me/.asdf/shims:').and(end_with(":/usr/local/bin:#{bin}")))
    end

    it('should keep a Ruby the caller chose first, as in fastlane or CI') do
      File.write(File.join(bin, 'ruby'), "#!/bin/sh\n")
      File.chmod(0o755, File.join(bin, 'ruby'))

      expect(phase_path(bin)).to(start_with("#{bin}:/home/me/.rbenv/shims:"))
    end

    it("should treat macOS's /usr/bin/ruby as no Ruby chosen") do
      install

      expect(phase.shell_script).to(include('"$(command -v ruby)" in ""|/usr/bin/ruby) export PATH="$HOME/.rbenv/shims:'))
    end
  end
end
