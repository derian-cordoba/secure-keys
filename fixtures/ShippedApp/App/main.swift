// ShippedApp: reads its secrets the way an app does. scripts/binary-check builds it into
// ShippedApp.app with the file secure-keys generates, then audits what would ship.
@main
struct ShippedApp {
    static func main() {
        let lengths = [SecureKeys.apiKey.count, SecureKeys.mapsKey.count, SecureKeys.pin.count]
        print("read \(lengths.count) secrets")
    }
}
