"Multicœur, étape 0 (#225) : mesures de référence en temps réel (lancé par bench/multicore.sh).
 $MC : scénario (vm, wire, gc, parallel, collect, raster, pipeline, chatty, transfer) ; $MC_VMS : nombre de VM
 (parallel, pipeline, chatty ; 4) ; $MC_WORK : tours de boucle par VM (parallel ; 3000000) ;
 $MC_MSGS : messages (chatty ; 2000). Lit /proc/self/status pour la mémoire résidente ; n'écrit
 aucun fichier. Chaque ligne : « clé valeur unité » (relue par le script)."
Object subclass: McBench [
  McBench class >> rssKb [ ^self statusKb: 'VmRSS:' ]
  "mémoire privée (pages anonymes) : sans les pages communes des bases en copie à l'écriture"
  McBench class >> anonKb [ ^self statusKb: 'Anonymous:' in: '/proc/self/smaps_rollup' ]
  McBench class >> statusKb: key [ ^self statusKb: key in: '/proc/self/status' ]
  McBench class >> statusKb: key in: path [
    | s i |
    s := [Fs read: path] on: Error do: [:e | ^0].
    s splitLines do: [:l |
      (l startsWith: key) ifTrue: [
        i := (l copyFrom: key size + 1 to: l size) trimSeparators.
        ^(i copyFrom: 1 to: (i indexOf: $ ) - 1) asNumber]].
    ^0
  ]
  McBench class >> env: name default: n [ ^((Fs getenv: name) ifNil: [n printString]) asNumber ]
  McBench class >> line: key value: v unit: u [ Transcript showCr: key , ' ' , v printString , ' ' , u ]
  "µs pour aBlock"
  McBench class >> us: aBlock [ | t | t := Delay clock. aBlock value. ^Delay clock - t ]

  "--- coût d'une VM : création, mémoire résidente, part du modèle (noyau)"
  McBench class >> vm [
    | ws t r0 r1 a0 n st |
    n := self env: 'MC_VMS' default: 8.
    st := Smalltalk gcStats.
    self line: 'hôte : tas' value: (st at: #heapBytes) // 1024 unit: 'Ko'.
    self line: 'hôte : vivants' value: (st at: #liveBytes) // 1024 unit: 'Ko'.
    r0 := self rssKb.
    t := self us: [VmWorld makeTemplate].
    self line: 'modèle : création' value: t // 1000 unit: 'ms'.
    self line: 'modèle : mémoire résidente' value: self rssKb - r0 unit: 'Ko'.
    "(lu dans une copie du modèle : le modèle reste en pause, intact)"
    ws := VmWorld fromTemplate.
    st := (ws root evaluate: '{Smalltalk gcStats at: #heapBytes. Smalltalk gcStats at: #liveBytes}') wait.
    ws kill.
    self line: 'modèle : tas' value: (st at: 1) // 1024 unit: 'Ko'.
    self line: 'modèle : vivants' value: (st at: 2) // 1024 unit: 'Ko'.
    "copie de l'hôte entier (VmWorld new)"
    r0 := self rssKb.
    t := self us: [(VmWorld new) kill].
    self line: 'copie de l''hôte (VmWorld new)' value: t // 1000 unit: 'ms'.
    r0 := self rssKb.
    a0 := self anonKb.
    ws := OrderedCollection new.
    t := self us: [n timesRepeat: [ws add: VmWorld fromTemplate]].
    self line: 'création depuis le modèle' value: t // n unit: 'µs/VM'.
    (ws first root evaluate: '1') wait.
    t := self us: [ws do: [:w | (w root evaluate: '1') wait]].
    self line: 'premier message' value: t // n unit: 'µs/VM'.
    r1 := self rssKb.
    self line: 'mémoire résidente' value: (r1 - r0) // n unit: 'Ko/VM'.
    self line: 'mémoire privée' value: (self anonKb - a0) // n unit: 'Ko/VM'.
    "après un peu de travail (tas, JIT) dans chaque VM"
    t := self us: [ws do: [:w | (w root evaluate: '(1 to: 20000) inject: 0 into: [:a :b | a + b]') wait]].
    self line: 'mémoire résidente après travail' value: (self rssKb - r0) // n unit: 'Ko/VM'.
    self line: 'mémoire privée après travail' value: (self anonKb - a0) // n unit: 'Ko/VM'.
    "après un cycle complet du GC dans chaque VM (marques dans les en-têtes de l'ancien tas)"
    ws do: [:w | (w root evaluate: 'Smalltalk gcAtOnce. 1') wait].
    self line: 'mémoire privée après un cycle du GC' value: (self anonKb - a0) // n unit: 'Ko/VM'.
    ws do: [:w | w kill]
  ]

  "--- Wire : aller-retour (copie aller et retour) selon la taille et la forme"
  McBench class >> wire [
    | w k cases |
    w := VmWorld new.
    (w root evaluate: '1') wait.
    cases := {
      'entier' -> 1.
      'chaîne 1 Ko' -> (String new: 1024 withAll: $a).
      'chaîne 1 Mo' -> (String new: 1048576 withAll: $a).
      'tableau 10 000 entiers' -> (1 to: 10000) asArray.
      'graphe 10 000 objets' -> ((1 to: 10000) collect: [:i | Array with: i with: i printString]) asArray}.
    cases do: [:c | | t |
      k := (c value isString and: [c value size > 100000]) ifTrue: [5] ifFalse: [50].
      (w root evaluate: '[:x | x]' with: c value) wait.
      t := self us: [k timesRepeat: [(w root evaluate: '[:x | x]' with: c value) wait]].
      self line: 'aller-retour ' , c key value: t // k unit: 'µs'].
    w kill
  ]

  "--- GC : part du temps et plus longue pause selon la taille des vivants"
  McBench class >> gc [
    #(0 100000 1000000) do: [:live | | keep s0 t s1 gcUs |
      keep := (1 to: live) collect: [:i | Array new: 4].
      Smalltalk gcAtOnce.
      s0 := Smalltalk gcStats.
      t := self us: [1 to: 2000000 do: [:i | Array new: 8]].
      s1 := Smalltalk gcStats.
      gcUs := (s1 at: #totalMicroseconds) - (s0 at: #totalMicroseconds).
      self line: 'gc vivants ' , live printString , ' : plus longue pause (depuis le départ)' value: (s1 at: #maxMicroseconds) unit: 'µs'.
      self line: 'gc vivants ' , live printString , ' : allocation' value: t // 1000 unit: 'ms'.
      self line: 'gc vivants ' , live printString , ' : part du GC' value: gcUs * 100 // (t max: 1) unit: '%'.
      keep := nil]
  ]

  "--- calcul parfaitement parallèle : n VM, chacune sa boucle ; accélération par rapport à une"
  McBench class >> parallel [
    | n work ws t1 tn |
    n := self env: 'MC_VMS' default: 4.
    work := self env: 'MC_WORK' default: 3000000.
    ws := (1 to: n) collect: [:i | VmWorld pooled].
    ws do: [:w | (w root evaluate: '1') wait].
    t1 := self us: [(ws first root evaluate: '| s | s := 0. 1 to: ' , work printString , ' do: [:i | s := s + (i \\ 7)]. s') wait].
    tn := self us: [(Promise all: (ws collect: [:w | w root evaluate: '| s | s := 0. 1 to: ' , work printString , ' do: [:i | s := s + (i \\ 7)]. s'])) wait].
    self line: 'une VM' value: t1 // 1000 unit: 'ms'.
    self line: n printString , ' VM ensemble' value: tn // 1000 unit: 'ms'.
    self line: 'accélération' value: n * t1 * 100 // (tn max: 1) unit: '/100'.
    ws do: [:w | w kill]
  ]

  "--- parallélisme de données (#228) : parallelCollect: d'une collection de n éléments (un
   calcul de MC_WORK tours chacun) par un groupe de n VM, contre collect: ici"
  McBench class >> collect [
    | n work data w t1 tn r1 rn |
    n := self env: 'MC_VMS' default: 4.
    work := self env: 'MC_WORK' default: 3000000.
    data := (1 to: n) collect: [:i | work].
    w := Workers new: n.
    w collect: [:k | k] over: data.
    t1 := self us: [r1 := data collect: [:k | | s | s := 0. 1 to: k do: [:i | s := s + (i \\ 7)]. s]].
    tn := self us: [rn := w collect: [:k | | s | s := 0. 1 to: k do: [:i | s := s + (i \\ 7)]. s] over: data].
    r1 = rn ifFalse: [self error: 'résultats différents'].
    self line: 'collect: ici' value: t1 // 1000 unit: 'ms'.
    self line: 'parallelCollect: ' , n printString , ' VM' value: tn // 1000 unit: 'ms'.
    self line: 'accélération' value: t1 * 100 // (tn max: 1) unit: '/100'.
    w kill
  ]

  "--- raster (#232) : un Mandelbrot de MC_SIZE × MC_SIZE pixels, une ligne par élément, calculé
   ici, par parallelCollect: (lignes renvoyées par Wire) et par n VM qui écrivent dans un
   SharedBuffer (rien ne revient) ; même image les trois fois"
  McBench class >> rowBlock [
    ^[:a | | n y row |
      n := a at: 2. y := a at: 3.
      row := String new: n.
      1 to: n do: [:x | | cr ci zr zi k t |
        cr := x * 3.0 / n - 2.0. ci := y * 2.4 / n - 1.2. zr := 0.0. zi := 0.0. k := 0.
        [k < 100 and: [zr * zr + (zi * zi) < 4.0]] whileTrue: [
          t := zr * zr - (zi * zi) + cr. zi := 2.0 * zr * zi + ci. zr := t. k := k + 1].
        row at: x put: (Character value: k)].
      (a at: 1) = 0 ifTrue: [row] ifFalse: [(SharedBuffer handle: (a at: 1)) bytesAt: y - 1 * n + 1 put: row. nil]] ]
  McBench class >> raster [
    | n size w buf rows t1 t2 t3 local copied shared |
    n := self env: 'MC_VMS' default: 4.
    size := self env: 'MC_SIZE' default: 400.
    w := Workers new: n.
    w collect: [:k | k] over: (1 to: n) asArray.
    buf := SharedBuffer new: size * size.
    w share: buf.
    rows := (1 to: size) collect: [:y | {0. size. y}].
    t1 := self us: [local := (rows collect: self rowBlock) inject: '' into: [:a :r | a , r]].
    t2 := self us: [copied := (w collect: self rowBlock over: rows) inject: '' into: [:a :r | a , r]].
    t3 := self us: [w do: self rowBlock over: ((1 to: size) collect: [:y | {buf id. size. y}]). shared := buf bytesAt: 1 size: size * size].
    (local = copied and: [local = shared]) ifFalse: [self error: 'images différentes'].
    self line: 'raster ici' value: t1 // 1000 unit: 'ms'.
    self line: 'raster parallelCollect: ' , n printString , ' VM' value: t2 // 1000 unit: 'ms'.
    self line: 'raster SharedBuffer ' , n printString , ' VM' value: t3 // 1000 unit: 'ms'.
    self line: 'accélération (SharedBuffer)' value: t1 * 100 // (t3 max: 1) unit: '/100'.
    w kill
  ]

  "--- pipeline : un message traverse n VM à la suite (chacune le passe à la suivante)"
  McBench class >> pipeline [
    | n ws k t |
    n := self env: 'MC_VMS' default: 4.
    k := 200.
    ws := (1 to: n) collect: [:i | VmWorld pooled].
    ws do: [:w | (w root evaluate: '1') wait].
    t := self us: [k timesRepeat: [| v |
      v := 'message'.
      ws do: [:w | v := (w root evaluate: '[:x | x , ''.'']' with: v) wait]]].
    self line: 'pipeline de ' , n printString value: t // k unit: 'µs/message'.
    ws do: [:w | w kill]
  ]

  "--- acteurs bavards : beaucoup de petits messages, n VM en même temps"
  McBench class >> chatty [
    | n m ws t |
    n := self env: 'MC_VMS' default: 4.
    m := self env: 'MC_MSGS' default: 2000.
    ws := (1 to: n) collect: [:i | VmWorld pooled].
    ws do: [:w | (w root evaluate: '1') wait].
    t := self us: [(Promise all: (ws collect: [:w | | last | m timesRepeat: [last := w root evaluate: '[:x | x + 1]' with: 1]. last])) wait].
    self line: 'acteurs bavards ' , n printString value: n * m * 1000000 // (t max: 1) unit: 'messages/s'.
    ws do: [:w | w kill]
  ]

  "--- gros transferts : 16 Mo envoyés à une VM en morceaux de 1 Mo (aller seulement)"
  McBench class >> transfer [
    | w chunk t |
    w := VmWorld pooled.
    (w root evaluate: '1') wait.
    chunk := String new: 1048576 withAll: $x.
    t := self us: [(Promise all: ((1 to: 16) collect: [:i | w root evaluate: '[:x | x size]' with: chunk])) wait].
    self line: 'transfert 16 Mo' value: 16 * 1048576 * 1000000 // (t max: 1) // 1048576 unit: 'Mo/s'.
    w kill
  ]
]

Eval [ | s | s := (Fs getenv: 'MC') ifNil: ['vm']. McBench perform: s asSymbol ]
