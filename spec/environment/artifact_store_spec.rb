require 'tmpdir'
require 'fileutils'
require 'secure_keys/application/environment_catalog'
require 'secure_keys/infrastructure/environments/artifact_store'

describe(SecureKeys::Environment::ArtifactStore) do
  let(:store) { described_class.new }
  let(:output) { File.join(Dir.mktmpdir('secure_keys_artifact_spec'), 'nested', 'out') }
  let(:name) { SecureKeys::Swift::XCFRAMEWORK_DIRECTORY }
  let(:target) { File.join(output, name) }

  after(:each) do
    FileUtils.rm_rf(File.dirname(output, 2))
  end

  def produce_framework(marker:)
    artifact = File.join(SecureKeys::Swift::KEYS_DIRECTORY, name)
    FileUtils.mkdir_p(artifact)
    File.write(File.join(artifact, 'marker'), marker)
  end

  it('should create a missing output directory and install the framework') do
    store.build(output:) { produce_framework(marker: 'new') }

    expect(File.read(File.join(target, 'marker'))).to(eq('new'))
  end

  it('should replace a previously installed framework') do
    store.build(output:) { produce_framework(marker: 'old') }
    store.build(output:) { produce_framework(marker: 'new') }

    expect(File.read(File.join(target, 'marker'))).to(eq('new'))
  end

  it('should leave no staging directories behind') do
    store.build(output:) { produce_framework(marker: 'new') }

    expect(Dir.children(output)).to(eq([name]))
  end

  it('should raise and keep the previous framework when the build produces nothing') do
    store.build(output:) { produce_framework(marker: 'old') }

    expect { store.build(output:) { nil } }.to(raise_error(SecureKeys::Environment::Error, /did not produce/))
    expect(File.read(File.join(target, 'marker'))).to(eq('old'))
  end

  it('should restore the previous framework when installing the new one fails') do
    store.build(output:) { produce_framework(marker: 'old') }
    allow(File).to(receive(:rename).and_call_original)
    allow(File).to(receive(:rename).with(a_string_ending_with(name), target).and_raise(Errno::EXDEV))

    expect { store.build(output:) { produce_framework(marker: 'new') } }.to(raise_error(Errno::EXDEV))
    expect(File.read(File.join(target, 'marker'))).to(eq('old'))
  end

  it('should not change the caller working directory') do
    expect { store.build(output:) { produce_framework(marker: 'new') } }.not_to(change { Dir.pwd })
  end
end
