import Foundation

// Quattro in fila: griglia 7×6, il gettone scende fino in fondo alla colonna.

struct Connect4 {
    static let cols = 7
    static let rows = 6
    var grid = [Int?](repeating: nil, count: 42)   // indice = riga * 7 + colonna, riga 0 in basso
    var turn = 0
    var winner: Int? = nil
    var winLine: [Int] = []

    var isDraw: Bool { winner == nil && !grid.contains { $0 == nil } }
    var currentPlayer: Int? { (winner != nil || isDraw) ? nil : turn }

    func dropRow(_ c: Int) -> Int? {
        (0..<Connect4.rows).first { grid[$0 * Connect4.cols + c] == nil }
    }

    mutating func apply(_ m: String) -> Bool {
        guard currentPlayer != nil, let c = Int(m), c >= 0, c < Connect4.cols, let r = dropRow(c) else { return false }
        grid[r * Connect4.cols + c] = turn
        checkWin(r, c)
        turn = 1 - turn
        return true
    }

    private mutating func checkWin(_ r: Int, _ c: Int) {
        for (dr, dc) in [(0, 1), (1, 0), (1, 1), (1, -1)] {
            var line = [r * Connect4.cols + c]
            for sign in [1, -1] {
                var rr = r + dr * sign, cc = c + dc * sign
                while rr >= 0, rr < Connect4.rows, cc >= 0, cc < Connect4.cols, grid[rr * Connect4.cols + cc] == turn {
                    line.append(rr * Connect4.cols + cc)
                    rr += dr * sign
                    cc += dc * sign
                }
            }
            if line.count >= 4 {
                winner = turn
                winLine = line
                return
            }
        }
    }
}
