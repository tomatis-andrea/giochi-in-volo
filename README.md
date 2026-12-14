# A bordo

<img src="ScacchiMesh/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Icona di A bordo">

App per iPhone per giocare e chattare con gli amici **senza internet** (in aereo, in modalità aereo con Wi‑Fi e Bluetooth accesi): i telefoni vicini si collegano tra loro e si passano mosse, partite e messaggi.

- **Giochi a turni:** scacchi, quattro in fila, dama, punti e quadratini, dadi.
- **Giochi in tempo reale, a schermo intero e in orizzontale:** Turbo Calcio (macchine e pallone visti di lato, in 3D), Rissa in Arena (tutti contro tutti con personaggi diversi), Scie di luce (moto al neon), Serpentoni. Si gioca anche da soli: i posti liberi li prende il computer.
- **Chat:** gruppi, foto, messaggi vocali, inviti a giocare; i messaggi arrivano anche con l'app in background (Bluetooth).
- **Chiamate di gruppo:** la cornetta in ogni chat; gli altri vedono «Chiamata in corso» ed entrano con un tocco. Mentre si gioca o si scrive resta una barra verde in alto (microfono, esci), nelle partite un microfono piccolo. L'audio si sceglie dalla barra o dal foglio della chiamata: AirPods e altre cuffie Bluetooth (anche col loro microfono), cuffie col filo, auto, iPhone all'orecchio, vivavoce; cuffie collegate durante la chiamata prendono subito l'audio. Solo via Wi‑Fi tra telefoni vicini (il Bluetooth è troppo lento per la voce).

## Installare

1. Scarica [ScacchiMesh.ipa](https://github.com/tomatis-andrea/giochi-in-volo/releases/latest/download/ScacchiMesh.ipa) dall'iPhone.
2. Aprilo con **SideStore** (o AltStore): «+» → scegli il file. Con un Apple ID gratuito va rinnovata ogni 7 giorni.
3. Tutti usano lo **stesso nome di stanza** e accettano i permessi (rete locale, Bluetooth, notifiche).

Gli screenshot dal simulatore sono nella [pagina della versione](https://github.com/tomatis-andrea/giochi-in-volo/releases/latest).

La build è automatica (GitHub Actions su macOS): test, screenshot e IPA non firmata a ogni modifica.

## Com'è fatto il codice

```
ScacchiMesh/
  App/        avvio, modello condiviso (rete + chat + notifiche), schermata con le due schede, chat di prova
  Network/    Mesh (stato della partita e scene, su tre canali: Multipeer, rete locale, Bluetooth)
  Games/      scheda di ogni gioco (GameKind) e regole dei giochi a turni, un file per gioco
  Realtime/   motori dei giochi in tempo reale (girano sul telefono host), un file per gioco
  Chat/       archivio dei messaggi con sincronizzazione, foto e vocali, schermate della chat
  Call/       chiamate di gruppo: voce compressa, code contro i ritardi, chi c'è, microfono e altoparlante, schermate
  UI/         tema (colori, vibrazioni), schermata dei giochi e tavolieri dei giochi a turni
  UI/Realtime/  partita a schermo intero: comandi a tocco (più dita), scritte dei giochi, Serpentoni
  UI/Scenes/    scene 3D (SceneKit) di Calcio, Arena e Scie, kit comune (materiali, particelle, telecamera), suoni
ScacchiMeshTests/   regole, motori, chat, sincronizzazione tra due "telefoni" nello stesso simulatore
```

- **Un gioco = una scheda in `GameKind.info`** (nome, icona, giocatori, regole) più il suo file di regole o motore. I comandi in partita sono uno degli schemi di `GameControls` (`GameKind.controlScheme`): guida, rissa con mira, swipe, dito che guida.
- **Giochi a turni:** la partita è un elenco di mosse; ogni telefono la ricostruisce rigiocandole (`Snapshot`), quindi basta sincronizzare l'elenco.
- **Giochi in tempo reale:** il primo seduto fa girare il motore 30 volte al secondo (`RealtimeHost`) e manda le scene; gli altri mandano comandi (joystick, mira, pressioni contate così non se ne perde nessuna). Le scene 3D leggono le ultime due scene da `FrameBuffer` sul thread del disegno e disegnano a 60 immagini al secondo il movimento tra l'una e l'altra. Per la batteria: con il risparmio energetico o il telefono caldo si scende a 30, senza antialiasing né bagliore, e con l'app in sottofondo non si disegna niente (`GameSCNView.applyPower`). Lo schermo resta acceso solo mentre si gioca. In chiamata la voce parte solo quando si parla, una volta sola per telefono (Multipeer dove c'è, se no la rete Wi‑Fi), e le schermate si ridisegnano solo quando cambia chi c'è o chi parla.
- **Chiamate:** la voce a 16 kHz è compressa in μ-law (8 bit) e parte a pezzi di 40 ms solo quando si parla (`CallCore`); ognuno ha la sua coda nel mixer, che aspetta 60 ms prima di suonare e salta avanti se il ritardo cresce (`VoiceMixer`). Ogni secondo ognuno dice «ci sono»: chi tace per 4 secondi esce (`CallRoster`). L'eco la toglie iOS (sessione «voiceChat», `VoiceEngine`); quali cuffie mostrare e quale è attiva lo decide `AudioRoutes`, con i suoi test. Le parti senza audio hanno i loro test, compresa una chiamata tra due telefoni simulati.
- **Effetti sonori** sintetizzati all'avvio in `UI/Scenes/Sound.swift` (nessun file audio).
- **Anteprima veloce:** un push sul ramo `anteprima` compila solo per il simulatore e fa screenshot delle partite giocate dal computer (`scripts/anteprima-giochi.sh`).
- **Colori e vibrazioni** si cambiano solo in `UI/Theme.swift`.
- **Icona** disegnata da `scripts/icona.py` (aereo sul cielo al tramonto, tre telefoni collegati).
