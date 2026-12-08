"Interface des conteneurs (mondes Smalltalk isolés, 99-world.st) : WorldSession (un conteneur de
 la session : nom, base, journal des évaluations, valeurs gardées, verrou), WorldEnvironment (miroirs
 de ses classes et méthodes par des évaluations dans le monde : Browser openIn:on:), WorldInspector
 (inspection d'un objet du monde par un chemin d'expressions), WorldTool (outil « Conteneurs » du
 bureau : création, état, limites, évaluation, valeurs, erreurs avec leur pile, navigateur, remise à
 zéro). Tout passe par des copies de données : aucun objet du monde n'arrive dans l'hôte. Une
 évaluation tourne par tranches (SliceBudget instructions de la VM à la priorité 5, ≈ 100 ms, proportionnel au
 poids de la priorité du conteneur ; Processor yield entre deux, au plus MaxMs ms par lancement ou
 reprise, puis suspendue : reprendre) ; la limite de temps du conteneur porte sur toute
 l'évaluation, reprises comprises (atteinte : l'évaluation ne se reprend plus) ; une nouvelle évaluation (ou une requête des outils) abandonne
 l'évaluation suspendue. Pas de pas à pas dans un monde (la pile d'une erreur est relevée dans le
 monde par Exception>>debugFrames, quand le noyau du monde l'a)."

