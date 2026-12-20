require 'tmpdir'
require 'xcodeproj'
require 'secure_keys/infrastructure/generation/xcode_project'

describe(SecureKeys::Infrastructure::Generation::XcodeProject) do
  let(:dir) { Dir.mktmpdir('secure_keys_xcode_project_spec') }
  let(:project_path) { File.join(dir, 'App.xcodeproj') }

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  # What Xcode 27 leaves in a project saved in its new format: no project.pbxproj
  def xcode27_project
    FileUtils.mkdir_p(project_path)
    File.write(File.join(project_path, 'project.xcproj'), "{}\n")
  end

  it('should open a project.pbxproj project') do
    Xcodeproj::Project.new(project_path).tap { |project| project.new_target(:application, 'App', :ios, '16.0') }.save

    expect(described_class.open(project_path).targets.map(&:name)).to(eq(['App']))
  end

  it('should refuse a project in the Xcode 27 format with a one-line error that points at the manual setup') do
    xcode27_project
    message = "App.xcodeproj uses the Xcode 27 project format (project.xcproj), which secure-keys can't read or edit yet. " \
              'Add the build phase by hand: https://github.com/derian-cordoba/secure-keys#adding-the-build-phase-by-hand'

    expect { described_class.open(project_path) }.to(
      raise_error(described_class::UnsupportedFormat, message) do |error|
        expect(error).to(be_a(SecureKeys::UsageError))
      end
    )
  end

  it('should still open the project.pbxproj when a project has both files') do
    Xcodeproj::Project.new(project_path).save
    File.write(File.join(project_path, 'project.xcproj'), "{}\n")

    expect(described_class.new_format?(project_path)).to(be(false))
    expect { described_class.open(project_path) }.not_to(raise_error)
  end

  it("should turn the xcodeproj gem's errors into a one-line usage error") do
    FileUtils.mkdir_p(project_path)

    expect { described_class.open(project_path) }.to(
      raise_error(SecureKeys::UsageError, /\ACan't open App\.xcodeproj: The plist file at path `.+project\.pbxproj` doesn't exist\.\z/)
    )
  end
end
