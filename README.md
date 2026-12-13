# Giochi in volo

App per iPhone per giocare e chattare con gli amici **senza internet** (in aereo, in modalità aereo con Wi‑Fi e Bluetooth accesi): i telefoni vicini si collegano tra loro e si passano mosse, partite e messaggi.

- **Giochi a turni:** scacchi, quattro in fila, dama, punti e quadratini, dadi.
- **Giochi in tempo reale:** Turbo Calcio, Rissa in Arena, Scie di luce, Serpentoni (anche da soli, contro i serpenti del computer).
- **Chat:** gruppi, foto, messaggi vocali, inviti a giocare; i messaggi arrivano anche con l'app in background (Bluetooth).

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
  UI/         tema (colori, vibrazioni), schermata dei giochi, tavolieri e campi in tempo reale
ScacchiMeshTests/   regole, motori, chat, sincronizzazione tra due "telefoni" nello stesso simulatore
```

- **Un gioco = una scheda in `GameKind.info`** (nome, icona, giocatori, regole) più il suo file di regole o motore. I comandi in partita stanno in `GameKind.buttons`.
- **Giochi a turni:** la partita è un elenco di mosse; ogni telefono la ricostruisce rigiocandole (`Snapshot`), quindi basta sincronizzare l'elenco.
- **Giochi in tempo reale:** il primo seduto fa girare il motore 30 volte al secondo (`RealtimeHost`) e manda le scene; gli altri mandano joystick e pulsanti. I campi disegnano con movimento fluido tra una scena e l'altra (`Smooth`).
- **Colori e vibrazioni** si cambiano solo in `UI/Theme.swift`.
