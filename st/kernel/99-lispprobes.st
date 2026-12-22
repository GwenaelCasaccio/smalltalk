"Sondes dans le runtime, posées depuis l'image (épique « runtime vivant », piste 5, #121). Le runtime
 a des points de sonde nommés (st/16-probes.lisp) : des fonctions vides, inlinées là où elles sont
 appelées, qui ne coûtent rien. Une RuntimeProbe choisit un point, des filtres et ce qu'il faut en
 faire ; l'installer compile le code des sondes posées dans le dialecte du runtime (SysCompiler,
 un module par point, sans compiler de Lisp : épique #299, étape 10g) et change l'entrée du point en
 saut vers lui ; la retirer remet l'instruction d'origine : même code, mêmes comptes d'instructions.

 Le code posé dans le runtime est restreint : il tourne pendant une collecte ou dans une section
 critique, il n'alloue rien et n'envoie aucun message. Il compare des champs (des oid, stables, et
 des entiers) à des constantes et écrit un événement de mots dans un tampon circulaire du Lisp. La
 partie Smalltalk de la sonde (do:) tourne plus tard, quand l'image lit le tampon (drain).

   p := RuntimeProbe on: #lookupMiss.
   p where: #selector is: #foo.
   p do: [:e | Transcript showCr: (e objectAt: #class) printString].
   p install.  …  RuntimeProbe drain.  p remove.
   (RuntimeProbe on: #gcMove) where: #class is: Point; during: [ … ]     événements reçus

 Points : RuntimeProbe points ; leurs champs : RuntimeProbe fieldsOf: #gcMove. Un champ #object
 vaut l'oid (identityHash) de l'objet ; objectAt: le retrouve parmi les classes, leurs sélecteurs
 et leurs méthodes. Refusé dans un conteneur (pas de compilation du runtime)."

Object subclass: RuntimeProbe [
  | point filters action id count events |
  State := nil.
  RuntimeProbe class >> sharedVariables [ ^#(#State) ]

  "--- points du runtime : nom, fonction, ses paramètres, champs (nom, expression du dialecte, genre) ;
   un oid est le mot 1 de l'objet (oop-oid)"
  RuntimeProbe class >> pointTable [
    ^#(#(#gcMove 'probe-gc-move!' #(#obj #old)
         #(#(#object 'Memory at: obj + 8' #object) #(#class 'Memory at: (Memory at: obj) + 8' #object)
           #(#bytes '8 * (3 + (Lisp call: ''data-words'' with: (Lisp call: ''oop-fmt'' with: obj) with: (Lisp call: ''oop-size'' with: obj)))' #integer)
           #(#promoted 'obj < (Lisp at: ''nur-lo'') ifTrue: [1] ifFalse: [0]' #boolean)))
       #(#lookupMiss 'probe-lookup-miss!' #(#cls #sel #method)
         #(#(#class 'Memory at: cls + 8' #object) #(#selector 'Memory at: sel + 8' #object)
           #(#found 'method = 0 ifTrue: [0] ifFalse: [1]' #boolean)))
       #(#contextRefused 'probe-context-refused!' #(#ctx #meta)
         #(#(#method '(Memory at: ctx) = (Lisp at: ''cls-context'') ifTrue: [Memory at: (Lisp call: ''oop-at'' with: ctx with: 3) + 8] ifFalse: [0]' #object)
           #(#reason 'Lisp call: ''probe-refusal'' with: ctx with: meta' #reason) #(#size 'meta >> 8' #integer))))
  ]
  "raisons d'un contexte non recyclé, dans l'ordre des codes de probe-refusal"
  RuntimeProbe class >> reasons [ ^#(#escaped #stepping #notContext #old #tooBig) ]
  RuntimeProbe class >> points [ ^self pointTable collect: [:p | p first] ]
  RuntimeProbe class >> descriptionOf: aSymbol [
    ^self pointTable detect: [:p | p first == aSymbol] ifNone: [self error: 'no runtime probe point ' , aSymbol printString]
  ]
  RuntimeProbe class >> fieldsOf: aSymbol [ ^((self descriptionOf: aSymbol) at: 4) collect: [:f | f first] ]
  RuntimeProbe class >> on: aSymbol [ ^self new setPoint: (self descriptionOf: aSymbol) ]

  "--- état partagé : sondes posées, événements déjà lus, instructions d'origine des entrées des points"
  RuntimeProbe class >> state [
    State isNil ifTrue: [
      State := Dictionary new.
      State at: #probes put: OrderedCollection new; at: #read put: nil; at: #lost put: 0;
        at: #originals put: Dictionary new; at: #nextId put: 1; at: #globals put: Dictionary new].
    ^State
  ]
  RuntimeProbe class >> installed [ ^(self state at: #probes) copy ]
  RuntimeProbe class >> removeAll [ self installed do: [:p | p remove] ]
  "événements écrasés avant d'avoir été lus (tampon plein entre deux lectures)"
  RuntimeProbe class >> lost [ ^self state at: #lost ]

  "--- le tampon du Lisp"
  RuntimeProbe class >> lispGlobal: aString [
    | g |
    g := (self state at: #globals) at: aString ifAbsent: [nil].
    g isNil ifTrue: [
      g := LispEnvironment runtime globalNamed: aString.
      g isNil ifTrue: [^self error: 'runtime without probes'].
      (self state at: #globals) at: aString put: g].
    ^g value
  ]
  RuntimeProbe class >> runtimeCount [ ^self lispGlobal: 'probe-count' ]
  "lit les événements écrits depuis la dernière lecture et les donne à leurs sondes ; rend leur
   nombre. Les mots sont d'abord tous copiés : la lecture alloue, des sondes posées sur la collecte
   écrivent pendant ce temps ; un événement écrasé avant d'être copié est compté comme perdu"
  RuntimeProbe class >> drain [
    | st env count buf cap width first raw after probes n |
    st := self state.
    env := LispEnvironment runtime.
    count := self runtimeCount.
    (st at: #read) isNil ifTrue: [st at: #read put: count].
    buf := self lispGlobal: 'probe-buf'. cap := self lispGlobal: 'probe-cap'. width := self lispGlobal: 'probe-width'.
    first := (st at: #read) max: count - cap.
    raw := (first to: count - 1) asArray collect: [:i | | base |
      base := buf + (i \\ cap * width * 8).
      (0 to: width - 1) asArray collect: [:k | env read: base + (k * 8)]].
    after := self runtimeCount.
    st at: #lost put: (st at: #lost) + (first - (st at: #read)).
    st at: #read put: count.
    probes := Dictionary new.
    (st at: #probes) do: [:p | probes at: p id put: p].
    n := 0.
    raw doWithIndex: [:words :i |
      first + i - 1 < (after - cap)
        ifTrue: [st at: #lost put: (st at: #lost) + 1]
        ifFalse: [(probes at: words first ifAbsent: [nil]) ifNotNil: [:p | p accept: (words copyFrom: 2 to: words size). n := n + 1]]].
    ^n
  ]

  "--- objets désignés par un oid : classes, métaclasses, sélecteurs et méthodes"
  RuntimeProbe class >> objectWithOid: anInteger [
    | index |
    index := self state at: #objects ifAbsent: [nil].
    (index isNil or: [(index includesKey: anInteger) not]) ifTrue: [
      index := self objectIndex.
      self state at: #objects put: index].
    ^index at: anInteger ifAbsent: [nil]
  ]
  RuntimeProbe class >> objectIndex [
    | d |
    d := Dictionary new.
    Metaclass allInstances do: [:meta | | c | c := meta soleInstance.
      {c. c class} do: [:k |
        d at: k identityHash put: k.
        k selectors do: [:s | | m |
          d at: s identityHash put: s.
          m := k compiledMethodAt: s ifAbsent: [nil].
          m isNil ifFalse: [d at: m identityHash put: m]]]].
    ^d
  ]

  "--- une sonde"
  setPoint: aDescription [ point := aDescription. filters := OrderedCollection new. count := 0. events := OrderedCollection new ]
  point [ ^point first ]
  id [ ^id ]
  count [ ^count ]
  "les derniers événements reçus (au plus keep)"
  events [ ^events asArray ]
  keep [ ^1000 ]
  isInstalled [ ^id notNil ]
  field: aSymbol [ ^(point at: 4) detect: [:f | f first == aSymbol] ifNone: [self error: 'no field ' , aSymbol printString , ' at ' , self point printString] ]
  fieldIndex: aSymbol [ ^((point at: 4) collect: [:f | f first]) indexOf: aSymbol ]
  "filtres : champ égal à un objet (son oid), un entier, un booléen ou une raison ; au moins n"
  where: aSymbol is: aValue [ filters add: '(' , ((self field: aSymbol) at: 2) , ') = ' , (self word: aValue for: aSymbol) printString ]
  where: aSymbol atLeast: anInteger [ filters add: '(' , ((self field: aSymbol) at: 2) , ') >= ' , anInteger asInteger printString ]
  word: aValue for: aSymbol [
    | kind |
    kind := (self field: aSymbol) at: 3.
    kind == #object ifTrue: [^aValue identityHash].
    kind == #boolean ifTrue: [^aValue ifTrue: [1] ifFalse: [0]].
    kind == #reason ifTrue: [^self class reasons indexOf: aValue].
    ^aValue asInteger
  ]
  "ce qui est fait de chaque événement, quand l'image le lit"
  do: aBlock [ action := aBlock ]
  accept: words [
    | e |
    e := RuntimeProbeEvent probe: self words: words.
    count := count + 1.
    events add: e.
    events size > self keep ifTrue: [events removeFirst].
    action isNil ifFalse: [action value: e]
  ]
  "code de la sonde dans le point (une instruction du dialecte) : les filtres, puis l'écriture d'un
   événement"
  probeCode [
    | record |
    record := WriteStream on: String new.
    record nextPutAll: 'Lisp call: ''probe-record!'' with: '; print: id.
    1 to: 4 do: [:i | record nextPutAll: ' with: ('; nextPutAll: (i <= (point at: 4) size ifTrue: [((point at: 4) at: i) at: 2] ifFalse: ['0']); nextPut: $)].
    ^filters reverse inject: record contents into: [:code :f | '(' , f , ') ifTrue: [' , code , ']']
  ]

  "--- pose et retrait"
  install [
    | st |
    self isInstalled ifTrue: [^self].
    st := self class state.
    self class drain.
    id := st at: #nextId. st at: #nextId put: id + 1.
    (st at: #probes) add: self.
    [self class compilePoint: self point] ifCurtailed: [(st at: #probes) remove: self. id := nil]
  ]
  remove [
    | st |
    self isInstalled ifFalse: [^self].
    st := self class state.
    self class drain.
    (st at: #probes) remove: self.
    id := nil.
    self class compilePoint: self point
  ]
  "pose la sonde le temps de aBlock, lit ce qu'elle a vu ; rend ses événements"
  during: aBlock [
    self install.
    [aBlock value] ensure: [self remove].
    ^self events
  ]

  "module du dialecte qui sert un point : une fonction aux paramètres du point, le code des sondes
   posées sur lui ; nil s'il n'en a plus"
  RuntimeProbe class >> moduleNameOf: aSymbol [ ^'SysProbe' , (String with: aSymbol first asUppercase) , (aSymbol copyFrom: 2 to: aSymbol size) ]
  RuntimeProbe class >> selectorOf: aSymbol [ ^((self descriptionOf: aSymbol) at: 3) inject: '' into: [:a :p | a , p , ':'] ]
  RuntimeProbe class >> sourceOfPoint: aSymbol [
    | d probes m s |
    d := self descriptionOf: aSymbol.
    probes := (self state at: #probes) select: [:p | p point == aSymbol].
    probes isEmpty ifTrue: [^nil].
    m := self moduleNameOf: aSymbol.
    s := WriteStream on: String new.
    s nextPutAll: 'SysModule subclass: '; nextPutAll: m; nextPutAll: ' ['; nl; nextPutAll: '  '; nextPutAll: m; nextPutAll: ' class >>'.
    (d at: 3) do: [:p | s space; nextPutAll: p; nextPutAll: ': '; nextPutAll: p].
    s nextPutAll: ' ['; nl.
    probes do: [:p | s nextPutAll: '    '; nextPutAll: p probeCode; nextPut: $.; nl].
    s nextPutAll: '    ^0'; nl; nextPutAll: '  ]'; nl; nextPut: $].
    ^s contents
  ]
  "l'entrée du point devient un saut vers le module compilé, ou reprend son instruction d'origine
   quand il n'a plus de sonde (même code, mêmes comptes d'instructions)"
  RuntimeProbe class >> compilePoint: aSymbol [
    | env m entry src u |
    env := LispEnvironment runtime.
    m := env functionNamed: ((self descriptionOf: aSymbol) at: 2).
    m isNil ifTrue: [^self error: 'runtime without probes'].
    entry := m entry.
    (self state at: #originals) at: aSymbol ifAbsent: [(self state at: #originals) at: aSymbol put: (env instructionAt: entry)].
    src := self sourceOfPoint: aSymbol.
    src isNil ifTrue: [^env instructionAt: entry put: ((self state at: #originals) at: aSymbol)].
    u := SysCompiler new load: src named: 'sonde ' , aSymbol.
    env instructionAt: entry put: {SysCompiler opcodes at: #jump. u entryOf: (self moduleNameOf: aSymbol) , '>>' , (self selectorOf: aSymbol). 0}
  ]
  printOn: aStream [
    aStream nextPutAll: 'RuntimeProbe '; print: self point.
    filters do: [:f | aStream nextPutAll: ' '; nextPutAll: f].
    aStream nextPutAll: (self isInstalled ifTrue: [' (posée, '] ifFalse: [' (']); print: count; nextPutAll: ' événements)'
  ]
]

"Un événement lu : ses champs par nom (mots), objectAt: pour un champ #object, reason"
Object subclass: RuntimeProbeEvent [
  | probe words |
  RuntimeProbeEvent class >> probe: aProbe words: anArray [ ^self new setProbe: aProbe words: anArray ]
  setProbe: p words: a [ probe := p. words := a ]
  runtimeProbe [ ^probe ]
  words [ ^words ]
  at: aSymbol [
    | i kind w |
    i := probe fieldIndex: aSymbol.
    i = 0 ifTrue: [^self error: 'no field ' , aSymbol printString].
    w := words at: i.
    kind := (probe field: aSymbol) at: 3.
    kind == #boolean ifTrue: [^w = 1].
    kind == #reason ifTrue: [^RuntimeProbe reasons at: w ifAbsent: [w]].
    ^w
  ]
  objectAt: aSymbol [ ^RuntimeProbe objectWithOid: (self at: aSymbol) ]
  printOn: aStream [
    aStream nextPutAll: 'RuntimeProbeEvent '; print: probe point.
    (RuntimeProbe fieldsOf: probe point) do: [:f | aStream nextPutAll: ' '; nextPutAll: f; nextPutAll: '='; print: (self at: f)]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Dictionary LispEnvironment Metaclass Object OrderedCollection String SysCompiler WriteStream"
