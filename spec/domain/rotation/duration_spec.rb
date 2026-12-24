require 'secure_keys/domain/rotation/duration'

describe(SecureKeys::Domain::Rotation::Duration) do
  let(:day) { 86_400 }

  it('should read minutes, hours, days, weeks and years, and a number of days, as seconds') do
    expect(%w[30min 12h 90d 12w 1y 2Y 1MIN].map { |value| described_class.seconds(value) }).to(eq([1800, 43_200, 90 * day, 84 * day, 365 * day, 730 * day, 60]))
    expect(described_class.seconds(30)).to(eq(30 * day))
    expect(described_class.seconds(' 45 d ')).to(eq(45 * day))
  end

  it('should refuse anything else, including zero and a bare m, which could mean months') do
    expect(['90', '3m', '0d', '0min', '-1d', '30s', '', nil, 0, 1.5, 'ninety days'].map { |value| described_class.seconds(value) }).to(all(be_nil))
  end

  it('should format a limit in its largest whole unit') do
    expect([180 * day, 36 * 3600, 90, 120].map { |seconds| described_class.format(seconds) }).to(eq(%w[180d 36h 90s 2min]))
  end

  it('should describe an age in words, rounded down, keeping the seconds under an hour') do
    expect([0, 1, 59, 60, 63, 119, 120, 3600, 3663, day - 1, day, (90 * day) + 5].map { |seconds| described_class.describe(seconds) })
      .to(eq(['0 seconds', '1 second', '59 seconds', '1 minute', '1 minute 3 seconds', '1 minute 59 seconds', '2 minutes', '1 hour', '1 hour', '23 hours', '1 day', '90 days']))
  end
end
