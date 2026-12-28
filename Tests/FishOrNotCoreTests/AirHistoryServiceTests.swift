import XCTest
@testable import FishOrNotCore

/// Answers each request with the next scripted status and counts them.
private final class ScriptedFeed: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var statuses: [Int] = []
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var count = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.count += 1
        let status = Self.statuses.isEmpty ? 200 : Self.statuses.removeFirst()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: status == 200 ? Self.body : Data())
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}

final class AirHistoryServiceTests: XCTestCase {
    func testADroppedRequestIsRetriedOnceAndGoodAnswersAreReused() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [ScriptedFeed.self]
        let service = AirHistoryService(cacheDirectory: directory, session: URLSession(configuration: configuration))
        let now = NWSWeatherService.isoDate("2026-10-25T09:00:00-05:00")!, ely = GeoPoint(latitude: 47.90, longitude: -91.87)
        ScriptedFeed.body = Data(#"{"data":[\#((15...24).map { #"["2026-10-\#($0)",40,30]"# }.joined(separator: ","))]}"#.utf8)
        ScriptedFeed.statuses = [503]; ScriptedFeed.count = 0
        let first = await service.history(near: ely, now: now)
        XCTAssertEqual(first?.meansF.count, 10); XCTAssertEqual(ScriptedFeed.count, 2)
        // The same tenth of a degree is not asked for again, here or after a restart.
        let near = await service.history(near: .init(latitude: 47.91, longitude: -91.88), now: now.addingTimeInterval(3600))
        let restarted = await AirHistoryService(cacheDirectory: directory, session: URLSession(configuration: configuration)).history(near: ely, now: now.addingTimeInterval(3600))
        XCTAssertEqual(near, first); XCTAssertEqual(restarted, first); XCTAssertEqual(ScriptedFeed.count, 2)
        // A day later the service is down: yesterday's history still counts. A week later it does not.
        ScriptedFeed.statuses = Array(repeating: 503, count: 4)
        let stale = await service.history(near: ely, now: now.addingTimeInterval(86_400)), old = await service.history(near: ely, now: now.addingTimeInterval(7 * 86_400))
        XCTAssertEqual(stale, first); XCTAssertNil(old); XCTAssertEqual(ScriptedFeed.count, 6)
        // Down for a lake 20 km away, the neighbor's history stands in. Bemidji is too far for that.
        ScriptedFeed.statuses = Array(repeating: 503, count: 4)
        let neighbor = await service.history(near: .init(latitude: 47.75, longitude: -92.0), now: now), far = await service.history(near: .init(latitude: 47.47, longitude: -94.88), now: now)
        XCTAssertEqual(neighbor, first); XCTAssertNil(far)
    }
}
