import Foundation

// Punti e quadratini (2–4 giocatori)

struct Dots {
    let n: Int          // quadratini per lato
    let players: Int
    var h: [Int?]       // linee orizzontali: (n+1) righe × n
    var v: [Int?]       // linee verticali: n righe × (n+1)
    var boxes: [Int?]
    var turn = 0
    var scores: [Int]
    var lastLine: String? = nil

    init(players: Int) {
        let count = max(2, players)
        let size = count <= 2 ? 4 : 5
        self.players = count
        n = size
        h = [Int?](repeating: nil, count: (size + 1) * size)
        v = [Int?](repeating: nil, count: size * (size + 1))
        boxes = [Int?](repeating: nil, count: size * size)
        scores = [Int](repeating: 0, count: count)
    }

    var isOver: Bool { !boxes.contains { $0 == nil } }
    var currentPlayer: Int? { isOver ? nil : turn }

    private func complete(_ r: Int, _ c: Int) -> Bool {
        h[r * n + c] != nil && h[(r + 1) * n + c] != nil && v[r * (n + 1) + c] != nil && v[r * (n + 1) + c + 1] != nil
    }

    // Mossa: "h:riga:colonna" oppure "v:riga:colonna"
    mutating func apply(_ m: String) -> Bool {
        guard !isOver else { return false }
        let parts = m.split(separator: ":")
        guard parts.count == 3, let r = Int(parts[1]), let c = Int(parts[2]) else { return false }
        var candidates: [(Int, Int)] = []
        if parts[0] == "h" {
            guard r >= 0, r <= n, c >= 0, c < n, h[r * n + c] == nil else { return false }
            h[r * n + c] = turn
            if r > 0 { candidates.append((r - 1, c)) }
            if r < n { candidates.append((r, c)) }
        } else if parts[0] == "v" {
            guard r >= 0, r < n, c >= 0, c <= n, v[r * (n + 1) + c] == nil else { return false }
            v[r * (n + 1) + c] = turn
            if c > 0 { candidates.append((r, c - 1)) }
            if c < n { candidates.append((r, c)) }
        } else {
            return false
        }
        lastLine = m
        var scored = false
        for (br, bc) in candidates where boxes[br * n + bc] == nil && complete(br, bc) {
            boxes[br * n + bc] = turn
            scores[turn] += 1
            scored = true
        }
        if !scored { turn = (turn + 1) % players }
        return true
    }
}
