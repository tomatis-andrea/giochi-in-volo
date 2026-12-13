# Scacchi in volo — installazione (circa 30 minuti in tutto)

App iPhone che sincronizza le mosse da sola tra telefoni vicini, **senza internet**,
usando la rete peer-to-peer di Apple (Bluetooth + Wi-Fi diretto, la stessa di AirDrop).

Servono: il Mac con **Xcode**, il tuo Apple ID (gratuito va bene), il cavo, e gli iPhone degli amici **lì con te**.

## 1. Crea il progetto (5 minuti)
1. Xcode → **File → New → Project… → iOS → App** → Next.
2. Product Name: `ScacchiMesh` · Interface: **SwiftUI** · Language: **Swift** · Storage: None · niente test.
3. Team: se non c'è, **Xcode → Settings → Accounts → +** e aggiungi il tuo Apple ID, poi scegli il "(Personal Team)".
   Organization Identifier: qualcosa di unico, per esempio `com.andrea.voli`.
4. Nel progetto **cancella** `ContentView.swift` e `ScacchiMeshApp.swift` generati (Move to Trash).
5. Trascina dentro la cartella gialla `ScacchiMesh` i 4 file: `ScacchiMeshApp.swift`, `GameScreen.swift`, `Mesh.swift`, `Chess.swift`
   (spunta "Copy items if needed" e il target ScacchiMesh).

## 2. Permessi di rete (obbligatorio, altrimenti i telefoni non si trovano)
Clicca il progetto → target **ScacchiMesh** → scheda **Info** → nella lista "Custom iOS Target Properties" aggiungi con il **+**:

| Chiave | Tipo | Valore |
|---|---|---|
| `Privacy - Local Network Usage Description` | String | `Serve per giocare a scacchi con gli amici vicini.` |
| `Bonjour services` | Array | Item 0: `_scacchi-mesh._tcp` · Item 1: `_scacchi-mesh._udp` |
| `Privacy - Bluetooth Always Usage Description` | String | `Serve per giocare a scacchi con gli amici vicini.` |

Nella scheda **General** metti *Minimum Deployments* a **iOS 17.0**: così l’app si installa anche su iPhone non aggiornati all’ultima versione (serve almeno iOS 17).

## 3. Installa su ogni iPhone (5 minuti a telefono)
1. Collega l'iPhone col cavo, sblocca e tocca **"Autorizza"** questo computer.
2. Sull'iPhone: **Impostazioni → Privacy e sicurezza → Modalità sviluppatore → attiva** → il telefono si riavvia → conferma "Attiva".
   (La voce compare dopo aver collegato l'iPhone al Mac con Xcode aperto.)
3. In Xcode, in alto, scegli quell'iPhone come destinazione e premi **▶ (Run)**.
4. La prima volta l'iPhone dice "sviluppatore non attendibile": **Impostazioni → Generali → VPN e gestione dispositivi** → il tuo Apple ID → **Autorizza**. Poi riapri l'app.
5. Al primo avvio accetta **"Consenti rete locale"** (e il Bluetooth, se lo chiede).
6. Ripeti per ogni amico.

Con l'Apple ID gratuito l'app funziona **7 giorni**, poi va reinstallata: per il volo basta.

## 4. Prova al gate (importante)
1. Tutti: **modalità aereo ON**, poi riaccendi **Wi-Fi** e **Bluetooth** (in modalità aereo si possono riattivare entrambi).
2. Aprite l'app, mettete nomi diversi e **la stessa stanza** (es. `volo`).
3. In alto deve comparire il pallino verde "Collegato con …".
4. Uno tocca "Gioco col bianco", un altro "Gioco col nero". Gli altri guardano la partita in diretta.

## Come funziona
- Ogni mossa arriva in automatico a tutti i telefoni della stanza; chi si ricollega riceve la partita aggiornata.
- Si possono muovere solo i propri pezzi e solo mosse legali.
- La partita resta salvata anche se chiudi l'app.
- Tieni l'app aperta: in background iOS chiude il collegamento (si riconnette da solo quando la riapri).
- Il posto di chi non è più collegato si può liberare con "Libera".
- Portata: qualche fila di sedili (circa 10 metri).

## Se Xcode dà un errore di compilazione
Copia il messaggio di errore e mandamelo: lo correggo subito.
