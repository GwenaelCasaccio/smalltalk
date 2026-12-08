"Historique des évaluations du Workspace (plan de l'historique, étape 1) : sessions et évaluations
 rangées dans une base objet (ObjectDB), partagée entre les processus st.

 Seul du texte est gardé (source, printString du résultat, sortie, issue, durée), jamais les objets
 évalués : un objet rangé dans une base refuserait toute écriture hors transaction.

 Un EvalHistory a son processus, seul propriétaire de la session de la base (comme ChatStore) ;
 rien de persistant n'en sort ni n'y entre (copies). Les écritures (évaluations, brouillons,
 renommages) sont confiées sans attendre et regroupées dans une transaction ; une panne de la base
 n'est jamais signalée à l'appelant (comptée : stats, lastProblem).

 Racine : #sessions (PersistentDictionary n° -> #(nom créée utilisée brouillon nombre épinglée)),
 #evals (n° -> #(session heure texte issue résultat classe sortie µs genre)),
 #sessionEvals (n° de session -> PersistentList des n° d'évaluation), #texts (texte ->
 #(nombre première dernière dernier-n°) : ordre alphabétique par le B-arbre), #nextSession, #nextEval.
 Heures en µs UTC depuis 1970 ; les n° croissent avec le temps (ordre des dates)."
