require_relative '../../support/logger'

module SecureKeys
  module Infrastructure
    module Scanning
      class DirectorySource
        attr_reader :options

        def initialize(options:)
          @options = options
        end

        def each_line(path:)
          raise Errno::ENOENT, path unless File.exist?(path)

          files = File.directory?(path) ? find_files(path:) : [path]
          files.each do |file|
            File.foreach(file).with_index(1) do |line, number|
              # Keep scanning past undecodable bytes (e.g. binary plists) instead of dropping the rest of the file
              line = line.scrub('?') unless line.valid_encoding?
              yield(file_path: file, line_number: number, line:)
            end
          rescue SystemCallError, EncodingError => e
            Support::Logger.verbose(message: "Skipping #{file}: #{e.message}")
          end
          files.size
        end

        private

        # Recursively find all scannable files under a root path
        # @param path [String] The root directory path
        # @return [Array<String>] The list of matching absolute file paths
        def find_files(path:)
          result = []
          traverse_directory(
            path:,
            result:,
            current_depth: 0,
            max_depth: options.fetch(:max_depth)
          )
          result
        end

        # Recursively traverse a directory, collecting files that match the scan criteria
        # @param path [String] The current directory path
        # @param result [Array<String>] The accumulator for matching file paths
        # @param current_depth [Integer] The current traversal depth
        # @param max_depth [Integer] The maximum allowed traversal depth
        def traverse_directory(
          path:,
          result:,
          current_depth:,
          max_depth:
        )
          return if current_depth > max_depth

          Dir.each_child(path) do |entry|
            next if excluded?(name: entry)

            full_path = File.join(path, entry)

            next if File.symlink?(full_path) && !options.fetch(:follow_symlinks, false)

            if File.directory?(full_path)
              traverse_directory(
                path: full_path,
                result:,
                current_depth: current_depth + 1,
                max_depth:
              )
            elsif File.file?(full_path) && included_extension?(path: full_path)
              result << full_path
            end
          end
        rescue Errno::EACCES, Errno::ENOENT => e
          Support::Logger.verbose(message: "Skipping #{path}: #{e.message}")
        end

        # Check whether a file or directory name matches an exclude pattern
        # @param name [String] The file or directory name to check
        # @return [Boolean] true if the entry should be excluded
        def excluded?(name:)
          exclude_patterns.any? { |pattern| name == pattern }
        end

        # Check whether a file path has an extension that should be scanned
        # @param path [String] The file path to check
        # @return [Boolean] true if the file extension is in the inclusion list
        def included_extension?(path:)
          return true if file_extensions.include?(File.extname(path))

          # File.extname ignores leading dots, so dotfiles such as `.env` or `.env.local` need a name check
          name = File.basename(path)
          file_extensions.any? { |extension| name == extension || name.start_with?("#{extension}.") }
        end

        # Returns the configured list of file extensions to scan
        # @return [Array<String>] The file extensions
        def file_extensions
          options.fetch(:extensions)
        end

        # Returns the configured list of directory and file names to exclude
        # @return [Array<String>] The exclude patterns
        def exclude_patterns
          options.fetch(:excludes)
        end
      end
    end
  end
end
