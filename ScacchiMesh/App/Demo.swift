import UIKit

// Conversazioni di prova, usate solo dagli screenshot automatici (argomento di avvio -giochi.demo YES).
extension ChatStore {
    static let demoGroup = "demo-gruppo"

    func loadDemo() {
        let luca = "demo-luca", marco = "demo-marco", giulia = "demo-giulia"
        let names = [luca: "Luca", marco: "Marco", giulia: "Giulia"]
        let now = Date()
        var list: [ChatMessage] = []
        var seqs: [String: Int] = [:]
        func add(_ sender: String, _ conv: String, _ minutesAgo: Double, _ kind: ChatMessage.Kind,
                 text: String? = nil, media: Data? = nil, duration: Double? = nil, game: GameKind? = nil,
                 groupName: String? = nil, members: [String: String]? = nil) {
            seqs[sender, default: 0] += 1
            let name = sender == myId ? myName : (names[sender] ?? "?")
            list.append(ChatMessage(sender: sender, senderName: name, seq: seqs[sender] ?? 1, conv: conv,
                                    date: now.addingTimeInterval(-minutesAgo * 60), kind: kind, text: text, media: media,
                                    duration: duration, game: game, groupName: groupName, members: members))
        }
        let group = ChatStore.demoGroup
        let dm = "dm:" + [myId, luca].sorted().joined(separator: "+")
        add(marco, ChatStore.everyone, 70, .text, text: "Stanza «volo» pronta, collegatevi tutti 👋")
        add(myId, dm, 62, .group, text: "Chat iniziata", members: [myId: myName, luca: "Luca"])
        add(luca, dm, 61, .text, text: "Hai il caricabatterie?")
        add(myId, dm, 60, .text, text: "Sì, te lo passo dopo il decollo")
        add(myId, group, 30, .group, text: "\(myName) ha creato il gruppo", groupName: "Volo per Lisbona ✈️",
            members: [myId: myName, luca: "Luca", marco: "Marco", giulia: "Giulia"])
        add(luca, group, 29, .text, text: "Ci siamo tutti? Io sono al 14C")
        add(giulia, group, 28, .text, text: "Io al 15A, proprio dietro di te 😄")
        add(marco, group, 25, .photo, media: ChatStore.demoPhoto())
        add(marco, group, 25, .text, text: "Vista dal finestrino!")
        add(myId, group, 21, .text, text: "Che spettacolo. Partita a Turbo Calcio appena spengono la cintura?")
        add(myId, group, 20, .invite, game: .soccer)
        add(luca, group, 12, .audio, media: Data(count: 16), duration: 7)
        add(giulia, group, 4, .text, text: "Ci sto! E dopo vi sfido a Dadi, si gioca in 4")
        add(giulia, group, 3, .invite, game: .yacht)
        let mine = seqs[myId] ?? 0
        seed(list, people: names,
             summaries: [luca: [myId: mine], marco: [myId: mine], giulia: [myId: mine]],
             lastRead: [ChatStore.everyone: now.addingTimeInterval(-65 * 60), dm: now, group: now.addingTimeInterval(-15 * 60)])
    }

    // Foto di prova disegnata al volo: cielo e nuvole dal finestrino.
    static func demoPhoto() -> Data? {
        let size = CGSize(width: 900, height: 1100)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [UIColor(red: 0.16, green: 0.36, blue: 0.75, alpha: 1).cgColor,
                          UIColor(red: 0.55, green: 0.76, blue: 0.97, alpha: 1).cgColor,
                          UIColor(red: 0.99, green: 0.85, blue: 0.65, alpha: 1).cgColor]
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.65, 1]) {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            UIColor.white.withAlphaComponent(0.92).setFill()
            var rng = SplitMix(state: 7)
            for _ in 0..<26 {
                let x = CGFloat(rng.next() % 1000) - 50
                let y = 640 + CGFloat(rng.next() % 380)
                let w = 140 + CGFloat(rng.next() % 220)
                cg.fillEllipse(in: CGRect(x: x, y: y, width: w, height: w * 0.45))
            }
            // Ala dell'aereo
            let wing = UIBezierPath()
            wing.move(to: CGPoint(x: 900, y: 560))
            wing.addLine(to: CGPoint(x: 260, y: 830))
            wing.addLine(to: CGPoint(x: 300, y: 870))
            wing.addLine(to: CGPoint(x: 900, y: 700))
            wing.close()
            UIColor(white: 0.86, alpha: 1).setFill()
            wing.fill()
            // Bordo del finestrino
            let frame = UIBezierPath(rect: CGRect(origin: .zero, size: size))
            frame.append(UIBezierPath(roundedRect: CGRect(x: 70, y: 70, width: 760, height: 960), cornerRadius: 300).reversing())
            UIColor(white: 0.93, alpha: 1).setFill()
            frame.fill()
        }
        return img.jpegData(compressionQuality: 0.6)
    }
}