"--- résultat d'une évaluation dans un conteneur"
Object subclass: WorldResult [
  | code ok suspended text className index output frames |
  WorldResult class >> code: aString [ ^self new setCode: aString ]
  setCode: aString [ code := aString. ok := false. suspended := false. text := ''. output := ''. frames := #() ]
  code [ ^code ]
  isOk [ ^ok ]
  isSuspended [ ^suspended ]
  isError [ ^ok not and: [suspended not] ]
  "printString de la valeur, ou message de l'erreur"
  text [ ^text ]
  className [ ^className ]
  "rang de la valeur gardée dans le monde (WorldToolValues), nil si non gardée"
  index [ ^index ]
  output [ ^output ]
  output: aString [ output := aString ifNil: [''] ]
  "pile de l'erreur (textes des cadres, du plus interne au plus externe)"
  frames [ ^frames ]
  value: aString class: aName index: n [ ok := true. text := aString. className := aName. index := n ]
  error: aString class: aName frames: anArray [ ok := false. text := aString ifNil: ['?']. className := aName. frames := anArray ifNil: [#()] ]
  suspended: aString [ suspended := true. text := aString ]
  summary [
    ok ifTrue: [^'=> ' , text].
    suspended ifTrue: [^'… suspendu (' , text , ') : c pour continuer'].
    ^'Erreur : ' , text
  ]
  "compte rendu d'une erreur : message, classe, pile"
  reportText [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: String new.
    s nextPutAll: 'Code : '; nextPutAll: (code ifNil: ['']); nextPutAll: nl; nextPutAll: nl.
    s nextPutAll: self summary; nextPutAll: nl.
    className isNil ifFalse: [s nextPutAll: 'Classe : '; nextPutAll: className; nextPutAll: nl].
    output isEmpty ifFalse: [s nextPutAll: nl; nextPutAll: 'Sortie :'; nextPutAll: nl; nextPutAll: output; nextPutAll: nl].
    frames isEmpty
      ifTrue: [self isError ifTrue: [s nextPutAll: nl; nextPutAll: '(pile non disponible dans ce conteneur)'; nextPutAll: nl]]
      ifFalse: [
        s nextPutAll: nl; nextPutAll: 'Pile :'; nextPutAll: nl.
        frames doWithIndex: [:f :i | s nextPutAll: '#'; print: i - 1; nextPutAll: ' '; nextPutAll: f; nextPutAll: nl]].
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'WorldResult('; nextPutAll: self summary; nextPutAll: ')' ]
]

"--- un conteneur de la session"
Object subclass: WorldSession [
  | name world base lock log lastResult evaluations elapsed |
  Sessions := nil.
  Counter := 0.
  "instructions de la VM par tranche à la priorité 5 (≈ 100 ms) : le conteneur tourne dans un
   autre fil ; entre deux tranches l'hôte reprend la main (temps maximal, limite de temps,
   interruption) ; des tranches plus petites (300 000 avant) coûtaient à l'hôte autant
   d'instructions qu'au conteneur"
  SliceBudget := 10000000.
  MaxMs := 30000.
  LogLimit := 200.
  WorldSession class >> all [ ^Sessions ifNil: [Sessions := OrderedCollection new] ]
  WorldSession class >> named: aString [ ^self all detect: [:s | s name = aString] ifNone: [nil] ]
  WorldSession class >> nextName [ Counter := Counter + 1. ^'conteneur ' , Counter printString ]
  "bytecodes par tranche, durée maximale d'une évaluation avant suspension (ms)"
  WorldSession class >> sliceBudget [ ^SliceBudget ]
  WorldSession class >> sliceBudget: n [ SliceBudget := n ]
  WorldSession class >> maxMs [ ^MaxMs ]
  WorldSession class >> maxMs: n [ MaxMs := n ]
  WorldSession class >> defaultSize [ ^16777216 ]
  WorldSession class >> defaultLimits [ ^'lisp=16777216 temps=0 sortie=1048576 réponse=0 source=0 scellé=non vms=32' ]
  "bases : clone (copie de la session), modele (modèle propre fait à la fin du noyau), bac (noyau
   réduit du bac à sable des plans, démarré à vide, plus la réflexion pour le navigateur)"
  WorldSession class >> baseNames [ ^#('clone' 'modele' 'bac') ]
  WorldSession class >> sandboxFiles [ ^OutlineSandbox kernelFiles , #('82-reflect.st') ]
  WorldSession class >> newWorld: aBase size: bytes [
    aBase = 'clone' ifTrue: [^World new: bytes].
    aBase = 'modele' ifTrue: [^World fromTemplate: bytes].
    aBase = 'bac' ifTrue: [^World bootFrom: self sandboxFiles size: bytes].
    ^WorldError signal: 'base inconnue : ' , aBase , ' (clone, modele, bac)'
  ]
  WorldSession class >> create: aBase size: bytes [ ^self create: aBase size: bytes named: self nextName ]
  WorldSession class >> create: aBase size: bytes named: aName [
    | b |
    b := aBase asString trimSeparators.
    ^self adopt: (self newWorld: b size: bytes) named: aName base: b
  ]
  "un monde déjà créé (World new:…) devient un conteneur de la session"
  WorldSession class >> adopt: aWorld named: aName base: aString [
    | s |
    s := self new setWorld: aWorld name: aName base: aString.
    self all add: s.
    ^s
  ]
  setWorld: aWorld name: aName base: aString [
    world := aWorld. name := aName. base := aString.
    lock := Semaphore forMutualExclusion.
    log := OrderedCollection new.
    evaluations := 0.
    elapsed := 0
  ]
  "instructions par tranche : SliceBudget à la priorité 5, proportionnel au poids (le conteneur
   est en pause entre deux tranches : sans cela, deux conteneurs repris au même rythme auraient la
   même part quelles que soient leurs priorités)"
  sliceBudget [ ^SliceBudget * world weight // 16 max: 1000 ]
  "temps passé (ms) dans l'évaluation en cours, reprises comprises"
  elapsed [ ^elapsed ]
  "limite de temps de l'évaluation atteinte (elle ne se reprend plus)"
  isOutOfTime [ ^world timeLimit > 0 and: [elapsed >= world timeLimit] ]
  "une tranche : la limite de temps du conteneur ramenée à ce qui reste à l'évaluation"
  timed: aBlock [
    | limit t0 |
    limit := world timeLimit.
    limit > 0 ifTrue: [world timeLimit: (limit - elapsed max: 1)].
    t0 := Delay millisecondClock.
    ^[aBlock value: self sliceBudget] ensure: [
      elapsed := elapsed + (Delay millisecondClock - t0).
      world timeLimit: limit]
  ]
  name [ ^name ]
  world [ ^world ]
  base [ ^base ]
  log [ ^log ]
  lastResult [ ^lastResult ]
  evaluations [ ^evaluations ]
  state [ ^world state ]
  isDead [ ^world isDead ]
  isSealed [ ^world isSealed ]
  "retiré du registre et détruit : sa VM s'arrête et sa mémoire est rendue (une évaluation en cours
   finit par « conteneur mort »)"
  forget [
    WorldSession all remove: self ifAbsent: [nil].
    world isAlive ifTrue: [world kill]
  ]
  baseLabel [
    base = 'clone' ifTrue: [^'copie de la session'].
    base = 'modele' ifTrue: [^'modèle propre'].
    base = 'bac' ifTrue: [^'noyau réduit'].
    ^base
  ]
  label [
    ^name , '  ' , self state , (self isSealed ifTrue: [' · scellé'] ifFalse: ['']) ,
      (self priority = 5 ifTrue: [''] ifFalse: [' · priorité ' , self priority printString])
  ]
  "part du processeur parmi les conteneurs (1 à 9, 5 par défaut ; poids 2^(p-1))"
  priority [ ^world isAlive ifTrue: [world priority] ifFalse: [5] ]
  printOn: aStream [ aStream nextPutAll: 'WorldSession('; nextPutAll: name; nextPutAll: ')' ]

  "--- limites : texte `clé=valeur …` (lisp temps sortie réponse source scellé ; 0 = aucune ;
   temps = toute une évaluation, reprises comprises), priorité (1 à 9) et vms (VM dans sa
   descendance ; - = pas de limite)"
  limitsString [
    ^'lisp=' , world lispQuota printString , ' temps=' , world timeLimit printString ,
      ' sortie=' , world outputLimit printString , ' réponse=' , world resultLimit printString ,
      ' source=' , world sourceLimit printString , ' scellé=' , (world isSealed ifTrue: ['oui'] ifFalse: ['non']) ,
      ' priorité=' , self priority printString ,
      ' vms=' , (world maxVms isNil ifTrue: ['-'] ifFalse: [world maxVms printString])
  ]
  limitKey: k [
    (k = 'lisp' or: [k = 'memoire' or: [k = 'mémoire']]) ifTrue: [^1].
    k = 'sortie' ifTrue: [^2].
    (k = 'réponse' or: [k = 'reponse']) ifTrue: [^3].
    k = 'temps' ifTrue: [^4].
    k = 'source' ifTrue: [^5].
    (k = 'scellé' or: [k = 'scelle']) ifTrue: [^6].
    (k = 'priorité' or: [k = 'priorite']) ifTrue: [^7].
    k = 'vms' ifTrue: [^8].
    ^nil
  ]
  "applique les limites ; nil si tout va bien, sinon le message (rien n'est changé)"
  applyLimits: aString [
    | pairs err |
    pairs := OrderedCollection new.
    err := nil.
    ((aString splitOn: $ ) reject: [:w | w isEmpty]) do: [:w | | i k v key |
      i := w indexOf: $=.
      i = 0
        ifTrue: [err isNil ifTrue: [err := 'clé=valeur attendu : ' , w]]
        ifFalse: [
          k := w copyFrom: 1 to: i - 1.
          v := w copyFrom: i + 1 to: w size.
          key := self limitKey: k.
          key isNil
            ifTrue: [err isNil ifTrue: [err := 'limite inconnue : ' , k]]
            ifFalse: [
              key = 6
                ifTrue: [v := (v = 'oui' or: [v = 'true' or: [v = '1']]) ifTrue: [true] ifFalse: [
                  (v = 'non' or: [v = 'false' or: [v = '0']]) ifTrue: [false] ifFalse: [nil]]]
                ifFalse: [
                  "vms=- : pas de limite (vms=0 : aucune VM dans le conteneur)"
                  (key = 8 and: [v = '-']) ifTrue: [v := #none] ifFalse: [v := v asNumber].
                  (v notNil and: [v ~~ #none and: [v < 0]]) ifTrue: [v := nil].
                  (key = 7 and: [v notNil and: [v ~~ #none and: [(v between: 1 and: 9) not]]]) ifTrue: [v := nil].
                  (key ~= 8 and: [v == #none]) ifTrue: [v := nil]].
              v isNil
                ifTrue: [err isNil ifTrue: [err := 'valeur invalide : ' , w]]
                ifFalse: [pairs add: key -> v]]]].
    err isNil ifFalse: [^err].
    pairs do: [:p |
      p key = 1 ifTrue: [world lispQuota: p value].
      p key = 2 ifTrue: [world outputLimit: p value].
      p key = 3 ifTrue: [world resultLimit: p value].
      p key = 4 ifTrue: [world timeLimit: p value].
      p key = 5 ifTrue: [world sourceLimit: p value].
      p key = 7 ifTrue: [world priority: p value].
      p key = 8 ifTrue: [world maxVms: (p value == #none ifTrue: [nil] ifFalse: [p value])].
      "un conteneur scellé le reste : le desceller = le remettre à neuf sans scellé (état perdu)"
      p key = 6 ifTrue: [
        (p value not and: [world isSealed])
          ifTrue: [world resetUnsealed. self note: 'descellé : remis à neuf']
          ifFalse: [world sealed: p value]]].
    ^nil
  ]

  "--- état"
  infoText [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: String new.
    s nextPutAll: name; nextPutAll: ' · '; nextPutAll: self baseLabel; nextPutAll: ' · '; nextPutAll: self state.
    s nextPutAll: ' · tas '; print: world size // 1024; nextPutAll: ' Ko ×2 · mémoire Lisp '; print: world lispUsed // 1024; nextPutAll: ' Ko'.
    s nextPutAll: nl; nextPutAll: 'limites : '; nextPutAll: self limitsString.
    s nextPutAll: nl; nextPutAll: 'priorité '; print: self priority; nextPutAll: ' (part ×'; print: world weight; nextPutAll: '/16 de la priorité 5)'.
    s nextPutAll: nl; print: evaluations; nextPutAll: ' évaluation(s)'.
    world isSuspended ifTrue: [s nextPutAll: ' · suspendu ('; print: world suspendReason; nextPutAll: ')'].
    (world isSuspended and: [world timeLimit > 0]) ifTrue: [
      s nextPutAll: ' · '; print: elapsed; nextPutAll: ' ms sur '; print: world timeLimit].
    world outputTruncated ifTrue: [s nextPutAll: ' · sortie tronquée'].
    world isDead ifTrue: [s nextPutAll: ' · mort : '; nextPutAll: (world deathReason ifNil: ['?'])].
    (world isDead and: [world deathDetail notNil]) ifTrue: [s nextPutAll: nl; nextPutAll: world deathDetail].
    "vats : ce que le lien porte (seulement s'il sert)"
    world channel connectionOrNil isNil ifFalse: [| c |
      c := world channel connectionOrNil.
      s nextPutAll: nl; nextPutAll: 'vats : '; print: c exportCount; nextPutAll: ' exporté(s) · ';
        print: c importCount; nextPutAll: ' importé(s) · '; print: c pendingQuestions; nextPutAll: ' question(s) en attente · ';
        print: c answerCount; nextPutAll: ' réponse(s) gardée(s) · '; print: c relayedCount; nextPutAll: ' relayé(s)'.
      c isGone ifTrue: [s nextPutAll: ' · lien mort'].
      c lastError isNil ifFalse: [s nextPutAll: ' · erreur : '; nextPutAll: c lastError]].
    ^s contents
  ]
  logText [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: String new.
    log do: [:e | s nextPutAll: e; nextPutAll: nl].
    ^s contents
  ]
  note: aString [
    log add: aString.
    [log size > LogLimit] whileTrue: [log removeFirst]
  ]
  firstLineOf: aString [ | ls | ls := aString splitLines. ^ls isEmpty ifTrue: [''] ifFalse: [ls first] ]
  noteResult: r [
    | out |
    lastResult := r.
    self note: '» ' , (self firstLineOf: (r code ifNil: [''])).
    out := r output.
    (out notEmpty and: [out last value = 10]) ifTrue: [out := out copyFrom: 1 to: out size - 1].
    out isEmpty ifFalse: [out splitLines do: [:l | self note: '  ' , l]].
    self note: r summary
  ]

  "--- évaluation"
  "code évalué dans le monde : valeur gardée (sauf monde scellé) et décrite, ou erreur avec sa pile"
  guestFor: code [
    | nl |
    nl := String with: (Character value: 10).
    ^'| wtVal wtErr wtIdx wtPr |' , nl ,
      'wtPr := [:x | | s | s := [x printString] on: Error do: [:e | ''an object'']. s size > 100000 ifTrue: [(s copyFrom: 1 to: 100000) , ''…''] ifFalse: [s]].' , nl ,
      'wtVal := [[' , nl , code , nl , '] value] on: Error do: [:e | | fr |' , nl ,
      '  fr := [(e respondsTo: #debugFrames) ifTrue: [(e debugFrames collect: [:c | [c label , '' ligne '' , c currentLine printString] on: Error do: [:x | ''?'']]) asArray] ifFalse: [#()]] on: Error do: [:x | #()].' , nl ,
      '  wtErr := {[e messageText ifNil: [e class name asString]] on: Error do: [:x | ''?'']. e class name asString. fr}. nil].' , nl ,
      (world isSealed ifTrue: [''] ifFalse: [
        'wtErr isNil ifTrue: [wtIdx := [| t | t := Smalltalk at: #WorldToolValues ifAbsent: [nil]. t isNil ifTrue: [t := OrderedCollection new. Smalltalk at: #WorldToolValues put: t]. t add: wtVal. t size] on: Error do: [:x | nil]].' , nl]) ,
      'wtErr isNil ifTrue: [{''ok''. wtPr value: wtVal. wtVal class name asString. wtIdx}] ifFalse: [{''error''. wtErr at: 1. wtErr at: 2. wtErr at: 3}]'
  ]
  "expression qui désigne la valeur gardée de rang n"
  valueExpression: n [ ^'((Smalltalk at: #WorldToolValues) at: ' , n printString , ')' ]
  "première tranche par firstBlock (bloc qui reçoit le budget de la tranche), puis reprises
   (Processor yield entre deux) tant que le monde est
   suspendu par le budget, au plus MaxMs ms ; #(valeur échec suspendu)"
  slices: firstBlock [
    | r failure start |
    failure := nil.
    start := Delay millisecondClock.
    r := [self timed: firstBlock] on: WorldError do: [:e | failure := e messageText. nil].
    [failure isNil and: [world isSuspended and: [world suspendReason == #budget and: [Delay millisecondClock - start <= MaxMs]]]] whileTrue: [
      Processor yield.
      r := [self timed: [:b | world resume: b]] on: WorldError do: [:e | failure := e messageText. nil]].
    ^{r. failure. failure isNil and: [world isSuspended]}
  ]
  resultFrom: triple code: code [
    | res r |
    res := WorldResult code: code.
    res output: world output.
    (triple at: 3) ifTrue: [res suspended: (world suspendReason == #time ifTrue: ['temps'] ifFalse: ['budget']). ^res].
    (triple at: 2) isNil ifFalse: [res error: (triple at: 2) class: nil frames: #(). ^res].
    r := triple at: 1.
    ((r isKindOf: Array) and: [r size = 4]) ifFalse: [res value: (ToolEval print: r max: 100000) class: nil index: nil. ^res].
    (r at: 1) = 'ok'
      ifTrue: [res value: (r at: 2) class: (r at: 3) index: (r at: 4)]
      ifFalse: [res error: (r at: 2) class: (r at: 3) frames: (self userFrames: (r at: 4))].
    ^res
  ]
  "pile de l'erreur dans le code de l'utilisateur : les cadres les plus externes sont ceux de
   guestFor: (4) et de l'enveloppe du monde (envelopeFrames) ; les lignes du code évalué sont
   comptées depuis sa première ligne (3 lignes de guestFor: et envelopeLines avant lui), « code » à
   la place de UndefinedObject>>doit"
  userFrames: anArray [
    | fs k |
    k := 4 + world envelopeFrames.
    fs := anArray size > k ifTrue: [anArray copyFrom: 1 to: anArray size - k] ifFalse: [anArray].
    ^fs collect: [:f | self userLine: f]
  ]
  userLine: aFrame [
    | key i n |
    key := 'UndefinedObject>>doit ligne '.
    i := aFrame indexOfSubstring: key.
    i = 0 ifTrue: [^aFrame].
    n := (aFrame copyFrom: i + key size to: aFrame size) asNumber.
    n isNil ifTrue: [^aFrame].
    ^(aFrame copyFrom: 1 to: i - 1) , 'code ligne ' , (n - 3 - world envelopeLines max: 1) printString
  ]
  "évalue code dans le monde (WorldResult, aussi noté dans le journal)"
  run: code [
    | r |
    r := lock critical: [
      world isDead
        ifTrue: [(WorldResult code: code) error: 'conteneur mort : ' , (world deathReason ifNil: ['?']) class: nil frames: #(); yourself]
        ifFalse: [
          evaluations := evaluations + 1.
          elapsed := 0.
          self resultFrom: (self slices: [:b | world evaluate: (self guestFor: code) budget: b]) code: code]].
    self noteResult: r.
    ^r
  ]
  "continue l'évaluation suspendue"
  resume [
    | r |
    world isSuspended ifFalse: [^WorldError signal: 'aucune évaluation suspendue'].
    r := lock critical: [| code |
      code := lastResult isNil ifTrue: [''] ifFalse: [lastResult code].
      self isOutOfTime
        ifTrue: [(WorldResult code: code) error: 'temps dépassé : limite de ' , world timeLimit printString , ' ms pour l''évaluation (reprises comprises)' class: nil frames: #(); yourself]
        ifFalse: [self resultFrom: (self slices: [:b | world resume: b]) code: code]].
    self noteResult: r.
    ^r
  ]
  "requête des outils (navigateur, inspecteur) : valeur copiée, ou WorldError"
  query: code [
    | t |
    t := lock critical: [elapsed := 0. self slices: [:b | world evaluate: code budget: b]].
    (t at: 2) isNil ifFalse: [^WorldError signal: (t at: 2)].
    (t at: 3) ifTrue: [^WorldError signal: 'requête trop longue (conteneur suspendu)'].
    ^t at: 1
  ]
  "remis à zéro depuis sa base (mêmes blocs, limites gardées) ; valeurs gardées perdues"
  reset [
    lock critical: [
      base = 'clone' ifTrue: [world resetFrom: nil].
      base = 'modele' ifTrue: [world resetFromTemplate].
      base = 'bac' ifTrue: [world rebootFrom: WorldSession sandboxFiles].
      world output].
    lastResult := nil.
    self note: '— remis à zéro (' , self baseLabel , ') —'
  ]
  "charge un texte source (classes GNU, extend, Eval) ; nil si tout va bien, sinon le message"
  load: aString [
    | err |
    err := nil.
    lock critical: [[world load: aString] on: WorldError do: [:e | err := e messageText]].
    self note: (err isNil ifTrue: ['— source chargée —'] ifFalse: ['— chargement : ' , err , ' —']).
    ^err
  ]
]

"--- miroirs d'un conteneur (Browser openIn:on:) : chaque information est demandée au monde"
Environment subclass: WorldEnvironment [
  | session order supers infos cats |
  WorldEnvironment class >> on: aSession [ ^self new setSession: aSession ]
  setSession: aSession [ session := aSession. infos := Dictionary new ]
  session [ ^session ]
  name [ ^session name ]
  isLive [ ^false ]
  query: code [ ^session query: code ]
  "oublie ce qui a été lu (classes, informations par classe)"
  refresh [ order := nil. supers := nil. infos := Dictionary new. cats := nil ]
  "catégories du monde, lues en une requête (lecture seule ; aucune si le monde n'en a pas)"
  organization [
    | o |
    cats isNil ifTrue: [
      cats := self query: '(Smalltalk includesKey: #SystemOrganization) ifFalse: [#()] ifTrue: [SystemOrganization categories asArray collect: [:c | {c name. c classNames asArray}]]'].
    o := SystemOrganizer new environment: self; yourself.
    cats do: [:r | o addCategory: (r at: 1). (r at: 2) do: [:n | o classify: n under: (r at: 1)]].
    ^o
  ]
  loadClasses [
    | rows |
    rows := self query: '(Smalltalk respondsTo: #allClasses) ifFalse: [nil] ifTrue: [Smalltalk allClasses asArray collect: [:c | {c name asString. c superclass isNil ifTrue: [nil] ifFalse: [c superclass name asString]}]]'.
    rows isNil ifTrue: [^WorldError signal: 'pas de réflexion dans ce conteneur (Smalltalk allClasses)'].
    order := rows collect: [:r | r at: 1].
    supers := Dictionary new.
    rows do: [:r | supers at: (r at: 1) put: (r at: 2)]
  ]
  ensure [ order isNil ifTrue: [self loadClasses] ]
  classNames [ self ensure. ^order ]
  classes [ self ensure. ^order collect: [:n | self mirrorNamed: n meta: false] ]
  classNamed: aString [
    self ensure.
    (supers includesKey: aString asString) ifFalse: [^nil].
    ^self mirrorNamed: aString asString meta: false
  ]
  superNameOf: aName [ self ensure. ^supers at: aName ifAbsent: [nil] ]
  mirrorNamed: aName meta: aBoolean [ ^WorldClassMirror new setEnvironment: self name: aName meta: aBoolean ]
  classExpression: aName [ ^'(Smalltalk at: ' , aName quotedLiteral , ')' ]
  "#(ivars toutes-ivars cvars sélecteurs ivars-classe toutes-ivars-classe sélecteurs-classe sous-classes)"
  infoOf: aName [ ^infos at: aName ifAbsent: [infos at: aName put: (self query: (self infoQuery: aName))] ]
  forgetInfo: aName [ infos removeKey: aName ifAbsent: [nil] ]
  infoQuery: aName [
    ^'| c m s | c := ' , (self classExpression: aName) , '. m := c class. s := [:x | x asArray collect: [:y | y asString]].' ,
      ' {s value: c instVarNames. s value: c allInstVarNames. s value: c classVarNames. c selectors asArray. s value: m instVarNames. s value: m allInstVarNames. m selectors asArray. s value: (c subclasses collect: [:k | k name])}'
  ]
  methodsFrom: rows [
    ^rows collect: [:r | WorldMethodMirror new setEnvironment: self class: (self mirrorNamed: (r at: 1) meta: (r at: 2)) selector: (r at: 3)]
  ]
  methodQuery: aSelector [ ^'(Smalltalk ' , aSelector , ') asArray collect: [:m | {m methodClass instanceClass name asString. m methodClass isMeta. m selector}]' ]
  implementorsOf: aSymbol [ ^self methodsFrom: (self query: (self methodQuery: 'implementorsOf: ' , aSymbol asSymbol symbolLiteral)) ]
  sendersOf: aSymbol [ ^self methodsFrom: (self query: (self methodQuery: 'sendersOf: ' , aSymbol asSymbol symbolLiteral)) ]
]

ClassMirror subclass: WorldClassMirror [
  | className meta |
  setEnvironment: anEnvironment name: aName meta: aBoolean [ environment := anEnvironment. className := aName. meta := aBoolean ]
  className [ ^className ]
  info [ ^environment infoOf: className ]
  name [ ^meta ifTrue: [className , ' class'] ifFalse: [className] ]
  isMeta [ ^meta ]
  instanceSide [ ^environment mirrorNamed: className meta: false ]
  classSide [ ^environment mirrorNamed: className meta: true ]
  superclass [
    | s |
    s := environment superNameOf: className.
    ^s isNil ifTrue: [nil] ifFalse: [environment mirrorNamed: s meta: meta]
  ]
  subclasses [ meta ifTrue: [^#()]. ^(self info at: 8) collect: [:n | environment mirrorNamed: n meta: false] ]
  instVarNames [ ^self info at: (meta ifTrue: [5] ifFalse: [1]) ]
  allInstVarNames [ ^self info at: (meta ifTrue: [6] ifFalse: [2]) ]
  classVarNames [ ^self info at: 3 ]
  category [ ^(environment organization categoryOfClassNamed: className) ifNotNil: [:k | k name] ]
  selectors [ ^(self info at: (meta ifTrue: [7] ifFalse: [4])) asArray sort; yourself ]
  includesSelector: aSymbol [ ^(self info at: (meta ifTrue: [7] ifFalse: [4])) includes: aSymbol asSymbol ]
  "expression qui désigne la classe dans le monde"
  expression [ ^meta ifTrue: [(environment classExpression: className) , ' class'] ifFalse: [environment classExpression: className] ]
  methodAt: aSymbol [
    (self includesSelector: aSymbol) ifFalse: [^nil].
    ^WorldMethodMirror new setEnvironment: environment class: self selector: aSymbol asSymbol
  ]
  sourceAt: aSymbol [
    (self includesSelector: aSymbol) ifFalse: [^nil].
    ^environment query: self expression , ' sourceCodeAt: ' , aSymbol asSymbol symbolLiteral
  ]
  methodSourcesDo: aBlock [
    (environment query: '| c | c := ' , self expression , '. c selectors asArray collect: [:s | {s. c sourceCodeAt: s}]')
      do: [:r | aBlock value: (r at: 1) value: (r at: 2)]
  ]
  sourceOf: aSymbol ifAbsent: aBlock [ (self includesSelector: aSymbol) ifFalse: [^aBlock value]. ^self sourceAt: aSymbol ]
  compile: aString ifFail: failBlock [
    | r err |
    err := nil.
    environment session isSealed
      ifTrue: [err := CompileError new line: 0; messageText: 'conteneur scellé : compilation refusée'; yourself]
      ifFalse: [
        r := environment query: '| err m | m := ' , self expression , ' compile: ' , aString quotedLiteral ,
          ' ifFail: [:e | err := {e line. e messageText}. nil]. err isNil ifTrue: [{true. m selector}] ifFalse: [{false. err at: 1. err at: 2}]'.
        (r at: 1) ifFalse: [err := CompileError new line: (r at: 2); messageText: (r at: 3); yourself]].
    err isNil ifFalse: [^failBlock numArgs = 0 ifTrue: [failBlock value] ifFalse: [failBlock value: err]].
    environment forgetInfo: className.
    environment session note: '— compilé : ' , self name , '>>' , (r at: 2) , ' —'.
    ^self methodAt: (r at: 2)
  ]
  removeSelector: aSymbol [
    environment session isSealed ifTrue: [^WorldError signal: 'conteneur scellé : modification refusée'].
    environment query: self expression , ' removeSelector: ' , aSymbol asSymbol symbolLiteral , '. nil'.
    environment forgetInfo: className.
    environment session note: '— supprimé : ' , self name , '>>' , aSymbol , ' —'
  ]
  fileOutString [ ^environment query: (environment classExpression: className) , ' fileOutString' ]
  "écrit la classe dans Nom.st (répertoire courant du processus de l'hôte) ; renvoie le chemin"
  fileOut [ | p | p := className , '.st'. Fs write: p with: self fileOutString. ^Fs absolute: p ]
  = other [ ^(other isKindOf: WorldClassMirror) and: [environment == other environment and: [className = other className and: [meta == other isMeta]]] ]
  hash [ ^className hash ]
]

MethodMirror subclass: WorldMethodMirror [
  | methodClass selector source |
  setEnvironment: anEnvironment class: aMirror selector: aSymbol [ environment := anEnvironment. methodClass := aMirror. selector := aSymbol ]
  selector [ ^selector ]
  methodClass [ ^methodClass ]
  source [ ^source ifNil: [source := methodClass sourceAt: selector] ]
  numArgs [ ^selector numArgs ]
  sendsSelector: aSymbol [
    ^environment query: '(' , methodClass expression , ' compiledMethodAt: ' , selector symbolLiteral , ') sendsSelector: ' , aSymbol asSymbol symbolLiteral
  ]
  = other [ ^(other isKindOf: WorldMethodMirror) and: [methodClass = other methodClass and: [selector == other selector]] ]
  hash [ ^selector hash ]
]

"--- inspecteur d'un objet du monde : chemin d'expressions (racine = valeur gardée, puis champs)"
Application subclass: WorldInspector [
  | session window fields valueView input path stack description |
  WorldInspector class >> appName [ ^'Inspecteur de conteneur' ]
  WorldInspector class >> appDescription [ ^'objets d''un conteneur, lus par requêtes' ]
  WorldInspector class >> appCategory [ ^'Conteneurs' ]
  WorldInspector class >> defineActions: a [
    super defineActions: a.
    (a name: #diveField label: 'Inspecter le champ' do: [:i | i fields open]) category: 'Objet'.
    ((a name: #back label: 'Revenir' do: [:i | i back]) category: 'Objet'; yourself) enabled: [:i | i window focusView == i fields].
    (a name: #reread label: 'Relire' do: [:i | i show: i path]) category: 'Objet'
  ]
  WorldInspector class >> defineKeys: k [ super defineKeys: k. k bind: 'Left' to: #back. k bind: 'Backspace' to: #back ]
  WorldInspector class >> inspect: anExpression in: aSession on: aDesktop [
    ^self runNew: [:app | app attachTo: aDesktop session: aSession; open: anExpression] in: aDesktop
  ]
  attachTo: aDesktop session: aSession [ self attachTo: aDesktop. session := aSession. stack := OrderedCollection new ]
  window [ ^window ]
  fields [ ^fields ]
  valueView [ ^valueView ]
  input [ ^input ]
  path [ ^path ]
  stack [ ^stack ]
  description [ ^description ]
  open: anExpression [
    | top |
    fields := ListView new.
    fields displayBlock: [:f | f at: 1].
    fields onSelect: [:f | self showField: f].
    fields onOpen: [:f | self dive: f].
    valueView := TextView new.
    valueView readOnly: true.
    input := LineInput new.
    input onAccept: [:src | self evaluate: src].
    top := (SplitView horizontal: {fields. valueView}) weights: #(1 2); yourself.
    window := self open: ((SplitView vertical: {top. input}) weights: #(1 -1); yourself) title: 'Inspecteur (' , session name , ')'.
    window menuBlock: [self contextMenuEntries].
    self show: anExpression.
    window focusView: fields.
    ^self
  ]
  "description : #(classe printString champs nommés #(nom texte) taille-indexée éléments)"
  describeQuery: p [
    ^'| o n names pr | o := ' , p , '. pr := [:x :max | | s | s := [x printString] on: Error do: [:e | ''an object'']. s size > max ifTrue: [(s copyFrom: 1 to: max) , ''…''] ifFalse: [s]].' ,
      ' names := o class allInstVarNames. n := (o isString or: [o isKindOf: Integer]) ifTrue: [0] ifFalse: [o basicSize min: 200].' ,
      ' {o class name asString. pr value: o value: 20000.' ,
      ' (1 to: o instSize) asArray collect: [:i | {i <= names size ifTrue: [(names at: i) asString] ifFalse: [''slot '' , i printString]. pr value: (o instVarAt: i) value: 200}].' ,
      ' (o isString or: [o isKindOf: Integer]) ifTrue: [0] ifFalse: [o basicSize].' ,
      ' (1 to: n) asArray collect: [:i | pr value: (o basicAt: i) value: 200]}'
  ]
  "lignes : #(libellé texte expression-ou-nil)"
  rowsFor: p [
    | r |
    r := OrderedCollection new.
    r add: {'self'. description at: 2. nil}.
    (description at: 3) doWithIndex: [:f :i | r add: {f at: 1. f at: 2. '(' , p , ' instVarAt: ' , i printString , ')'}].
    (description at: 5) doWithIndex: [:t :i | r add: {i printString. t. '(' , p , ' basicAt: ' , i printString , ')'}].
    (description at: 4) > (description at: 5) size ifTrue: [r add: {'…'. ((description at: 4) - (description at: 5) size) printString , ' élément(s) de plus'. nil}].
    ^r asArray
  ]
  show: anExpression [
    | err |
    err := nil.
    description := [session query: (self describeQuery: anExpression)] on: WorldError do: [:e | err := e messageText. nil].
    err isNil ifFalse: [^desktop message: 'Erreur : ' , err].
    path := anExpression.
    fields items: (self rowsFor: anExpression).
    fields selection: 1.
    self showField: fields selectedItem.
    window title: 'Inspecteur (' , session name , ') : ' , (description at: 1).
    desktop invalidate
  ]
  showField: f [ f isNil ifFalse: [valueView text: (f at: 2)] ]
  dive: f [
    | p |
    p := f at: 3.
    p isNil ifTrue: [^self].
    stack add: path.
    self show: p.
    path == p ifFalse: [stack removeLast]
  ]
  back [ stack isEmpty ifFalse: [self show: stack removeLast] ]
  "évalue src dans le monde avec `it` = l'objet inspecté"
  evaluate: src [
    | r |
    r := session run: '[:it | ' , src , '] value: ' , path.
    valueView text: (r output isEmpty ifTrue: [''] ifFalse: [r output]) , r summary.
    r isOk ifTrue: [| i | i := fields selection. fields items: (self rowsFor: path). self show: path. fields selection: i].
    desktop invalidate
  ]
]

"--- outil « Conteneurs »"
View subclass: WorldToolStatus [
  | tool |
  tool: aTool [ tool := aTool ]
  canFocus [ ^false ]
  drawOn: c [
    | t |
    t := self theme.
    c fill: c bounds attr: t status.
    c text: ' ' , tool statusText x: 0 y: 0 width: c width attr: t status
  ]
]

Application subclass: WorldTool [
  | window list info logView input status jobs |
  WorldTool class >> appName [ ^'Conteneurs' ]
  WorldTool class >> appDescription [ ^'mondes Smalltalk isolés : évaluer, inspecter, limites, navigateur' ]
  WorldTool class >> appCategory [ ^'Conteneurs' ]
  WorldTool class >> defineActions: a [
    | act onList |
    super defineActions: a.
    onList := [:t | t window focusView == t list].
    act := [:n :l :blk | ((a name: n label: l do: blk) category: 'Conteneur'; yourself) enabled: onList; yourself].
    act value: #create value: 'Nouveau conteneur…' value: [:t | t create].
    ((a name: #evaluate label: 'Évaluer' do: [:t | t window focusView: t input]) category: 'Conteneur'; yourself) shortcutText: 'Entrée'.
    act value: #resume value: 'Continuer' value: [:t | t resume].
    ((a name: #interrupt label: 'Interrompre' do: [:t | t interrupt]) category: 'Conteneur'; yourself) enabled: [:t | t isRunning].
    act value: #inspectLast value: 'Inspecter la valeur' value: [:t | t inspectLast].
    act value: #inspectExpression value: 'Inspecter une expression…' value: [:t | t inspectExpression].
    act value: #showError value: 'Détails de l''erreur' value: [:t | t showError].
    act value: #browse value: 'Navigateur' value: [:t | t browse].
    act value: #editLimits value: 'Limites…' value: [:t | t editLimits].
    act value: #editPriority value: 'Priorité…' value: [:t | t editPriority].
    act value: #loadFile value: 'Charger un fichier…' value: [:t | t loadFile].
    act value: #reset value: 'Remettre à zéro…' value: [:t | t reset].
    act value: #forget value: 'Détruire…' value: [:t | t forget].
    ((a name: #help label: 'Aide' do: [:t | t showHelp]) category: 'Aide'; yourself) enabled: onList
  ]
  WorldTool class >> defineKeys: k [
    super defineKeys: k.
    #(#('n' #create) #('c' #resume) #('Ctrl-C' #interrupt) #('i' #inspectLast) #('g' #inspectExpression) #('e' #showError)
      #('b' #browse) #('l' #editLimits) #('p' #editPriority) #('f' #loadFile) #('r' #reset) #('d' #forget) #('?' #help))
      do: [:p | k bind: (p at: 1) to: (p at: 2)]
  ]
  WorldTool class >> openIn: aDesktop [ ^self runNew: [:app | app openIn: aDesktop] in: aDesktop ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    | right |
    self attachTo: aDesktop.
    list := ListView new.
    list displayBlock: [:s | ((self isRunning: s) ifTrue: ['⟳ '] ifFalse: ['']) , s label].
    list onSelect: [:s | self showSession].
    list onOpen: [:s | window focusView: input].
    info := TextView new.
    info readOnly: true.
    logView := TextView new.
    logView readOnly: true.
    input := LineInput new.
    input onAccept: [:src | self evaluate: src].
    status := WorldToolStatus new tool: self.
    right := (SplitView vertical: {info. logView. input}) weights: #(-3 1 -1); yourself.
    window := self
      open: ((SplitView vertical: {(SplitView horizontal: {list. right}) weights: #(1 3); yourself. status}) weights: #(1 -1); yourself)
      title: 'Conteneurs'.
    window menuBlock: [self menuEntries].
    window onClose: [:win | self jobs do: [:j | j abort]. jobs := nil].
    window focusView: list.
    self refresh.
    ^self
  ]
  window [ ^window ]
  list [ ^list ]
  info [ ^info ]
  logView [ ^logView ]
  input [ ^input ]
  "une évaluation en cours par conteneur (ils calculent en même temps, chacun dans sa VM)"
  jobs [ ^jobs ifNil: [jobs := IdentityDictionary new] ]
  job [ ^self session isNil ifTrue: [nil] ifFalse: [self jobs at: self session ifAbsent: [nil]] ]
  isRunning: aSession [ | j | j := self jobs at: aSession ifAbsent: [nil]. ^j notNil and: [j isRunning] ]
  "évaluation en cours dans le conteneur choisi"
  isRunning [ ^self session notNil and: [self isRunning: self session] ]
  anyRunning [ ^self jobs anySatisfy: [:j | j isRunning] ]
  "le conteneur choisi, s'il n'évalue rien (ses requêtes attendraient la fin de l'évaluation)"
  needIdle [
    self needSession ifFalse: [^false].
    self isRunning ifTrue: [desktop message: 'Évaluation en cours dans ' , self session name , ' (Ctrl-C l''interrompt)'. ^false].
    ^true
  ]
  session [ ^list selectedItem ]
  refresh [
    | s |
    self closeToolsOfDead.
    s := self session.
    list items: WorldSession all asArray.
    (s notNil and: [WorldSession all includes: s])
      ifTrue: [list selectItem: s]
      ifFalse: [list items isEmpty ifFalse: [list selection: list items size]].
    self showSession
  ]
  showSession [
    | s |
    "libellés de la liste relus : état et évaluation en cours de chaque conteneur"
    list computeLabels.
    s := self session.
    info text: (s isNil ifTrue: ['Aucun conteneur : n pour en créer un'] ifFalse: [s infoText]).
    logView text: (s isNil ifTrue: [''] ifFalse: [s logText]).
    logView row: (logView lines size - 1 max: 0) col: 0.
    desktop invalidate
  ]
  statusText [
    ^(self isRunning ifTrue: ['⟳ évaluation (Ctrl-C) · '] ifFalse: [
        self anyRunning ifTrue: ['⟳ évaluation dans un autre conteneur · '] ifFalse: ['']]) , WorldSession all size printString ,
      ' conteneur(s) · n nouveau · Entrée évaluer · b navigateur · i inspecter · e erreur · ? aide'
  ]
  needSession [
    self session isNil ifTrue: [desktop message: 'Choisir un conteneur (n : nouveau)'. ^false].
    ^true
  ]

  "--- création"
  create [
    desktop prompt: 'Base (clone, modele, bac) :' initial: 'clone' then: [:b |
      desktop prompt: 'Taille du tas (octets par demi-espace) :' initial: WorldSession defaultSize printString then: [:n |
        desktop prompt: 'Limites :' initial: WorldSession defaultLimits then: [:l | self create: b size: n limits: l]]]
  ]
  create: aBase size: aSize limits: aString [
    | s err n |
    n := aSize isString ifTrue: [aSize trimSeparators asNumber] ifFalse: [aSize].
    n isNil ifTrue: [desktop message: 'Taille invalide'. ^nil].
    err := nil.
    s := [WorldSession create: aBase size: n] on: WorldError do: [:e | err := e messageText. nil].
    err isNil ifFalse: [desktop message: 'Erreur : ' , err. ^nil].
    err := s applyLimits: aString.
    list items: WorldSession all asArray.
    list selectItem: s.
    self showSession.
    desktop message: (err isNil ifTrue: ['Créé : ' , s name] ifFalse: ['Créé : ' , s name , ' (limites : ' , err , ')']).
    ^s
  ]

  "--- évaluation (processus à part : l'interface reste libre, Ctrl-C interrompt)"
  evaluate: src [
    | s |
    self needIdle ifFalse: [^nil].
    s := self session.
    self runJob: [s run: src] for: s
  ]
  resume [
    | s |
    self needIdle ifFalse: [^nil].
    s := self session.
    s world isSuspended ifFalse: [^desktop message: 'Aucune évaluation suspendue'].
    self runJob: [s resume] for: s
  ]
  runJob: aBlock for: aSession [
    | j |
    j := ToolJob run: [[aBlock value] on: UserInterrupt do: [:e | nil]] in: desktop then: [:r |
      (j notNil and: [(self jobs at: aSession ifAbsent: [nil]) == j]) ifTrue: [self jobs removeKey: aSession].
      self finished: r in: aSession].
    "un calcul court a pu finir pendant la grâce, avant d'être noté"
    j isRunning ifTrue: [self jobs at: aSession put: j].
    list computeLabels.
    desktop invalidate
  ]
  "fin d'une évaluation (pas forcément celle du conteneur choisi : message préfixé de son nom)"
  finished: r in: aSession [
    | who |
    who := aSession == self session ifTrue: [''] ifFalse: [aSession name , ' : '].
    self closeToolsOfDead.
    r isNil ifTrue: [aSession note: '— interrompu —'. desktop message: who , 'Interrompu'].
    self showSession.
    r isNil ifFalse: [
      r isSuspended ifTrue: [desktop message: who , 'Suspendu : c pour continuer'].
      r isError ifTrue: [desktop message: who , 'Erreur : ' , r text , ' (e : détails)'].
      (r isOk and: [who notEmpty]) ifTrue: [desktop message: who , r summary]]
  ]
  interrupt [ self job isNil ifFalse: [self job interrupt] ]

  "--- autres actions"
  browse [ self needIdle ifTrue: [^Browser openIn: desktop on: (WorldEnvironment on: self session)] ]
  inspectLast [
    | s r |
    self needIdle ifFalse: [^nil].
    s := self session.
    r := s lastResult.
    (r isNil or: [r isOk not]) ifTrue: [^desktop message: 'Pas de valeur à inspecter'].
    r index isNil ifTrue: [^desktop message: 'Valeur non gardée (conteneur scellé)'].
    ^WorldInspector inspect: (s valueExpression: r index) in: s on: desktop
  ]
  "inspecte la valeur d'une expression (évaluée, puis gardée)"
  inspectExpression [
    self needIdle ifTrue: [desktop prompt: 'Inspecter :' initial: 'Smalltalk' then: [:src | self inspectExpression: src]]
  ]
  inspectExpression: src [
    | s r |
    s := self session.
    r := s run: src.
    self showSession.
    r isOk ifFalse: [^desktop message: r summary].
    r index isNil ifTrue: [^desktop message: 'Valeur non gardée (conteneur scellé)'].
    ^WorldInspector inspect: (s valueExpression: r index) in: s on: desktop
  ]
  showError [
    | r |
    self needSession ifFalse: [^nil].
    r := self session lastResult.
    (r isNil or: [r isOk]) ifTrue: [^desktop message: 'Pas d''erreur'].
    ^ResultViewer open: r reportText title: 'Erreur (' , self session name , ')' in: desktop
  ]
  editLimits [
    | s |
    self needSession ifFalse: [^nil].
    s := self session.
    desktop prompt: 'Limites :' initial: s limitsString then: [:l | self setLimits: l]
  ]
  editPriority [
    self needSession ifFalse: [^nil].
    desktop prompt: 'Priorité de ' , self session name , ' (1 à 9, 5 par défaut) :' initial: self session priority printString
      then: [:t | self setPriority: t]
  ]
  setPriority: aString [
    | err |
    err := self session applyLimits: 'priorité=' , aString trimSeparators.
    self refresh.
    desktop message: (err isNil ifTrue: ['Priorité de ' , self session name , ' : ' , self session priority printString] ifFalse: ['Erreur : ' , err])
  ]
  setLimits: aString [
    | err |
    err := self session applyLimits: aString.
    self showSession.
    desktop message: (err isNil ifTrue: ['Limites : ' , self session limitsString] ifFalse: ['Erreur : ' , err])
  ]
  reset [
    self needIdle ifFalse: [^nil].
    desktop confirm: 'Remettre à zéro ' , self session name , ' ?' then: [:ok | ok ifTrue: [self resetNow]]
  ]
  resetNow [
    | err |
    err := nil.
    [self session reset] on: WorldError do: [:e | err := e messageText].
    err isNil ifTrue: [self resetToolsOf: self session].
    self showSession.
    desktop message: (err isNil ifTrue: ['Remis à zéro'] ifFalse: ['Erreur : ' , err])
  ]
  forget [
    self needSession ifFalse: [^nil].
    desktop confirm: 'Détruire ' , self session name , ' ? (son état est perdu)' then: [:ok | ok ifTrue: [self forgetNow]]
  ]
  forgetNow [
    | s n |
    s := self session.
    n := self closeToolsOf: s.
    s forget.
    self refresh.
    desktop message: 'Détruit : ' , s name , (n = 0 ifTrue: [''] ifFalse: [' (' , n printString , ' fenêtre(s) fermée(s))'])
  ]
  "ferme les fenêtres des outils qui travaillent sur ce conteneur (navigateur, inspecteur, listes de
   méthodes) : une fois détruit, chacune de leurs requêtes échouerait (« conteneur mort ») ; rend
   leur nombre"
  closeToolsOf: aSession [
    | ws |
    ws := OrderedCollection new.
    (self toolsOf: aSession) do: [:a | ws addAll: a windows].
    ws do: [:w | desktop forceClose: w].
    ^ws size
  ]
  toolsOf: aSession [ ^desktop applications select: [:a | a ~~ self and: [a usesWorldSession: aSession]] ]
  "conteneurs morts d'eux-mêmes (quota, tas plein, erreur fatale) : leurs outils sont fermés"
  closeToolsOfDead [
    | n |
    n := 0.
    WorldSession all do: [:s | s isDead ifTrue: [n := n + (self closeToolsOf: s)]].
    n > 0 ifTrue: [desktop message: 'Conteneur mort : ' , n printString , ' fenêtre(s) fermée(s)']
  ]
  "après une remise à zéro : les navigateurs relisent les classes (dans leur processus), les
   inspecteurs et listes de méthodes, dont les objets n'existent plus, sont fermés"
  resetToolsOf: aSession [
    (self toolsOf: aSession) do: [:a |
      a refreshesAfterWorldReset
        ifTrue: [a post: [a worldSessionReset]]
        ifFalse: [a windows copy do: [:w | desktop forceClose: w]]]
  ]
  "charge un fichier source dans le conteneur"
  loadFile [ self needIdle ifTrue: [desktop chooseFile: 'Charger dans le conteneur' in: nil filter: '*.st' then: [:p | self loadFile: p]] ]
  loadFile: aPath [
    | src err |
    err := nil.
    src := [Fs read: aPath] on: FileError do: [:e | err := e messageText. nil].
    err isNil ifTrue: [err := self session load: src].
    self showSession.
    desktop message: (err isNil ifTrue: ['Chargé : ' , aPath] ifFalse: ['Erreur : ' , err])
  ]
  helpText [
    ^'Conteneurs : mondes Smalltalk isolés, chacun dans sa propre VM (copies de données seulement)
n nouveau conteneur (base clone / modele / bac, taille, limites)
Entrée (liste) ou clic dans la ligne du bas : évaluer du code dans le conteneur choisi
c continuer une évaluation suspendue · Ctrl-C interrompre l''évaluation en cours
i inspecter la dernière valeur · g inspecter une expression · e détails de la dernière erreur (pile)
b navigateur de classes du conteneur (Ctrl-S compile dans le conteneur, sauf s''il est scellé)
l limites (lisp temps sortie réponse source scellé priorité vms ; 0 = aucune ; temps = toute une
  évaluation, reprises comprises ; vms = VM dans sa descendance, - = pas de limite) · f charger un fichier source
p priorité (1 à 9, 5 par défaut) : part du processeur, ×2 par cran, sans famine
r remettre à zéro depuis sa base · d détruire le conteneur (sa mémoire est rendue)
Une nouvelle évaluation (ou le navigateur, l''inspecteur) abandonne l''évaluation suspendue.'
  ]
  showHelp [ ResultViewer open: self helpText title: 'Aide des conteneurs' in: desktop ]
  menuEntries [ ^self contextMenuEntries ]
]

Eval [
  Application register: WorldTool
]

"--- outils liés à un conteneur (fermés quand il est détruit : WorldTool>>closeToolsOf:)"
Application extend [
  usesWorldSession: aSession [ ^false ]
  "vrai : l'outil se met à jour après une remise à zéro du conteneur (worldSessionReset) ; sinon il est fermé"
  refreshesAfterWorldReset [ ^false ]
]
Browser extend [
  usesWorldSession: aSession [ ^(self environment isKindOf: WorldEnvironment) and: [self environment session == aSession] ]
  refreshesAfterWorldReset [ ^true ]
  worldSessionReset [
    | n m |
    self environment refresh.
    n := current isNil ifTrue: [nil] ifFalse: [current instanceSide name].
    m := n isNil ifTrue: [nil] ifFalse: [self environment classNamed: n].
    "classe disparue avec la remise à zéro : plus de classe choisie (comme après une suppression)"
    m isNil ifTrue: [current := nil. source text: ''].
    self refreshClasses.
    m isNil ifFalse: [self selectClass: m].
    desktop isNil ifFalse: [desktop invalidate]
  ]
]
WorldInspector extend [ usesWorldSession: aSession [ ^session == aSession ] ]
MethodList extend [
  usesWorldSession: aSession [
    list isNil ifTrue: [^false].
    ^list items anySatisfy: [:m | (m isKindOf: WorldMethodMirror) and: [m environment session == aSession]]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Browser Character ClassMirror CompileError Delay Dictionary Environment FileError
  Fs IdentityDictionary LineInput ListView MethodList MethodMirror Object OrderedCollection OutlineSandbox
  Processor ResultViewer Semaphore SplitView String SystemOrganizer TextView ToolEval ToolJob UserInterrupt
  View World WorldError WriteStream"
