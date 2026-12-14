# Cosa riprendere nell'anteprima (letto da anteprima.sh). Il computer guida tutti i posti.
AUTO="-giochi.tab games -giochi.autopilot YES"

# serie nome stato "secondi..." : un avvio, più screenshot a tempi diversi (secondi dall'avvio)
serie() {
  local name=$1 st=$2 times=$3 prev=0
  state "$st"; launch $AUTO
  for t in $times; do sleep $((t - prev)); prev=$t; xcrun simctl io "$SIM" screenshot "anteprima/$name-$t.png"; done
  stop
}

serie calcio-1v1 '{"gameId":"p1","rev":5,"kind":"soccer","players":["Andrea"],"moves":["start"]}' "5 9 13 18 24"
serie calcio-2v2 '{"gameId":"p2","rev":5,"kind":"soccer","players":["Andrea","Luca","Marco","Sara"],"moves":["start"]}' "10 16 22 30 40"
state '{"gameId":"p3","rev":5,"kind":"soccer","players":["Andrea","Luca","Marco","Sara"],"moves":["start"]}'
video calcio-video 8 20 $AUTO
