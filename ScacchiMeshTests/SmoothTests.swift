import XCTest
@testable import ScacchiMesh

// Movimento fluido tra una scena e l'altra dei giochi in tempo reale.
final class SmoothTests: XCTestCase {
    func testAlphaGoesFromPreviousToLatest() {
        let t0 = Date(timeIntervalSince1970: 100)
        let t1 = t0.addingTimeInterval(1.0 / 30)
        XCTAssertEqual(Smooth.alpha(t1, t0, t1), 0, accuracy: 0.001)
        XCTAssertEqual(Smooth.alpha(t1.addingTimeInterval(1.0 / 60), t0, t1), 0.5, accuracy: 0.01)
        XCTAssertEqual(Smooth.alpha(t1.addingTimeInterval(1), t0, t1), 1, "se la scena dopo tarda si resta fermi sull'ultima")
        // Intervalli assurdi (prima scena, pausa lunga) restano entro limiti ragionevoli
        XCTAssertEqual(Smooth.interval(.distantPast, t1), 0.12)
        XCTAssertEqual(Smooth.interval(t1, t1), 0.016)
    }

    func testAngleTakesTheShortWay() {
        let a = Smooth.angle(3.0, -3.0, 0.5)   // da quasi +π a quasi -π: passa da π, non da 0
        XCTAssertGreaterThan(abs(a), 3.0)
        XCTAssertEqual(Smooth.angle(0, 1, 0.25), 0.25, accuracy: 0.0001)
    }

    func testPointSnapsOnBigJumps() {
        let mid = Smooth.point([0, 0], [10, 20], 0.5, maxJump: 100)
        XCTAssertEqual(mid.x, 5, accuracy: 0.001)
        XCTAssertEqual(mid.y, 10, accuracy: 0.001)
        let snap = Smooth.point([0, 0], [300, 0], 0.5, maxJump: 100)   // rimessa al centro dopo un gol
        XCTAssertEqual(snap.x, 300)
        XCTAssertEqual(Smooth.point(nil, [7, 8], 0.1, maxJump: 100), CGPoint(x: 7, y: 8))
    }

    func testFeedKeepsPreviousFrame() {
        let feed = RTFeed()
        feed.push(Data([1]))
        XCTAssertNil(feed.prev)
        feed.push(Data([2]))
        XCTAssertEqual(feed.prev, Data([1]))
        XCTAssertEqual(feed.frame, Data([2]))
        XCTAssertLessThanOrEqual(feed.prevAt, feed.lastAt)
        feed.reset()
        XCTAssertNil(feed.frame)
        XCTAssertNil(feed.prev)
    }

    func testArenaFrameCarriesBulletSpeed() {
        let e = ArenaEngine(players: 2, seed: 1)
        for _ in 0..<3 { e.step(dt: 1.0 / 30, inputs: [0: RTInput(p: 0, x: 0, y: 0, a: true, b: false)]) }
        let f = try? JSONDecoder().decode(ArenaFrame.self, from: e.frameData())
        guard let b = f?.b.first else { return XCTFail("non ha sparato") }
        XCTAssertEqual(b.count, 5)
        XCTAssertEqual(hypot(b[3], b[4]), ArenaC.bulletSpeed, accuracy: 1)
    }
}
