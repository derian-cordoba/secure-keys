require 'json'
require 'open3'
require 'tmpdir'
require 'secure_keys/infrastructure/generation/build_phase_installer'
require 'secure_keys/infrastructure/generation/build_phase_uninstaller'
require 'secure_keys/infrastructure/diagnostics/project_inspector'

# Install, uninstall and doctor on a project in Xcode 27's format (project.xcproj).
#
# spec/fixtures/xcode27/Sample.xcodeproj is a new iOS app project from Xcode 27.3. The
# Sample-installed-*.xcproj files are what Xcode writes for the same project after the xcodeproj
# gem installs the phase in its project.pbxproj: Xcode converted Sample to project.pbxproj,
# BuildPhaseInstaller edited it, and Xcode converted it back. So they show what Xcode itself
# expects, independently of Projects::JSONProject.
describe('A project in the Xcode 27 format') do
  let(:fixtures) { File.expand_path('../../fixtures/xcode27', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_xcode27_spec') }
  let(:project_path) { File.join(dir, 'Sample.xcodeproj') }
  let(:file) { File.join(project_path, 'project.xcproj') }
  let(:pristine) { File.read(File.join(fixtures, 'Sample.xcodeproj/project.xcproj')) }
  let(:unformatted) { ->(*, **) {} }
  let(:strict) { { redacted: true, strict: true, environments: { 'Debug' => 'development', 'Release' => 'production' }, disable_sandboxing: true } }

  before(:each) do
    FileUtils.cp_r(File.join(fixtures, 'Sample.xcodeproj'), dir)
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def install(formatter: unformatted, **options)
    SecureKeys::Infrastructure::Generation::BuildPhaseInstaller.new(project_path:, target_name: 'Sample', formatter:, **options).install
  end

  def uninstall(**options)
    SecureKeys::Infrastructure::Generation::BuildPhaseUninstaller.new(project_path:, target_name: 'Sample', formatter: unformatted, **options).uninstall
  end

  def parse(content)
    JSON.parse(content, allow_trailing_comma: true)
  end

  def expected(variant)
    parse(File.read(File.join(fixtures, "Sample-installed-#{variant}.xcproj")))
  end

  describe(SecureKeys::Infrastructure::Generation::BuildPhaseInstaller) do
    it('should make the changes Xcode makes for a phase installed in project.pbxproj') do
      expect(install).to(eq([]))
      expect(parse(File.read(file))).to(eq(expected('default')))
    end

    it('should set the redacted script, the strict flags, the environments and the sandboxing like Xcode') do
      install(**strict)

      expect(parse(File.read(file))).to(eq(expected('strict')))
    end

    it('should leave the project untouched when it is already installed') do
      install(**strict)
      before = File.read(file)

      install(formatter: ->(*, **) { raise 'formatter called' }, **strict)

      expect(File.read(file)).to(eq(before))
    end

    it('should declare .secure-keys.yml as an input, as for project.pbxproj') do
      File.write(File.join(dir, '.secure-keys.yml'), "environments: {}\n")
      install

      phase = parse(File.read(file)).dig('targets', 0, 'build-phases', 0)
      expect(phase['input-paths']).to(eq(['$(SRCROOT)/.secure-keys.yml']))
    end

    it('should declare the central policy the organization policy extends, which doctor reads back') do
      File.write(File.join(dir, '.secure-keys-policy.yml'), "version: 1\n")
      base = %w[.secure-keys/policy/base.yml .secure-keys/policy/lock.json]
      install(base_policy_inputs: base)

      phase = parse(File.read(file)).dig('targets', 0, 'build-phases', 0)
      expect(phase['input-paths']).to(eq(['$(SRCROOT)/.secure-keys-policy.yml', *base.map { |path| "$(SRCROOT)/#{path}" }]))

      inspector = SecureKeys::Infrastructure::Diagnostics::ProjectInspector.new(project_path:, variables: {}, git: ->(*) { 1 })
      expect(inspector.targets.first.inputs).to(eq(['.secure-keys-policy.yml', *base]))
    end

    it('should not add the generated file again when a synchronized folder of the target already has it') do
      install(output: 'Sample/Generated/SecureKeys.swift')

      document = parse(File.read(file))
      expect(document['files'].map { |entry| entry['path'] }).to(eq(['Sample', nil]))
      expect(document.dig('targets', 0, 'build-phases', 0, 'output-paths')).to(eq(['$(SRCROOT)/Sample/Generated/SecureKeys.swift', '$(SRCROOT)/.secure-keys/.gitignore']))
    end

    it('should warn that Xcode will reformat the project when it could not format it') do
      allow(SecureKeys::Support::Logger).to(receive(:warning))

      install

      expect(SecureKeys::Support::Logger).to(have_received(:warning).with(message: /Couldn't run Xcode 27\.2 or later to format Sample\.xcodeproj/))
    end

    it('should refuse a target that still uses the legacy XCFramework, which it can not unlink') do
      document = parse(pristine)
      document['files'] << { 'path' => '.secure-keys/SecureKeys.xcframework', 'target-membership' => ['Sample/frameworks'] }
      File.write(file, JSON.pretty_generate(document))

      expect { install }.to(raise_error(SecureKeys::UsageError, /Target 'Sample' still uses SecureKeys\.xcframework\. Remove it from the target in Xcode/))
    end

    it('should raise when the target does not exist') do
      expect do
        SecureKeys::Infrastructure::Generation::BuildPhaseInstaller.new(project_path:, target_name: 'Nope', formatter: unformatted).install
      end.to(raise_error(SecureKeys::UsageError, /Target 'Nope' was not found/))
    end

    # Needs Xcode 27.2 or later, which formats the document; CI runners may not have it yet
    it('should write exactly what Xcode writes, byte for byte, when Xcode is available') do
      version = Open3.capture2e('xcodebuild', '-version').first[/Xcode (\d+\.\d+)/, 1] rescue nil # rubocop:disable Style/RescueModifier
      skip('Xcode 27.2 or later is required') unless version && Gem::Version.new(version) >= Gem::Version.new('27.2')

      install(formatter: SecureKeys::Infrastructure::Generation::Projects::XcodebuildFormatter, **strict)

      expect(File.read(file)).to(eq(File.read(File.join(fixtures, 'Sample-installed-strict.xcproj'))))
      # No temporary project from the formatter is left behind
      expect(Dir.children(dir).sort).to(eq(['.secure-keys', 'Sample.xcodeproj']))
    end
  end

  describe(SecureKeys::Infrastructure::Generation::BuildPhaseUninstaller) do
    it('should restore the project, leaving ENABLE_USER_SCRIPT_SANDBOXING as install does for project.pbxproj') do
      install(**strict)

      result = uninstall

      expect(result).to(
        have_attributes(
          phase: true,
          output: '.secure-keys/Generated/SecureKeys.swift',
          source_removed: true,
          settings: ['Debug: SECURE_KEYS_ENV', 'Debug: OTHER_SWIFT_FLAGS', 'Release: SECURE_KEYS_ENV', 'Release: OTHER_SWIFT_FLAGS'],
          sandboxing_disabled: %w[Debug Release],
          cleaned: false
        )
      )
      restored = parse(pristine)
      restored.dig('targets', 0, 'build-settings')['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO'
      restored['targets'][0]['build-settings'] = restored.dig('targets', 0, 'build-settings').sort.to_h
      expect(parse(File.read(file))).to(eq(restored))
    end

    it('should restore the project exactly when install changed no sandboxing setting') do
      install

      expect(uninstall.changed?).to(be(true))
      expect(parse(File.read(file))).to(eq(parse(pristine)))
      expect(uninstall.changed?).to(be(false))
    end

    it('should keep Swift flags that were there before --strict') do
      document = parse(pristine)
      document.dig('targets', 0, 'build-settings')['OTHER_SWIFT_FLAGS[config=Debug]'] = '$(inherited) -DTRACE'
      File.write(file, JSON.pretty_generate(document))
      install(strict: true, redacted: true)

      expect(parse(File.read(file)).dig('targets', 0, 'build-settings')).to(
        include(
          'OTHER_SWIFT_FLAGS[config=Debug]' => '$(inherited) -DTRACE -Werror DeprecatedDeclaration',
          'OTHER_SWIFT_FLAGS[config=Release]' => '$(inherited) -Werror DeprecatedDeclaration'
        )
      )

      uninstall

      settings = parse(File.read(file)).dig('targets', 0, 'build-settings')
      expect(settings).to(include('OTHER_SWIFT_FLAGS[config=Debug]' => '$(inherited) -DTRACE'))
      expect(settings.keys.grep(/OTHER_SWIFT_FLAGS/)).to(eq(['OTHER_SWIFT_FLAGS[config=Debug]']))
    end

    it('should delete the generated file with --clean') do
      install
      output = File.join(dir, '.secure-keys/Generated/SecureKeys.swift')
      FileUtils.mkdir_p(File.dirname(output))
      File.write(output, '// generated')

      expect(uninstall(clean: true).cleaned).to(be(true))
      expect(File.exist?(output)).to(be(false))
    end
  end

  describe(SecureKeys::Infrastructure::Diagnostics::ProjectInspector) do
    let(:inspector) { described_class.new(project_path:, variables: {}, git: ->(*) { 1 }) }

    it('should find no target before the phase is installed, and describe a target asked for by name') do
      expect(inspector.targets).to(be_empty)
      expect(inspector.targets(target_name: 'Sample').first).to(
        have_attributes(name: 'Sample', phase_position: nil, output: nil, output_compiled: false, sandboxed_configurations: %w[Debug Release])
      )
    end

    it('should flag a phase that still has the PATH line from 3.4 and earlier') do
      install
      content = File.read(file).sub(/"case \\"\$\(command -v ruby\)\\".*?esac"/) { JSON.generate(SecureKeys::Infrastructure::Generation::BuildPhaseInstaller::LEGACY_SCRIPT_PATH) }
      File.write(file, content)

      expect(inspector.targets.first.legacy_path).to(be(true))
    end

    it('should describe an installed target') do
      install(**strict)

      expect(inspector.targets.map(&:to_h)).to(
        eq(
          [
            {
              name: 'Sample',
              phase_position: 0,
              phase_before: nil,
              output: '.secure-keys/Generated/SecureKeys.swift',
              output_compiled: true,
              output_ignored: true,
              command: 'secure-keys',
              sandboxed_configurations: [],
              environments: { 'Debug' => 'development', 'Release' => 'production' },
              legacy_path: false,
              configurations: %w[Debug Release],
              unsandboxed_configurations: %w[Debug Release],
              redacted: true,
              strict_configurations: %w[Debug Release],
              inputs: [],
            }
          ]
        )
      )
    end

    it('should report a phase that is not first, and the command set in the build settings') do
      install
      document = parse(File.read(file))
      document.dig('targets', 0, 'build-phases').rotate!
      document.dig('targets', 0, 'build-settings')['SECURE_KEYS_COMMAND'] = 'bundle exec secure-keys'
      File.write(file, JSON.pretty_generate(document))

      expect(inspector.targets.first).to(have_attributes(phase_position: 3, phase_before: 'Sources', command: 'bundle exec secure-keys'))
    end

    it('should raise when the target does not exist') do
      expect { inspector.targets(target_name: 'Nope') }.to(raise_error(SecureKeys::UsageError, /Target 'Nope' was not found/))
    end
  end
end
