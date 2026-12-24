"Recettes d'image (épique #203, étape 2, #206) : ce qu'une image contient et comment elle démarre,
 décrit par un objet au lieu des options de la CLI. Le texte d'une recette est un tableau littéral de
 paires clé valeur, lu par le parser sans rien exécuter (comme le manifeste des paquets) :
   #(#name 'bureau' #version '1' #packages #(#all) #compiler #smalltalk #heap 67108864
     #steps #(#absorbLoaded #recompileKernel #warmUp) #entry #desktop)
 Les recettes livrées sont des ressources embarquées (st/recipes/NOM.st, ImageRecipe named:). Une
 recette lue n'a pas confiance : clés connues seulement, chaque valeur vérifiée et bornée, sinon
 ImageRecipeError (jamais une autre erreur : cible de fuzz recipe)."
Error subclass: ImageRecipeError [ ]

Object subclass: ImageRecipe [
  | name version description author packages files compiler heap heapMax jitThreshold optThreshold
    worldTemplate steps entry |
  "taille maximale d'un texte de recette (octets)"
  ImageRecipe class >> maxSource [ ^65536 ]
  "taille maximale d'un texte court (nom de paquet, de fichier, description…)"
  ImageRecipe class >> maxText [ ^1024 ]
  "nombre maximal de paquets ou de fichiers d'une recette"
  ImageRecipe class >> maxItems [ ^512 ]
  "clés dans l'ordre d'écriture"
  ImageRecipe class >> keys [
    ^#(#name #version #description #author #packages #files #compiler #heap #heapMax #jitThreshold #optThreshold
      #worldTemplate #steps #entry)
  ]
  "étapes d'initialisation, dans l'ordre où le démarrage les fait : absorbLoaded (sources du noyau
   notées dans les classes), recompileKernel (noyau recompilé par le compilateur Smalltalk),
   worldTemplate (modèle des conteneurs), warmUp (caches de l'écran natif dans l'image)"
  ImageRecipe class >> knownSteps [ ^#(#absorbLoaded #recompileKernel #worldTemplate #warmUp) ]
  "points d'entrée : REPL, bureau, script (les fichiers donnés puis fin), service (pas de REPL)"
  ImageRecipe class >> entries [ ^#(#repl #desktop #script #service) ]
  ImageRecipe class >> compilers [ ^#(#smalltalk #runtime) ]
  "bornes du tas (octets)"
  ImageRecipe class >> minHeap [ ^1048576 ]
  ImageRecipe class >> maxHeap [ ^1099511627776 ]

  "recettes livrées (ressources recipes/NOM.st)"
  ImageRecipe class >> shippedNames [ ^#('bureau' 'minimale' 'serveur') ]
  ImageRecipe class >> named: aName [
    | src |
    (self shippedNames includes: aName) ifFalse: [^ImageRecipeError signal: 'recette inconnue : ' , aName printString].
    src := Fs resource: 'recipes/' , aName , '.st'.
    src isNil ifTrue: [^ImageRecipeError signal: 'recette absente de la VM : ' , aName].
    ^self fromString: src
  ]
  "lecture sans exécution : un seul tableau littéral de paires clé valeur ; sinon ImageRecipeError"
  ImageRecipe class >> fromString: aString [ ^self new read: aString ]

  read: aString [
    | tree stmts value seen |
    aString isString ifFalse: [^ImageRecipeError signal: 'texte attendu'].
    aString size > self class maxSource ifTrue: [^ImageRecipeError signal: 'recette trop grande'].
    tree := [StParser parseDoIt: aString] on: Error do: [:e |
      ^ImageRecipeError signal: 'recette illisible : ' , e messageText asString].
    stmts := tree body statements.
    (tree body temporaries isEmpty and: [stmts size = 1 and: [stmts first isLiteralArray]])
      ifFalse: [^ImageRecipeError signal: 'un tableau littéral attendu'].
    value := stmts first literalArrayValue.
    (value isArray and: [value size even]) ifFalse: [^ImageRecipeError signal: 'paires clé valeur attendues'].
    self setDefaults.
    seen := Set new.
    1 to: value size by: 2 do: [:i | | k |
      k := value at: i.
      (k isSymbol and: [self class keys includes: k]) ifFalse: [^ImageRecipeError signal: 'clé inconnue : ' , k printString].
      (seen includes: k) ifTrue: [^ImageRecipeError signal: 'clé en double : ' , k].
      seen add: k.
      self set: k to: (value at: i + 1)].
    #(#name #packages #entry) do: [:k |
      (seen includes: k) ifFalse: [^ImageRecipeError signal: 'clé obligatoire absente : ' , k]].
    heap > heapMax ifTrue: [^ImageRecipeError signal: 'heap plus grand que heapMax'].
    ^self
  ]
  setDefaults [
    version := '1'. description := ''. author := ''. files := #(). compiler := #smalltalk.
    heap := 67108864. heapMax := 1073741824. jitThreshold := nil. optThreshold := nil.
    worldTemplate := false. steps := #(#absorbLoaded #recompileKernel)
  ]
  set: k to: v [
    k == #name ifTrue: [^name := self checkName: v].
    k == #version ifTrue: [^version := self checkText: v].
    k == #description ifTrue: [^description := self checkText: v].
    k == #author ifTrue: [^author := self checkText: v].
    k == #packages ifTrue: [
      (v isArray and: [v size = 1 and: [(v at: 1) == #all]]) ifTrue: [^packages := #all].
      ^packages := self checkTexts: v].
    k == #files ifTrue: [^files := self checkTexts: v].
    k == #compiler ifTrue: [^compiler := self check: v among: self class compilers].
    k == #heap ifTrue: [^heap := self checkHeap: v].
    k == #heapMax ifTrue: [^heapMax := self checkHeap: v].
    k == #jitThreshold ifTrue: [^jitThreshold := self checkCount: v].
    k == #optThreshold ifTrue: [^optThreshold := self checkCount: v].
    k == #worldTemplate ifTrue: [
      (v == true or: [v == false]) ifFalse: [^ImageRecipeError signal: 'worldTemplate : true ou false'].
      ^worldTemplate := v].
    k == #steps ifTrue: [^steps := self checkSteps: v].
    k == #entry ifTrue: [^entry := self check: v among: self class entries].
    ^ImageRecipeError signal: 'clé inconnue : ' , k
  ]
  checkText: v [
    (v isString and: [v isSymbol not and: [v size <= self class maxText]])
      ifFalse: [^ImageRecipeError signal: 'texte de ' , self class maxText printString , ' caractères au plus attendu'].
    ^v asString
  ]
  checkName: v [
    | s |
    s := self checkText: v.
    (s notEmpty and: [s size <= 64 and: [s allSatisfy: [:c | c isLetter or: [c isDigit or: ['-_.' includes: c]]]]])
      ifFalse: [^ImageRecipeError signal: 'nom : lettres, chiffres, - _ . (64 au plus)'].
    ^s
  ]
  checkTexts: v [
    | r |
    (v isArray and: [v size <= self class maxItems]) ifFalse: [^ImageRecipeError signal: 'liste de textes attendue'].
    r := v collect: [:x | self checkText: x].
    r asSet size = r size ifFalse: [^ImageRecipeError signal: 'élément en double'].
    ^r
  ]
  check: v among: allowed [
    (v isSymbol and: [allowed includes: v]) ifFalse: [^ImageRecipeError signal: 'valeur attendue parmi ' , allowed printString].
    ^v
  ]
  checkHeap: v [
    (v isInteger and: [v between: self class minHeap and: self class maxHeap])
      ifFalse: [^ImageRecipeError signal: 'taille du tas hors des bornes'].
    ^v
  ]
  checkCount: v [
    (v isInteger and: [v between: 0 and: 1000000000]) ifFalse: [^ImageRecipeError signal: 'seuil hors des bornes'].
    ^v
  ]
  checkSteps: v [
    | known |
    (v isArray and: [v allSatisfy: [:s | s isSymbol and: [self class knownSteps includes: s]]])
      ifFalse: [^ImageRecipeError signal: 'étapes attendues parmi ' , self class knownSteps printString].
    v asSet size = v size ifFalse: [^ImageRecipeError signal: 'étape en double'].
    "toujours dans l'ordre du démarrage"
    known := self class knownSteps.
    ^(known select: [:s | v includes: s]) asArray
  ]

  name [ ^name ]
  version [ ^version ]
  description [ ^description ]
  author [ ^author ]
  "noms des paquets, ou #all"
  packages [ ^packages ]
  "fichiers chargés après le noyau"
  files [ ^files ]
  compiler [ ^compiler ]
  heap [ ^heap ]
  heapMax [ ^heapMax ]
  jitThreshold [ ^jitThreshold ]
  optThreshold [ ^optThreshold ]
  worldTemplate [ ^worldTemplate ]
  steps [ ^steps ]
  entry [ ^entry ]
  includesStep: aSymbol [ ^steps includes: aSymbol ]

  "unités du noyau de l'image (noms de fichiers), dans l'ordre de chargement : les paquets nommés et
   ceux qu'ils requièrent ; un paquet inconnu est une erreur de la recette. L'ordre est celui des
   fichiers, égal à l'ordre calculé (KernelPackages loadOrder, vérifié par kernelpackages.st) sans
   analyser tout le noyau"
  unitNames [ ^self unitNamesIn: KernelPackages current ]
  unitNamesIn: ps [
    | wanted order |
    order := World kernelFileNames asArray.
    packages == #all ifTrue: [^order].
    wanted := Set new.
    packages do: [:n | | p |
      p := ps named: n.
      p isNil ifTrue: [^ImageRecipeError signal: 'paquet inconnu : ' , n].
      (ps closureOf: p) do: [:m | wanted addAll: (ps named: m) unitNames]].
    ^order select: [:f | wanted includes: (SystemOrganizer unitStem: f)]
  ]
  "paquets de l'image, requis compris"
  packageNamesIn: ps [
    | r |
    packages == #all ifTrue: [^ps packages collect: [:p | p name]].
    r := OrderedCollection new.
    packages do: [:n | | p |
      p := ps named: n.
      p isNil ifTrue: [^ImageRecipeError signal: 'paquet inconnu : ' , n].
      (ps closureOf: p) do: [:m | (r includes: m) ifFalse: [r add: m]]].
    ^(ps packages select: [:p | r includes: p name]) collect: [:p | p name]
  ]

  "texte de la recette, relu en une recette égale (forme canonique : toutes les clés, dans l'ordre)"
  recipeString [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: '#('.
    self class keys doWithIndex: [:k :i | | v |
      v := self perform: k.
      v isNil ifFalse: [
        i > 1 ifTrue: [s nl; nextPutAll: '  '].
        s nextPutAll: k printString; space.
        self write: v on: s]].
    s nextPut: $).
    ^s contents
  ]
  write: v on: s [
    v == #all ifTrue: [^s nextPutAll: '#(#all)'].
    v isSymbol ifTrue: [^s nextPutAll: v printString].
    v isString ifTrue: [^s nextPutAll: v printString].
    v isArray ifTrue: [
      s nextPutAll: '#('.
      v do: [:x | self write: x on: s] separatedBy: [s space].
      ^s nextPut: $)].
    s print: v
  ]
  = other [ ^other class == self class and: [other recipeString = self recipeString] ]
  hash [ ^self recipeString hash ]
  printOn: aStream [ aStream nextPutAll: 'ImageRecipe '; nextPutAll: name printString ]
  "lignes pour st image info"
  summary [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'recette : ' , name , ' ' , version; nl.
    description isEmpty ifFalse: [s nextPutAll: '  ' , description; nl].
    s nextPutAll: '  paquets : '.
    packages == #all ifTrue: [s nextPutAll: 'tous'] ifFalse: [packages do: [:p | s nextPutAll: p] separatedBy: [s nextPutAll: ', ']].
    s nl; nextPutAll: '  entrée : ' , entry; nextPutAll: ', compilateur : ' , compiler; nl.
    ^s contents
  ]
]

"requires: Error Fs KernelPackages Object OrderedCollection Set StParser String SystemOrganizer World WriteStream"
