"Outils du multicœur (étape 9 : #234 ; guide docs/parallelisme.md) : PoolMonitor (charge du groupe de
 fils du processus et de chaque VM enfant, op POOL_STATS), PoolSample (un relevé et sa différence avec
 le précédent), Workers>>report (où passe le temps d'un calcul réparti : requêtes, attente, instructions
 de chaque VM du groupe) et l'outil « Multicœur » du bureau, qui les montre en continu et lance un
 calcul de démonstration pour l'observer de bout en bout."

"--- un relevé"
Object subclass: PoolSample [
  | pool vms ms |
  "lignes de l'op POOL_STATS (src/fs.rs) : des paires mot valeur"
  PoolSample class >> fromText: aString at: msClock [ ^self new setText: aString at: msClock ]
  PoolSample class >> pairs: aLine [
    | w d |
    w := aLine substrings.
    d := Dictionary new.
    2 to: w size - 1 by: 2 do: [:i | d at: (w at: i) asSymbol put: ((w at: i + 1) asInteger ifNil: [w at: i + 1])].
    ^d
  ]
  setText: aString at: msClock [
    ms := msClock.
    pool := Dictionary new.
    vms := OrderedCollection new.
    aString splitLines do: [:l |
      (l startsWith: 'pool ') ifTrue: [pool := PoolSample pairs: l].
      (l startsWith: 'vm ') ifTrue: [vms add: ((PoolSample pairs: 'x ' , l) at: #vm put: (l substrings at: 2) asInteger; yourself)]].
    vms := vms asArray
  ]
  "#target #threads #stuck #queued #running #tasks #spawned #relief #locks #lockwait #slices #wakeups"
  pool [ ^pool ]
  "un Dictionary par VM enfant : #vm #placement #state #priority #instructions #slices"
  vms [ ^vms ]
  ms [ ^ms ]
  at: aSymbol [ ^pool at: aSymbol ifAbsent: [0] ]
  vmNamed: id [ ^vms detect: [:v | (v at: #vm) = id] ifNone: [nil] ]
  instructionsOf: id [ ^(self vmNamed: id) ifNil: [0] ifNotNil: [:v | v at: #instructions] ]
  "rapport, avec le débit depuis un relevé précédent (ou nil)"
  reportSince: previous [
    | s dt |
    s := WriteStream on: (String new: 1024).
    dt := previous isNil ifTrue: [0] ifFalse: [ms - previous ms].
    s nextPutAll: 'Groupe de fils : '; print: (self at: #threads); nextPutAll: ' fil(s) (taille voulue ';
      print: (self at: #target); nextPutAll: '), '; print: (self at: #running); nextPutAll: ' en tranche, ';
      print: (self at: #queued); nextPutAll: ' VM en file, '; print: (self at: #stuck); nextPutAll: ' fil(s) relevé(s)'; nl.
    s nextPutAll: 'Depuis le démarrage : '; print: (self at: #tasks); nextPutAll: ' VM, '; print: (self at: #slices);
      nextPutAll: ' tranches, '; print: (self at: #wakeups); nextPutAll: ' réveils, '; print: (self at: #relief);
      nextPutAll: ' fils de relève, verrou pris '; print: (self at: #locks); nextPutAll: ' fois, attendu ';
      print: (self at: #lockwait) // 1000; nextPutAll: ' ms'; nl.
    (dt > 0 and: [previous notNil]) ifTrue: [
      s nextPutAll: 'Sur les '; print: dt; nextPutAll: ' dernières ms : '; print: (self at: #slices) - (previous at: #slices);
        nextPutAll: ' tranches'; nl].
    s nl; nextPutAll: 'VM enfants : '; print: vms size; nl.
    vms do: [:v | | d |
      s nextPutAll: '  VM '; print: (v at: #vm); nextPutAll: '  '; nextPutAll: (v at: #placement) asString; nextPutAll: '  ';
        nextPutAll: (v at: #state) asString; nextPutAll: '  priorité '; print: (v at: #priority);
        nextPutAll: '  '; print: (v at: #instructions) // 1000; nextPutAll: ' k instructions'.
      (dt > 0 and: [previous notNil]) ifTrue: [
        d := (v at: #instructions) - (previous instructionsOf: (v at: #vm)).
        s nextPutAll: '  ('; print: d // 1000; nextPutAll: ' k depuis)'].
      s nl].
    ^s contents
  ]
  report [ ^self reportSince: nil ]
]

"--- la charge du multicœur, vue de cette VM"
Object subclass: PoolMonitor [
  "relevé maintenant (op POOL_STATS : le seul accès au service Fs de ce fichier)"
  PoolMonitor class >> sample [ ^PoolSample fromText: (Fs data: 95 a: nil b: nil) at: Delay millisecondClock ]
  PoolMonitor class >> report [ ^self sample report ]
]

Workers extend [
  "où passe le temps d'un calcul réparti : par VM, requêtes faites, ms passées à les attendre,
   instructions faites par la VM (relevé du groupe de fils)"
  report [
    | s sample |
    sample := PoolMonitor sample.
    s := WriteStream on: (String new: 512).
    s nextPutAll: 'Workers : '; print: self size; nextPutAll: ' VM'; nl.
    1 to: self size do: [:i | | w st |
      w := self worldOrNilAt: i.
      st := self stats at: i.
      s nextPutAll: '  VM '; print: i; nextPutAll: ' : '; print: (st at: 1); nextPutAll: ' requête(s), ';
        print: (st at: 2); nextPutAll: ' ms'.
      w isNil ifFalse: [s nextPutAll: ', '; print: (sample instructionsOf: w id) // 1000; nextPutAll: ' k instructions'].
      s nl].
    ^s contents
  ]
]

"--- l'outil du bureau"
Application subclass: MulticoreTool [
  | window text previous timer demo demoSize |
  MulticoreTool class >> appName [ ^'Multicœur' ]
  MulticoreTool class >> appInitial [ ^$K ]
  MulticoreTool class >> appDescription [ ^'charge du groupe de fils et des VM enfants, calcul parallèle de démonstration' ]
  MulticoreTool class >> appCategory [ ^'Conteneurs' ]
  MulticoreTool class >> isSingleInstance [ ^true ]
  MulticoreTool class >> defineActions: a [
    super defineActions: a.
    (a name: #refresh label: 'Lire de nouveau' do: [:t | t refresh]) category: 'Multicœur'.
    (a name: #demo label: 'Démonstration : calcul parallèle' do: [:t | t startDemo]) category: 'Multicœur'
  ]
  MulticoreTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'g' to: #refresh.
    k bind: 'd' to: #demo
  ]
  MulticoreTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  start [ self openIn: desktop ]
  openIn: aDesktop [
    self attachTo: aDesktop.
    text := TextView new.
    text readOnly: true.
    window := self open: text title: 'Multicœur'.
    window menuBlock: [self contextMenuEntries].
    self refresh.
    timer := desktop every: 1000 do: [self refresh].
    ^self
  ]
  window [ ^window ]
  text [ ^text ]
  "le calcul de démonstration : nil, #running, ou son résultat"
  demo [ ^demo ]
  "tours de boucle par élément du calcul de démonstration (200 000 par défaut)"
  demoSize: n [ demoSize := n ]
  refresh [
    | s now |
    "refusé dans un vat (la charge de l'hôte n'y est pas visible)"
    now := [PoolMonitor sample] on: Error do: [:e | e return: e messageText].
    now isString
      ifTrue: [s := 'Relevé refusé ici : ' , now , ' (outil à placer chez l''hôte)']
      ifFalse: [s := now reportSince: previous. previous := now].
    s := s , (String with: (Character value: 10)) , 'Démonstration (d) : ' , (demo isNil ifTrue: ['pas lancée'] ifFalse: [demo printString]) , (String with: (Character value: 10)).
    Workers hasDefault ifTrue: [s := s , (String with: (Character value: 10)) , Workers default report].
    text text: s.
    desktop invalidate
  ]
  "parallelCollect: dans un calcul (priorité 4) : le bureau ne bloque pas, l'outil voit la charge"
  startDemo [
    demo = #running ifTrue: [^desktop message: 'Démonstration déjà en cours'].
    demo := #running.
    [| r n |
     n := demoSize ifNil: [200000].
     r := [(((1 to: 32) collect: [:k | {k. n}])
             parallelCollect: [:a | | s | s := 0. 1 to: a last do: [:i | s := s + (i * a first \\ 7)]. s])
               inject: 0 into: [:a :b | a + b]]
           on: Error do: [:e | e messageText].
     demo := r.
     self post: [self refresh]] forkAt: 4.
    self refresh
  ]
  stopped [ timer isNil ifFalse: [timer cancel] ]
]

Eval [ Application register: MulticoreTool ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Character Delay Dictionary Error Fs Object OrderedCollection String
  TextView Workers WriteStream"
