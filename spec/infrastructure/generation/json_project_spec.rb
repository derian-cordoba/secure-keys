require 'json'
require 'tmpdir'
require 'secure_keys/infrastructure/generation/projects/json_project'

describe(SecureKeys::Infrastructure::Generation::Projects::JSONProject) do
  let(:dir) { Dir.mktmpdir('secure_keys_json_project_spec') }
  let(:project_path) { File.join(dir, 'App.xcodeproj') }
  let(:file) { File.join(project_path, 'project.xcproj') }
  let(:formatter) { ->(*, **) {} }
  # A project as Xcode 27 writes it: trailing commas, a synchronized folder, a group, a file entry
  let(:document) do
    <<~JSON
      {
        "configurations": [
          "Debug",
          "Release",
        ],
        "files": [
          {
            "kind": "folder",
            "path": "App",
            "target-membership": [ "App", "Kit" ],
            "membership-exceptions": [ { "target": "App", "exclusions": [ "Excluded", "Info.plist" ] } ],
          },
          {
            "kind": "group",
            "name": "Shared",
            "children": [
              { "path": "Config/Shared.swift", "target-membership": [ "Kit/compile-sources" ] },
            ],
          },
          { "path": "<PRODUCTS>/App.app", "index": false },
        ],
        "targets": [
          {
            "name": "App",
            "build-phases": [ "compile-sources", "frameworks", { "kind": "copy", "name": "Embed Frameworks" } ],
            "build-settings": {
              "OTHER_SWIFT_FLAGS": "-DAPP",
              "SECURE_KEYS_COMMAND[config=Debug]": "bundle exec secure-keys",
            },
          },
          { "name": "Kit", "build-phases": [ "compile-sources" ] },
          { "name": "Aggregate" },
        ],
        "build-settings": {
          "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
          "OTHER_SWIFT_FLAGS[config=Debug]": [ "-DDEBUG", "-DTRACE" ],
        },
      }
    JSON
  end

  before(:each) do
    FileUtils.mkdir_p(project_path)
    File.write(file, document)
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def project
    @project ||= described_class.open(project_path, formatter:)
  end

  def saved
    JSON.parse(File.read(file))
  end

  it('should read a document with trailing commas') do
    expect(project.configurations).to(eq(%w[Debug Release]))
    expect(project.target_names).to(eq(%w[App Kit Aggregate]))
    expect(project.target?('Nope')).to(be(false))
  end

  it('should refuse invalid JSON with a one-line error that does not quote the file') do
    File.write(file, '{ "targets": [ "secret-looking-value" ')

    expect { project }.to(raise_error(SecureKeys::UsageError, "Can't open App.xcodeproj: project.xcproj isn't valid JSON"))
  end

  it('should name the build phases like Xcodeproj does') do
    expect(project.phase_names('App')).to(eq(['Sources', 'Frameworks', 'Embed Frameworks']))
  end

  describe('compiled files') do
    it('should count a file inside a synchronized folder of the target, unless an exception excludes it') do
      expect(project.compiled?('App', 'App/Sources/View.swift')).to(be(true))
      expect(project.compiled?('App', 'App/Excluded/Old.swift')).to(be(false))
      expect(project.compiled?('Kit', 'App/Excluded/Old.swift')).to(be(true))
      expect(project.compiled?('App', 'Other/View.swift')).to(be(false))
    end

    it('should count a file entry inside a group by its membership') do
      expect(project.compiled?('Kit', 'Config/Shared.swift')).to(be(true))
      expect(project.compiled?('App', 'Config/Shared.swift')).to(be(false))
    end

    it('should add a new file entry the way Xcode writes it, or reuse the existing one') do
      project.add_compiled_file('App', './.secure-keys/Generated/SecureKeys.swift')
      project.add_compiled_file('App', 'Config/Shared.swift')
      project.save

      expect(saved['files'].last).to(eq('path' => '.secure-keys/Generated/SecureKeys.swift', 'index' => true, 'target-membership' => ['App/compile-sources']))
      expect(saved.dig('files', 1, 'children', 0, 'target-membership')).to(eq(%w[Kit/compile-sources App/compile-sources]))
    end

    it('should remove a file from one target, and its entry once no target compiles it') do
      project.add_compiled_file('App', 'Config/Shared.swift')

      expect(project.remove_compiled_file('App', 'Config/Shared.swift')).to(be(true))
      expect(project.compiled?('Kit', 'Config/Shared.swift')).to(be(true))
      expect(project.remove_compiled_file('Kit', 'Config/Shared.swift')).to(be(true))
      expect(project.remove_compiled_file('App', 'Config/Shared.swift')).to(be(false))
      project.save

      expect(saved.dig('files', 1, 'children')).to(eq([]))
    end

    it('should refuse to unlink a legacy framework that a target uses, and do nothing for the others') do
      File.write(file, document.sub('"Config/Shared.swift"', '"Frameworks/SecureKeys.xcframework"'))

      expect(project.unlink_frameworks('App', /\.xcframework\z/)).to(eq([]))
      expect { project.unlink_frameworks('Kit', /\.xcframework\z/) }.to(
        raise_error(SecureKeys::UsageError, "Target 'Kit' still uses SecureKeys.xcframework. Remove it from the target in Xcode, then run install again")
      )
    end
  end

  describe('script phases') do
    let(:phase) { SecureKeys::Infrastructure::Generation::Projects::ScriptPhase.new(name: 'Generate', script: "set -e\necho hi\n", input_paths: [], output_paths: ['$(SRCROOT)/out.swift']) }

    def app_phases
      saved.dig('targets', 0, 'build-phases')
    end

    it('should add the phase first, stored the way Xcode writes it, and read it back') do
      project.put_script_phase_first('App', phase)
      project.save

      expect(project.phase_index('App', 'Generate')).to(eq(0))
      expect(project.script_phase('App', 'Generate')).to(eq(phase))
      expect(app_phases.first).to(
        eq(
          'kind' => 'script',
          'name' => 'Generate',
          'output-paths' => ['$(SRCROOT)/out.swift'],
          'run-on-every-build' => true,
          'shell' => '/bin/sh',
          'script' => ['set -e', 'echo hi', '']
        )
      )
    end

    it('should replace an existing phase, keeping the keys it does not manage, and move it first') do
      existing = '{ "kind": "script", "name": "Generate", "log-environment-variables": true, "input-file-list-paths": [ "$(SRCROOT)/in.xcfilelist" ], "script": "old" }'
      File.write(file, document.sub('{ "kind": "copy", "name": "Embed Frameworks" }', "{ \"kind\": \"copy\", \"name\": \"Embed Frameworks\" }, #{existing}"))

      project.put_script_phase_first('App', phase)
      project.save

      expect(app_phases.count { |candidate| candidate.is_a?(Hash) && candidate['name'] == 'Generate' }).to(eq(1))
      expect(app_phases.first).to(include('input-file-list-paths' => ['$(SRCROOT)/in.xcfilelist'], 'script' => ['set -e', 'echo hi', '']))
      expect(app_phases.first).not_to(have_key('log-environment-variables'))
    end

    it('should refuse a target without a build-phases list, which has no phases at all') do
      expect { project.put_script_phase_first('Aggregate', phase) }.to(
        raise_error(SecureKeys::UsageError, "Target 'Aggregate' has no build phases in App.xcodeproj")
      )
    end

    it('should remove the phase') do
      project.put_script_phase_first('App', phase)

      expect(project.remove_script_phase('App', 'Generate')).to(be(true))
      expect(project.remove_script_phase('App', 'Generate')).to(be(false))
      expect(project.phase_names('App')).to(eq(['Sources', 'Frameworks', 'Embed Frameworks']))
    end
  end

  describe('build settings') do
    it("should resolve a setting per configuration, the target's over the project's and a configuration's over every one") do
      expect(project.resolved_setting('App', 'OTHER_SWIFT_FLAGS')).to(eq('Debug' => '-DAPP', 'Release' => '-DAPP'))
      expect(project.resolved_setting('Kit', 'OTHER_SWIFT_FLAGS')).to(eq('Debug' => '-DDEBUG -DTRACE'))
      expect(project.resolved_setting('App', 'ENABLE_USER_SCRIPT_SANDBOXING')).to(eq('Debug' => 'YES', 'Release' => 'YES'))
      expect(project.target_setting('App', 'ENABLE_USER_SCRIPT_SANDBOXING')).to(be_empty)
      expect(project.resolved_setting('App', 'SECURE_KEYS_COMMAND')).to(eq('Debug' => 'bundle exec secure-keys'))
    end

    it('should store a value shared by every configuration once, and others per configuration, sorted like Xcode') do
      project.update_target_setting('App', 'SECURE_KEYS_ENV') { |configuration, _| configuration.downcase }
      project.update_target_setting('App', 'ENABLE_USER_SCRIPT_SANDBOXING') { 'NO' }
      project.update_target_setting('App', 'SECURE_KEYS_COMMAND') { |_, value| value || 'bundle exec secure-keys' }
      project.save

      expect(saved.dig('targets', 0, 'build-settings')).to(
        eq(
          'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO',
          'OTHER_SWIFT_FLAGS' => '-DAPP',
          'SECURE_KEYS_COMMAND' => 'bundle exec secure-keys',
          'SECURE_KEYS_ENV[config=Debug]' => 'debug',
          'SECURE_KEYS_ENV[config=Release]' => 'release'
        )
      )
      expect(saved.dig('targets', 0, 'build-settings').keys).to(eq(saved.dig('targets', 0, 'build-settings').keys.sort))
    end

    it('should remove a setting, and an emptied build-settings object') do
      project.update_target_setting('App', 'OTHER_SWIFT_FLAGS') { nil }
      project.update_target_setting('App', 'SECURE_KEYS_COMMAND') { nil }
      project.save

      expect(saved.dig('targets', 0)).not_to(have_key('build-settings'))
    end
  end

  describe('saving') do
    it('should not write an unchanged document, nor ask Xcode to format it') do
      before = File.read(file)
      formatter = ->(*) { raise 'formatter called' }

      expect(described_class.open(project_path, formatter:).save).to(eq(:unchanged))
      expect(File.read(file)).to(eq(before))
    end

    it("should write Xcode's formatting when the formatter returns it, keeping the file's permissions") do
      File.chmod(0o640, file)
      calls = []
      formatter = lambda { |content, directory:|
        calls << [JSON.parse(content), directory]
        "formatted\n"
      }
      project = described_class.open(project_path, formatter:)
      project.update_target_setting('App', 'SECURE_KEYS_ENV') { 'development' }

      expect(project.save).to(eq(:formatted))
      expect(File.read(file)).to(eq("formatted\n"))
      expect(File.stat(file).mode & 0o777).to(eq(0o640))
      expect(calls.map(&:last)).to(eq([dir]))
      expect(calls.first.first.dig('targets', 0, 'build-settings', 'SECURE_KEYS_ENV')).to(eq('development'))
      expect(Dir.children(project_path)).to(eq(['project.xcproj']))
    end

    it('should write valid JSON when Xcode cannot format it') do
      project.update_target_setting('App', 'SECURE_KEYS_ENV') { 'development' }

      expect(project.save).to(eq(:unformatted))
      expect(saved.dig('targets', 0, 'build-settings', 'SECURE_KEYS_ENV')).to(eq('development'))
      expect(project.save).to(eq(:unchanged))
    end
  end
end
