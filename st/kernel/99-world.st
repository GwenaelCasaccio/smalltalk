"Conteneurs : World est la façade historique des conteneurs, sur VmWorld (88-vmworld.st, plan des
 conteneurs en VM) : chaque monde est une VM enfant à part (copie du système, d'un modèle, ou
 système refait depuis des fichiers), qui ne bloque jamais l'hôte. World new: octets (copie du
 système courant ; la taille est gardée pour information : le tas de l'enfant est celui de l'hôte),
 cloneOf:size:, fromTemplate:, bootFrom:size: ; evaluate: (budget par défaut), evaluate:budget:
 (budget en instructions de la VM : nil s'il ne suffit pas, isSuspended, resume:), load:, at:,
 at:put:, output (depuis le dernier appel), limites (lispQuota: outputLimit: resultLimit: timeLimit:
 sourceLimit: sealed:), resetFrom: (monde refait depuis sa source), state (#ready #suspended #done
 #dead), deathReason. Échanges par copie de données (Wire : entiers, nil/true/false, chaînes,
 symboles, tableaux ; un autre objet devient nil, et evaluate: rend alors son printString).
 Modèle propre : démarré au premier besoin depuis les sources du noyau gardées au démarrage (aucune
 donnée de la session ; une VM enfant n'est pas dans l'image), mis en pause ; ses copies ne
 repassent pas par l'hôte."

VmWorld subclass: World [
  | size done |
  "budget par défaut d'une évaluation (instructions de la VM : ≈ 10 s)"
  DefaultBudget := 1000000000.
  Template := nil.
  World class >> new: heapBytes [ ^(self spawn: '') setSize: heapBytes ]
  World class >> new [ ^self new: 16777216 ]
  "nouveau monde copié du monde source (nil : de l'hôte)"
  World class >> cloneOf: aWorld size: heapBytes [
    aWorld isNil ifTrue: [^self new: heapBytes].
    ^(self cloneOf: aWorld) setSize: heapBytes; yourself
  ]
  "modèle : au premier besoin, système refait depuis les sources du noyau (st --no-world-template :
   pas de modèle) ; en pause"
  World class >> template [
    (Template isNil or: [Template isDead]) ifTrue: [
      self bootTemplateWanted ifFalse: [^nil].
      "28 Mo : le noyau seul occupe déjà plus de 22 Mo du tas d'un conteneur (24 Mo jusqu'à l'épique
       #437 : le démarrage du modèle y passait à l'alerte de mémoire basse de niveau 1, puis ne tenait
       plus, tas plein) ; les conteneurs sont des copies du modèle et en gardent la taille"
      Template := self bootFrom: self templateFileNames size: 29360128.
      Template pause].
    ^Template
  ]
  World class >> makeTemplate: heapBytes [
    Template := self bootFrom: self templateFileNames size: heapBytes.
    Template pause.
    ^Template
  ]
  World class >> fromTemplate: heapBytes [
    self template isNil ifTrue: [^WorldError signal: 'pas de modèle de conteneur (World makeTemplate:)'].
    ^self cloneOf: self template size: heapBytes
  ]
  World class >> bootFrom: fileNames size: heapBytes [ ^(self bootFrom: fileNames size: heapBytes options: '') setSize: heapBytes; yourself ]
  World class >> bootFromSources: anArray size: heapBytes [ ^(self bootFromSources: anArray size: heapBytes options: '') setSize: heapBytes; yourself ]
  World class >> defaultBudget [ ^DefaultBudget ]
  World class >> defaultBudget: n [ DefaultBudget := n ]
  "le modèle peut-il être créé ? (st --no-world-template : non)"
  World class >> bootTemplateWanted [ <primitive: #worldBootTemplateWanted> ^true ]
  World class >> primKernelSource: aName [ <primitive: #worldKernelSource> ^nil ]
  World class >> primKernelNames [ <primitive: #worldKernelNames> ^#() ]
  "fichiers du noyau chargés au démarrage (noms, dans l'ordre) et leurs sources gardées"
  World class >> kernelFileNames [ ^self primKernelNames ]
  World class >> kernelSource: aName [ ^self primKernelSource: aName ]
  "fichiers du noyau du modèle des conteneurs : sans ceux qui ne servent qu'à l'hôte (le noyau occupe
   déjà près de 90 % du tas de 24 Mo d'un conteneur)"
  World class >> templateFileNames [ ^self kernelFileNames reject: [:f | self hostOnlyFileNames includes: f] ]
  "IR SSA des méthodes (épique #437) : outil de l'hôte tant que l'optimiseur ne la produit pas"
  World class >> hostOnlyFileNames [ ^#('85-optimizerssa.st') ]

  setSize: n [ size := n. done := false ]
  size [ ^size ]
  handle [ ^id ]
  isTemplate [ ^self == Template ]
  "--- remise à zéro : le monde redevient une copie de sa source (nil : l'hôte) ; limites gardées"
  resetFrom: aWorld [
    VmWorld primKill: id.
    aWorld isNil
      ifTrue: [
        id := VmWorld primSpawn: ''.
        id = 0 ifTrue: [VmWorld serveParent].
        raw := false. source := nil]
      ifFalse: [
        aWorld pause.
        id := VmWorld primSpawn: 'from=' , aWorld id printString.
        self inheritKindFrom: aWorld].
    id isNil ifTrue: [^WorldError signal: 'remise à zéro impossible'].
    suspended := false. pending := ''. truncated := false. done := false.
    self restorePriority.
    lispQuota > 0 ifTrue: [self lispQuota: lispQuota].
    sealed ifTrue: [self setting: #(#seal)].
    ^self
  ]
  resetFromTemplate [
    World template isNil ifTrue: [^WorldError signal: 'pas de modèle de conteneur'].
    ^self resetFrom: World template
  ]
  "redémarre le monde à vide puis charge les fichiers"
  rebootFrom: fileNames [
    | srcs |
    srcs := fileNames asArray collect: [:f |
      (World kernelFileNames includes: f)
        ifTrue: [f asSymbol]
        ifFalse: [[Fs read: (Fs absolute: f)] on: FileError do: [:e | ^WorldError signal: f , ' : ' , e messageText]]].
    VmWorld primKill: id.
    id := VmWorld primBoot: options sources: srcs size: size.
    id isNil ifTrue: [^WorldError signal: 'redémarrage impossible'].
    suspended := false. pending := ''. truncated := false. done := false.
    self setBoot: srcs size: size.
    self restorePriority.
    lispQuota > 0 ifTrue: [self lispQuota: lispQuota].
    sealed ifTrue: [self setting: #(#seal)].
    ^self
  ]
  "nom d'un fichier du noyau → source gardée, sinon chemin lu par Fs"
  loadFiles: fileNames [
    fileNames do: [:f | | src |
      src := (World kernelSource: f) ifNil: [[Fs read: (Fs absolute: f)] on: FileError do: [:e | WorldError signal: f , ' : ' , e messageText]].
      [self load: src] on: WorldError do: [:e | WorldError signal: f , ' : ' , e messageText]]
  ]
  "--- limites : clés de l'ancienne interface (1 mémoire Lisp, 2 sortie, 3 réponse, 4 temps µs,
   5 source, 6 scellé)"
  configure: key value: n [
    key = 1 ifTrue: [^self lispQuota: n].
    key = 2 ifTrue: [^self outputLimit: n].
    key = 3 ifTrue: [^self resultLimit: n].
    key = 4 ifTrue: [^self timeLimit: n // 1000].
    key = 5 ifTrue: [^self sourceLimit: n].
    key = 6 ifTrue: [^self sealed: n = 1].
    ^WorldError signal: 'limite invalide'
  ]
  "mémoire Lisp prise par le monde : elle est à lui (sa VM), elle n'est plus mesurée ici"
  lispUsed [ ^0 ]
  "#ready, #suspended (budget épuisé ou temps dépassé), #done, #dead"
  state [
    self isAlive ifFalse: [^#dead].
    suspended ifTrue: [^#suspended].
    ^done == true ifTrue: [#done] ifFalse: [#ready]
  ]
  printOn: aStream [ aStream nextPutAll: 'World('; print: id; nextPutAll: ' '; print: self state; nextPutAll: ')' ]
  "--- évaluation (budget par défaut)"
  evaluate: aString [ ^self evaluate: aString budget: DefaultBudget ]
  evaluate: aString budget: n [
    | r |
    r := super evaluate: aString budget: n.
    done := suspended not.
    ^r
  ]
  resume: n [
    | r |
    r := super resume: n.
    done := suspended not.
    ^r
  ]
  "évalue code dans le monde et rend sa valeur comme un graphe d'objets typé : encodée dans le monde
   par son registre registryName (racine rootName), copiée, décodée et vérifiée par le registre de
   même nom de l'hôte (qui fait autorité : seules ses classes, ses champs, ses types)"
  evaluate: code as: rootName in: registryName [
    | nl data reg |
    reg := DataRegistry named: registryName.
    reg isNil ifTrue: [^WorldError signal: 'no data registry ' , registryName printString].
    nl := String with: (Character value: 10).
    data := self evaluate: '(DataRegistry named: ' , registryName symbolLiteral , ') encode: ([' , nl , code , nl ,
      '] value) root: ' , rootName symbolLiteral.
    ^[reg decode: data root: rootName] on: DataError do: [:e | WorldError signal: e messageText]
  ]
]

SystemDictionary extend [
  primLoadSource: aString [ ^self primLoadSource: aString mirror: StructureMirror system ]
  primLoadSource: aString mirror: aMirror [
    <primitive: #systemDictionaryLoadSourceMirror>
    (StructureMirror mirror: aMirror allows: nil) ifFalse: [^StructureMirror denied: self].
    (Compiler useSmalltalkFor: aString) ifFalse: [^'loader unavailable here'].
    ^StLoader loadCapturing: aString
  ]
  "charge un texte source (classes GNU, extend, Eval) dans le système courant ; nil si tout s'est
   bien passé, sinon le texte des erreurs (« error line N: … ») ; refusé dans un monde scellé"
  loadSource: aString [ ^self primLoadSource: aString ]
]

"recette d'un modèle de conteneur : une base (clone : le modèle fait à la fin du noyau ; files: une
 liste de fichiers, monde démarré à vide — voir bootFrom:), puis des extensions (fichiers de
 confiance, chargés dans l'ordre). build construit le modèle (au premier besoin : template) : base,
 puis chaque extension par World>>load: ; une extension qui échoue fait échouer la construction
 (WorldError, avec le fichier) et rien n'est chargé dans l'hôte ; si tout va bien, les extensions
 sont aussi chargées dans l'hôte (loadInHost, vrai par défaut : l'hôte doit connaître leurs classes,
 par exemple pour reconstruire des genres de nœuds), une fois. rebuild : modèle refait (après
 addExtension:, par exemple)."
Object subclass: WorldSpec [
  | base files extensions size template loadInHost hostLoaded stale |
  WorldSpec class >> clone [ ^self new setBase: #clone files: #() ]
  WorldSpec class >> files: aCollection [ ^self new setBase: #files files: aCollection asArray ]
  setBase: aSymbol files: anArray [
    base := aSymbol. files := anArray. extensions := OrderedCollection new.
    "un clone porte le noyau complet : 4 Mo le laissaient presque plein (collectes incessantes)"
    size := aSymbol == #clone ifTrue: [16777216] ifFalse: [4194304].
    loadInHost := true. hostLoaded := Set new
  ]
  base [ ^base ]
  files [ ^files ]
  extensions [ ^extensions ]
  "taille d'un demi-espace du tas du modèle (et des mondes clonés par newWorld)"
  size [ ^size ]
  "une autre taille : un nouveau monde (les blocs de l'ancien ne servent plus)"
  size: bytes [ size := bytes. template := nil ]
  loadInHost: aBoolean [ loadInHost := aBoolean ]
  "ajoute une extension (chemin, relatif au répertoire courant) ; le modèle sera refait"
  addExtension: aPath [
    | p |
    p := Fs absolute: aPath.
    (extensions includes: p) ifFalse: [extensions add: p].
    stale := true
  ]
  removeExtension: aPath [ extensions remove: (Fs absolute: aPath) ifAbsent: [nil]. stale := true ]
  "extension déjà chargée dans l'hôte (par exemple au démarrage) : seulement dans le modèle"
  addLoadedExtension: aPath [ self addExtension: aPath. hostLoaded add: (Fs absolute: aPath) ]
  isBuilt [ ^template notNil and: [stale ~~ true and: [template isDead not]]]
  template [ self isBuilt ifFalse: [self build]. ^template ]
  "nouveau monde cloné du modèle"
  newWorld [ ^World cloneOf: self template size: size ]
  newWorld: bytes [ ^World cloneOf: self template size: bytes ]
  rebuild [ stale := true. ^self build ]
  build [
    | w |
    w := self buildBase.
    extensions do: [:p | | src |
      src := [Fs read: p] on: FileError do: [:e | WorldError signal: 'extension ' , p , ' : ' , e messageText].
      [w load: src] on: WorldError do: [:e | WorldError signal: 'extension ' , p , ' : ' , e messageText]].
    template := w.
    stale := false.
    loadInHost ifTrue: [self loadExtensionsInHost].
    ^w
  ]
  "base du modèle ; un modèle déjà construit (même taille) est refait dans ses blocs : remise à zéro
   depuis le modèle du démarrage, ou redémarrage à vide (pas de nouvelle mémoire)"
  buildBase [
    | reuse |
    reuse := template notNil and: [template size = size].
    base == #clone ifTrue: [
      World template isNil ifTrue: [^WorldError signal: 'pas de modèle cloné (World makeTemplate:)'].
      ^reuse ifTrue: [template resetFrom: World template] ifFalse: [World cloneOf: World template size: size]].
    ^reuse ifTrue: [template rebootFrom: files; yourself] ifFalse: [World bootFrom: files size: size]
  ]
  "chaque extension une seule fois dans l'hôte (déjà vérifiée dans le modèle)"
  loadExtensionsInHost [
    extensions do: [:p | | err |
      (hostLoaded includes: p) ifFalse: [
        err := Smalltalk loadSource: (Fs read: p).
        err isNil ifFalse: [WorldError signal: 'extension ' , p , ' (hôte) : ' , err trimSeparators].
        hostLoaded add: p]]
  ]
  printOn: aStream [ aStream nextPutAll: 'WorldSpec('; print: base; nextPutAll: ' + '; print: extensions size; nextPutAll: ' extension(s))' ]
]


"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Character Compiler DataError DataRegistry FileError Fs Object OrderedCollection Set Smalltalk
  StLoader String StructureMirror SystemDictionary VmWorld WorldError"
