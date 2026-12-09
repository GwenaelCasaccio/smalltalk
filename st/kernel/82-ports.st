"Ports de primitives (plan des primitives distantes, étape 2 ; runtime : st/26-ports.lisp).

 Un processus peut avoir un port : un objet à qui le runtime confie ses primitives d'autorité
 (genres 1 à 9 de la table : sortie, globales, compilation, processus, tas, appels système,
 terminal, Lisp, conteneurs) au lieu de les exécuter, même quand le code appelle directement la
 méthode qui porte la primitive. Le port reçoit
   primitiveCall: aPrimitive receiver: r arguments: args
 et sa réponse devient celle de la primitive : il l'exécute (forward:…, l'exécution directe, ou par
 le port d'en dessous), la refuse (il rend ce qu'elle rendrait en refusant, comme -1 pour un appel
 système, ou lève une erreur), l'enregistre, la simule, l'envoie ailleurs. Un port n'ajoute jamais
 de droits : ce qu'il fait exécuter passe par les contrôles habituels (refus dans un vat,
 capacité, conteneur scellé).

   Primitive usePort: aPort during: [ … ]       pour ce processus et ceux qu'il crée pendant le bloc
   aProcess imposePrimitivePort: aPort          à un processus neuf : il ne peut pas le retirer
   Primitive currentPort                        le port en vigueur (nil : aucun)
   Primitive stub: #fsSys with: [:r :args | …] during: [ … ]
   Primitive record: [ … ]                      les appels du bloc, #(nom receveur arguments)

 Le code d'un port qui répond n'est pas renvoyé à lui-même : ses propres primitives vont au port
 d'en dessous (ou s'exécutent directement s'il n'y en a pas). Un port ne doit pas rappeler, pendant
 qu'il répond, du code auquel il ne fait pas confiance : ce code aurait les droits du port d'en
 dessous."
Object subclass: PrimitivePort [
  "répondre à la place de aPrimitive : par défaut l'exécuter"
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [ ^self forward: aPrimitive receiver: anObject arguments: anArray ]
  "exécution par le port d'en dessous, ou directe"
  forward: aPrimitive receiver: anObject arguments: anArray [ ^aPrimitive value: anObject withArguments: anArray ]
]

"enregistre chaque appel (#(nom receveur arguments)) puis l'exécute"
PrimitivePort subclass: RecordingPort [
  | calls |
  calls [ ^calls ifNil: [calls := OrderedCollection new] ]
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [
    self calls add: {aPrimitive name. anObject. anArray}.
    ^self forward: aPrimitive receiver: anObject arguments: anArray
  ]
]

"répond par un bloc [:receveur :arguments | …] pour les primitives nommées, exécute les autres"
PrimitivePort subclass: StubPort [
  | stubs |
  stubs [ ^stubs ifNil: [stubs := Dictionary new] ]
  stub: aName with: aBlock [ (Primitive named: aName). self stubs at: aName asSymbol put: aBlock ]
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [
    ^(self stubs at: aPrimitive name ifAbsent: [nil])
      ifNil: [self forward: aPrimitive receiver: anObject arguments: anArray]
      ifNotNil: [:b | b value: anObject value: anArray]
  ]
]

"ne laisse passer que les primitives permises (noms ou genres) ; les autres reçoivent la réponse
 du bloc de refus [:primitive :receveur :arguments | …] (par défaut : PrimitiveError)"
PrimitivePort subclass: FilterPort [
  | names genres refusal |
  allowNames: aCollection [ names := (aCollection collect: [:n | n asSymbol]) asSet ]
  allowGenres: aCollection [ genres := aCollection asSet ]
  onRefusal: aBlock [ refusal := aBlock ]
  allows: aPrimitive [
    ^(names notNil and: [names includes: aPrimitive name]) or: [genres notNil and: [genres includes: aPrimitive genreName]]
  ]
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [
    (self allows: aPrimitive) ifTrue: [^self forward: aPrimitive receiver: anObject arguments: anArray].
    refusal isNil ifTrue: [^PrimitiveError new signal: aPrimitive name , ' refused by the port'].
    ^refusal value: aPrimitive value: anObject value: anArray
  ]
]

"une cellule de la chaîne des ports d'un processus : seul le runtime en crée (26-ports.lisp)"
Object subclass: PortCell [
  | port outer imposed |
  "port pour le processus actif (nil), ou imposé à un processus neuf (jamais lancé)"
  PortCell class >> primPush: aPort on: aProcess [ <primitive: #portCellPush> ^PrimitiveError new signal: 'cannot use this port for this process' ]
  PortCell class >> primPop: aPort [ <primitive: #portCellPop> ^PrimitiveError new signal: 'this port is not the last one used, or it is imposed' ]
  PortCell class >> primCurrent [ <primitive: #portCellCurrent> ^nil ]
  "le runtime envoie dispatch: à la place d'une primitive d'autorité ; la primitive échoue toujours,
   son cadre marque le port qui répond"
  dispatch: info [
    <primitive: #portCellDispatch>
    ^port primitiveCall: (Primitive number: (info at: 1)) receiver: (info at: 3) arguments: (info at: 4)
  ]
  port [ ^port ]
  isImposed [ ^imposed == true ]
  printOn: aStream [ aStream nextPutAll: 'a PortCell('; print: port; nextPut: $) ]
]

Primitive class extend [
  usePort: aPort during: aBlock [
    PortCell primPush: aPort on: nil.
    ^aBlock ensure: [PortCell primPop: aPort]
  ]
  currentPort [ ^PortCell primCurrent ]
  stub: aName with: aBlock during: anotherBlock [
    ^self usePort: (StubPort new stub: aName with: aBlock; yourself) during: anotherBlock
  ]
  "les appels de primitives d'autorité du bloc : #(nom receveur arguments), dans l'ordre"
  record: aBlock [
    | p |
    p := RecordingPort new.
    self usePort: p during: aBlock.
    ^p calls asArray
  ]
]

Process extend [
  "port imposé (le processus, neuf, ne pourra pas le retirer)"
  imposePrimitivePort: aPort [ PortCell primPush: aPort on: self ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Dictionary Object OrderedCollection Primitive PrimitiveError Process"
