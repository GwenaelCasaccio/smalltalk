"Outils réseau 5 (#143) : traceur CapTP — envois, réponses, envoi à une promesse, causalité
 (un message reçu et l'envoi qu'il a provoqué), filtres, arguments par leur forme sauf demande,
 anneau borné, sonde retirée à la fermeture"
Object subclass: CtService [
  | target |
  target: aRef [ target := aRef ]
  ping [ ^#pong ]
  me [ ^self ]
  secret: aString [ ^aString size ]
  forward [ ^target ping ]
]
Eval [
  | waitFor net alpha beta gamma ab bg scr d t es kinds small sv |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  kinds := [:x | (x collect: [:e | e at: 3]) asArray].
  net := SimNetwork new.
  alpha := Node named: 'ct-alpha'. beta := Node named: 'ct-beta'. gamma := Node named: 'ct-gamma'.
  {alpha. beta. gamma} do: [:n | n heartbeatMs: 100000].
  sv := CtService new.
  beta service: sv. gamma service: CtService new.
  ab := net connect: alpha to: beta.
  bg := net connect: beta to: gamma.
  sv target: bg root.
  VatConnection tracer printNl.
  scr := Screen width: 140 height: 40.
  d := Desktop on: scr.
  t := CapTraceTool openIn: d.
  (VatConnection tracer == t tracer) printNl.
  "un envoi et sa réponse"
  (ab root ping) wait printNl.
  (waitFor value: [(kinds value: t tracer entries) includes: #resolve]) printNl.
  (kinds value: t tracer entries) printNl.
  "un relais : beta reçoit forward et envoie ping à gamma (cause : le message reçu)"
  t tracer clear.
  (ab root forward) wait printNl.
  (waitFor value: [((t tracer entries) select: [:e | (e at: 3) == #resolve]) size >= 2]) printNl.
  es := t tracer entries.
  (kinds value: es) printNl.
  (((es detect: [:e | (e at: 3) == #send and: [(e at: 6) == #ping]]) at: 8) = ((es detect: [:e | (e at: 3) == #recv and: [(e at: 6) == #forward]]) at: 1)) printNl.
  "la chaîne de causalité du message reçu forward"
  t chain: ((es detect: [:e | (e at: 3) == #recv and: [(e at: 6) == #forward]]) at: 1).
  (kinds value: t entries) printNl.
  t showAll.
  "filtres par sélecteur et par pair"
  t selector: 'forward'.
  ((t entries collect: [:e | e at: 6]) asSet asArray) printNl.
  t showAll.
  t peer: 'ct-gamma'.
  (t entries allSatisfy: [:e | (t tracer nameOf: (e at: 4)) = 'ct-gamma']) printNl.
  t entries notEmpty printNl.
  t showAll.
  "un envoi à une promesse avant sa résolution"
  t tracer clear.
  ((ab root me) ping) wait printNl.
  (waitFor value: [(kinds value: t tracer entries) includes: #pipe]) printNl.
  "arguments : leur forme, sauf demande explicite"
  t tracer clear.
  (ab root secret: 'motdepasse') wait printNl.
  (waitFor value: [t tracer entries notEmpty]) printNl.
  ((t tracer entries first at: 7) printString) displayNl.
  t toggleValues.
  (ab root secret: 'motdepasse') wait printNl.
  (waitFor value: [(t tracer entries select: [:e | (e at: 3) == #send]) size >= 2]) printNl.
  (((t tracer entries select: [:e | (e at: 3) == #send]) last at: 7) printString) displayNl.
  t toggleValues.
  "diagramme et export"
  t refresh.
  ((t text text indexOfSubstring: '▶ secret: q') > 0 or: [(t text text indexOfSubstring: 'secret: q') > 0]) printNl.
  ((t exportText indexOfSubstring: 'Traceur CapTP') = 1) printNl.
  "suspendre : plus rien n'est noté, la sonde est retirée"
  t toggle.
  VatConnection tracer printNl.
  small := t tracer total.
  (ab root ping) wait.
  (t tracer total = small) printNl.
  t toggle.
  (VatConnection tracer == t tracer) printNl.
  "anneau borné"
  small := CapTracer capacity: 8.
  1 to: 20 do: [:i | small add: #send conn: nil q: i selector: #x summary: '' cause: nil].
  {small entries size. small total. (small entries first at: 5). (small entries last at: 5)} printNl.
  "fermer : sonde retirée"
  t sync: [t closeActiveWindow].
  VatConnection tracer printNl.
  alpha close. beta close. gamma close.
  'fin' displayNl
]
