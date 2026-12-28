"Présentations, diffusion (épique #190, étape 7) : une présentation suivie à plusieurs par une
 session répliquée (99-sharedsession.st, docs/croquet.md). Le modèle de la réplique
 (SharedDeckModel) ne tient que du texte et une position : l'écriture DSL de la présentation, la
 diapositive et l'étape, et le présentateur (le premier qui présente ; lui seul avance). Chaque
 spectateur (SharedDeckView) relit le texte par DeckReader (rien n'y est exécuté, la présentation n'a
 pas confiance : son code « live » n'est pas évalué chez lui) et montre la diapositive où en est le
 présentateur. Le présentateur diffuse depuis l'application Présentation (DeckTool>>broadcast:at:,
 « Session partagée : diffuser… »)."

"--- dans la réplique"
SharedModel subclass: SharedDeckModel [
  | text index step presenter |
  SharedDeckModel class >> inputs [ ^#(#present:at:step: #go:step: #stop #refresh) ]
  "taille maximale du texte d'une présentation"
  SharedDeckModel class >> maxText [ ^262144 ]
  text [ ^text ]
  presenter [ ^presenter ]
  "le texte et la position, par le présentateur (le premier qui présente le devient)"
  present: aString at: i step: k [
    (presenter isNil or: [presenter = participant]) ifFalse: [^self].
    ((aString isKindOf: String) and: [aString size <= self class maxText]) ifFalse: [^self].
    ((i isKindOf: Integer) and: [k isKindOf: Integer]) ifFalse: [^self].
    presenter := participant.
    text := aString. index := i. step := k.
    self publish: {#deck. text. index. step}
  ]
  go: i step: k [
    (presenter notNil and: [presenter = participant]) ifFalse: [^self].
    ((i isKindOf: Integer) and: [k isKindOf: Integer]) ifFalse: [^self].
    index := i. step := k.
    self publish: {#at. index. step}
  ]
  "le présentateur s'arrête : un autre peut présenter"
  stop [
    presenter = participant ifFalse: [^self].
    presenter := nil.
    self publish: {#stopped}
  ]
  refresh [ self publish: {#state. text. index. step. presenter. participant} ]
]

"--- sur chaque hôte : la vue d'un spectateur"
Application subclass: SharedDeckView [
  | link room window slides deck |
  SharedDeckView class >> appName [ ^'Présentation partagée' ]
  SharedDeckView class >> appDescription [ ^'suivre une présentation diffusée par une session répliquée' ]
  SharedDeckView class >> appCategory [ ^'Réseau' ]
  SharedDeckView class >> join: aRoom at: anAddress in: aDesktop [
    ^self runNew: [:app | app openIn: aDesktop room: aRoom address: anAddress] in: aDesktop
  ]
  openIn: aDesktop room: aRoom address: anAddress [
    self attachTo: aDesktop.
    room := SharedModelView labelOf: aRoom.
    slides := SlideView new.
    slides mode: #follow.
    slides deck: (Deck title: 'En attente du présentateur' do: [:d | d titleSlide: 'En attente du présentateur' subtitle: room]).
    window := self open: slides title: 'Présentation partagée : ' , room , ' (arrivée…)'.
    window onClose: [:w | self leave].
    link := SharedModelView join: aRoom at: anAddress model: #SharedDeckModel onEvent: [:e |
      e = #(#joined) ifTrue: [link do: #refresh with: #()] ifFalse: [self post: [self modelEvent: e]]].
    ^self
  ]
  link [ ^link ]
  "la session répliquée (moniteur de session), nil avant l'arrivée"
  sharedSession [ ^link isNil ifTrue: [nil] ifFalse: [link session] ]
  slides [ ^slides ]
  deck [ ^deck ]
  window [ ^window ]
  isReady [ ^window title = ('Présentation partagée : ' , room) ]
  "plein écran (Échap en sort, la fenêtre reste)"
  fullScreen [
    slides onExit: [desktop exitFullScreen].
    desktop fullScreen: window
  ]
  modelEvent: e [
    (e isKindOf: Array) ifFalse: [^self].
    e = #(#failed) ifTrue: [^window title: 'Présentation partagée : ' , room , ' (échec)'].
    (e first = #state and: [e size = 6]) ifTrue: [
      (e at: 6) = link me ifFalse: [^self].
      window title: 'Présentation partagée : ' , room.
      (e at: 2) isNil ifFalse: [self show: (e at: 2) at: (e at: 3) step: (e at: 4)].
      ^self].
    self isReady ifFalse: [^self].
    (e first = #deck and: [e size = 4]) ifTrue: [^self show: (e at: 2) at: (e at: 3) step: (e at: 4)].
    (e first = #at and: [e size = 3]) ifTrue: [^self moveTo: (e at: 2) step: (e at: 3)].
    e first = #stopped ifTrue: [^window title: 'Présentation partagée : ' , room , ' (terminée)']
  ]
  "le texte relu sans rien exécuter ; un texte refusé laisse la présentation d'avant"
  show: aString at: i step: k [
    | d |
    d := [Deck fromString: aString] on: DeckError do: [:x | ^window title: 'Présentation partagée : ' , room , ' (illisible)'].
    deck := d.
    slides deck: d.
    self moveTo: i step: k
  ]
  moveTo: i step: k [
    ((i isKindOf: Integer) and: [k isKindOf: Integer]) ifFalse: [^self].
    slides goTo: i step: k
  ]
  leave [ link isNil ifFalse: [link close. link := nil] ]
  stopProcess [
    self leave.
    super stopProcess
  ]
]

"requires: Application Array Deck DeckError Integer SharedModel SharedModelView SlideView String"
