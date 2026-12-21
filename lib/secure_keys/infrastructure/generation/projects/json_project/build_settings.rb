module SecureKeys
  module Infrastructure
    module Generation
      module Projects
        class JSONProject
          # The `build-settings` of the project and its targets. A setting is stored as "KEY" for every
          # configuration, or as "KEY[config=Name]" for one, which wins over "KEY".
          class BuildSettings
            # @param root [Hash] the document
            def initialize(root)
              @root = root
            end

            # @return [Array<String>]
            def configurations
              Array(@root['configurations'])
            end

            # @return [Hash{String => String}] configuration => the target's own value (an array is joined)
            def target_value(target, key)
              values(target['build-settings'] || {}, key).compact
            end

            # @return [Hash{String => String}] configuration => value, the target's over the project's
            def resolved(target, key)
              project = values(@root['build-settings'] || {}, key)
              own = values(target['build-settings'] || {}, key)
              configurations.to_h { |configuration| [configuration, own[configuration] || project[configuration]] }.compact
            end

            # Rewrites a target setting per configuration. The block gets each configuration and its
            # current value and returns the new one (nil removes it). Like Xcode, a value shared by
            # every configuration is stored once as "KEY", others as "KEY[config=Name]", and the
            # settings stay sorted.
            def update(target, key)
              settings = target['build-settings'] || {}
              current = configurations.to_h { |configuration| [configuration, settings.fetch(conditional(key, configuration)) { settings[key] }] }
              updated = current.to_h { |configuration, value| [configuration, yield(configuration, value)] }
              return if updated == current

              settings = settings.reject { |name, _| name == key || configurations.any? { |configuration| name == conditional(key, configuration) } }
              store(settings, key, updated.compact)
              target['build-settings'] = settings.sort.to_h
              target.delete('build-settings') if settings.empty?
            end

            private

            def store(settings, key, values)
              if values.size == configurations.size && values.values.uniq.size == 1
                settings[key] = values.values.first
              else
                values.each { |configuration, value| settings[conditional(key, configuration)] = value }
              end
            end

            def conditional(key, configuration)
              "#{key}[config=#{configuration}]"
            end

            # configuration => value, from "KEY[config=Name]" or else "KEY"
            def values(settings, key)
              configurations.to_h do |configuration|
                value = settings.fetch(conditional(key, configuration)) { settings[key] }
                [configuration, value.is_a?(Array) ? value.join(' ') : value]
              end
            end
          end
        end
      end
    end
  end
end
