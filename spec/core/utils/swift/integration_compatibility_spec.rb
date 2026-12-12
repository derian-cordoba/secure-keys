require 'tmpdir'
require 'core/utils/swift/xcodeproj'

describe SecureKeys::Swift::Xcodeproj do
  it 'removes obsolete links only from the selected target and preserves other framework search paths' do
    Dir.mktmpdir do |root|
      project = Xcodeproj::Project.new(File.join(root, 'Consumer.xcodeproj'))
      app, widget = %w[App Widget].map do |name|
        project.new_target(
          :application,
          name,
          :ios,
          '13.0'
        )
      end
      old_path = File.join(root, 'old', 'SecureKeys.xcframework')
      [app, widget].each do |target|
        described_class.add_xcframework_to_build_phases(
          xcodeproj: project,
          xcodeproj_target: target,
          xcframework_path: old_path
        )
      end
      app.build_settings('Debug')['FRAMEWORK_SEARCH_PATHS'] = ['$(inherited)', 'Custom', 'old/SecureKeys.xcframework']
      described_class.remove_xcframework(
        xcodeproj: project,
        xcodeproj_target: app,
        xcframework_path: old_path
      )
      expect(widget.frameworks_build_phase.files_references.map(&:real_path)).to include(Pathname(old_path))
      expect(app.frameworks_build_phase.files_references.map(&:real_path)).not_to include(Pathname(old_path))
      expect(app.build_settings('Debug')['FRAMEWORK_SEARCH_PATHS']).to eq(['$(inherited)', 'Custom'])
    end
  end
end
