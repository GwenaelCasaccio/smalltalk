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

"WorldError : défini dans 88-vmworld.st"

Object subclass: World [
  | handle |
  DefaultBudget := 10000000.
  Template := nil.
  TooLarge := nil.
  World class >> primNew: n [ <primitive: 191> ^nil ]
  World class >> primRun: h source: s budget: n [ <primitive: 192> ^nil ]
  World class >> primState: h [ <primitive: 193> ^nil ]
  World class >> primOutput: h [ <primitive: 194> ^'' ]
  World class >> primResult: h [ <primitive: 195> ^self tooLarge ]
  World class >> primAt: h name: n [ <primitive: 196> ^self tooLarge ]
  World class >> primAt: h name: n put: v [ <primitive: 197> ^nil ]
  World class >> primMessage: h [ <primitive: 198> ^nil ]
  World class >> primCode: h [ <primitive: 199> ^0 ]
  World class >> primConfigure: h key: k value: v [ <primitive: 201> ^nil ]
  World class >> primClone: h size: n from: src [ <primitive: 202> ^nil ]
  World class >> primInfo: h key: k [ <primitive: 203> ^nil ]
  World class >> primLoad: h source: s [ <primitive: 204> ^nil ]
  World class >> primBoot: n into: h [ <primitive: 206> ^nil ]
  "le modèle cloné doit-il être créé à la fin du noyau ? (st --no-world-template : non)"
  World class >> bootTemplateWanted [ <primitive: 211> ^true ]
  World class >> primKernelSource: aName [ <primitive: 207> ^nil ]
  World class >> primKernelNames [ <primitive: 208> ^#() ]
  "fichiers du noyau chargés au démarrage (noms, dans l'ordre) et leurs sources gardées"
  World class >> kernelFileNames [ ^self primKernelNames ]
  World class >> kernelSource: aName [ ^self primKernelSource: aName ]
  "monde démarré à vide (son tas, ses classes de base : comme au tout début du démarrage), puis
   chaque fichier chargé dans l'ordre : un nom de fichier du noyau prend la source gardée au
   démarrage, sinon le chemin est lu (Fs) ; WorldError si un fichier manque ou échoue"
  World class >> bootFrom: fileNames size: heapBytes [
    | h |
    h := self primBoot: heapBytes into: nil.
    h isNil ifTrue: [^WorldError signal: 'démarrage impossible : mémoire insuffisante (ou depuis un conteneur)'].
    ^(self basicNew setHandle: h) loadFiles: fileNames
  ]
  World class >> bootFromSources: anArray size: heapBytes [
    | h w |
    h := self primBoot: heapBytes into: nil.
    h isNil ifTrue: [^WorldError signal: 'démarrage impossible : mémoire insuffisante (ou depuis un conteneur)'].
    w := self basicNew setHandle: h.
    anArray do: [:src | w load: src].
    ^w
  ]
  "valeur rendue quand la réponse dépasse la limite (distincte de toute valeur copiée)"
  World class >> tooLarge [ ^TooLarge ifNil: [TooLarge := Object new] ]

  "--- modèle propre : clone de l'hôte fait juste après le chargement du noyau (avant toute donnée
   de l'utilisateur : presse-papiers, Workspaces, environnement…) ; les mondes qui doivent être
   isolés des données de la session en sont clonés"
  World class >> makeTemplate: heapBytes [
    | h |
    h := self primNew: heapBytes.
    h isNil ifTrue: [^nil].
    Template := self basicNew setHandle: h.
    ^Template
  ]
  World class >> template [ ^Template ]
  "nouveau monde cloné du monde source (nil : de l'hôte)"
  World class >> cloneOf: aWorld size: heapBytes [
    | h |
    h := self primClone: nil size: heapBytes from: (aWorld isNil ifTrue: [nil] ifFalse: [aWorld handle]).
    h isNil ifTrue: [^WorldError signal: 'conteneur impossible : tas trop petit ou mémoire insuffisante'].
    ^self basicNew setHandle: h
  ]
  World class >> fromTemplate: heapBytes [
    Template isNil ifTrue: [^WorldError signal: 'pas de modèle de conteneur (World makeTemplate:)'].
    ^self cloneOf: Template size: heapBytes
  ]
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
  World class >> new [ ^self new: 16777216 ]
  setHandle: h [ handle := h ]
  handle [ ^handle ]
  isTemplate [ ^self == Template ]
  "redémarre le monde à vide dans ses blocs (même taille, limites gardées) puis charge les fichiers"
  rebootFrom: fileNames [
    (World primBoot: self size into: handle) isNil ifTrue: [^WorldError signal: 'redémarrage impossible'].
    ^self loadFiles: fileNames
  ]
  "nom d'un fichier du noyau → source gardée, sinon chemin lu par Fs"
  loadFiles: fileNames [
    fileNames do: [:f | | src |
      src := (World kernelSource: f) ifNil: [[Fs read: (Fs absolute: f)] on: FileError do: [:e | WorldError signal: f , ' : ' , e messageText]].
      [self load: src] on: WorldError do: [:e | WorldError signal: f , ' : ' , e messageText]]
  ]

  "--- remise à zéro : le monde redevient un clone de la source (nil : l'hôte) dans ses blocs (pas de
   nouvelle mémoire ; ses limites sont gardées)"
  resetFrom: aWorld [
    | r |
    r := World primClone: handle size: self size from: (aWorld isNil ifTrue: [nil] ifFalse: [aWorld handle]).
    r isNil ifTrue: [^WorldError signal: 'remise à zéro impossible'].
    ^self
  ]
  resetFromTemplate [
    Template isNil ifTrue: [^WorldError signal: 'pas de modèle de conteneur'].
    ^self resetFrom: Template
  ]
  size [ ^World primInfo: handle key: 4 ]

  "--- limites (0 = aucune) : mémoire Lisp (octets, cumulée depuis la création ou la remise à zéro ;
   dépassée : le monde meurt), sortie (octets ; au-delà elle est tronquée), réponse (octets copiés
   vers l'hôte ; au-delà : WorldError), temps d'une évaluation (ms ; dépassé : suspendue, raison
   #time), source (octets, aussi pour les compilations faites dans le monde), scellé (pas de
   modification des classes, méthodes ni globales)"
  configure: key value: n [
    (World primConfigure: handle key: key value: n) isNil ifTrue: [^WorldError signal: 'limite invalide'].
    ^n
  ]
  lispQuota: bytes [ self configure: 1 value: bytes ]
  outputLimit: bytes [ self configure: 2 value: bytes ]
  resultLimit: bytes [ self configure: 3 value: bytes ]
  timeLimit: ms [ self configure: 4 value: ms * 1000 ]
  "limite du source de l'utilisateur ; la primitive reçoit en plus la marge de l'enveloppe (wrap:)"
  sourceLimit: bytes [ self configure: 5 value: (bytes = 0 ifTrue: [0] ifFalse: [bytes + 1024]) ]
  sealed: aBoolean [ self configure: 6 value: (aBoolean ifTrue: [1] ifFalse: [0]) ]
  lispQuota [ ^World primInfo: handle key: 11 ]
  outputLimit [ ^World primInfo: handle key: 12 ]
  resultLimit [ ^World primInfo: handle key: 13 ]
  timeLimit [ ^(World primInfo: handle key: 14) // 1000 ]
  sourceLimit [ | n | n := World primInfo: handle key: 15. ^n = 0 ifTrue: [0] ifFalse: [n - 1024] ]
  isSealed [ ^(World primInfo: handle key: 16) = 1 ]
  "mémoire Lisp consommée (octets) ; sortie tronquée ; raison de la dernière suspension"
  lispUsed [ ^World primInfo: handle key: 1 ]
  outputTruncated [ ^(World primInfo: handle key: 2) = 1 ]
  suspendReason [ ^(World primInfo: handle key: 3) = 1 ifTrue: [#time] ifFalse: [#budget] ]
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
    c = 4 ifTrue: [^'mémoire Lisp épuisée (quota)'].
    c = 5 ifTrue: [^'temps dépassé'].
    c = 0 ifTrue: [^nil].
    c > 100 ifTrue: [^'évaluation abandonnée (code ' , (c - 100) printString , ')'].
    ^'erreur fatale'
  ]
  printOn: aStream [ aStream nextPutAll: 'World('; print: handle; nextPutAll: ' '; print: self state; nextPutAll: ')' ]

  "--- injection de code : charge un texte source dans le monde (classes GNU, extend, Eval), comme
   le chargeur de fichiers ; refusé dans un monde scellé ; WorldError si le chargement échoue (les
   messages « error line N: … » du chargeur dans le texte de l'erreur)"
  load: aString [
    | r out |
    self isDead ifTrue: [^WorldError signal: 'conteneur mort : ' , (self deathReason ifNil: ['?'])].
    self isSealed ifTrue: [^WorldError signal: 'conteneur scellé : chargement refusé'].
    self output.
    r := World primLoad: handle source: aString.
    r isNil ifTrue: [^WorldError signal: 'chargement impossible'].
    out := self output.
    r = -2 ifTrue: [^WorldError signal: 'source trop grande'].
    r = -1 ifTrue: [
      ^WorldError signal: 'conteneur mort : ' , (self deathReason ifNil: ['?']) ,
        (out trimSeparators isEmpty ifTrue: [''] ifFalse: [' (' , out trimSeparators splitLines first , ')'])].
    r = 0 ifTrue: [^WorldError signal: 'chargement en erreur : ' , out trimSeparators].
    ^self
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

  "--- évaluation"
  evaluate: aString [ ^self evaluate: aString budget: DefaultBudget ]
  evaluate: aString budget: n [
    | lim |
    lim := self sourceLimit.
    (lim > 0 and: [aString size > lim]) ifTrue: [^WorldError signal: 'source trop grande (' , aString size printString , ' octets)'].
    ^self finish: (World primRun: handle source: (self wrap: aString) budget: n)
  ]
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
    r == World tooLarge ifTrue: [^WorldError signal: 'réponse trop grande'].
    (r isKindOf: Array) ifFalse: [^r].
    (r at: 3) isNil ifFalse: [^WorldError signal: (r at: 3)].
    "valeur non copiable (devenue nil) : son printString"
    ((r at: 1) isNil and: [(r at: 2) ~= 'nil']) ifTrue: [^r at: 2].
    ^r at: 1
  ]

  "--- globales du monde (valeurs copiées)"
  at: aName [
    | r |
    r := World primAt: handle name: aName asString.
    r == World tooLarge ifTrue: [^WorldError signal: 'valeur trop grande ou monde invalide'].
    ^r
  ]
  at: aName put: aValue [
    self isDead ifTrue: [^WorldError signal: 'conteneur mort'].
    World primAt: handle name: aName asString put: aValue.
    ^aValue
  ]
]

SystemDictionary extend [
  primLoadSource: aString [
    <primitive: 205>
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

"modèle propre des conteneurs, fait à la fin du chargement du noyau (dernier fichier) : avant toute
 donnée de la session ; la plus petite taille qui contient le noyau"
Eval [
  World bootTemplateWanted ifTrue: [
    #(3145728 4194304 6291456 8388608 12582912 16777216) do: [:n | World template isNil ifTrue: [World makeTemplate: n]]]
]
