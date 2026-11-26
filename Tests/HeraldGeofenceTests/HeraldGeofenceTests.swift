import CoreLocation
import XCTest
@testable import HeraldGeofence

final class HeraldGeofenceTests: XCTestCase {
    private func fence(_ id: String, _ lat: Double, _ lon: Double, radius: Double = 100) -> Geofence {
        Geofence(id: id, name: "Place \(id)", latitude: lat, longitude: lon, radiusMeters: radius)
    }

    func testDecodesTheServerBody() {
        let body = Data(#"{"data":{"enabled":true,"geofences":[{"id":"g1","name":"Store 12","latitude":40.7,"longitude":-74,"radiusMeters":200}]}}"#.utf8)
        XCTAssertEqual(GeofenceList.decode(body), GeofenceList(enabled: true, geofences: [fence("g1", 40.7, -74, radius: 200).renamed("Store 12")]))
        XCTAssertEqual(GeofenceList.decode(Data(#"{"data":{"enabled":false,"geofences":[]}}"#.utf8))?.enabled, false)
        XCTAssertNil(GeofenceList.decode(Data("nope".utf8)))
    }

    func testPicksTheNearestByEdgeDistance() {
        let here = CLLocation(latitude: 40.0, longitude: -74.0)
        let near = fence("near", 40.001, -74.0)  // ~111 m away
        let far = fence("far", 40.1, -74.0)  // ~11 km away
        let wide = fence("wide", 40.05, -74.0, radius: 10_000)  // ~5.5 km away, but its edge covers here
        XCTAssertEqual(GeofencePicker.nearest([far, near, wide], to: here, limit: 2).map(\.id), ["wide", "near"])
        XCTAssertEqual(GeofencePicker.nearest([far, near, wide], to: here, limit: 20).map(\.id), ["wide", "near", "far"])
        // No location yet: list order.
        XCTAssertEqual(GeofencePicker.nearest([far, near, wide], to: nil, limit: 2).map(\.id), ["far", "near"])
        XCTAssertEqual(GeofencePicker.nearest([far], to: here, limit: -1), [])
    }

    func testSignificantChangesOnlyWhenSomeDontFitAndASlotIsFree() {
        XCTAssertTrue(GeofencePicker.needsLocationUpdates(total: 30, monitored: 20, slots: 20))
        XCTAssertFalse(GeofencePicker.needsLocationUpdates(total: 10, monitored: 10, slots: 20))
        // The app's own regions fill all 20 slots: nothing to re-pick into.
        XCTAssertFalse(GeofencePicker.needsLocationUpdates(total: 5, monitored: 0, slots: 0))
    }

    func testTheStateIsKeptPerAppKeyAndDeletedOnForget() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("geofences.json")
        var state = GeofenceState(appKey: "pk_a")
        state.lastEvents["g1:$geofence_enter"] = Date(timeIntervalSince1970: 1)
        state.save(to: url)
        XCTAssertEqual(GeofenceState.load(appKey: "pk_a", from: url).lastEvents.count, 1)
        XCTAssertTrue(GeofenceState.load(appKey: "pk_b", from: url).lastEvents.isEmpty)
        GeofenceState.delete(at: url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(GeofenceState.load(appKey: "pk_a", from: url).lastEvents.isEmpty)
    }

    func testRateLimitsEachTransitionForFiveMinutes() {
        let t = Date(timeIntervalSince1970: 1_000_000)
        let last = ["g1:$geofence_enter": t]
        XCTAssertFalse(GeofenceRateLimit.allows("g1:$geofence_enter", at: t.addingTimeInterval(299), last: last))
        XCTAssertTrue(GeofenceRateLimit.allows("g1:$geofence_enter", at: t.addingTimeInterval(300), last: last))
        XCTAssertTrue(GeofenceRateLimit.allows("g1:$geofence_exit", at: t, last: last))
        XCTAssertTrue(GeofenceRateLimit.allows("g2:$geofence_enter", at: t, last: last))
    }
}

private extension Geofence {
    func renamed(_ name: String) -> Geofence {
        Geofence(id: id, name: name, latitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
    }
}
