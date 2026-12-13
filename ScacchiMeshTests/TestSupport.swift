import XCTest

extension XCTestCase {
    /// Aspetta che la condizione diventi vera facendo girare il run loop (timer, rete, Multipeer).
    func waitUntil(_ timeout: TimeInterval, _ what: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(condition(), "Scaduto il tempo: \(what)")
    }
}
