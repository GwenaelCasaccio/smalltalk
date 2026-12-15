"Présentation, étape 7 : diffusion par une session répliquée — le présentateur diffuse, un
 spectateur suit diapositives et étapes, un arrivant tardif reçoit l'état, une édition est diffusée ;
 seul le présentateur avance ; le texte est relu sans rien exécuter (code live non évalué)"
Eval [
  | waitFor r d1 d2 d3 tool v1 v2 v pres txt |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  txt := [:d | d screen lines inject: '' into: [:a :l | a , l]].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47645.
  d1 := Desktop on: (Screen width: 100 height: 30).
  d2 := Desktop on: (Screen width: 100 height: 30).
  tool := d1 launch: DeckTool.
  tool setDeck: (Deck title: 'Démo' do: [:d |
    d titleSlide: 'Démo' subtitle: 'diffusée'.
    d slide: 'Points' do: [:s | s bullets: #('premier' 'second') reveal: true].
    d slide: 'Code' do: [:s | s code: '3 + 4' live: true]]).
  tool broadcast: 'conf' at: 'localhost:47645'.
  v1 := SharedDeckView join: 'conf' at: 'localhost:47645' in: d2.
  (waitFor value: [v1 isReady and: [v1 deck notNil]]) printNl.
  v1 deck title printNl.
  v1 deck isTrusted printNl.
  pres := tool presentFrom: 2.
  pres next.
  (waitFor value: [v1 slides index = 2 and: [v1 slides step = 1]]) printNl.
  d2 draw.
  (((txt value: d2) indexOfSubstring: 'premier') > 0) printNl.
  (((txt value: d2) indexOfSubstring: 'second') > 0) printNl.
  pres next. pres next.
  (waitFor value: [v1 slides index = 3]) printNl.
  d2 draw.
  (((txt value: d2) indexOfSubstring: 'non évalué') > 0) printNl.
  "un spectateur n'avance pas la présentation"
  v1 link do: #go:step: with: #(1 0).
  v1 link do: #present:at:step: with: #('Deck title: ''pirate''' 1 0).
  d3 := Desktop on: (Screen width: 100 height: 30).
  v2 := SharedDeckView join: 'conf' at: 'localhost:47645' in: d3.
  (waitFor value: [v2 isReady and: [v2 deck notNil]]) printNl.
  {v2 deck title. v2 slides index. v1 slides index} printNl.
  "une édition du présentateur est diffusée"
  tool deck replaceSlideAt: 3 withSource: 'd slide: ''Fin'''.
  (waitFor value: [(v1 deck at: 3) title = 'Fin' and: [(v2 deck at: 3) title = 'Fin']]) printNl.
  "fin de la diffusion"
  d1 handleEvent: Key escape.
  d1 isFullScreen printNl.
  tool stopBroadcast.
  (waitFor value: [v1 window title endsWith: '(terminée)']) printNl.
  v1 forceQuit. v2 forceQuit. tool quit.
  r close.
  'fin' displayNl
]
