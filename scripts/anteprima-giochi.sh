# Cosa riprendere nell'anteprima (letto da anteprima.sh). Il computer guida tutti i posti.
AUTO="-giochi.tab games -giochi.autopilot YES"
DEMO="-giochi.demo YES"
CALL="-giochi.call demo-gruppo"

# serie nome stato "secondi..." : un avvio, più screenshot a tempi diversi (secondi dall'avvio)
serie() {
  local name=$1 st=$2 times=$3 prev=0
  state "$st"; launch $AUTO
  for t in $times; do sleep $((t - prev)); prev=$t; xcrun simctl io "$SIM" screenshot "anteprima/$name-$t.png"; done
  stop
}

# Chiamata di gruppo (finta, senza audio): avviso, barra in alto, foglio con i presenti, microfono nelle partite
shot chiamata-1-elenco 7 $DEMO $CALL
shot chiamata-2-avviso-gruppo 7 $DEMO $CALL -giochi.open demo-gruppo
shot chiamata-3-dentro 7 $DEMO $CALL -giochi.callJoined YES -giochi.open demo-gruppo
shot chiamata-4-foglio 8 $DEMO $CALL -giochi.callJoined YES -giochi.callSheet YES
shot chiamata-5-elenco-dentro 7 $DEMO $CALL -giochi.callJoined YES
video chiamata-video-foglio 6 8 $DEMO $CALL -giochi.callJoined YES -giochi.callSheet YES
xcrun simctl ui "$SIM" appearance dark
shot chiamata-7-dentro-scuro 7 $DEMO $CALL -giochi.callJoined YES -giochi.open demo-gruppo
shot chiamata-8-foglio-scuro 8 $DEMO $CALL -giochi.callJoined YES -giochi.callSheet YES
xcrun simctl ui "$SIM" appearance light
# Per ultima: la partita resta salvata e i lanci dopo si aprirebbero lì
state '{"gameId":"c1","rev":5,"kind":"arena","players":["Andrea"],"moves":["start"]}'
shot chiamata-6-partita 16 $AUTO -giochi.call all -giochi.callJoined YES
