require 'tmpdir'
require 'core/utils/swift/xcframework'

describe SecureKeys::Swift::XCFramework do
  around do |example|
    Dir.mktmpdir { |directory| Dir.chdir(directory) { example.run } }
  end

  it 'packages framework products for device and simulator from a shared Swift source target' do
    package = SecureKeys::Swift::Package
    package.new.generate
    runner = instance_double(SecureKeys::Infrastructure::ProcessRunner)
    commands = []
    allow(runner).to receive(:build) do |argv:, directory:|
      commands << argv
      FileUtils.mkdir_p(File.join(directory, argv.last)) if argv.include?('-create-xcframework')
    end

    allow(SecureKeys::Globals).to receive(:xcframework_configuration).and_return('Staging')
    described_class.new(runner:).generate
    project = Xcodeproj::Project.open('.secure-keys/Package/SecureKeys.xcodeproj')
    target = project.targets.fetch(0)
    expect(target.build_settings('Staging')['MACH_O_TYPE']).to eq('staticlib')
    expect(target.source_build_phase.files_references.map(&:real_path)).to all(exist)
    expect(commands.first(2).map { |args| args[args.index('-sdk') + 1] }).to contain_exactly(
      'iphoneos',
      'iphonesimulator'
    )
    expect(commands.last.count('-framework')).to eq(2)
    expect(File.directory?('.secure-keys/SecureKeys.xcframework')).to be(true)
  end
end
