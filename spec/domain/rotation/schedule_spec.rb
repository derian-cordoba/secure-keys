require 'secure_keys/domain/rotation/schedule'

describe(SecureKeys::Domain::Rotation::Schedule) do
  let(:now) { Time.utc(2026, 12, 24, 12, 0, 0) }
  let(:day) { 86_400 }

  def assess(schedule, name, seconds)
    schedule.assess(name:, changed_at: seconds && (now - seconds), now:)
  end

  it('should be inactive without any limit') do
    expect(described_class.new.active?).to(be(false))
    expect([described_class.new(default: 90), described_class.new(cap: 180), described_class.new(keys: { 'a' => 30 })].map(&:active?)).to(all(be(true)))
  end

  it('should use the per-key limit, then the default, under the cap') do
    schedule = described_class.new(default: 90, keys: { 'mapsKey' => 365, 'debugKey' => 30 }, cap: 180)

    expect(%w[apiKey mapsKey debugKey].map { |name| schedule.max_age(name) }).to(eq([90, 180, 30]))
    expect(described_class.new(cap: 180).max_age('apiKey')).to(eq(180))
    expect(schedule.limits(%w[apiKey mapsKey])).to(eq('apiKey' => 90, 'mapsKey' => 365))
    expect(described_class.new(cap: 180).limits(%w[apiKey])).to(eq({}))
  end

  it('should rate each age against its limit, warning 14 days ahead') do
    schedule = described_class.new(default: 90 * day)

    expect([10, 75, 76, 90].map { |days| assess(schedule, 'apiKey', days * day).state }).to(eq(%i[ok ok due_soon due_soon]))
    expect(assess(schedule, 'apiKey', (90 * day) + 1).state).to(eq(:overdue))
    expect(assess(schedule, 'apiKey', 100 * day).to_h).to(eq(name: 'apiKey', changed_at: now - (100 * day), age: 100 * day, max_age: 90 * day, state: :overdue))
    expect(assess(schedule, 'apiKey', 100 * day).remaining).to(eq(-10 * day))
  end

  it('should warn in the last quarter of a short limit, down to a minute') do
    expect([14, 15, 20, 21].map { |days| assess(described_class.new(default: 20 * day), 'apiKey', days * day).state }).to(eq(%i[ok due_soon due_soon overdue]))
    expect([0, 44, 45, 60, 61].map { |seconds| assess(described_class.new(default: 60), 'apiKey', seconds).state }).to(eq(%i[ok ok due_soon due_soon overdue]))
  end

  it('should say when the age is unknown, or there is no limit for the secret') do
    expect(assess(described_class.new(default: 90), 'apiKey', nil).to_h).to(eq(name: 'apiKey', changed_at: nil, age: nil, max_age: 90, state: :unknown))
    expect(assess(described_class.new(keys: { 'mapsKey' => 30 }), 'apiKey', 400).state).to(eq(:unlimited))
  end

  it('should count a date in the future as changed just now') do
    status = described_class.new(default: 90).assess(name: 'apiKey', changed_at: now + 3600, now:)

    expect(status.age).to(eq(0))
    expect(status.changed).to(eq('changed just now (2026-12-24 13:00 UTC)'))
  end

  it('should say when a value changed, with the time when it was today') do
    schedule = described_class.new(default: 90 * day)

    expect(assess(schedule, 'apiKey', 125).changed).to(eq('changed 2 minutes 5 seconds ago (2026-12-24 11:57 UTC)'))
    expect(assess(schedule, 'apiKey', 3 * day).changed).to(eq('changed 3 days ago (2026-12-21)'))
  end
end