Object subclass: EvalHistory [
  | dir db queue process commits writes failures lastError done clock shared |
  Default := nil.
  "coupé hors session interactive (REPL, bureau : st-replay-changes! l'active), comme ChangeLog"
  Enabled := false.
  Problem := nil.
  "variables partagées par tous les domaines (étape 6) : l'historique des évaluations (un par lancement)"
  EvalHistory class >> sharedVariables [ ^#(#Default #Enabled #Problem) ]
  "historique de l'utilisateur (~/.st/workspace), ouvert au premier besoin ; nil s'il est coupé ou
   inutilisable (raison : lastProblem)"
  EvalHistory class >> default [
    Enabled ifFalse: [^nil].
    Default isNil ifFalse: [^Default].
    ^[Default := self on: self defaultPath]
      on: Error do: [:e | Problem := e messageText. Enabled := false. nil]
  ]
  "un autre historique (tests) ; nil : celui par défaut, rouvert au besoin"
  EvalHistory class >> default: anEvalHistory [
    (Default isNil or: [Default == anEvalHistory]) ifFalse: [Default close].
    Default := anEvalHistory.
    anEvalHistory isNil ifFalse: [Enabled := true]
  ]
  EvalHistory class >> defaultPath [ ^Fs expand: '~/.st/workspace' ]
  EvalHistory class >> enabled [ ^Enabled ]
  EvalHistory class >> enabled: aBoolean [ Enabled := aBoolean. Problem := nil ]
  EvalHistory class >> lastProblem [ ^Problem ]
  "limites en octets"
  EvalHistory class >> maxText [ ^65536 ]
  EvalHistory class >> maxResult [ ^4096 ]
  EvalHistory class >> maxOutput [ ^16384 ]
  "l'historique du répertoire aPath (créé avec ses parents s'il le faut)"
  EvalHistory class >> on: aPath [ ^self new setDir: (Fs absolute: aPath) shared: true ]
  "instance à part en écriture, comme un autre processus st (tests)"
  EvalHistory class >> onUnshared: aPath [ ^self new setDir: (Fs absolute: aPath) shared: false ]
  "µs UTC depuis 1970"
  EvalHistory class >> now [ | w | w := Fs wallClock. ^(w at: 1) * 1000000 + (w at: 2) ]
  "'AAAA-MM-JJ HH:MM', heure locale"
  EvalHistory class >> timeString: micros [
    | s d m |
    micros isNil ifTrue: [^'--'].
    s := micros // 1000000 + (Fs wallClock at: 3).
    d := Date fromDays: s // 86400.
    m := s \\ 86400 // 60.
    ^d isoString , ' ' , (m // 60 printPaddedWith: $0 to: 2) , ':' , (m \\ 60 printPaddedWith: $0 to: 2)
  ]
  "aString coupé à n octets au plus, sans couper un caractère UTF-8"
  EvalHistory class >> truncate: aString max: n [
    | k |
    aString isNil ifTrue: [^nil].
    aString size <= n ifTrue: [^aString].
    k := n.
    [k > 0 and: [((aString at: k + 1) value between: 128 and: 191)]] whileTrue: [k := k - 1].
    ^aString copyFrom: 1 to: k
  ]
  "texte d'une évaluation tel qu'il est rangé (blancs autour retirés, borné)"
  EvalHistory class >> normalize: aString [ ^self truncate: aString trimSeparators max: self maxText ]
  setDir: aPath shared: aBoolean [
    dir := aPath.
    shared := aBoolean.
    queue := SharedQueue new.
    commits := 0. writes := 0. failures := 0. done := Semaphore new.
    clock := [EvalHistory now].
    process := [self loop] newProcess.
    process name: 'eval-history'.
    process resume.
    self do: [
      self ensureDirectory: dir.
      db := shared ifTrue: [ObjectDB open: dir] ifFalse: [ObjectDB openUnshared: dir].
      self ensureRoot]
  ]
  directory [ ^dir ]
  isOpen [ ^process notNil ]
  "bloc sans argument qui rend l'heure en µs (tests)"
  clock: aBlock [ clock := aBlock ]
  ensureDirectory: aDir [
    (aDir isEmpty or: [aDir = '/' or: [Fs exists: aDir]]) ifTrue: [^self].
    self ensureDirectory: (Fs dirname: aDir).
    Fs mkdir: aDir
  ]
  ensureRoot [
    db transactionRetrying: [
      #(#sessions #evals #sessionEvals #texts) do: [:k |
        (db includesKey: k) ifFalse: [db at: k put: PersistentDictionary new]].
      #(#nextSession #nextEval) do: [:k | (db includesKey: k) ifFalse: [db at: k put: 1]]]
  ]
  "--- processus du magasin : travaux {#do bloc sémaphore résultat}, {#write bloc}, {#close} ; les
   écritures qui se suivent dans la file partent dans une seule transaction"
  loop [
    | job next batch |
    job := queue next.
    [(job at: 1) == #close] whileFalse: [
      next := nil.
      (job at: 1) == #write
        ifTrue: [
          batch := OrderedCollection with: (job at: 2).
          [batch size < 500 and: [(next := queue tryNext) notNil and: [(next at: 1) == #write]]]
            whileTrue: [batch add: (next at: 2). next := nil].
          self commitWrites: batch]
        ifFalse: [
          "lecture à jour : ce que les autres processus ont validé depuis"
          job at: 4 put: ([db isNil ifFalse: [db refresh]. {#ok. (job at: 2) value}]
            on: Error do: [:e | {#error. e messageText}]).
          (job at: 3) signal].
      job := next ifNil: [queue next]].
    db isNil ifFalse: [db closeSession].
    done signal
  ]
  commitWrites: aCollection [
    db isNil ifTrue: [^failures := failures + aCollection size].
    [db transactionRetrying: [aCollection do: [:b |
      [b value] on: Error do: [:e | failures := failures + 1. lastError := e messageText]]]]
      on: Error do: [:e | failures := failures + aCollection size. lastError := e messageText].
    commits := commits + 1.
    writes := writes + aCollection size
  ]
  "aBlock exécuté par le magasin ; sa valeur (EvalHistoryError si le bloc échoue) ; les écritures
   confiées avant sont faites d'abord"
  do: aBlock [
    | job r |
    process isNil ifTrue: [^EvalHistoryError signal: 'eval history closed'].
    job := Array with: #do with: aBlock with: Semaphore new with: nil.
    queue nextPut: job.
    (job at: 3) wait.
    r := job at: 4.
    (r at: 1) == #ok ifFalse: [^EvalHistoryError signal: 'eval history: ' , (r at: 2)].
    ^r at: 2
  ]
  "aBlock exécuté plus tard dans une transaction (sans attendre) ; rien si l'historique est fermé"
  write: aBlock [ process isNil ifFalse: [queue nextPut: (Array with: #write with: aBlock)] ]
  "toutes les écritures confiées jusqu'ici sont faites"
  sync [ process isNil ifFalse: [self do: [nil]] ]
  "#(commits écritures échecs dernière-erreur)"
  stats [ ^{commits. writes. failures. lastError} ]
  close [
    process isNil ifTrue: [^self].
    queue nextPut: (Array with: #close).
    process := nil.
    done wait.
    Default == self ifTrue: [Default := nil]
  ]
  "copie non persistante (chaînes, symboles, entiers, tableaux)"
  copyOut: x [
    x isString ifTrue: [^x isSymbol ifTrue: [x] ifFalse: [x copy]].
    (x isKindOf: Array) ifTrue: [^x collect: [:e | self copyOut: e]].
    ^x
  ]
  "--- sessions"
  "nouvelle session (nom : sa date) ; son n°, nil si l'historique ne répond pas"
  newSession [ ^self newSessionNamed: nil ]
  newSessionNamed: aName [
    | t n |
    t := clock value.
    n := aName isNil ifTrue: [nil] ifFalse: [aName copy].
    ^[self do: [| id |
      db transactionRetrying: [
        id := db at: #nextSession.
        db at: #nextSession put: id + 1.
        (db at: #sessions) at: id put: {n ifNil: [EvalHistory timeString: t]. t. t. ''. 0. false}].
      id]]
      on: EvalHistoryError do: [:e | lastError := e messageText. nil]
  ]
  rename: sessionId to: aName [
    | n |
    n := aName copy.
    self write: [self updateSession: sessionId do: [:a | a at: 1 put: n]]
  ]
  "texte de l'éditeur de la session"
  draft: aString of: sessionId [
    | s |
    s := EvalHistory truncate: aString max: EvalHistory maxText.
    s := s copy.
    self write: [self updateSession: sessionId do: [:a |
      (a at: 4) = s ifTrue: [nil] ifFalse: [a at: 4 put: s]]]
  ]
  "dans une transaction : la ligne de la session réécrite si aBlock rend autre chose que nil"
  updateSession: sessionId do: aBlock [
    | d a |
    d := db at: #sessions.
    a := d at: sessionId ifAbsent: [^nil].
    a := a copy.
    (aBlock value: a) isNil ifFalse: [d at: sessionId put: a]
  ]
  "EvalSession du n° (nil s'il n'existe pas)"
  sessionAt: sessionId [
    ^self do: [((db at: #sessions) at: sessionId ifAbsent: [nil])
      ifNotNil: [:a | EvalSession id: sessionId data: (self copyOut: a)]]
  ]
  "toutes les sessions, la plus récemment utilisée d'abord"
  sessions [
    | r |
    r := self do: [| l |
      l := OrderedCollection new.
      (db at: #sessions) keysAndValuesDo: [:k :a | l add: (EvalSession id: k data: (self copyOut: a))].
      l asArray].
    ^(r asSortedCollection: [:a :b | a used > b used or: [a used = b used and: [a id > b id]]]) asArray
  ]
  "--- évaluations"
  "anEvalEntry rangé (sans attendre) : n° attribué, heure si elle manque, textes bornés ; rien
   pour un texte vide"
  record: anEvalEntry [
    | e |
    process isNil ifTrue: [^self].
    e := anEvalEntry copy.
    e text: (EvalHistory normalize: (e text ifNil: [''])).
    e text isEmpty ifTrue: [^self].
    e result: (EvalHistory truncate: e result max: EvalHistory maxResult).
    e output: (EvalHistory truncate: e output max: EvalHistory maxOutput).
    e time isNil ifTrue: [e time: clock value].
    self write: [self store: e]
  ]
  "dans une transaction"
  store: e [
    | id texts t s |
    id := db at: #nextEval.
    db at: #nextEval put: id + 1.
    (db at: #evals) at: id put: e asData.
    s := e session.
    s isNil ifFalse: [
      ((db at: #sessionEvals) at: s ifAbsentPut: [PersistentList new]) add: id.
      self updateSession: s do: [:a | a at: 3 put: e time. a at: 5 put: (a at: 5) + 1]].
    texts := db at: #texts.
    t := texts at: e text ifAbsent: [nil].
    texts at: e text put: (t isNil
      ifTrue: [{1. e time. e time. id}]
      ifFalse: [{(t at: 1) + 1. t at: 2. e time. id}])
  ]
  evalAt: id [
    ^self do: [((db at: #evals) at: id ifAbsent: [nil])
      ifNotNil: [:a | EvalEntry id: id data: (self copyOut: a)]]
  ]
  "évaluations de la session, dans l'ordre"
  evalsOf: sessionId [
    ^self do: [| l es |
      l := (db at: #sessionEvals) at: sessionId ifAbsent: [nil].
      es := db at: #evals.
      l isNil
        ifTrue: [#()]
        ifFalse: [l asArray collect: [:id | EvalEntry id: id data: (self copyOut: (es at: id))]]]
  ]
  "les n dernières évaluations, la plus récente d'abord"
  recent: n [
    ^self do: [| last r |
      last := (db at: #nextEval) - 1.
      r := OrderedCollection new.
      (db at: #evals) from: (last - n + 1 max: 1) to: last keysAndValuesDo: [:k :a |
        r addFirst: (EvalEntry id: k data: (self copyOut: a))].
      r asArray]
  ]
  evalCount [ ^self do: [(db at: #evals) size] ]
  "--- textes évalués (un par texte distinct)"
  "par ordre alphabétique (#text), par nombre d'évaluations (#count) ou du plus récent (#recent)"
  textsBy: aSymbol [
    | all |
    all := self do: [| r |
      r := OrderedCollection new.
      (db at: #texts) keysAndValuesDo: [:k :a | r add: (EvalText text: k copy data: (self copyOut: a))].
      r asArray].
    aSymbol == #text ifTrue: [^all].
    aSymbol == #count ifTrue: [^(all asSortedCollection: [:a :b | a count > b count or: [a count = b count and: [a isMoreRecentThan: b]]]) asArray].
    aSymbol == #recent ifTrue: [^(all asSortedCollection: [:a :b | a isMoreRecentThan: b]) asArray].
    ^EvalHistoryError signal: 'unknown order: ' , aSymbol printString
  ]
  texts [ ^self textsBy: #text ]
  "textes qui contiennent aString (casse ignorée s'il est en minuscules), du plus récent"
  search: aString [
    | low |
    low := aString = aString asLowercase.
    ^((self textsBy: #recent) select: [:t |
      (low ifTrue: [t text indexOfSubstringIgnoringCase: aString] ifFalse: [t text indexOfSubstring: aString]) > 0]) asArray
  ]
  "--- effacer, épingler, purger, compacter (étape 5) ; rendent le nombre d'évaluations retirées"
  "dans une transaction : l'évaluation id retirée de #evals, de sa session et du compte de son texte"
  forgetEval: id [
    | es a s l i texts t |
    es := db at: #evals.
    a := es at: id ifAbsent: [^0].
    es removeKey: id.
    s := a at: 1.
    s isNil ifFalse: [
      l := (db at: #sessionEvals) at: s ifAbsent: [nil].
      l isNil ifFalse: [(i := l asArray indexOf: id) > 0 ifTrue: [l removeIndex: i]].
      self updateSession: s do: [:x | x at: 5 put: ((x at: 5) - 1 max: 0)]].
    texts := db at: #texts.
    t := texts at: (a at: 3) ifAbsent: [nil].
    t isNil ifFalse: [
      (t at: 1) <= 1
        ifTrue: [texts removeKey: (a at: 3)]
        ifFalse: [texts at: (a at: 3) put: {(t at: 1) - 1. t at: 2. t at: 3. t at: 4}]].
    ^1
  ]
  removeEval: id [ ^self do: [db transactionRetrying: [self forgetEval: id]] ]
  "toutes les évaluations de ce texte"
  removeText: aString [
    | k |
    k := EvalHistory normalize: aString.
    ^self do: [| ids |
      ids := OrderedCollection new.
      (db at: #evals) keysAndValuesDo: [:id :a | (a at: 3) = k ifTrue: [ids add: id]].
      db transactionRetrying: [ids inject: 0 into: [:n :id | n + (self forgetEval: id)]]]
  ]
  "la session et toutes ses évaluations"
  removeSession: sessionId [
    ^self do: [db transactionRetrying: [| n l |
      l := (db at: #sessionEvals) at: sessionId ifAbsent: [nil].
      n := l isNil ifTrue: [0] ifFalse: [l asArray inject: 0 into: [:c :id | c + (self forgetEval: id)]].
      (db at: #sessionEvals) removeKey: sessionId ifAbsent: [nil].
      (db at: #sessions) removeKey: sessionId ifAbsent: [nil].
      n]]
  ]
  "une session épinglée n'est jamais purgée"
  pin: sessionId [ self pin: sessionId value: true ]
  unpin: sessionId [ self pin: sessionId value: false ]
  pin: sessionId value: aBoolean [
    self do: [db transactionRetrying: [self updateSession: sessionId do: [:a |
      a size < 6 ifTrue: [nil] ifFalse: [a at: 6 put: aBoolean]]]]
  ]
  "sessions non épinglées utilisées avant micros, et évaluations sans session d'avant micros, retirées ;
   #(sessions évaluations)"
  purgeBefore: micros [
    ^self do: [| ss lone |
      ss := OrderedCollection new.
      (db at: #sessions) keysAndValuesDo: [:k :a | ((a at: 3) < micros and: [(a at: 6 ifAbsent: [false]) ~~ true]) ifTrue: [ss add: k]].
      lone := OrderedCollection new.
      (db at: #evals) keysAndValuesDo: [:k :a | ((a at: 1) isNil and: [(a at: 2) < micros]) ifTrue: [lone add: k]].
      db transactionRetrying: [| n |
        n := 0.
        ss do: [:sid | | l |
          l := (db at: #sessionEvals) at: sid ifAbsent: [nil].
          l isNil ifFalse: [l asArray do: [:id | n := n + (self forgetEval: id)]].
          (db at: #sessionEvals) removeKey: sid ifAbsent: [nil].
          (db at: #sessions) removeKey: sid ifAbsent: [nil]].
        lone do: [:id | n := n + (self forgetEval: id)].
        {ss size. n}]]
  ]
  "purge de ce qui n'a pas servi depuis n jours"
  purgeOlderThanDays: n [ ^self purgeBefore: clock value - (n * 86400 * 1000000) ]
  "tout effacé (sessions, évaluations, textes)"
  clear [
    ^self do: [db transactionRetrying: [| n |
      n := (db at: #evals) size.
      #(#sessions #evals #sessionEvals #texts) do: [:k | db at: k put: PersistentDictionary new].
      n]]
  ]
  "base compactée (place des objets retirés rendue) ; #(objets gardés octets-avant octets-après) ;
   DbError si un autre processus st l'a ouverte"
  compact [
    ^self do: [| r |
      db closeSession.
      [r := ObjectDB compact: dir] ensure: [
        db := shared ifTrue: [ObjectDB open: dir] ifFalse: [ObjectDB openUnshared: dir]].
      r]
  ]
  "#(sessions évaluations textes)"
  sizes [ ^self do: [{(db at: #sessions) size. (db at: #evals) size. (db at: #texts) size}] ]
  textInfo: aString [
    | k |
    k := EvalHistory normalize: aString.
    ^self do: [((db at: #texts) at: k ifAbsent: [nil]) ifNotNil: [:a | EvalText text: k data: (self copyOut: a)]]
  ]
]

Error subclass: EvalHistoryError [
]

"une session du Workspace (copie : la modifier ne change pas l'historique)"
Object subclass: EvalSession [
  | id name created used draft count pinned |
  EvalSession class >> id: n data: anArray [ ^self new setId: n data: anArray ]
  setId: n data: a [
    id := n. name := a at: 1. created := a at: 2. used := a at: 3. draft := a at: 4. count := a at: 5.
    pinned := (a at: 6 ifAbsent: [false]) == true
  ]
  isPinned [ ^pinned ]
  id [ ^id ]
  name [ ^name ]
  created [ ^created ]
  used [ ^used ]
  draft [ ^draft ]
  count [ ^count ]
  printOn: aStream [ aStream nextPutAll: 'session '; print: id; nextPutAll: ' '; print: name ]
]

"une évaluation : session (nil possible), heure (µs), texte, issue (#ok #error #interrupted),
 printString du résultat, nom de sa classe, sortie, durée (µs), genre (#doIt #printIt #inspectIt…)"
Object subclass: EvalEntry [
  | id session time text status result resultClass output micros kind |
  EvalEntry class >> id: n data: anArray [ ^self new setId: n data: anArray ]
  EvalEntry class >> text: aString [ ^self new text: aString; status: #ok; kind: #doIt; yourself ]
  setId: n data: a [
    id := n. session := a at: 1. time := a at: 2. text := a at: 3. status := a at: 4. result := a at: 5.
    resultClass := a at: 6. output := a at: 7. micros := a at: 8. kind := a at: 9
  ]
  asData [ ^{session. time. text copy. status. result ifNotNil: [:r | r copy]. resultClass ifNotNil: [:r | r copy]. output ifNotNil: [:r | r copy]. micros. kind} ]
  id [ ^id ]
  session [ ^session ]
  session: n [ session := n ]
  time [ ^time ]
  time: n [ time := n ]
  timeString [ ^EvalHistory timeString: time ]
  text [ ^text ]
  text: s [ text := s ]
  status [ ^status ]
  status: aSymbol [ status := aSymbol ]
  isOk [ ^status == #ok ]
  result [ ^result ]
  result: s [ result := s ]
  resultClass [ ^resultClass ]
  resultClass: s [ resultClass := s ]
  output [ ^output ]
  output: s [ output := s ]
  micros [ ^micros ]
  micros: n [ micros := n ]
  kind [ ^kind ]
  kind: aSymbol [ kind := aSymbol ]
  "première ligne du texte"
  summary [ | l | l := text splitLines. ^l isEmpty ifTrue: [''] ifFalse: [l first] ]
  printOn: aStream [ aStream nextPutAll: 'eval '; print: id; nextPutAll: ' '; print: self summary ]
]

"un texte évalué : nombre d'évaluations, première et dernière fois (µs), n° de la dernière"
Object subclass: EvalText [
  | text count first last lastId |
  EvalText class >> text: aString data: a [ ^self new setText: aString data: a ]
  setText: s data: a [ text := s. count := a at: 1. first := a at: 2. last := a at: 3. lastId := a at: 4 ]
  text [ ^text ]
  count [ ^count ]
  first [ ^first ]
  last [ ^last ]
  lastId [ ^lastId ]
  "évalué plus récemment (heure, puis n° : deux heures égales)"
  isMoreRecentThan: other [ ^last > other last or: [last = other last and: [lastId > other lastId]] ]
  printOn: aStream [ aStream print: text; nextPutAll: ' x'; print: count ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Date Error Fs Object ObjectDB OrderedCollection PersistentDictionary PersistentList Semaphore
  SharedQueue"
