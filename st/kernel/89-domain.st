"Domaines (plan des domaines, étape 5) : un seul concept au-dessus des vats et des conteneurs. Un
 domaine est un espace d'objets décrit par des réglages ; les façons de faire d'aujourd'hui en sont
 des préréglages, construits sur les classes existantes, qui restent en dessous :

   préréglage  memory    edge      names  turns   construit sur
   host        shared    direct    host   sync    Vat local (le système)
   hostCode    shared    eventual  host   strict  Vat forHostCode: (code de l'hôte, sans vue)
   lightVat    shared    eventual  own    strict  Vat light:view: (vue, table de symboles)
   vat         separate  eventual  own    strict  VmWorld + lien CapTP (root, offer:)
   container   separate  copy      own    sync    VmWorld (texte évalué, valeurs copiées)

   d := Domain spawn: (DomainSpec lightVat name: 'calc'; maxMemory: 1000000).
   (d evaluate: '3 + 4') wait.          une promesse, quel que soit le préréglage
   d run: [ … ].                        un bloc : mémoire partagée seulement (supports: #blocks)
   d link: aUnit.                       une unité (module du vat, ou texte chargé dans la VM enfant)
   d state.  d stopReason.  d report.  d stop.
   d supports: #suspend                 ce qui n'existe que d'un côté : #blocks #suspend #seal
                                        #exactMemory #evaluate #offer #symbols #priority

 Ce qui ne s'unifie pas reste visible par supports: : un tas partagé ou séparé n'a ni le même coût
 ni la même sûreté. Un réglage incohérent ou une limite qui n'a pas de sens pour le préréglage est
 refusé (DomainError). Les classes d'en dessous restent accessibles (vat, world) et leurs anciens
 constructeurs restent des raccourcis."
Object subclass: DomainSpec [
  | preset name settings limits view options |
  "réglages de chaque préréglage : memory edge names failure turns"
  DomainSpec class >> presetTable [
    ^#(#(#host #shared #direct #host #shared #sync)
       #(#hostCode #shared #eventual #host #isolated #strict)
       #(#lightVat #shared #eventual #own #isolated #strict)
       #(#vat #separate #eventual #own #isolated #strict)
       #(#container #separate #copy #own #isolated #sync))
  ]
  DomainSpec class >> settingNames [ ^#(#memory #edge #names #failure #turns) ]
  DomainSpec class >> presets [ ^self presetTable collect: [:r | r first] ]
  DomainSpec class >> preset: aSymbol [
    | row |
    row := self presetTable detect: [:r | r first == aSymbol] ifNone: [
      aSymbol == #module ifTrue: [^DomainError signal: 'the module preset comes with step 6 of the domains plan'].
      ^DomainError signal: 'unknown domain preset: ' , aSymbol printString].
    ^self new setPreset: aSymbol row: row
  ]
  DomainSpec class >> host [ ^self preset: #host ]
  DomainSpec class >> hostCode [ ^self preset: #hostCode ]
  DomainSpec class >> lightVat [ ^self preset: #lightVat ]
  DomainSpec class >> vat [ ^self preset: #vat ]
  DomainSpec class >> container [ ^self preset: #container ]
  "limites, par préréglage où elles ont un sens"
  DomainSpec class >> limitTable [
    ^#(#(#maxMemory #hostCode #lightVat)
       #(#maxGcInstructions #hostCode #lightVat)
       #(#maxProcesses #hostCode #lightVat)
       #(#maxPending #hostCode #lightVat)
       #(#maxTurnBytes #hostCode #lightVat)
       #(#maxMs #vat #container)
       #(#maxOutput #vat #container)
       #(#maxResult #vat #container)
       #(#lispQuota #vat #container)
       #(#priority #vat #container))
  ]
  setPreset: aSymbol row: row [
    preset := aSymbol.
    settings := IdentityDictionary new.
    self class settingNames doWithIndex: [:k :i | settings at: k put: (row at: i + 1)].
    limits := IdentityDictionary new.
    options := ''
  ]
  preset [ ^preset ]
  name [ ^name ]
  name: aString [ name := aString ]
  at: aSetting [ ^settings at: aSetting ]
  settings [ ^settings copy ]
  "un réglage changé : seulement s'il reste cohérent avec les autres et avec ce que le préréglage
   sait construire"
  at: aSetting put: aValue [
    | old |
    (self class settingNames includes: aSetting) ifFalse: [^DomainError signal: 'unknown setting: ' , aSetting printString].
    old := settings at: aSetting.
    settings at: aSetting put: aValue.
    self checkCoherence ifFalse: [
      settings at: aSetting put: old.
      ^DomainError signal: 'incoherent setting: ' , aSetting , ' ' , aValue printString , ' for a ' , preset , ' domain']
  ]
  checkCoherence [
    | row |
    ((settings at: #memory) == #separate and: [(settings at: #edge) == #direct or: [(settings at: #edge) == #wrapped]]) ifTrue: [^false].
    ((settings at: #memory) == #shared and: [(settings at: #edge) == #copy]) ifTrue: [^false].
    "le préréglage ne construit que ses propres réglages"
    row := self class presetTable detect: [:r | r first == preset].
    self class settingNames doWithIndex: [:k :i | (settings at: k) == (row at: i + 1) ifFalse: [^false]].
    ^true
  ]
  "vue d'un vat léger (VatView) ; défaut : la vue standard"
  view [ ^view ]
  view: aVatView [
    preset == #lightVat ifFalse: [^DomainError signal: 'a view is for a lightVat domain'].
    view := aVatView
  ]
  "options de création d'une VM enfant (VmWorld spawn:) : 'limit=… maxvms=…'"
  options [ ^options ]
  options: aString [
    (settings at: #memory) == #separate ifFalse: [^DomainError signal: 'spawn options are for a separate memory'].
    options := aString
  ]
  limits [ ^limits copy ]
  limit: aSymbol put: aValue [
    | row |
    row := self class limitTable detect: [:r | r first == aSymbol] ifNone: [^DomainError signal: 'unknown limit: ' , aSymbol printString].
    ((row copyFrom: 2 to: row size) includes: preset) ifFalse: [
      ^DomainError signal: aSymbol , ' has no meaning for a ' , preset , ' domain'].
    limits at: aSymbol put: aValue
  ]
  maxMemory: n [ self limit: #maxMemory put: n ]
  maxGcInstructions: n [ self limit: #maxGcInstructions put: n ]
  maxProcesses: n [ self limit: #maxProcesses put: n ]
  maxPending: n [ self limit: #maxPending put: n ]
  maxTurnBytes: n [ self limit: #maxTurnBytes put: n ]
  maxMs: n [ self limit: #maxMs put: n ]
  maxOutput: n [ self limit: #maxOutput put: n ]
  maxResult: n [ self limit: #maxResult put: n ]
  lispQuota: n [ self limit: #lispQuota put: n ]
  priority: n [ self limit: #priority put: n ]
  printOn: aStream [ aStream nextPutAll: 'a DomainSpec ('; nextPutAll: preset; nextPut: $) ]
]

Object subclass: Domain [
  | spec vat world |
  "le domaine de l'hôte"
  Domain class >> host [ ^self basicNew setSpec: DomainSpec host vat: Vat local world: nil ]
  "le domaine du processus actif : son vat léger, sinon l'hôte"
  Domain class >> current [
    | v |
    v := Processor activeProcess vat.
    v isNil ifTrue: [^self host].
    ^self basicNew setSpec: (v isForHostCode ifTrue: [DomainSpec hostCode] ifFalse: [DomainSpec lightVat]) vat: v world: nil
  ]
  "un domaine neuf selon aSpec (DomainSpec) ; l'hôte ne se crée pas"
  Domain class >> spawn: aSpec [ ^self basicNew spawn: aSpec ]
  setSpec: aSpec vat: aVat world: aWorld [ spec := aSpec. vat := aVat. world := aWorld ]
  spawn: aSpec [
    | p n |
    spec := aSpec.
    p := aSpec preset.
    n := aSpec name.
    p == #host ifTrue: [^DomainError signal: 'the host domain is not spawned (Domain host)'].
    p == #hostCode ifTrue: [vat := Vat forHostCode: n].
    p == #lightVat ifTrue: [vat := Vat light: n view: (aSpec view ifNil: [VatView standard])].
    (p == #vat or: [p == #container]) ifTrue: [world := VmWorld spawn: aSpec options].
    aSpec limits keysAndValuesDo: [:k :v | self applyLimit: k value: v].
    ^self
  ]
  applyLimit: aSymbol value: v [
    vat notNil ifTrue: [^vat perform: (aSymbol , ':') asSymbol with: v].
    aSymbol == #maxMs ifTrue: [^world timeLimit: v].
    aSymbol == #maxOutput ifTrue: [^world outputLimit: v].
    aSymbol == #maxResult ifTrue: [^world resultLimit: v].
    aSymbol == #lispQuota ifTrue: [^world lispQuota: v].
    aSymbol == #priority ifTrue: [^world priority: v]
  ]
  spec [ ^spec ]
  preset [ ^spec preset ]
  name [ ^spec name ifNil: [vat isNil ifTrue: [nil] ifFalse: [vat name]] ]
  "ce qui est construit en dessous"
  vat [ ^vat ]
  world [ ^world ]
  isSeparate [ ^world notNil ]
  "ce que ce domaine sait faire, selon son préréglage"
  supports: aSymbol [
    | p |
    p := spec preset.
    aSymbol == #blocks ifTrue: [^self isSeparate not].
    (aSymbol == #suspend or: [aSymbol == #seal or: [aSymbol == #exactMemory or: [aSymbol == #priority]]]) ifTrue: [^self isSeparate].
    aSymbol == #evaluate ifTrue: [^p ~~ #hostCode and: [p ~~ #host]].
    aSymbol == #offer ifTrue: [^p == #vat].
    aSymbol == #symbols ifTrue: [^p == #lightVat].
    aSymbol == #stop ifTrue: [^p ~~ #host].
    ^false
  ]
  refuse: aSymbol [ ^DomainError signal: 'a ' , spec preset , ' domain does not support ' , aSymbol ]

  "--- protocole commun"
  "le texte évalué dans le domaine : une promesse de sa valeur (conteneur : valeur copiée, déjà
   résolue)"
  evaluate: aString [
    | r |
    (self supports: #evaluate) ifFalse: [^self refuse: #evaluate].
    spec preset == #lightVat ifTrue: [^vat evaluate: aString].
    spec preset == #vat ifTrue: [^world root evaluate: aString].
    r := PromiseResolver new.
    [r resolve: (world evaluate: aString)] on: Error do: [:e | r break: e].
    ^r promise
  ]
  "un bloc de l'appelant exécuté dans un tour du domaine : mémoire partagée seulement"
  run: aBlock [
    (self supports: #blocks) ifFalse: [^self refuse: #blocks].
    ^vat run: aBlock
  ]
  "référence vers l'objet d'amorce (vat dans une VM enfant)"
  root [ (self supports: #offer) ifFalse: [^self refuse: #root]. ^world root ]
  offer: anObject [ (self supports: #offer) ifFalse: [^self refuse: #offer]. ^world offer: anObject ]
  "une unité : module du vat léger, lien dans l'hôte, texte chargé dans la VM enfant"
  link: aUnit [
    | p |
    p := spec preset.
    p == #host ifTrue: [^aUnit link].
    p == #lightVat ifTrue: [^vat instantiate: aUnit].
    self isSeparate ifTrue: [^world load: aUnit source].
    ^self refuse: #link
  ]
  "#ready #running #suspended #done #dead"
  state [
    | s |
    vat notNil ifTrue: [^vat isDead ifTrue: [#dead] ifFalse: [vat isInTurn ifTrue: [#running] ifFalse: [#ready]]].
    s := world state.
    (s == #dead or: [s == #gone]) ifTrue: [^#dead].
    (s == #suspended or: [s == #paused]) ifTrue: [^#suspended].
    s == #waiting ifTrue: [^#ready].
    ^s
  ]
  isDead [ ^self state == #dead ]
  stopReason [ ^vat notNil ifTrue: [vat stopReason] ifFalse: [world deathReason] ]
  stop [
    (self supports: #stop) ifFalse: [^self refuse: #stop].
    vat notNil ifTrue: [^vat stop].
    ^world kill
  ]
  priority [ (self supports: #priority) ifFalse: [^self refuse: #priority]. ^world priority ]
  priority: n [ (self supports: #priority) ifFalse: [^self refuse: #priority]. ^world priority: n ]
  "ce que le domaine coûte et fait (mémoire, travail, processus, tours)"
  report [
    | d |
    d := Dictionary new.
    d at: #name put: self name; at: #preset put: spec preset; at: #state put: self state.
    vat notNil ifTrue: [
      d at: #turns put: vat turnCount; at: #pending put: vat pendingCount.
      vat isLight ifTrue: [
        d at: #processes put: vat processCount; at: #retainedBytes put: vat retainedBytes;
          at: #gcInstructions put: vat gcInstructions]].
    world notNil ifTrue: [d at: #priority put: world priority; at: #vms put: world vmCount].
    ^d
  ]
  printOn: aStream [
    aStream nextPutAll: 'a Domain ('; nextPutAll: spec preset.
    self name isNil ifFalse: [aStream space; nextPutAll: self name].
    aStream nextPut: $)
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Dictionary DomainError Error IdentityDictionary Object Processor PromiseResolver Vat VatView
  VmWorld"
