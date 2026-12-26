import Foundation

/// macOS's record of each app's "Allow in Menu Bar" switch, as stored under `trackedApplications`.
///
/// The records are a flat list: key, value, key, value. Everything MenuMan doesn't know stays as it is.
struct TrackedApps {
    private var records: [Any]

    init(data: Data) throws {
        guard let records = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any],
              records.count.isMultiple(of: 2)
        else { throw SwitchProblem.unreadable }
        self.records = records
        // macOS may have changed the layout if nothing in it makes sense. A program without a bundle has a record
        // too, and they can be the only ones.
        let known = stride(from: 0, to: records.count, by: 2).contains {
            isAllowed(at: $0) != nil && (bundleID(at: $0) != nil || isAdHoc(at: $0))
        }
        guard records.isEmpty || known else { throw SwitchProblem.unreadable }
    }

    /// Whether each app's switch is on, by bundle ID.
    var isAllowed: [String: Bool] {
        var result: [String: Bool] = [:]
        for index in stride(from: 0, to: records.count, by: 2) {
            guard let bundleID = bundleID(at: index), let isAllowed = self.isAllowed(at: index) else { continue }
            result[bundleID] = isAllowed
        }
        return result
    }

    mutating func setAllowed(_ isAllowed: Bool, for bundleID: String) {
        for index in stride(from: 0, to: records.count, by: 2) where self.bundleID(at: index) == bundleID {
            guard var value = records[index + 1] as? [String: Any], self.isAllowed(at: index) != nil else { continue }
            value["isAllowed"] = isAllowed
            records[index + 1] = value
        }
    }

    func menuItemLocations(for bundleID: String) -> [MenuItemLocation]? {
        guard let index = locationRecord(for: bundleID),
              let locations = locations(at: index) else { return nil }
        return locations.compactMap(MenuItemLocation.init)
    }

    /// Adds a location to a switch-off. Existing entries, including ones macOS may add in the future, stay as they are.
    mutating func append(_ location: MenuItemLocation, for bundleID: String) -> Bool {
        guard let index = locationRecord(for: bundleID), isAllowed(at: index) == false,
              var value = records[index + 1] as? [String: Any], var locations = locations(at: index),
              !locations.compactMap(MenuItemLocation.init).contains(location) else { return false }
        locations.append(location.record)
        value["menuItemLocations"] = locations
        records[index + 1] = value
        return true
    }

    private func locationRecord(for bundleID: String) -> Int? {
        let indices = stride(from: 0, to: records.count, by: 2).filter { self.bundleID(at: $0) == bundleID }
        guard indices.count == 1, let index = indices.first, isAllowed(at: index) != nil else { return nil }
        return index
    }

    private func locations(at index: Int) -> [Any]? {
        let value = (records[index + 1] as? [String: Any])?["menuItemLocations"]
        guard let value else { return [] }
        return value as? [Any]
    }

    /// Adds a record with the switch on, as macOS makes one for an app. Only for Apple's own apps, which get none.
    /// - Returns: False if the app has a record already, also one whose switch MenuMan can't read.
    mutating func add(_ bundleID: String) -> Bool {
        let indices = stride(from: 0, to: records.count, by: 2)
        guard !indices.contains(where: { self.bundleID(at: $0) == bundleID }) else { return false }
        let location: [String: Any] = ["bundle": ["_0": bundleID]]
        let record: [String: Any] = ["isAllowed": true, "location": location, "menuItemLocations": [location]]
        records += [location, record]
        return true
    }

    /// Removes the record that `add` made. One whose switch MenuMan can't read is not its own, and stays.
    mutating func remove(_ bundleID: String) {
        for index in stride(from: 0, to: records.count, by: 2).reversed() where self.bundleID(at: index) == bundleID {
            guard isAllowed(at: index) != nil else { continue }
            records.removeSubrange(index ... index + 1)
        }
    }

    func data() throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: records, format: .binary, options: 0)
    }

    /// The switch of a record. Nil unless it is a property-list Boolean: Swift takes the integers 0 and 1 for one
    /// too, and a write would then change their type.
    private func isAllowed(at index: Int) -> Bool? {
        guard let value = (records[index + 1] as? [String: Any])?["isAllowed"] as? NSNumber,
              CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return value.boolValue
    }

    private func isAdHoc(at index: Int) -> Bool {
        ((records[index] as? [String: Any])?["adhocBinary"] as? [String: Any])?["_0"] is [String: Any]
    }

    private func bundleID(at index: Int) -> String? {
        ((records[index] as? [String: Any])?["bundle"] as? [String: Any])?["_0"] as? String
    }
}
