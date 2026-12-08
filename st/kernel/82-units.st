"Unités du noyau (plan « sans globales, primitives explicites », étape 5). Chaque fichier du noyau est
 une unité qui déclare, dans un commentaire à sa fin, les noms libres dont elle a besoin :
     requires: Array Character Fs ...   (entre guillemets doubles, sur une ou plusieurs lignes)
 Ce qu'elle fournit se lit dans le fichier : les classes qu'elle définit. Ses noms libres sont les
 globales que désignent ses méthodes, ses Eval [ ], les valeurs initiales de ses variables de classe
 (littéraux du code compilé), plus la superclasse de chaque classe définie et chaque classe étendue,
 sans les noms qu'elle définit elle-même. Les recherches par nom (Smalltalk at: #Foo) n'en sont pas :
 c'est l'étape 7.
 tests/sunit/kernelunits.st vérifie que les requis déclarés sont exactement les noms libres : un
 nouvel usage du réseau, des fichiers ou d'un service se voit dans le diff du fichier.
 Le lien reste celui d'aujourd'hui (mêmes Associations, image identique) ; l'unité est la
 déclaration que le lieur des domaines prendra."
Object subclass: KernelUnit [
  | name source items problems |
  KernelUnit class >> named: aString [ ^self new setName: aString ]
  "les unités du noyau, dans l'ordre de chargement"
  KernelUnit class >> all [ ^World kernelFileNames asArray collect: [:f | self named: f] ]
  "chaque unité à son tour (une seule à la fois en mémoire : textes et éléments sont gros)"
  KernelUnit class >> allDo: aBlock [ World kernelFileNames do: [:f | aBlock value: (self named: f)] ]
  setName: aString [ name := aString ]
  name [ ^name ]
  "le texte, lu au premier besoin (les 143 textes ensemble pèsent plusieurs Mo)"
  source [ ^source ifNil: [source := World kernelSource: name] ]
  "éléments de premier niveau (ModelEnvironment primParse:, sans rien exécuter)"
  items [ ^items ifNil: [items := ModelEnvironment primParse: self source] ]
  "textes qui n'ont pas pu être compilés pendant le calcul des noms libres"
  problems [ ^problems isNil ifTrue: [#()] ifFalse: [problems asArray] ]
  isClassItem: it [ ^(it at: 1) ~~ #eval and: [(it at: 1) ~~ #doit] ]
  "noms (String) des classes définies par l'unité"
  provides [
    ^(self items select: [:it | (self isClassItem: it) and: [(it at: 2) = 0]]) collect: [:it | (it at: 4) asString]
  ]
  "requis déclarés (Strings triées), nil si le fichier n'a pas de commentaire requires:"
  declaredRequires [
    | key i j |
    key := '"requires:'.
    self source.
    i := self lastIndexOf: key.
    i = 0 ifTrue: [^nil].
    j := i + key size.
    [j <= source size and: [(source at: j) ~= $"]] whileTrue: [j := j + 1].
    ^(source copyFrom: i + key size to: j - 1) substrings asSortedCollection asArray
  ]
  lastIndexOf: aString [
    | i |
    i := source size - aString size + 1.
    [i >= 1] whileTrue: [
      (source at: i) = $" ifTrue: [((source copyFrom: i to: i + aString size - 1) = aString) ifTrue: [^i]].
      i := i - 1].
    ^0
  ]
  "noms libres (Strings triées)"
  freeNames [
    | names own |
    names := Set new.
    problems := OrderedCollection new.
    own := self provides asSet.
    self items do: [:it |
      (self isClassItem: it)
        ifTrue: [self noteClassItem: it into: names]
        ifFalse: [self noteDoit: (it at: 2) in: UndefinedObject into: names]].
    ^(names reject: [:n | own includes: n]) asSortedCollection asArray
  ]
  noteClassItem: it into: names [
    | cls |
    (it at: 2) = 0
      ifTrue: [(it at: 3) isNil ifFalse: [names add: (it at: 3) asString]]
      ifFalse: [names add: (it at: 4) asString].
    cls := Smalltalk at: (it at: 4) asSymbol ifAbsent: [nil].
    cls isNil ifTrue: [^problems add: name , ' : classe ' , (it at: 4) asString , ' absente'].
    (it at: 6) do: [:p | (p at: 2) isNil ifFalse: [
      self noteCompiled: 'zzUnitInit ^(' , (p at: 2) , ')' in: cls class into: names]].
    (it at: 7) do: [:m | (m at: 3) isNil ifFalse: [
      self noteMethod: (m at: 3) selector: (m at: 2) in: ((m at: 1) ifTrue: [cls class] ifFalse: [cls]) into: names]]
  ]
  "la méthode installée si c'est bien ce texte (une unité suivante a pu la redéfinir), sinon le texte compilé"
  noteMethod: aString selector: aSymbol in: aClass into: names [
    | live |
    live := aClass compiledMethodAt: aSymbol ifAbsent: [nil].
    (live notNil and: [live source = aString]) ifTrue: [^self noteCode: live into: names].
    self noteCompiled: aString in: aClass into: names
  ]
  "un Eval, une instruction isolée, une valeur initiale : compilés comme le corps d'une méthode"
  noteDoit: aString in: aClass into: names [
    self noteCompiled: 'zzUnitDoit ' , (String with: Character lf) , (self bodyOf: aString) in: aClass into: names
  ]
  "le corps d'un Eval [ … ] (le texte gardé par le parser comprend l'enveloppe)"
  bodyOf: aString [
    | t i j |
    t := aString trimSeparators.
    (t startsWith: 'Eval') ifFalse: [^t].
    i := t indexOf: $[.
    j := t size.
    [j > i and: [(t at: j) ~= $]]] whileTrue: [j := j - 1].
    ^(i = 0 or: [j <= i]) ifTrue: [t] ifFalse: [t copyFrom: i + 1 to: j - 1]
  ]
  noteCompiled: aString in: aClass into: names [
    | m |
    m := StCompiler compile: aString in: aClass install: false.
    m isCompileError ifTrue: [^problems add: name , ' : ' , m messageText , ' dans ' , aString printString].
    self noteCode: m into: names
  ]
  "globales désignées par les littéraux de aCode et de ses blocs (pas les variables de classe)"
  noteCode: aCode into: names [
    | lits |
    lits := aCode literals.
    lits isNil ifTrue: [^self].
    lits do: [:l |
      (l isKindOf: CompiledMethod)
        ifTrue: [self noteCode: l into: names]
        ifFalse: [((l isKindOf: Association) and: [l key isString and: [(StCompiler primGlobalAt: l key asString create: false) == l]])
          ifTrue: [names add: l key asString]]]
  ]
  "écart entre requis déclarés et noms libres : #(manquants enTrop)"
  discrepancy [
    | free declared |
    free := self freeNames.
    declared := self declaredRequires ifNil: [#()].
    ^Array with: (free reject: [:n | declared includes: n]) with: (declared reject: [:n | free includes: n])
  ]
  "le commentaire à écrire à la fin du fichier (lignes de 110 colonnes au plus)"
  requiresComment [
    | s col |
    s := WriteStream on: String new.
    s nextPutAll: '"requires:'.
    col := 10.
    self freeNames do: [:n |
      col + n size + 1 > 110 ifTrue: [s nl; nextPutAll: '  '. col := 2] ifFalse: [s space. col := col + 1].
      s nextPutAll: n.
      col := col + n size].
    s nextPut: $".
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'KernelUnit '; nextPutAll: name ]
]

"Recherche d'une classe par son nom pour la persistance et les échanges (étape 8) : le seul endroit
 où un nom lu dans une base objet devient une classe. Deux formes :
 - le nom canonique, 'Foo' : celui que les bases, images et messages existants gardent, inchangé ;
 - le nom qualifié par l'unité qui définit la classe, '85-files.st::Fs' : il ne désigne la classe que si
   elle vient bien de cette unité. C'est le nom qui servira hors de l'instance canonique du noyau
   (domaines liés autrement, plan des domaines) ; aujourd'hui il se lit partout où le nom se lit."
Object subclass: ClassRegistry [
  ClassRegistry class >> separator [ ^'::' ]
  "la classe de ce nom (canonique ou qualifié), nil si aucune"
  ClassRegistry class >> classNamed: aString [
    | s i c |
    s := aString asString.
    i := s indexOfSubstring: self separator.
    i = 0 ifTrue: [^self canonicalClassNamed: s].
    c := self canonicalClassNamed: (s copyFrom: i + self separator size to: s size).
    (c notNil and: [(self unitOf: c) = (s copyFrom: 1 to: i - 1)]) ifTrue: [^c].
    ^nil
  ]
  ClassRegistry class >> canonicalClassNamed: aString [
    | c |
    c := Smalltalk at: aString asSymbol ifAbsent: [nil].
    ^(c notNil and: [c isClass]) ifTrue: [c] ifFalse: [nil]
  ]
  "unité (nom du fichier chargé, '85-files.st') qui a défini la classe, nil si inconnue (classe créée par
   le runtime ou par programme)"
  ClassRegistry class >> unitOf: aClass [ ^SystemOrganizer live unitOf: aClass name ]
  ClassRegistry class >> qualifiedNameOf: aClass [
    | u |
    u := self unitOf: aClass.
    ^u isNil ifTrue: [aClass name asString] ifFalse: [u , self separator , aClass name]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Character CompiledMethod ModelEnvironment Object OrderedCollection Set Smalltalk
  StCompiler String SystemOrganizer UndefinedObject World WriteStream"
