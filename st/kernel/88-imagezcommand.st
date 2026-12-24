"Migration des images préservées, étape 8 (épique #70) : la chaîne complète, sa politique de
 compatibilité et la commande `st image …` (en Smalltalk ; le binaire ne fait que lui passer ses
 arguments).

 Politique : le runtime de contrat N importe une image de contrat N telle quelle ; une image de
 contrat N-1 est migrée à la volée à l'import (code traduit par les noms, tables de hachage rangées
 à nouveau si la fonction a changé) ; plus ancienne, elle est refusée : `st image migrate` la fait
 passer par la chaîne complète. Une image dont la disposition des objets diffère (lignes du contrat
 autres que les opcodes, primitives, sélecteurs spéciaux, méthodes rapides et hachage) demande un
 changelog du noyau pour cette version (ImageMigrationChain class >> kernelChangelogFor:, aucun pour
 l'instant) : sans lui, refus."

Object subclass: ImageMigrationChain [
  | report changelog |
  "lignes du contrat que la chaîne sait traduire (le reste décrit la disposition des objets)"
  "lignes du contrat que la chaîne traduit par les noms : les racines aussi (écrites dans l'ordre
   du contrat cible, une racine nouvelle vide ; une racine exigée absente fait échouer l'éditeur)"
  ImageMigrationChain class >> translatableWords [ ^#('contract' 'opcode' 'primitive' 'special' 'arith' 'quick' 'hash' 'root' 'retired') ]
  "#direct, #migrate (à la volée) ou #refuse, pour une image de contrat v sous un runtime de contrat n"
  ImageMigrationChain class >> policyFor: v current: n [
    v = n ifTrue: [^#direct].
    v = (n - 1) ifTrue: [^#migrate].
    ^#refuse
  ]
  "changelog du noyau d'une version du contrat à la suivante (disposition des objets) : aucun"
  ImageMigrationChain class >> kernelChangelogFor: v [ ^nil ]
  "le service des fichiers : celui des images (ImageFile class >> files)"
  ImageMigrationChain class >> fs [ ^ImageFile files ]
  changelog: anImageChangelogOrNil [ changelog := anImageChangelogOrNil ]
  report [ ^report ]
  note: aString [ report add: aString ]
  layoutOf: aContract [
    ^(aContract text splitLines reject: [:l | | w |
      w := l lines.
      w isEmpty or: [self class translatableWords includes: w first]]) asArray
  ]
  "src → dst (chemins) : contrat du runtime, puis les étapes du changelog ; dst vérifiée ; rend le rapport"
  migrate: src to: dst [
    | f c cur e part steps |
    report := OrderedCollection new.
    (self class fs exists: dst) ifTrue: [^ImageMigrationError new signal: 'image: ' , dst , ' exists'].
    f := ImageFile read: src.
    c := f header contract.
    c isNil ifTrue: [^ImageFormatError new signal: 'image: no contract description'].
    cur := ImageContract current.
    self note: 'from contract ' , c version printString , ' schema ' , ((f header at: 'schema') ifNil: ['0']) , ' to contract ' , cur version printString.
    (ImageVerifier on: (ImageHeap on: f contract: c)) check.
    part := dst , '.part0'.
    c text = cur text
      ifTrue: [part := src]
      ifFalse: [
        (self layoutOf: c) = (self layoutOf: cur) ifFalse: [
          (c version + 1 to: cur version) do: [:v | (self class kernelChangelogFor: v) isNil ifTrue: [
            ^ImageMigrationError new signal: 'image: the object layout of contract ' , c version printString , ' differs and there is no kernel changelog to contract ' , v printString]]].
        e := ImageEditor on: (ImageHeap on: f contract: c).
        self note: 'translated code: ' , e translateCode printString , ' methods'.
        (c linesAt: 'hash') = (cur linesAt: 'hash') ifFalse: [| r |
          r := e rehashCollections: nil.
          self note: 'rehashed tables: ' , (r at: 1) printString , ', by simulated hash: ' , (r at: 2) printString , ', deferred: ' , (r at: 3) printString].
        e writeTo: part.
        self notesOf: part].
    changelog isNil
      ifTrue: [part = src ifTrue: [self copy: src to: dst] ifFalse: [self class fs rename: part to: dst]]
      ifFalse: [
        steps := changelog migrate: part to: dst.
        part = src ifFalse: [self class fs unlink: part].
        steps isEmpty
          ifTrue: [self note: 'schema: nothing to apply']
          ifFalse: [steps do: [:s | self note: 'step ' , s from printString , ' -> ' , s to printString , ' ' , s name]].
        steps isEmpty ifFalse: [self notesOf: dst]].
    (ImageVerifier on: (ImageHeap read: dst)) check.
    self note: 'verified ' , dst.
    ^report
  ]
  "ce que le journal de la dernière écriture dit des objets et des avertissements"
  notesOf: aPath [
    | j |
    j := ImageJournal of: (ImageFile read: aPath).
    (j linesAt: 'objects') isEmpty ifFalse: [self note: 'objects ' , (j linesAt: 'objects') last].
    (j linesAt: 'step') do: [:l |
      ((l startsWith: 'kept ') or: [l startsWith: 'defer '])
        ifTrue: [(report includes: 'warning: ' , l) ifFalse: [self note: 'warning: ' , l]]]
  ]
  copy: src to: dst [ (ImageRewriter read: src) writeTo: dst ]
]

ImageLoader class extend [
  "politique de compatibilité (install:thenEvaluate:) : contrat N tel quel, N-1 migré à la volée
   (à côté : chemin.contractN), plus ancien refusé"
  compatiblePath: aPath [
    | c p tmp |
    c := (ImageFile read: aPath) header contract.
    c isNil ifTrue: [^aPath].
    p := ImageMigrationChain policyFor: c version current: ImageContract current version.
    (p = #direct or: [c version > ImageContract current version]) ifTrue: [^aPath].
    p = #refuse ifTrue: [
      ^ImageFormatError new signal: 'image: contract ' , c version printString , ' is too old for this runtime (contract ' , ImageContract current version printString , ') : st image migrate'].
    tmp := aPath , '.contract' , ImageContract current version printString.
    (ImageMigrationChain fs exists: tmp) ifTrue: [ImageMigrationChain fs unlink: tmp].
    ImageMigrationChain new migrate: aPath to: tmp.
    ^tmp
  ]
]

"Commande `st image SOUS-COMMANDE …` : rapport sur le Transcript, code de sortie 0 ou 1"
Object subclass: ImageCommand [
  | status out |
  ImageCommand class >> usage [
    ^'usage: st [FICHIERS.st] image COMMANDE
  info IMAGE                                   en-tête, contrat, objets, journal
  verify IMAGE                                 vérification complète
  migrate IMAGE -o SORTIE [--changelog F]      chaîne complète (contrat, puis étapes du changelog)
  start IMAGE [--eval TEXTE]                   importe l''image et évalue le texte
  save SORTIE                                  écrit le système (après les FICHIERS)
  build RECETTE -o SORTIE                      construit l''image d''une recette dans une VM enfant
  build RECETTE --snapshot [-m TEXTE]          (bureau, serveur, minimale ou FICHIER.st)
  recipes                                      recettes livrées (bureau, serveur, minimale)
  check RECETTE                                vérifie une recette sans rien construire
  derive SRC [--add P] [--remove P] [--shake] [--force] [--changelog F] (-o SORTIE | --snapshot)
                                               image dérivée d''une image, d''un snapshot ou d''une recette
snapshots (magasin : --store DIR, sinon $ST_IMAGE_STORE, sinon ~/.st/images) :
  list                                         arbre des snapshots (sans lire aucune image)
  info SNAP                                    méta-informations, filiation, étiquettes
  snapshot [-m TEXTE] [--name N] [IMAGE [--parent SNAP]]
                                               le système (après les FICHIERS) ou un fichier
  open SNAP [--eval TEXTE]                     importe le snapshot (le suivant en sera un enfant)
  diff A B                                     classes et méta-informations qui diffèrent
  tag SNAP NOM                                 étiquette (déplacée si elle existe)
  migrate SNAP [--changelog F] [-m TEXTE]      enfant migré par la chaîne complète
  export SNAP -o FICHIER, import FICHIER       fichier à partager (manifeste compris)
  delete SNAP, prune                           retrait explicite d''une feuille ; pages orphelines'
  ]
  ImageCommand class >> cliRun: args [
    | c |
    c := self new out: Transcript.
    c run: args asArray.
    self exit: c status.
    ^c status
  ]
  "code de sortie du programme (texte évalué par start --eval : résultat des tests de l'image)"
  ImageCommand class >> exit: n [ ^ImageMigrationChain fs sys: 75 a: n printString b: '' ]
  "la commande, son rapport rendu au lieu d'être écrit : #(code lignes)"
  ImageCommand class >> capture: args [
    | c s |
    s := WriteStream on: (String new: 1000).
    c := self new out: s.
    c run: args asArray.
    ^{c status. s contents splitLines}
  ]
  status [ ^status ifNil: [0] ]
  out: aStream [ out := aStream ]
  say: aString [ out nextPutAll: aString; nl ]
  fail: aString [ self say: aString. status := 1 ]
  run: args [
    | cmd |
    args isEmpty ifTrue: [^self fail: self class usage].
    cmd := args first.
    ^[(#('info' 'verify' 'migrate' 'start' 'save' 'list' 'snapshot' 'open' 'diff' 'tag' 'export' 'import' 'delete' 'prune' 'build' 'check' 'derive' 'recipes') includes: cmd)
        ifTrue: [self perform: (cmd , ':') asSymbol with: (args copyFrom: 2 to: args size)]
        ifFalse: [self fail: self class usage]]
      on: Error do: [:x | self fail: x messageText. x return: nil]
  ]
  option: aName in: args [
    | i |
    i := args indexOf: aName.
    (i = 0 or: [i = args size]) ifTrue: [^nil].
    ^args at: i + 1
  ]
  "arguments qui ne sont ni une option ni sa valeur"
  positional: args [
    | out i |
    out := OrderedCollection new. i := 1.
    [i <= args size] whileTrue: [
      ((args at: i) startsWith: '-') ifTrue: [i := i + 2] ifFalse: [out add: (args at: i). i := i + 1]].
    ^out
  ]
  info: args [
    | j |
    (self positional: args) size = 1 ifFalse: [^self fail: self class usage].
    (self isFile: (self positional: args) first) ifFalse: [^self snapInfo: args].
    args size = 1 ifFalse: [^self fail: self class usage].
    self say: (ImageInspector read: args first) report.
    j := ImageJournal of: (ImageFile read: args first).
    self say: 'migrations: ' , j migrationCount printString.
    (j linesAt: 'step') do: [:l | self say: 'step: ' , l]
  ]
  verify: args [
    | problems |
    args size = 1 ifFalse: [^self fail: self class usage].
    problems := (ImageVerifier on: (ImageHeap read: args first)) verify.
    problems isEmpty ifTrue: [^self say: 'ok'].
    problems do: [:p | self say: p].
    status := 1
  ]
  migrate: args [
    | src dst cl chain |
    src := (self positional: args) isEmpty ifTrue: [nil] ifFalse: [(self positional: args) first].
    dst := self option: '-o' in: args.
    (src notNil and: [dst isNil and: [(self isFile: src) not]]) ifTrue: [^self snapMigrate: args].
    (src isNil or: [dst isNil]) ifTrue: [^self fail: self class usage].
    chain := ImageMigrationChain new.
    cl := self option: '--changelog' in: args.
    cl isNil ifFalse: [chain changelog: (ImageChangelog fromText: (ImageMigrationChain fs read: cl))].
    (chain migrate: src to: dst) do: [:l | self say: l]
  ]
  start: args [
    | p |
    p := self positional: args.
    p size = 1 ifFalse: [^self fail: self class usage].
    ImageLoader install: p first thenEvaluate: ((self option: '--eval' in: args) ifNil: ['true'])
  ]
  save: args [
    args size = 1 ifFalse: [^self fail: self class usage].
    ImageWriter snapshotTo: args first.
    self say: 'saved ' , args first
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Error ImageChangelog ImageContract ImageEditor ImageFile ImageFormatError ImageHeap ImageInspector ImageJournal ImageLoader ImageMigrationError ImageRewriter ImageVerifier ImageWriter Object OrderedCollection String Transcript WriteStream"
