import AlarmCore
import CoreLocation
import Foundation
import MapKit

/// How long the trip to an event takes. MapKit's estimate uses typical
/// traffic for the time asked and costs nothing. The phone's location goes
/// to Apple's MapKit only, never to abera.tech.
protocol TravelEstimating: Sendable {
    /// Where a trip starts now, with no question asked of Neb.
    @MainActor var origin: TravelEstimate.Origin { get }
    func estimate(to address: String, departing: Date, mode: String, home: String?) async -> TravelResult
}

enum TravelResult: Equatable, Sendable {
    case estimate(TravelEstimate)
    /// What stops an estimate, in words for the screen.
    case problem(TravelProblem)
}

enum TravelProblem: Equatable, Sendable {
    /// Location is off for the app and no home address is set.
    case noOrigin
    case unknownAddress(String)
    case noRoute

    var text: String {
        switch self {
        case .noOrigin: "Allow location, or set a home address, to see when to leave."
        case .unknownAddress(let address): "Maps could not find \(address)."
        case .noRoute: "Maps found no route for the travel mode."
        }
    }
}

/// MapKit's estimate from the phone's location, or from the home address
/// when the app may not read the location.
struct MapKitTravel: TravelEstimating {
    @MainActor var origin: TravelEstimate.Origin {
        switch CLLocationManager().authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: .here
        default: .home
        }
    }

    func estimate(to address: String, departing: Date, mode: String, home: String?) async -> TravelResult {
        guard let destination = await Self.place(address) else { return .problem(.unknownAddress(address)) }
        let source: MKMapItem
        let origin: TravelEstimate.Origin
        if await Self.mayUseLocation() {
            source = MKMapItem.forCurrentLocation()
            origin = .here
        } else if let home, !home.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let place = await Self.place(home) else { return .problem(.unknownAddress(home)) }
            source = place
            origin = .home
        } else {
            return .problem(.noOrigin)
        }
        let request = MKDirections.Request()
        request.source = source
        request.destination = destination
        request.transportType = Self.transport(mode)
        request.departureDate = departing
        do {
            let response = try await MKDirections(request: request).calculateETA()
            return .estimate(TravelEstimate(seconds: response.expectedTravelTime, origin: origin))
        } catch {
            return .problem(.noRoute)
        }
    }

    static func transport(_ mode: String) -> MKDirectionsTransportType {
        switch mode {
        case "walking": .walking
        case "transit": .transit
        default: .automobile
        }
    }

    /// The first place Maps finds for an address.
    static func place(_ address: String) async -> MKMapItem? {
        guard let request = MKGeocodingRequest(addressString: address) else { return nil }
        return try? await request.mapItems.first
    }

    /// Asks once for location while the app is in use. True when allowed.
    @MainActor static func mayUseLocation() async -> Bool {
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return true
        case .notDetermined:
            // A session asks for When In Use and holds it while it lives.
            let session = CLServiceSession(authorization: .whenInUse)
            do {
                for try await diagnostic in session.diagnostics {
                    if !diagnostic.authorizationRequestInProgress { break }
                }
            } catch {
                return false
            }
            _ = session
            let status = CLLocationManager().authorizationStatus
            return status == .authorizedWhenInUse || status == .authorizedAlways
        default:
            return false
        }
    }
}

/// The trips the Day tab shows, one per day at most: to the day's first
/// event with a place. Kept 30 minutes for the same event, place, start,
/// mode, and home address, so moving between days asks Maps nothing new.
@MainActor @Observable final class TravelModel {
    private(set) var estimates: [String: TravelEstimate] = [:]
    private(set) var problems: [String: TravelProblem] = [:]
    private var asked: [String: (key: String, at: Date)] = [:]
    private let estimator: any TravelEstimating

    init(estimator: any TravelEstimating) {
        self.estimator = estimator
    }

    /// The trips the alarms are set from, before Maps answers. Without them
    /// the row that says when to leave came in 0.36 s after the Agenda and
    /// moved every row under it down (iPhone, 2026-12-30).
    func restore(_ trips: [String: TimeInterval]) {
        let origin = estimator.origin
        estimates = trips.mapValues { TravelEstimate(seconds: $0, origin: origin) }
    }

    /// Asks Maps for the trip to `event` when the answer is missing or old.
    /// The departure asked about is the time to leave: the start, less the
    /// arrival buffer, less the last trip known, or an hour before the
    /// start the first time. Maps answers with typical traffic for then.
    func refresh(_ event: PlannedAlert, settings: PhoneSettings, now: Date = Date()) async {
        guard let address = event.location?.trimmingCharacters(in: .whitespaces), !address.isEmpty else { return }
        let key = [address, event.startsAt.ISO8601Format(), settings.travelMode, settings.homeAddress ?? ""]
            .joined(separator: "|")
        let last = asked[event.key]
        if let last, last.key == key, now.timeIntervalSince(last.at) < 30 * 60 { return }
        asked[event.key] = (key, now)
        let result = await estimator.estimate(
            to: address,
            departing: estimates[event.key].map { event.leaveAt(trip: $0.seconds, settings: settings) }
                ?? event.startsAt.addingTimeInterval(-3600),
            mode: settings.travelMode,
            home: settings.homeAddress)
        switch result {
        case .estimate(let estimate):
            estimates[event.key] = estimate
            problems[event.key] = nil
        case .problem(let problem):
            // With no route, as with no network, the last trip for the same
            // question stands. The alarm rings by it too.
            if problem != .noRoute || (last != nil && last?.key != key) { estimates[event.key] = nil }
            problems[event.key] = problem
        }
    }

    /// Forgets every answer, so the next look asks again: after the travel settings change.
    func forget() {
        asked = [:]
        estimates = [:]
        problems = [:]
    }
}
