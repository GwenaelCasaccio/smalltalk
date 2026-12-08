"Événements et messages des vues (plan des applications, étape 4).
 - Propriétés d'une vue (props, créées au premier besoin) : gestionnaires de messages, ordre de
   tabulation, état divers des composants.
 - Messages (à la Textual) : une vue émet `emit: #pressed with: donnée` ; le message remonte de la
   vue à ses parents ; chaque gestionnaire posé par `on: #pressed do: [:msg | ]` (sur la vue ou un
   ancêtre) le reçoit, jusqu'à ce que l'un d'eux l'arrête (msg stop). Les vues émettent #focus et
   #blur quand elles prennent ou perdent le focus.
 - Touches : une touche que la vue focalisée ne traite pas remonte à ses parents (bubbleKey:).
 - Focus : tabIndex: n (les vues numérotées d'abord, dans l'ordre, puis les autres dans l'ordre de
   l'arbre).
 - Dommages par vue : invalidate marque la vue ; dans une fenêtre en dessin partiel
   (partialRedraw: true), le bureau ne redessine que les vues marquées."

Object subclass: ViewMessage [
  | name sender data stopped |
  ViewMessage class >> name: aSymbol sender: aView data: anObject [ ^self new setName: aSymbol sender: aView data: anObject ]
  setName: aSymbol sender: aView data: anObject [ name := aSymbol. sender := aView. data := anObject. stopped := false ]
  name [ ^name ]
  sender [ ^sender ]
  data [ ^data ]
  stop [ stopped := true ]
  isStopped [ ^stopped ]
  printOn: aStream [ aStream nextPutAll: 'ViewMessage '; print: name ]
]

View extend [
  "--- propriétés"
  props [ ^props ifNil: [props := IdentityDictionary new] ]
  propertyAt: aSymbol [ ^props isNil ifTrue: [nil] ifFalse: [props at: aSymbol ifAbsent: [nil]] ]
  propertyAt: aSymbol put: anObject [ ^self props at: aSymbol put: anObject ]
  "--- messages"
  on: aSymbol do: aBlock [
    | hs |
    hs := self propertyAt: #handlers.
    hs isNil ifTrue: [hs := self propertyAt: #handlers put: OrderedCollection new].
    hs add: aSymbol -> aBlock.
    ^aBlock
  ]
  "émet un message : gestionnaires de la vue puis de ses parents, jusqu'à msg stop ; rend le message"
  emit: aSymbol [ ^self emit: aSymbol with: nil ]
  emit: aSymbol with: anObject [
    | msg v |
    msg := ViewMessage name: aSymbol sender: self data: anObject.
    v := self.
    [v notNil and: [msg isStopped not]] whileTrue: [
      v deliver: msg.
      v := v parent].
    ^msg
  ]
  deliver: aMessage [
    | hs |
    hs := self propertyAt: #handlers.
    hs isNil ifTrue: [^self].
    hs do: [:a | (aMessage isStopped not and: [a key == aMessage name]) ifTrue: [
      a value numArgs = 0 ifTrue: [a value value] ifFalse: [a value value: aMessage]]]
  ]
  "--- touches non traitées par la vue focalisée : remontent aux parents (vrai si traitée)"
  bubbleKey: ev [ ^false ]
  "--- focus"
  tabIndex [ ^self propertyAt: #tabIndex ]
  tabIndex: n [ self propertyAt: #tabIndex put: n ]
  "--- fenêtre et dessin partiel"
  enclosingWindow [
    | v |
    v := self.
    [v notNil and: [(v isKindOf: Window) not]] whileTrue: [v := v parent].
    ^v
  ]
  "à redessiner (fenêtre en dessin partiel : seulement les vues marquées)"
  invalidate [
    | w |
    w := self enclosingWindow.
    w isNil ifFalse: [w noteDirty: self]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: IdentityDictionary Object OrderedCollection View Window"
