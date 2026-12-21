require 'secure_keys/infrastructure/generation/strict_flags'

describe(SecureKeys::Infrastructure::Generation::StrictFlags) do
  it('should append the flags once, after $(inherited) when there were no flags') do
    expect(described_class.add(nil)).to(eq('$(inherited) -Werror DeprecatedDeclaration'))
    expect(described_class.add(['$(inherited)', '-DTRACE'])).to(eq('$(inherited) -DTRACE -Werror DeprecatedDeclaration'))
    expect(described_class.add('$(inherited) -Werror DeprecatedDeclaration')).to(eq('$(inherited) -Werror DeprecatedDeclaration'))
  end

  it('should remove the flags, and the whole value when only $(inherited) is left') do
    expect(described_class.remove('$(inherited) -Werror DeprecatedDeclaration')).to(be_nil)
    expect(described_class.remove('$(inherited) -DTRACE -Werror DeprecatedDeclaration')).to(eq('$(inherited) -DTRACE'))
    expect(described_class.remove(%w[-DTRACE])).to(eq(%w[-DTRACE]))
    expect(described_class.remove(nil)).to(be_nil)
  end

  it('should tell whether a value has the flags') do
    expect(described_class.present?(['$(inherited)', '-Werror', 'DeprecatedDeclaration'])).to(be(true))
    expect(described_class.present?(nil)).to(be(false))
  end
end
