"Compilateur Smalltalk écrit en Smalltalk, étape 8 : cache compilé des textes chargés après le
 démarrage (fichiers donnés à st, extensions, Smalltalk loadSource:, :load du REPL).
 Clé : SHA-256 de la version du format, des sources du compilateur (84-st*.st) et du texte ;
 fichier $HOME/.st/cache/<clé>.stc (au plus MaxEntries, les plus anciens retirés). Contenu (Wire) :
 ce que StLoader a compilé, élément par élément (do-its, classes : variables d'instance, méthodes,
 variables de classe), chaque méthode avec les hypothèses prises à la compilation : variables
 d'instance de la classe, et pour chaque Association du code, variable de classe (#v) ou globale
 (#g). Relecture (StLoader>>replay:source:) : une méthode n'est reprise que si ces hypothèses
 tiennent encore ; sinon (et pour une méthode qui était en erreur), le texte est analysé et la
 méthode compilée comme d'habitude. Les do-its sont toujours réexécutés."
Error subclass: StCacheError [ ]

Object subclass: StCache [
  Version := 'stc1'.
  MaxEntries := 256.
  MinSize := 256.
  CompilerHash := nil.
  Enabled := true.
  "méthodes reprises du cache / recompilées depuis le texte (une hypothèse ne tenait plus)"
  Reused := 0.
  Recompiled := 0.

  StCache class >> enabled: aBoolean [ | old | old := Enabled. Enabled := aBoolean. ^old ]
  StCache class >> enabled [ ^Enabled ]
  StCache class >> stats [ ^{Reused. Recompiled} ]
  StCache class >> resetStats [ Reused := 0. Recompiled := 0 ]
  StCache class >> note: m [ m isNil ifTrue: [Recompiled := Recompiled + 1] ifFalse: [Reused := Reused + 1]. ^m ]
  StCache class >> enabledFor: aString [ ^Enabled and: [aString size >= MinSize and: [self directory notNil]] ]
  "répertoire du cache (créé au besoin dans $HOME), nil sans $HOME existant ou si les fichiers
   sont refusés (conteneur)"
  StCache class >> directory [
    | home d |
    ^[home := Fs getenv: 'HOME'.
      (home isNil or: [home isEmpty or: [(Fs isDirectory: home) not]]) ifTrue: [nil] ifFalse: [
        d := home , '/.st/cache'.
        (Fs isDirectory: d) ifFalse: [
          [Fs mkdir: home , '/.st'] on: Error do: [:e | nil].
          [Fs mkdir: d] on: Error do: [:e | nil]].
        (Fs isDirectory: d) ifTrue: [d] ifFalse: [nil]]] on: Error do: [:e | nil]
  ]
  StCache class >> compilerHash [
    CompilerHash isNil ifTrue: [| s |
      s := WriteStream on: (String new: 65536).
      World kernelFileNames do: [:f | (f startsWith: '84-st') ifTrue: [s nextPutAll: f; nextPutAll: (World kernelSource: f)]].
      CompilerHash := Crypto sha256: s contents].
    ^CompilerHash
  ]
  StCache class >> keyFor: aString [ ^Crypto sha256: Version , self compilerHash , aString ]
  StCache class >> pathFor: key [ ^self directory , '/' , key , '.stc' ]
  "contenu relu (éléments), ou nil (absent, illisible)"
  StCache class >> read: key [
    | p data |
    ^[p := self pathFor: key.
      (Fs exists: p) ifFalse: [nil] ifTrue: [
        data := Wire decode: (Fs read: p).
        ((data isKindOf: Array) and: [data size = 2 and: [(data at: 1) = Version and: [(data at: 2) isKindOf: Array]]])
          ifTrue: [data at: 2] ifFalse: [nil]]] on: Error do: [:e | nil]
  ]
  "écrit ce que le chargement a enregistré (rien si un littéral ne peut pas l'être)"
  StCache class >> write: key record: items [
    | data p tmp |
    [data := Wire encode: {Version. (items collect: [:it | self encodeItem: it]) asArray}.
     p := self pathFor: key.
     tmp := p , '.tmp'.
     Fs write: tmp with: data.
     Fs rename: tmp to: p.
     self prune] on: Error do: [:e | nil]
  ]
  StCache class >> prune [
    | d names |
    d := self directory.
    names := (Fs names: d) select: [:n | n endsWith: '.stc'].
    names size <= MaxEntries ifTrue: [^self].
    names := names asArray sortedCopyBy: [:a :b | (Fs mtime: d , '/' , a) <= (Fs mtime: d , '/' , b)].
    1 to: names size - MaxEntries do: [:i | [Fs unlink: d , '/' , (names at: i)] on: Error do: [:e | nil]]
  ]

  "--- codage (données simples de Wire)"
  StCache class >> encodeItem: it [
    it first == #parseError ifTrue: [^it].
    it first == #doit ifTrue: [^{#doit. self encodeRecord: (it at: 2)}].
    ^{#class. it at: 2. it at: 3. it at: 4. it at: 5. (it at: 6) asArray.
      ((it at: 7) collect: [:e | {e at: 1. e at: 2. self encodeRecord: (e at: 3)}]) asArray.
      it size >= 8 ifTrue: [it at: 8] ifFalse: [nil]}
  ]
  StCache class >> encodeRecord: rec [
    (rec isNil or: [rec first == #error]) ifTrue: [^{#error}].
    ^{#ok. self encodeMethod: (rec at: 2). rec at: 3}
  ]
  StCache class >> encodeMethod: m [
    | code |
    code := String new: (m instVarAt: 5) size.
    1 to: code size do: [:i | code at: i put: (Character value: ((m instVarAt: 5) at: i))].
    ^{m instVarAt: 1. m instVarAt: 2. m instVarAt: 3.
      ((m instVarAt: 4) collect: [:x | self encodeLiteral: x]) asArray.
      code. m instVarAt: 6. m instVarAt: 8. m instVarAt: 9. m instVarAt: 10. m instVarAt: 11}
  ]
  StCache class >> encodeLiteral: x [
    | s |
    (x isNil or: [x == true or: [x == false or: [x isSymbol or: [x class == SmallInteger]]]]) ifTrue: [^x].
    x isInteger ifTrue: [^{#i. x printString}].
    x class == String ifTrue: [^x].
    (x isKindOf: Character) ifTrue: [^{#c. x value}].
    x isFloat ifTrue: [^{#f. x primPrintString}].
    x class == Array ifTrue: [^{#a} , (x collect: [:e | self encodeLiteral: e])].
    x class == ByteArray ifTrue: [
      s := String new: x size.
      1 to: x size do: [:i | s at: i put: (Character value: (x at: i))].
      ^{#b. s}].
    (x isKindOf: CompiledMethod) ifTrue: [^{#m. self encodeMethod: x}].
    x class == Association ifTrue: [
      ^(StCompiler primGlobalAt: x key create: false) == x ifTrue: [{#g. x key}] ifFalse: [{#v. x key}]].
    ^StCacheError signal: 'literal not cacheable: ' , x class name
  ]

  "--- décodage : la méthode, ou nil si une hypothèse ne tient plus"
  StCache class >> method: rec target: target doIt: aBoolean [
    | ivars |
    rec first == #ok ifFalse: [^nil].
    ivars := (target class == Metaclass) ifTrue: [nil] ifFalse: [target instVarAt: 7].
    aBoolean ifFalse: [(rec at: 3) = (ivars isNil ifTrue: [nil] ifFalse: [ivars asArray]) ifFalse: [^nil]].
    ^[self decodeMethod: (rec at: 2) target: target doIt: aBoolean] on: StCacheError do: [:e | nil]
  ]
  StCache class >> decodeMethod: d target: target doIt: aBoolean [
    | m code comp |
    comp := StCompiler new reset: target; yourself.
    m := CompiledMethod basicNew.
    code := ByteArray new: (d at: 5) size.
    1 to: code size do: [:i | code at: i put: ((d at: 5) at: i) value].
    m instVarAt: 1 put: (d at: 1).
    m instVarAt: 2 put: (d at: 2).
    m instVarAt: 3 put: (d at: 3).
    m instVarAt: 4 put: ((d at: 4) collect: [:x | self decodeLiteral: x compiler: comp target: target doIt: aBoolean]) asArray.
    m instVarAt: 5 put: code.
    m instVarAt: 6 put: (d at: 6).
    m instVarAt: 7 put: target.
    m instVarAt: 8 put: (d at: 7).
    m instVarAt: 9 put: (d at: 8).
    m instVarAt: 10 put: (d at: 9).
    m instVarAt: 11 put: (d at: 10).
    ^m
  ]
  StCache class >> decodeLiteral: x compiler: comp target: target doIt: aBoolean [
    | tag a b s |
    (x isKindOf: Array) ifFalse: [^x].
    tag := x first.
    tag == #c ifTrue: [^Character value: (x at: 2)].
    tag == #f ifTrue: [^Float readFrom: (x at: 2)].
    tag == #i ifTrue: [^Integer readFrom: (x at: 2) radix: 10].
    tag == #a ifTrue: [^((x copyFrom: 2 to: x size) collect: [:e | self decodeLiteral: e compiler: comp target: target doIt: aBoolean]) asArray].
    tag == #b ifTrue: [
      s := x at: 2. b := ByteArray new: s size.
      1 to: s size do: [:i | b at: i put: (s at: i) value].
      ^b].
    tag == #m ifTrue: [^self decodeMethod: (x at: 2) target: target doIt: aBoolean].
    tag == #v ifTrue: [
      a := comp classVarAt: (x at: 2).
      a isNil ifTrue: [^StCacheError signal: 'class variable gone'].
      ^a].
    tag == #g ifTrue: [
      (comp classVarAt: (x at: 2)) isNil ifFalse: [^StCacheError signal: 'global shadowed'].
      a := StCompiler primGlobalAt: (x at: 2) create: false.
      a isNil ifFalse: [^a].
      ((comp isUppercase: (x at: 2)) or: [aBoolean]) ifTrue: [^StCompiler primGlobalAt: (x at: 2) create: true].
      ^StCacheError signal: 'global gone'].
    ^StCacheError signal: 'bad literal'
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association ByteArray Character CompiledMethod Crypto Error Float Fs Integer Metaclass Object
  SmallInteger StCompiler String Wire World WriteStream"
