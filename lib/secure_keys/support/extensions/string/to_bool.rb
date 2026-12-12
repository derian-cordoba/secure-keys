# Adds some useful methods to the String class
module BooleanCasting
  # Casts a string to a boolean
  # @return [Boolean] the boolean value of the string
  def to_bool
    return self if [true, false].include?(self)
    return false if nil? || empty?
    # \A/\z anchor the whole string; ^/$ would accept values like "foo\ntrue"
    return false if strip.match?(/\A(false|f|no|n|0)\z/i)
    return true if strip.match?(/\A(true|t|yes|y|1)\z/i)

    # If the string is not a boolean, return false by default
    false
  end
  alias to_b to_bool
  alias to_boolean to_bool
end
