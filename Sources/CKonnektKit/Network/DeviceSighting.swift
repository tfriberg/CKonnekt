/// Works out what a fresh sighting of a device means.
///
/// A device is seen more than once. The first sighting can hold only the
/// identity, because the record with the address sometimes goes stale and
/// arrives later. A later sighting can hold a new address, because the
/// phone got a new lease from the router.
enum DeviceSighting {
    /// What changed about the device.
    enum Change: Sendable, Equatable {
        /// The device was not known before.
        case new
        /// The device is known, and its address is different now.
        case addressChanged
        /// The device is known, and its address is the same.
        case unchanged
    }

    /// Compares what was known before with what is known now.
    ///
    /// - Parameters:
    ///   - previous: The device as it was known before, if it was known.
    ///   - current: The device as it is known now.
    /// - Returns: What changed.
    static func change(previous: DiscoveredDevice?, current: DiscoveredDevice) -> Change {
        guard let previous else { return .new }
        if previous.host != current.host || previous.port != current.port {
            return .addressChanged
        }
        return .unchanged
    }
}
