import Foundation

// Tutti i giochi funzionano allo stesso modo: la partita è un elenco di mosse (testi)
// e ogni telefono ricostruisce lo stato rigiocandole. Così basta sincronizzare l'elenco.

/// Scheda di un gioco: nome, icona, giocatori e regole, tutto in un posto solo.
struct GameInfo {
    let title: String
    let icon: String
    let players: ClosedRange<Int>
    let isRealtime: Bool
    let rules: String
}

enum GameKind: String, Codable, CaseIterable, Identifiable {
    case chess, connect4, checkers, dots, yacht, soccer, arena, trails, snake

    var id: String { rawValue }

    var info: GameInfo {
        switch self {
        case .chess:
            return GameInfo(title: "Scacchi", icon: "crown", players: 2...2, isRealtime: false,
                            rules: "Regole classiche. Il primo seduto ha il bianco.")
        case .connect4:
            return GameInfo(title: "Quattro in fila", icon: "circle.grid.3x3.fill", players: 2...2, isRealtime: false,
                            rules: "Tocca una colonna per far cadere il gettone. Vince chi mette 4 gettoni in fila (orizzontale, verticale o diagonale).")
        case .checkers:
            return GameInfo(title: "Dama", icon: "circle.circle", players: 2...2, isRealtime: false,
                            rules: "Le pedine vanno in diagonale in avanti, la dama anche indietro di una casa. Mangiare è obbligatorio, anche più pezzi di fila. Perde chi resta senza mosse.")
        case .dots:
            return GameInfo(title: "Punti e quadratini", icon: "square.grid.3x3", players: 2...4, isRealtime: false,
                            rules: "A turno si traccia una linea. Chi chiude un quadratino prende il punto e gioca ancora. Vince chi ha più quadratini.")
        case .yacht:
            return GameInfo(title: "Dadi", icon: "dice", players: 2...6, isRealtime: false,
                            rules: "Fino a 3 tiri per turno: tocca i dadi da tenere, poi scegli una casella del punteggio. Bonus di 35 punti con almeno 63 nelle caselle da 1 a 6.")
        case .soccer:
            return GameInfo(title: "Turbo Calcio", icon: "car.fill", players: 2...4, isRealtime: true,
                            rules: "Macchine e un pallone gigante. Col joystick guidi (la macchina va dove punti), tieni premuto «Turbo» per accelerare. In 2 è 1 contro 1, in 4 è 2 contro 2 (Blu contro Arancio). Partita da 2 minuti; in parità, golden gol.")
        case .arena:
            return GameInfo(title: "Rissa in Arena", icon: "bolt.shield.fill", players: 2...4, isRealtime: true,
                            rules: "Tutti contro tutti. Joystick per muoverti, «Attacca» spara verso il nemico più vicino (3 colpi che si ricaricano). Colpendo carichi il «Super»: una raffica in tutte le direzioni. Nasconditi dietro i muri. Vince chi fa 10 KO o ne ha di più dopo 2 minuti.")
        case .trails:
            return GameInfo(title: "Scie di luce", icon: "scribble.variable", players: 2...4, isRealtime: true,
                            rules: "Ognuno lascia una scia di luce. Col joystick giri (su, giù, destra, sinistra). Chi tocca una scia o il bordo è fuori; l'ultimo rimasto vince il round. Vince chi arriva a 3 round.")
        case .snake:
            return GameInfo(title: "Serpentoni", icon: "lizard.fill", players: 1...6, isRealtime: true,
                            rules: "Guidi il tuo serpente col joystick: va dove punti. Mangia le palline luminose per allungarti. Se la tua testa tocca il corpo di un altro sei fuori e diventi cibo; occhio anche al bordo. Tieni premuto «Turbo» per scattare (costa un po' di lunghezza). Rinasci dopo 3 secondi. I serpenti del computer riempiono l'arena. Vince chi arriva più lungo in 3 minuti.")
        }
    }

    var title: String { info.title }
    var icon: String { info.icon }
    var rules: String { info.rules }
    var isRealtime: Bool { info.isRealtime }
    var minPlayers: Int { info.players.lowerBound }
    var maxPlayers: Int { info.players.upperBound }

    var playersLabel: String {
        minPlayers == maxPlayers ? "\(minPlayers) giocatori" : "\(minPlayers)–\(maxPlayers) giocatori"
    }
}
