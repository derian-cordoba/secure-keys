require 'pathname'

module SecureKeys
  module Infrastructure
    module Generation
      module Projects
        class JSONProject
          # The document's `files`: file entries (`path`), groups (`kind: group`, `children`) and
          # synchronized folders (`kind: folder`). A file entry is compiled by a target when its
          # `target-membership` has "Target/compile-sources"; a folder compiles everything inside it
          # for each target in its `target-membership`, minus its `membership-exceptions`.
          class FileTree
            COMPILE_SOURCES = 'compile-sources'.freeze

            # Every entry, depth first, with its path from the project folder and the array that holds it
            Entry = Data.define(:data, :path, :siblings) do
              def kind
                data['kind']
              end

              def membership
                Array(data['target-membership'])
              end

              def member?(target)
                membership.any? { |member| member.split('/').first == target }
              end
            end

            # @param root [Hash] the document
            def initialize(root)
              @root = root
            end

            # @return [Boolean] whether the target compiles +path+, as a file entry or inside a synchronized folder
            def compiled?(target, path)
              path = normalize(path)
              entries.any? do |entry|
                case entry.kind
                when 'folder' then in_folder?(entry, target, path)
                when nil then entry.path == path && compiled_by?(entry, target)
                end
              end
            end

            # Adds +path+ to the target's Compile Sources, reusing its file entry when there is one
            def add_compiled(target, path)
              path = normalize(path)
              membership = "#{target}/#{COMPILE_SOURCES}"
              entry = files.find { |candidate| candidate.path == path }
              if entry
                (entry.data['target-membership'] ||= []) << membership
              else
                (@root['files'] ||= []) << { 'path' => path, 'index' => true, 'target-membership' => [membership] }
              end
            end

            # Drops +path+ from the target's Compile Sources, and its entry once no target compiles it
            # @return [Boolean] whether the target compiled it through a file entry
            def remove_compiled(target, path)
              path = normalize(path)
              removed = files.select { |entry| entry.path == path && compiled_by?(entry, target) }
              removed.each do |entry|
                entry.data['target-membership'] -= [target, "#{target}/#{COMPILE_SOURCES}"]
                entry.siblings.delete(entry.data) if entry.data['target-membership'].empty?
              end
              !removed.empty?
            end

            # @return [Array<String>] base names of the target's file entries that match +pattern+
            def names_matching(target, pattern)
              entries.filter_map { |entry| File.basename(entry.path) if entry.member?(target) && File.basename(entry.path).match?(pattern) }.uniq
            end

            private

            # File entries, without groups and folders
            def files
              entries.select { |entry| entry.kind.nil? }
            end

            def entries(list = Array(@root['files']), prefix = nil)
              list.flat_map do |data|
                next [] unless data.is_a?(Hash)

                path = data['path'] ? normalize([prefix, data['path']].compact.join('/')) : prefix
                own = data['path'] ? [Entry.new(data:, path:, siblings: list)] : []
                own + (data['children'].is_a?(Array) ? entries(data['children'], path) : [])
              end
            end

            def compiled_by?(entry, target)
              entry.membership.include?("#{target}/#{COMPILE_SOURCES}") || entry.membership.include?(target)
            end

            # A synchronized folder compiles +path+ for the target, unless an exception excludes it
            def in_folder?(folder, target, path)
              return false unless folder.membership.include?(target) && path.start_with?("#{folder.path}/")

              inside = path.delete_prefix("#{folder.path}/")
              Array(folder.data['membership-exceptions']).none? do |exception|
                exception['target'] == target && Array(exception['exclusions']).any? { |excluded| inside == excluded || inside.start_with?("#{excluded}/") }
              end
            end

            def normalize(path)
              Pathname.new(path.to_s).cleanpath.to_s
            end
          end
        end
      end
    end
  end
end
