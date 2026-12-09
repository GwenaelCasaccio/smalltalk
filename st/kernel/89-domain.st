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
       #(#module #shared #direct #own #shared #sync)
       #(#lightVat #shared #eventual #own #isolated #strict)
       #(#vat #separate #eventual #own #isolated #strict)
       #(#container #separate #copy #own #isolated #sync))
  ]
  DomainSpec class >> settingNames [ ^#(#memory #edge #names #failure #turns) ]
  DomainSpec class >> presets [ ^self presetTable collect: [:r | r first] ]
  DomainSpec class >> preset: aSymbol [
    | row |
    row := self presetTable detect: [:r | r first == aSymbol] ifNone: [
      ^DomainError signal: 'unknown domain preset: ' , aSymbol printString].
    ^self new setPreset: aSymbol row: row
  ]
  DomainSpec class >> host [ ^self preset: #host ]
  DomainSpec class >> hostCode [ ^self preset: #hostCode ]
  DomainSpec class >> module [ ^self preset: #module ]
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
  | spec vat world units dead |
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
  "le domaine d'un vat ou d'une VM enfant qui existe déjà (préréglage d'après ce qu'il est : un vat
   léger avec ou sans table, une VM enfant avec ou sans lien de vats)"
  Domain class >> on: aVatOrWorld [
    | p |
    (aVatOrWorld isKindOf: Vat) ifFalse: [
      p := aVatOrWorld channel connectionOrNil isNil ifTrue: [#container] ifFalse: [#vat].
      ^self basicNew setSpec: (DomainSpec preset: p) vat: nil world: aVatOrWorld].
    aVatOrWorld isLight ifFalse: [^self host].
    ^self basicNew setSpec: (aVatOrWorld isForHostCode ifTrue: [DomainSpec hostCode] ifFalse: [DomainSpec lightVat])
      vat: aVatOrWorld world: nil
  ]
  "tous les domaines vivants : l'hôte, les modules liés, les vats légers, les VM enfants (d'après le
   tas : après une collecte, ceux que plus rien ne retient ont disparu)"
  Domain class >> all [
    | r |
    r := OrderedCollection with: self host.
    ClassRegistry modules do: [:m | | d |
      d := m domain.
      ((d isKindOf: Domain) and: [(r includes: d) not]) ifTrue: [r add: d]].
    (Vat allInstances select: [:v | v isLight and: [v isDead not]]) do: [:v | r add: (self on: v)].
    (VmWorld allInstances select: [:w | w isAlive]) do: [:w | r add: (self on: w)].
    ^r asArray
  ]
  setSpec: aSpec vat: aVat world: aWorld [ spec := aSpec. vat := aVat. world := aWorld ]
  spawn: aSpec [
    | p n |
    spec := aSpec.
    p := aSpec preset.
    n := aSpec name.
    p == #host ifTrue: [^DomainError signal: 'the host domain is not spawned (Domain host)'].
    p == #module ifTrue: [^self].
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
  name [
    spec name isNil ifFalse: [^spec name].
    vat notNil ifTrue: [^vat name].
    world notNil ifTrue: [^'vm ' , world id printString].
    ^nil
  ]
  "ce que le domaine désigne : son vat, sa VM enfant, ou lui-même (hôte, module) ; deux domaines sur
   le même vat ou la même VM sont égaux"
  target [ ^vat ifNil: [world ifNil: [self]] ]
  "limites en vigueur : lues sur le vat (mémoire partagée), sinon celles du réglage"
  limits [
    | d |
    vat isNil ifTrue: [^spec limits].
    d := IdentityDictionary new.
    DomainSpec limitTable do: [:r | ((r includes: spec preset) and: [r first ~~ #priority]) ifTrue: [
      (vat perform: r first) ifNotNil: [:v | d at: r first put: v]]].
    ^d
  ]
  = other [ ^(other isKindOf: Domain) and: [self target == other target] ]
  hash [ ^self target identityHash ]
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
    aSymbol == #evaluate ifTrue: [^p ~~ #hostCode and: [p ~~ #host and: [p ~~ #module]]].
    aSymbol == #offer ifTrue: [^p == #vat].
    aSymbol == #symbols ifTrue: [^p == #lightVat or: [p == #module]].
    aSymbol == #stop ifTrue: [^p ~~ #host].
    aSymbol == #unlink ifTrue: [^p == #module or: [p == #host]].
    aSymbol == #reload ifTrue: [^p == #module or: [p == #host or: [p == #lightVat]]].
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
    p == #module ifTrue: [| inst |
      (ClassRegistry moduleNamed: aUnit name) isNil ifFalse: [^DomainError signal: 'a module named ' , aUnit name , ' is already linked'].
      inst := (ModuleUnitLinker unit: aUnit domain: self) link.
      ClassRegistry registerModule: inst.
      ChangeLog logModule: aUnit domain: self name.
      ^self noteUnit: inst].
    p == #lightVat ifTrue: [^vat instantiate: aUnit].
    self isSeparate ifTrue: [^world load: aUnit source].
    ^self refuse: #link
  ]
  "nouvelle version d'une unité déjà liée dans ce domaine (même nom) : mêmes classes, formes
   changées sur place, instances migrées (module : sa table de symboles refaite)"
  reload: aUnit [
    | inst |
    (self supports: #reload) ifFalse: [^self refuse: #reload].
    spec preset == #module ifFalse: [^DomainError signal: 'reload the unit instance itself (inst reload: aUnit)'].
    dead == true ifTrue: [^DomainError signal: 'the module domain is stopped'].
    inst := self units detect: [:u | u unit name = aUnit name] ifNone: [
      ^DomainError signal: 'no unit named ' , aUnit name , ' in this domain'].
    ^self reloadInstance: inst with: aUnit
  ]
  reloadInstance: anInstance with: aUnit [
    (self units includes: anInstance) ifFalse: [^DomainError signal: 'this unit is not linked in this domain'].
    anInstance unit name = aUnit name ifFalse: [^DomainError signal: 'a reloaded module keeps its name (' , anInstance unit name , ')'].
    (ModuleUnitLinker unit: aUnit domain: self previous: anInstance) link.
    ChangeLog logModule: aUnit domain: self name.
    ^anInstance
  ]
  "unités liées dans un domaine module (dans l'ordre)"
  units [ ^units ifNil: [#()] ]
  noteUnit: anInstance [ (units ifNil: [units := OrderedCollection new]) add: anInstance. ^anInstance ]
  "#ready #running #suspended #done #dead"
  state [
    | s |
    spec preset == #module ifTrue: [^dead == true ifTrue: [#dead] ifFalse: [#ready]].
    vat notNil ifTrue: [^vat isDead ifTrue: [#dead] ifFalse: [vat isInTurn ifTrue: [#running] ifFalse: [#ready]]].
    s := world state.
    (s == #dead or: [s == #gone]) ifTrue: [^#dead].
    (s == #suspended or: [s == #paused]) ifTrue: [^#suspended].
    s == #waiting ifTrue: [^#ready].
    ^s
  ]
  isDead [ ^self state == #dead ]
  stopReason [
    spec preset == #module ifTrue: [^dead == true ifTrue: ['stopped'] ifFalse: [nil]].
    ^vat notNil ifTrue: [vat stopReason] ifFalse: [world deathReason]
  ]
  stop [
    (self supports: #stop) ifFalse: [^self refuse: #stop].
    "module : ses unités retirées, la dernière liée d'abord"
    spec preset == #module ifTrue: [
      self units isEmpty ifFalse: [ChangeLog logUnlinkModules: (self units collect: [:u | u unit name]) asArray].
      self units reverseDo: [:u | u unlink. ClassRegistry unregisterModule: u].
      units := nil. dead := true. ^self].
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
    spec preset == #module ifTrue: [d at: #units put: (self units collect: [:u | u unit name]) asArray].
    ^d
  ]
  printOn: aStream [
    aStream nextPutAll: 'a Domain ('; nextPutAll: spec preset.
    self name isNil ifFalse: [aStream space; nextPutAll: self name].
    aStream nextPut: $)
  ]
]


"Modules (plan des domaines, étape 6 ; préréglage module) : une unité liée dans l'hôte avec sa
 propre table de symboles. Global par défaut, privé déclaré :
   requires:   les noms de l'hôte que le module voit (obligatoire : ses imports)
   private:    classes (nom en majuscule) et sélecteurs qui restent au module
   overrides:  sélecteurs d'extensions qui remplacent volontairement une méthode existante
 Les classes non privées deviennent des globales de l'hôte (exports) ; les privées ne sont nommées
 que par le code du module. Un sélecteur privé est un symbole de la table du module : l'hôte ne
 peut ni l'envoyer ni le définir par mégarde (deux modules ont chacun le leur, sans conflit). Une
 extension sous un sélecteur global qui remplacerait une méthode existante est refusée au lien,
 sauf déclarée (overrides:). La table importe exactement les sélecteurs du texte (définis, envoyés,
 symboles littéraux) moins les privés ; asSymbol reste global (le code tourne dans l'hôte).
 Retrait (unlink) : exports retirés, extensions rétablies."
UnitLinker subclass: ModuleUnitLinker [
  | syms privates overrides exported |
  ModuleUnitLinker class >> unit: aUnit domain: aDomain [ ^self new setUnit: aUnit domain: aDomain previous: nil ]
  "rechargement : depuis l'instance liée"
  ModuleUnitLinker class >> unit: aUnit domain: aDomain previous: anInstance [
    ^self new setUnit: aUnit domain: aDomain previous: anInstance
  ]
  setUnit: aUnit domain: aDomain previous: anInstance [
    super setUnit: aUnit domain: aDomain previous: anInstance.
    privates := (aUnit declared: '"private:') ifNil: [#()].
    overrides := ((aUnit declared: '"overrides:') ifNil: [#()]) collect: [:s | s asSymbol].
    exported := OrderedCollection new
  ]
  isPrivateName: aString [ ^privates includes: aString asString ]
  "sélecteurs du texte : définis, envoyés, symboles littéraux (et ceux que le générateur compile
   en ligne), moins les privés"
  globalSelectors [
    | set |
    set := Set new.
    set addAll: VatView baseSelectors.
    unit items do: [:it | (it at: 7) do: [:md | | node |
      set add: (md at: 2) asSymbol.
      node := [StParser parseMethod: (md at: 3)] on: Error do: [:e | nil].
      node isNil ifFalse: [node nodesDo: [:n |
        n isMessage ifTrue: [set add: n selector].
        ((n isKindOf: StLiteralValueNode) and: [n value isSymbol]) ifTrue: [set add: n value]]]]].
    ^(set reject: [:s | self isPrivateName: s]) asArray
  ]
  symbols [ ^syms ]
  "rechargement : une classe qui reste garde son statut (exportée ou privée)"
  checkSamePrivacy [
    | before |
    before := (previous unit declared: '"private:') ifNil: [#()].
    previous classNames do: [:n |
      (unit classItems anySatisfy: [:it | (it at: 4) asString = n asString]) ifTrue: [
        (before includes: n asString) = (self isPrivateName: n) ifFalse: [
          ^self fail: n , ' changes between exported and private (unlink the module, then link it)']]]
  ]
  "les requis déclarés, liés aux globales de l'hôte (même Association) ; puis les classes du module"
  bindings [
    | names r |
    syms isNil ifTrue: [syms := VatSymbols imports: self globalSelectors].
    names := unit declaredRequires.
    names isNil ifTrue: [^self fail: 'module ' , unit name , ': a module declares its requires (requires: comment)'].
    previous isNil ifFalse: [self checkSamePrivacy].
    r := (names collect: [:n | StCompiler primGlobalAt: (Symbol globalNamed: n) create: false]) asOrderedCollection.
    "rechargement : les classes déjà liées restent nommées par le code du module"
    previous isNil ifFalse: [previous classNames do: [:n |
      (r anySatisfy: [:x | x key == n]) ifFalse: [r add: (Association key: n value: (previous classNamed: n))]]].
    ^r
  ]
  outside: n [ binds do: [:a | a key == n ifTrue: [^a value]]. ^nil ]
  outsideOf: aName [ ^self outside: (Symbol globalNamed: aName) ]
  "une globale nil (nom déjà écrit par du code de l'hôte) est libre : l'export lui donne sa valeur"
  checkFree: n [
    (self isPrivateName: n)
      ifFalse: [((self globals includesKey: n) and: [(self globals at: n) notNil]) ifTrue: [^self fail: n , ' is already a global']]
      ifTrue: [(binds anySatisfy: [:a | a key == n]) ifTrue: [^self fail: n , ' is already in the module view']].
    added add: n
  ]
  noteBinding: n class: aClass [ binds add: (Association key: n value: aClass) ]
  primCompile: aSource in: aBehavior [ ^aBehavior primCompile: aSource view: bindArray symbols: syms mirror: mirror ]
  selectorFor: aString [ ^syms intern: aString ]
  compileInit: i [ ^UnitLinker compiler compile: (i at: 3) for: (i at: 1) view: bindArray symbols: syms ]
  "une extension sous un sélecteur global qui remplacerait une méthode : seulement déclarée ;
   vérifié aussi à blanc (rechargement : avant que les formes changent)"
  checkOverride: md in: aBehavior label: aString [
    | sel |
    sel := self selectorFor: (md at: 2).
    ((self isPrivateName: (md at: 2)) not and: [(aBehavior ownMethodAt: sel) notNil
      and: [(overrides includes: sel) not
      and: [previous isNil or: [(previous extensionBefore: aBehavior selector: sel) isNil]]]])
      ifTrue: [^self fail: aString , ' replaces an existing method (declare it in overrides:)']
  ]
  dryExtend: md in: aBehavior label: aString [
    self checkOverride: md in: aBehavior label: aString.
    ^super dryExtend: md in: aBehavior label: aString
  ]
  install: md in: aBehavior label: aString [
    self checkOverride: md in: aBehavior label: aString.
    ^super install: md in: aBehavior label: aString
  ]
  "les classes exportées deviennent des globales de l'hôte"
  registerAdded [
    added do: [:n | (self isPrivateName: n) ifFalse: [
      self globals at: n put: (self resolve: n).
      exported add: n]]
  ]
  removeAdded [ exported do: [:n | (self globals includesKey: n) ifTrue: [self globals primRemoveKey: n asString mirror: mirror]] ]
  forgetAdded [ ]
  newInstanceClasses: anArray extensions: exts [
    ^(super newInstanceClasses: anArray extensions: exts) moduleSymbols: syms; yourself
  ]
  "rechargement : l'instance (la même) prend la nouvelle table de symboles"
  finish [ ^super finish moduleSymbols: syms; yourself ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Association ChangeLog ClassRegistry Dictionary DomainError Error IdentityDictionary Object
  OrderedCollection Processor PromiseResolver Set StCompiler StLiteralValueNode StParser Symbol UnitLinker Vat
  VatSymbols VatView VmWorld"
