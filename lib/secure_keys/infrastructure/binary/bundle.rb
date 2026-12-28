require 'find'
require 'tmpdir'
require 'fileutils'
require_relative '../../errors'
require_relative '../process/runner'

module SecureKeys
  module Infrastructure
    module Binary
      # The files of a built app to audit:
      # - a folder: an .app, .appex, .framework or .xcframework (or any folder);
      # - an .xcarchive, without its dSYMs unless asked (they never ship);
      # - an .ipa, unzipped into a private temporary folder that is always removed;
      # - a single file.
      # Paths are named from the audited path, so "MyApp.ipa/Payload/MyApp.app/Info.plist".
      # Symbolic links are never followed, an .ipa entry that would land outside its folder
      # (an absolute path or ..) refuses the whole archive, and so does one that unzips too big.
      class Bundle
        include Enumerable

        # path: inside the audited bundle, with / separators; absolute: where to read it
        Entry = Data.define(:path, :absolute)

        IPA = '.ipa'.freeze
        XCARCHIVE = '.xcarchive'.freeze
        DSYMS = 'dSYMs'.freeze
        # An .ipa is refused past this, uncompressed: a zip bomb would fill the disk
        MAXIMUM_UNZIPPED_BYTES = 4 * 1024 * 1024 * 1024
        # The last line of `unzip -l`: the total size, then the number of entries
        UNZIPPED_TOTAL = /\A\s*(\d+)\s+\d+\s+files?\s*\z/
        # `unzip -Z` (zipinfo) lines: permissions, version, system, size, type, method, date, time, name
        ZIPINFO_FIELDS = 9
        # unzip reads -x names as patterns; these are matched literally once bracketed
        WILDCARDS = /[\[\]*?]/

        # @param path [String]
        # @param include_dsyms [Boolean] audit an .xcarchive's dSYMs too
        # @param runner [ProcessRunner] runs unzip, without a shell
        # @param maximum_bytes [Integer] the largest .ipa, unzipped
        # @raise [UsageError] when the path doesn't exist
        def initialize(path:, include_dsyms: false, runner: ProcessRunner.new, maximum_bytes: MAXIMUM_UNZIPPED_BYTES)
          raise UsageError, "Nothing to audit at #{path}" unless File.exist?(path)

          @root = File.expand_path(path)
          @include_dsyms = include_dsyms
          @runner = runner
          @maximum_bytes = maximum_bytes
        end

        # @yieldparam file [Entry]
        # @raise [UsageError] for an .ipa that can't be unzipped safely
        def each(&)
          return enum_for(:each) unless block_given?

          name = File.basename(@root)
          if File.file?(@root) && File.extname(@root).casecmp?(IPA)
            each_in_ipa(name:, &)
          elsif File.file?(@root)
            yield Entry.new(path: name, absolute: @root)
          else
            walk(folder: @root, name:, &)
          end
        end

        private

        def walk(folder:, name:)
          skip = (File.join(folder, DSYMS) if File.extname(folder).casecmp?(XCARCHIVE) && !@include_dsyms)

          Find.find(folder) do |absolute|
            Find.prune if absolute == skip
            next if File.symlink?(absolute) || !File.file?(absolute)

            yield Entry.new(path: "#{name}#{absolute.delete_prefix(folder)}", absolute:)
          end
        end

        # Lists the entries before unzipping anything, and refuses the archive when one would land
        # outside the folder, be written through a symbolic link, or the whole would be too big.
        # Symbolic links themselves are never unzipped: they would never be followed anyway.
        def each_in_ipa(name:, &)
          entries = unzip('-Z1', @root).lines.map(&:chomp)
          escaping = entries.find { |entry| entry.start_with?('/', '\\') || entry.split(%r{[/\\]}).include?('..') }
          raise UsageError, "#{name} has an entry outside its folder (#{escaping}); refusing to unzip it" if escaping

          links = symbolic_links
          through = entries.find { |entry| links.any? { |link| entry.start_with?("#{link.chomp('/')}/") } }
          raise UsageError, "#{name} writes #{through} through a symbolic link; refusing to unzip it" if through

          size = unzip('-l', @root).lines.last.to_s[UNZIPPED_TOTAL, 1].to_i
          raise UsageError, "#{name} unzips to #{size} bytes, more than the #{@maximum_bytes} audited" if size > @maximum_bytes

          Dir.mktmpdir('secure-keys-ipa') do |folder|
            File.chmod(0o700, folder)
            excluded = links.empty? ? [] : ['-x', *links.map { |link| link.gsub(WILDCARDS) { |char| "[#{char}]" } }]
            unzip('-q', '-o', @root, '-d', folder, *excluded)
            # Modes come from the archive: a folder without x could neither be read nor removed
            FileUtils.chmod_R('u+rwX', folder)
            walk(folder:, name:, &)
          end
        end

        # The archive's symbolic links, from `unzip -Z` (zipinfo), whose lines start with the mode
        def symbolic_links
          unzip('-Z', @root).lines.filter_map { |line| line.split(' ', ZIPINFO_FIELDS).last.chomp if line.start_with?('l') }
        end

        def unzip(*arguments)
          @runner.capture(argv: ['unzip', *arguments])
        rescue ProcessFailure, SystemCallError => e
          raise UsageError, "Can't unzip #{File.basename(@root)}: #{e.message.lines.first.to_s.strip}"
        end
      end
    end
  end
end
