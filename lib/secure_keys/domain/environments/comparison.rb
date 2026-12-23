module SecureKeys
  module Domain
    module Environments
      Comparison = Data.define(:changed, :shared, :removed, :added) do
        def self.between(left:, right:)
          changed = %i[identifier source delimiter command onepassword aws vault].reject do |field|
            left.public_send(field) == right.public_send(field)
          end

          new(
            changed: changed.freeze,
            shared: (left.keys & right.keys).freeze,
            removed: (left.keys - right.keys).freeze,
            added: (right.keys - left.keys).freeze
          )
        end
      end
    end
  end
end
