# Cosa riprendere nell'anteprima (letto da anteprima.sh). Il computer guida tutti i posti.
AUTO="-giochi.tab games -giochi.autopilot YES"

# serie nome stato "secondi..." : un avvio, più screenshot a tempi diversi (secondi dall'avvio)
serie() {
  local name=$1 st=$2 times=$3 prev=0
  state "$st"; launch $AUTO
  for t in $times; do sleep $((t - prev)); prev=$t; xcrun simctl io "$SIM" screenshot "anteprima/$name-$t.png"; done
  stop
}

serie calcio '{"gameId":"p1","rev":5,"kind":"soccer","players":["Andrea","Luca","Marco"],"moves":["start"]}' "14 20 26 34"
serie arena '{"gameId":"p2","rev":5,"kind":"arena","players":["Andrea"],"moves":["start"]}' "14 20 27 36"
serie scie '{"gameId":"p3","rev":5,"kind":"trails","players":["Andrea"],"moves":["start"]}' "14 19 24 30"
serie serpentoni '{"gameId":"p4","rev":5,"kind":"snake","players":["Andrea"],"moves":["start"]}' "12 20"
