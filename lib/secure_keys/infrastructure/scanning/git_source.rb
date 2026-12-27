require_relative '../process/runner'

module SecureKeys
  module Infrastructure
    module Scanning
      class GitSource
        # Pin the output format so user git config (color.diff, diff.noprefix,
        # diff.mnemonicPrefix, external diff tools, core.quotePath) cannot break parsing.
        BASE_ARGV = %w[
          git -c core.quotePath=false diff
          --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/
        ].freeze

        def self.argv(staged_only:)
          staged_only ? [*BASE_ARGV, '--cached'] : BASE_ARGV.dup
        end

        # Yields each added line of the diff
        # @return [Integer] the number of files with added lines
        def each_line(staged_only:)
          diff_output = Infrastructure::ProcessRunner.new.capture(argv: self.class.argv(staged_only:))

          return 0 if diff_output.strip.empty?

          current_file = nil
          line_number = 0
          in_header = false
          files = Set.new

          diff_output.each_line do |line|
            if line.start_with?('diff --git ')
              in_header = true
              current_file = nil
            elsif in_header && line.start_with?('+++ ')
              current_file = parse_path(line:)
            elsif line.start_with?('@@')
              in_header = false
              hunk_match = line.match(/\+(\d+)/)
              line_number = hunk_match ? hunk_match[1].to_i - 1 : 0
            elsif in_header
              next
            elsif line.start_with?('+') && current_file
              line_number += 1
              files << current_file
              yield(
                file_path: current_file,
                line_number:,
                line: line[1..],
                is_addition: true
              )
            elsif line.start_with?(' ')
              line_number += 1
            end
          end

          files.size
        end

        private

        # Extract the destination path from a `+++ ` header line
        # @return [String, nil] nil for deleted files (`+++ /dev/null`)
        def parse_path(line:)
          # git appends a tab after paths containing spaces
          path = line.delete_prefix('+++ ').chomp.delete_suffix("\t")
          return nil if path == '/dev/null' # rubocop:disable Style/FileNull -- literal git diff marker, not the host null device

          path = path.undump if path.start_with?('"') && path.end_with?('"')
          path.delete_prefix('b/')
        end
      end
    end
  end
end
