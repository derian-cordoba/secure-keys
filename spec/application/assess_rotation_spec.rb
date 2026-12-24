require 'secure_keys/application/assess_rotation'

describe(SecureKeys::Application::AssessRotation) do
  let(:now) { Time.utc(2026, 12, 24) }
  let(:schedule) { SecureKeys::Domain::Rotation::Schedule.new(default: 90) }

  def assess(source, names: %w[apiKey mapsKey], schedule: self.schedule)
    described_class.new(source:, clock: -> { now }).call(names:, schedule:)
  end

  it('should ask the store when each value changed, never for the value') do
    source = double('source')
    allow(source).to(receive(:changed_at)) { |name:| name == 'apiKey' ? now - (100 * 86_400) : nil }

    expect(assess(source).map { |status| [status.name, status.state] }).to(eq([['apiKey', :overdue], ['mapsKey', :unknown]]))
  end

  it('should leave the age unknown for a store without dates, or one that fails') do
    failing = double('source')
    allow(failing).to(receive(:changed_at).and_raise(SecureKeys::Domain::SecretUnavailable, 'down'))

    expect(assess(Object.new).map(&:state)).to(eq(%i[unknown unknown]))
    expect(assess(failing).map(&:state)).to(eq(%i[unknown unknown]))
  end

  it('should not ask anything when no secret has a maximum age') do
    source = double('source')

    expect(assess(source, schedule: SecureKeys::Domain::Rotation::Schedule.new)).to(eq([]))
  end
end
