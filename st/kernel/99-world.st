"Conteneurs (étape 7 du plan miroirs / modèle) : World new: octets crée un monde Smalltalk isolé
 dans la même VM, clone du système courant (classes, méthodes, globales au moment de la création),
 avec son propre tas (quota mémoire : la taille de chacun de ses deux demi-espaces). Le code s'y
 évalue par budget de bytecodes (quota CPU) : evaluate:budget: (nil si le budget est épuisé :
 isSuspended, resume:). Une erreur du code évalué remonte en WorldError (le monde reste vivant) ;
 une erreur fatale (tas plein, erreur du runtime) tue le monde (isDead, deathReason), jamais l'hôte.
 Sortie (Transcript, printNl…) capturée : output. Terminal, interruptions, attente et fichiers
 sont refusés dans un monde. Échanges par copie de données (entiers, nil/true/false, caractères,
 chaînes, symboles, ByteArray, tableaux ; un autre objet devient nil, et evaluate: rend alors son
 printString) : evaluate:, at:, at:put: (globales du monde). Pas de monde dans un monde. La mémoire
 d'un monde (tas, structures) n'est pas rendue."

Error subclass: WorldError [ ]

Object subclass: World [
  | handle |
  DefaultBudget := 10000000.
  World class >> primNew: n [ <primitive: 191> ^nil ]
  World class >> primRun: h source: s budget: n [ <primitive: 192> ^nil ]
  World class >> primState: h [ <primitive: 193> ^nil ]
  World class >> primOutput: h [ <primitive: 194> ^'' ]
  World class >> primResult: h [ <primitive: 195> ^nil ]
  World class >> primAt: h name: n [ <primitive: 196> ^nil ]
  World class >> primAt: h name: n put: v [ <primitive: 197> ^nil ]
  World class >> primMessage: h [ <primitive: 198> ^nil ]
  World class >> primCode: h [ <primitive: 199> ^0 ]
  "budget par défaut d'une évaluation (bytecodes)"
  World class >> defaultBudget [ ^DefaultBudget ]
  World class >> defaultBudget: n [ DefaultBudget := n ]
  "nouveau monde (clone du système courant) ; heapBytes par demi-espace, au moins le système vivant + marge"
  World class >> new: heapBytes [
    | h |
    h := self primNew: heapBytes.
    h isNil ifTrue: [^WorldError signal: 'conteneur impossible : tas trop petit, mémoire insuffisante, ou déjà dans un conteneur'].
    ^self basicNew setHandle: h
  ]
  World class >> new [ ^self new: 8388608 ]
  setHandle: h [ handle := h ]
  handle [ ^handle ]
  "#ready, #suspended (budget épuisé), #done, #dead"
  state [ ^#(#ready #suspended #done #dead) at: (World primState: handle) + 1 ]
  isDead [ ^self state == #dead ]
  isSuspended [ ^self state == #suspended ]
  "sortie produite depuis le dernier appel"
  output [ ^World primOutput: handle ]
  deathReason [
    | c |
    c := World primCode: handle.
    c = 2 ifTrue: [^'tas plein'].
    c = 3 ifTrue: [^'message non compris (erreur du runtime)'].
    c = 0 ifTrue: [^nil].
    ^'erreur fatale'
  ]
  printOn: aStream [ aStream nextPutAll: 'World('; print: handle; nextPutAll: ' '; print: self state; nextPutAll: ')' ]

  "--- évaluation"
  evaluate: aString [ ^self evaluate: aString budget: DefaultBudget ]
  evaluate: aString budget: n [ ^self finish: (World primRun: handle source: (self wrap: aString) budget: n) ]
  "continue une évaluation suspendue"
  resume: n [
    self isSuspended ifFalse: [^WorldError signal: 'aucune évaluation suspendue'].
    ^self finish: (World primRun: handle source: nil budget: n)
  ]
  "le code est évalué dans un bloc : une erreur ordinaire est rattrapée dans le monde"
  wrap: aString [
    | nl |
    nl := String with: (Character value: 10).
    ^'| worldValue worldError |' , nl ,
      'worldValue := [[' , nl , aString , nl , '] value] on: Error do: [:e | worldError := e messageText. nil].' , nl ,
      '{worldValue. [worldValue printString] on: Error do: [:e | ''an object'']. worldError}'
  ]
  finish: status [
    | r |
    status isNil ifTrue: [
      ^WorldError signal: (self isDead
        ifTrue: ['conteneur mort : ' , (self deathReason ifNil: ['?'])]
        ifFalse: ['évaluation impossible (poignée invalide, ou depuis un conteneur)'])].
    status = -2 ifTrue: [^WorldError signal: 'erreur de compilation : ' , ((World primMessage: handle) ifNil: ['?'])].
    status = -1 ifTrue: [^WorldError signal: 'conteneur mort : ' , (self deathReason ifNil: ['?'])].
    status = 0 ifTrue: [^nil].
    r := World primResult: handle.
    (r isKindOf: Array) ifFalse: [^r].
    (r at: 3) isNil ifFalse: [^WorldError signal: (r at: 3)].
    "valeur non copiable (devenue nil) : son printString"
    ((r at: 1) isNil and: [(r at: 2) ~= 'nil']) ifTrue: [^r at: 2].
    ^r at: 1
  ]

  "--- globales du monde (valeurs copiées)"
  at: aName [ ^World primAt: handle name: aName asString ]
  at: aName put: aValue [
    self isDead ifTrue: [^WorldError signal: 'conteneur mort'].
    World primAt: handle name: aName asString put: aValue.
    ^aValue
  ]
]
