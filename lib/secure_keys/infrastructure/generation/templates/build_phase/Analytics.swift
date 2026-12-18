// MARK: - Secret-access analytics
//
// A read of a secret flows through three roles, each behind a protocol:
//   Tracker (records reads) → Policy (decides which reads become events) → Reporter (delivers events)
// Events carry an opaque ID per secret ("sk_…"), never its name or value.
// `secure-keys analytics names <id>` shows which secret an ID stands for.

/// Delivers analytics events to a destination: os_log, Firebase, Mixpanel, your backend…
/// Built in: `LocalReporter`, `CompositeReporter`, and `FirebaseReporter` when the app links FirebaseAnalytics.
/// Conform to it to support any platform.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
<#accessLevel#> protocol <#typeName#>AnalyticsReporter: Sendable {
    func report(_ event: <#typeName#>.Analytics.Event)
}

/// Decides which reads become events: once per secret, every read, a sample…
/// Conform to it for your own rule.
@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
<#accessLevel#> protocol <#typeName#>AnalyticsPolicy: Sendable {
    func shouldReport(_ event: <#typeName#>.Analytics.Event) -> Bool
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension <#typeName#> {
    /// Secret-access analytics. Configure it once, at launch:
    ///
    ///     <#typeName#>.Analytics.configure(reporter: <#typeName#>.Analytics.LocalReporter())
    <#accessLevel#> enum Analytics {
        <#accessLevel#> typealias Reporter = <#typeName#>AnalyticsReporter
        <#accessLevel#> typealias Policy = <#typeName#>AnalyticsPolicy

        /// The event name the built-in platform reporters log
        <#accessLevel#> static let eventName = "<#eventName#>"

        /// The build configuration this app was built with
        <#accessLevel#> static let buildConfiguration = "<#configuration#>"

        /// Whether this build reports reads. False in configurations .secure-keys.yml doesn't list:
        /// `configure` is still accepted, so the same app code compiles, but nothing is reported.
        <#accessLevel#> static let isActive = <#isActive#>

        /// Starts reporting secret reads to `reporter`, filtered by `policy`.
        /// The default policy comes from .secure-keys.yml: <#cadenceDescription#>.
        <#accessLevel#> static func configure(reporter: any Reporter, policy: any Policy = defaultPolicy()) {
            tracker.configure(Pipeline(reporter: reporter, policy: policy))
        }

        /// Starts reporting secret reads to every reporter in `reporters`
        <#accessLevel#> static func configure(reporters: [any Reporter], policy: any Policy = defaultPolicy()) {
            configure(reporter: CompositeReporter(reporters), policy: policy)
        }

        /// Stops reporting
        <#accessLevel#> static func reset() {
            tracker.configure(nil)
        }

        /// A new instance of the policy .secure-keys.yml asks for, so its state starts empty
        <#accessLevel#> static func defaultPolicy() -> any Policy {
            <#defaultPolicy#>
        }

        fileprivate static let tracker = Tracker()
    }
}

// MARK: Event

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension <#typeName#>.Analytics {
    /// One read of a secret
    <#accessLevel#> struct Event: Sendable, Equatable {
        /// Opaque ID of the secret, e.g. "sk_3f9a1c0e7b2d4a6f"
        <#accessLevel#> let secretID: String
        /// The build configuration the app was built with
        <#accessLevel#> let configuration: String
        <#accessLevel#> let date: Date
    }
}

// MARK: Policies

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension <#typeName#>.Analytics {
    /// Reports the first read of each secret, until analytics is configured again
    /// (in practice, once per launch)
    <#accessLevel#> final class FirstReadPolicy: Policy, @unchecked Sendable {
        private let lock = NSLock()
        private var reported = Set<String>()

        <#accessLevel#> init() {}

        <#accessLevel#> func shouldReport(_ event: Event) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return reported.insert(event.secretID).inserted
        }
    }

    /// Reports every read, or a random sample of them
    <#accessLevel#> struct EveryReadPolicy: Policy {
        /// Fraction of reads reported, from 0 to 1
        <#accessLevel#> let sampleRate: Double

        <#accessLevel#> init(sampleRate: Double = 1) {
            self.sampleRate = min(max(sampleRate, 0), 1)
        }

        <#accessLevel#> func shouldReport(_ event: Event) -> Bool {
            sampleRate >= 1 || Double.random(in: 0..<1) < sampleRate
        }
    }
}

// MARK: Reporters

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension <#typeName#>.Analytics {
    /// Logs each event with os_log (debug level, ID only) and counts events in memory
    <#accessLevel#> final class LocalReporter: Reporter, @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [String: Int] = [:]
        private let log = OSLog(subsystem: "secure-keys", category: "analytics")

        <#accessLevel#> init() {}

        <#accessLevel#> func report(_ event: Event) {
            lock.lock()
            counts[event.secretID, default: 0] += 1
            lock.unlock()
            os_log("secret read: %{public}@ (%{public}@)", log: log, type: .debug, event.secretID, event.configuration)
        }

        /// Events reported so far, by secret ID
        <#accessLevel#> func eventCounts() -> [String: Int] {
            lock.lock()
            defer { lock.unlock() }
            return counts
        }
    }

    /// Delivers each event to several reporters, in order
    <#accessLevel#> struct CompositeReporter: Reporter {
        <#accessLevel#> let reporters: [any Reporter]

        <#accessLevel#> init(_ reporters: [any Reporter]) {
            self.reporters = reporters
        }

        <#accessLevel#> func report(_ event: Event) {
            reporters.forEach { $0.report(event) }
        }
    }
}

// MARK: Tracker

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension <#typeName#>.Analytics {
    /// The configured reporter and the policy in front of it
    fileprivate struct Pipeline: Sendable {
        let reporter: any Reporter
        let policy: any Policy
    }

    /// Records reads from the generated accessors and hands the ones the policy keeps to the
    /// reporter. Only swapping the pipeline takes the lock; the reporter runs outside it, on
    /// the thread that read the secret.
    fileprivate final class Tracker: @unchecked Sendable {
        private let lock = NSLock()
        private var pipeline: Pipeline?

        func configure(_ pipeline: Pipeline?) {
            lock.lock()
            self.pipeline = pipeline
            lock.unlock()
        }

        func record(secretID: String) {
            lock.lock()
            let pipeline = self.pipeline
            lock.unlock()
            guard let pipeline = pipeline else { return }

            let event = Event(secretID: secretID, configuration: buildConfiguration, date: Date())
            guard pipeline.policy.shouldReport(event) else { return }

            pipeline.reporter.report(event)
        }
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
@inline(never)
private func _secureKeysReport(_ secretID: String) {
    <#typeName#>.Analytics.tracker.record(secretID: secretID)
}

// MARK: Firebase (only when the app links FirebaseAnalytics)

#if canImport(FirebaseAnalytics)
import FirebaseAnalytics

@available(iOS 13.0, macOS 10.15, tvOS 13.0, watchOS 6.0, *)
extension <#typeName#>.Analytics {
    /// Logs each event to Firebase Analytics as `eventName`, with `secret_id` and
    /// `configuration` parameters (Firebase keeps parameter values up to 100 characters)
    <#accessLevel#> struct FirebaseReporter: Reporter {
        <#accessLevel#> init() {}

        <#accessLevel#> func report(_ event: Event) {
            FirebaseAnalytics.Analytics.logEvent(eventName, parameters: [
                "secret_id": event.secretID,
                "configuration": String(event.configuration.prefix(100)),
            ])
        }
    }
}
#endif
