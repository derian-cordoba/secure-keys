require 'secure_keys/support/extensions/kernel'

describe BooleanCasting do
  it('should cast truthy spellings regardless of case') do
    %w[true TRUE t yes Y 1].each { |value| expect(value.to_bool).to(be(true), value) }
  end

  it('should cast falsy spellings regardless of case') do
    %w[false F no n 0].each { |value| expect(value.to_bool).to(be(false), value) }
  end

  it('should ignore surrounding whitespace such as a trailing newline from a file') do
    expect(" true \n".to_bool).to(be(true))
  end

  it('should not treat a multi-line string as true because one line says "true"') do
    expect("foo\ntrue".to_bool).to(be(false))
    expect("true\nfoo".to_bool).to(be(false))
  end

  it('should default to false for empty and unknown values') do
    expect(''.to_bool).to(be(false))
    expect('enabled'.to_bool).to(be(false))
    expect('truely'.to_bool).to(be(false))
  end

  it('should expose to_b and to_boolean aliases') do
    expect('yes'.to_b).to(be(true))
    expect('yes'.to_boolean).to(be(true))
  end
end
