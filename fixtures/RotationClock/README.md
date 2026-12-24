# RotationClock

Key rotation with limits a thousand times shorter than real ones, so the whole schedule plays out in about a minute instead of 90 days. The rules are the same ones real limits follow:

- A value is **due soon** in the last quarter of its limit, or 14 days before it, whichever is shorter.
- A value is **overdue** once it is older than its limit.

| Secret | Limit | Due soon from | Overdue after |
|---|---|---|---|
| `apiKey` | `1min` | 45 seconds | 60 seconds |
| `mapsKey` | `2min` (its own limit under `keys:`) | 90 seconds | 120 seconds |

The organization policy caps every limit at `3min`, requires a source that records change dates, and fails the build on an overdue secret (`enforce: build`).

## Run it

You need a Mac (the values go in your login Keychain) and secure-keys. Xcode isn't needed.

```bash
make clock
# or, from a source checkout:
make clock SECURE_KEYS="$PWD/../../bin/secure-keys"
```

The script copies the configuration to a temporary folder and stores random values under the `secure-keys-rotation-clock` Keychain identifier. It checks each state as the clock passes it, and removes the values at the end:

```text
The organization's cap
  ✓ a project can't allow more than 3 minutes
      The organization policy (.secure-keys-policy.yml) forbids this: rotation max_age is above the organization's 3min: apiKey (5min)

Adding apiKey (max 1 minute) and mapsKey (max 2 minutes) with random values
  ✓ 0s: both are fresh   apiKey=ok(0s/60s) mapsKey=ok(0s/120s)
  ✓ 0s: the build passes and records the inventory
  ✓ 0s: inventory.json lists both secrets, without their values

The last quarter of apiKey's limit
  ✓ 47s: apiKey is due soon, mapsKey isn't   apiKey=due_soon(47s/60s) mapsKey=ok(47s/120s)
  ✓ 47s: doctor warns, and still passes
  ✓ 47s: the build warns, and still builds

Past apiKey's limit
  ✓ 63s: apiKey is overdue   apiKey=overdue(63s/60s) mapsKey=ok(63s/120s)
  ✓ 63s: doctor fails, and says how to rotate it
  ✓ 63s: the policy (enforce: build) fails the build

Rotating apiKey
  ✓ keys rotate apiKey takes a new value
  ✓ apiKey is fresh again; mapsKey keeps its age   apiKey=ok(0s/60s) mapsKey=ok(65s/120s)
  ✓ the build passes again

Every state came when the schedule says.
```

Each state comes from `doctor --format json`, whose `rotation` list gives every secret's `age_seconds` and `max_age_seconds`. The ages come from the Keychain item's modification date, which secure-keys reads without reading the value.

## Try it by hand

```bash
secure-keys keys add apiKey --env demo
secure-keys keys list --env demo        # apiKey  changed 20 seconds ago (…), max 1 minute
secure-keys doctor --env demo           # the Rotation group
secure-keys keys rotate apiKey --env demo
secure-keys keys remove apiKey --env demo
```

Real projects use days, weeks or years (`90d`, `12w`, `1y`). See the [Key rotation guide](https://derian-cordoba.github.io/secure-keys/rotation.html).

## Files

```text
RotationClock/
├── .secure-keys.yml            apiKey and mapsKey in the Keychain, with 1- and 2-minute limits
├── .secure-keys-policy.yml     a 3-minute cap, change dates required, enforced in the build
├── Makefile
└── scripts/rotation-clock      the schedule, checked state by state
```
