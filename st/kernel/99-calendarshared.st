"Agenda (épique #202, étape 9) : un calendrier partagé par une session répliquée
 (99-sharedsession.st, docs/croquet.md). Le modèle de la réplique (SharedCalendarModel) ne tient
 que du texte et un numéro de version : l'écriture DSL du calendrier. Une écriture porte la version
 sur laquelle elle a été faite ; si une autre est passée entre-temps, elle est refusée (#conflict)
 et son auteur reprend le texte de la session : rien n'est écrasé en silence. Chaque hôte relit le
 texte par CalendarReader (rien n'y est exécuté : le texte vient d'un pair) et remplace les
 événements du calendrier lié (SharedCalendarLink), qui garde son nom local. Une modification locale
 (édition, annulation, import) est envoyée par AgendaTool>>saveCalendar:."

"--- dans la réplique"
SharedModel subclass: SharedCalendarModel [
  | text version |
  SharedCalendarModel class >> inputs [ ^#(#put:base: #refresh) ]
  "taille maximale du texte d'un calendrier"
  SharedCalendarModel class >> maxText [ ^1048576 ]
  text [ ^text ]
  version [ ^version ifNil: [0] ]
  put: aString base: n [
    ((aString isKindOf: String) and: [aString size <= self class maxText]) ifFalse: [^self].
    (n isKindOf: Integer) ifFalse: [^self].
    n = self version ifFalse: [^self publish: {#conflict. participant. self version}].
    text := aString.
    version := self version + 1.
    self publish: {#calendar. text. version. participant}
  ]
  refresh [ self publish: {#state. text. self version. participant} ]
]

"--- sur chaque hôte : le lien entre un calendrier et une salle"
Object subclass: SharedCalendarLink [
  | link room calendar version onUpdate onMessage pending |
  "aCalendar suit la salle ; onUpdate reçoit le calendrier relu de chaque texte reçu, dans le
   processus du lecteur : l'application le repasse au sien et l'y applique (apply:) ; à l'arrivée, le texte de la salle
   l'emporte, sinon (salle vide) celui du calendrier y est écrit"
  SharedCalendarLink class >> share: aCalendar room: aRoom at: anAddress onUpdate: aBlock [
    ^self new setCalendar: aCalendar room: aRoom at: anAddress onUpdate: aBlock
  ]
  setCalendar: aCalendar room: aRoom at: anAddress onUpdate: aBlock [
    calendar := aCalendar. room := aRoom. onUpdate := aBlock. version := nil.
    onMessage := [:m | ].
    link := SharedModelView join: aRoom at: anAddress model: #SharedCalendarModel onEvent: [:e | self modelEvent: e]
  ]
  onMessage: aBlock [ onMessage := aBlock ]
  calendar [ ^calendar ]
  "le calendrier relu (AgendaTool>>reloadAll) : le même nom, un autre objet"
  calendar: aCalendar [ calendar := aCalendar ]
  link [ ^link ]
  room [ ^SharedModelView labelOf: room ]
  version [ ^version ]
  isReady [ ^version notNil ]
  modelEvent: e [
    (e isKindOf: Array) ifFalse: [^self].
    e = #(#joined) ifTrue: [^link do: #refresh with: #()].
    e = #(#failed) ifTrue: [^onMessage value: 'Session injoignable : ' , self room].
    (e first = #state and: [e size = 4]) ifTrue: [
      ((e at: 4) = link me and: [version isNil]) ifFalse: [^self].
      (e at: 2) isNil
        ifTrue: [version := e at: 3. ^self send]
        ifFalse: [^self receive: (e at: 2) version: (e at: 3)]].
    (e first = #calendar and: [e size = 4]) ifTrue: [
      version isNil ifTrue: [^self].
      (e at: 4) = link me
        ifTrue: [version := e at: 3. pending := nil]
        ifFalse: [self receive: (e at: 2) version: (e at: 3)].
      ^self].
    (e first = #conflict and: [e size = 3]) ifTrue: [
      (e at: 2) = link me ifFalse: [^self].
      onMessage value: 'Conflit : le calendrier a changé dans la session, sa version est reprise'.
      version := nil.
      link do: #refresh with: #()]
  ]
  "texte d'un pair : relu sans rien exécuter ; un texte refusé ne change rien"
  receive: aString version: n [
    | c |
    (n isKindOf: Integer) ifFalse: [^self].
    c := [EventCalendar fromString: aString] on: CalendarError do: [:x |
      onMessage value: 'Calendrier partagé illisible : ' , x messageText. nil].
    version := n.
    c isNil ifTrue: [^self].
    onUpdate value: c
  ]
  "remplace les événements du calendrier par ceux d'un calendrier reçu (dans le processus de
   l'application qui le montre) ; un changement comme un autre : Défaire le reprend"
  apply: aCalendar [ calendar edit: [calendar restore: {calendar name. calendar color. aCalendar events asArray}] ]
  "écrit le calendrier dans la salle (sur la dernière version reçue)"
  send [
    version isNil ifTrue: [^self].
    pending := calendar dslString.
    link do: #put:base: with: {pending. version}
  ]
  close [ link isNil ifFalse: [link close. link := nil] ]
]

"requires: Array CalendarError EventCalendar Integer Object SharedModel SharedModelView String"
