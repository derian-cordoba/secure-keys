require_relative 'package'

module SecureKeys
  module Swift
    module WriterTemplates
      # Preserve the standalone renderer's historical tabs between successive cases.
      def formatted_keys
        render_template(filename: 'StandaloneBody.swift', standalone: true)
      end

      def key_swift_file_template(content:)
        template(filename: 'Standalone.swift').sub('<#content#>') { content }
      end

      private

      def template(filename:)
        File.read(File.join(Package::TEMPLATES, filename), encoding: 'UTF-8')
      end

      # A Swift template line containing the name placeholder is repeated for each key.
      # Substitutions run once, so replacement text is always literal.
      def render_template(filename:, standalone: false)
        template(filename:).each_line.map do |line|
          unless line.include?('<#name#>')
            next substitute(
              line:,
              values: { buildKey: secure_key_bytes }
            )
          end

          rows = mapped_keys.map do |entry|
            substitute(line:, values: entry.merge(buildKey: secure_key_bytes))
          end
          next rows.join unless standalone

          indent = line[/\A[ ]*/]
          separator = line.include?('<#value#>') ? "\t\t" : "\t"
          indent + rows.map(&:lstrip).join(separator)
        end.join
      end

      def substitute(line:, values:)
        line.gsub(/<#(\w+)#>/) { values.fetch(Regexp.last_match(1).to_sym).to_s }
      end
    end
  end
end
