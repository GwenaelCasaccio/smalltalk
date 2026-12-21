"Raccourcis et actions, objets de première classe (plan des applications du bureau, étape 1).
 KeyChord = une touche avec ses modificateurs (lue de 'Ctrl-Shift-S', réécrite à l'identique) ;
 KeySequence = une suite d'accords ('Ctrl-X Ctrl-S', à la Emacs) ; Keymap = accord -> action (nom
 ou Action) ou sous-keymap de préfixe ; Action = une commande nommée (libellé, aide, bloc reçu avec
 sa cible, conditions « active » et « cochée »). Les keymaps sont essayées en couches (widget,
 dialogue, fenêtre, application, bureau) par un KeyDispatcher, qui garde l'état d'un préfixe en
 cours."

Object subclass: KeyChord [
  | code mods |
  "modificateurs : bits 1 Shift, 2 Alt, 4 Ctrl, 8 Super (comme les événements : bits 24..)"
  Names := nil.
  CodeNames := nil.
  KeyChord class >> code: c mods: m [ ^self new setCode: c mods: m ]
  KeyChord class >> names [
    Names isNil ifTrue: [
      Names := Dictionary new.
      Names at: 'Enter' put: Key enter; at: 'Return' put: Key enter; at: 'Tab' put: Key tab;
        at: 'Escape' put: Key escape; at: 'Esc' put: Key escape; at: 'Backspace' put: Key backspace;
        at: 'Delete' put: Key delete; at: 'Del' put: Key delete; at: 'Insert' put: Key insert;
        at: 'Up' put: Key up; at: 'Down' put: Key down; at: 'Left' put: Key left; at: 'Right' put: Key right;
        at: 'Home' put: Key home; at: 'End' put: Key end; at: 'PageUp' put: Key pageUp;
        at: 'PageDown' put: Key pageDown; at: 'Space' put: 32.
      1 to: 12 do: [:i | Names at: 'F' , i printString put: (Key function: i)]].
    ^Names
  ]
  "accord d'un événement du terminal (souris exclue) ; une majuscule seule devient Shift-lettre"
  KeyChord class >> fromEvent: ev [
    | c m |
    c := Key code: ev. m := ev // 16777216.
    (c between: 65 and: 90) ifTrue: [c := c + 32. m := m bitOr: 1].
    ^self code: c mods: m
  ]
  "'Ctrl-Alt-Shift-Super-x' (aussi Cmd, ⌘, Meta = Alt ; insensible à la casse des modificateurs),
   x = lettre (Q = q : Shift seulement s'il est écrit), chiffre, caractère, ou nom (Enter, F5,
   PageUp…) ; nil si illisible"
  KeyChord class >> parse: aString [
    | parts m key c |
    aString isEmpty ifTrue: [^nil].
    aString = '-' ifTrue: [^self code: 45 mods: 0].
    parts := (aString endsWith: '--')
      ifTrue: [((aString copyFrom: 1 to: aString size - 2) splitOn: $-) , #('-')]
      ifFalse: [aString splitOn: $-].
    m := 0.
    1 to: parts size - 1 do: [:i | | p |
      p := (parts at: i) asLowercase.
      p = 'shift' ifTrue: [m := m bitOr: 1] ifFalse: [
      (p = 'alt' or: [p = 'meta' or: [p = 'option']]) ifTrue: [m := m bitOr: 2] ifFalse: [
      (p = 'ctrl' or: [p = 'control']) ifTrue: [m := m bitOr: 4] ifFalse: [
      (p = 'super' or: [p = 'cmd' or: [p = '⌘']]) ifTrue: [m := m bitOr: 8] ifFalse: [^nil]]]]].
    key := parts last.
    key isEmpty ifTrue: [^nil].
    c := self names at: key ifAbsent: [nil].
    c isNil ifTrue: [
      (key utf8Size = 1) ifFalse: [^nil].
      c := key codePoints first.
      (c between: 65 and: 90) ifTrue: [c := c + 32]].
    ^self code: c mods: m
  ]
  setCode: c mods: m [ code := c. mods := m ]
  code [ ^code ]
  mods [ ^mods ]
  isShift [ ^(mods bitAnd: 1) ~= 0 ]
  isAlt [ ^(mods bitAnd: 2) ~= 0 ]
  isCtrl [ ^(mods bitAnd: 4) ~= 0 ]
  isSuper [ ^(mods bitAnd: 8) ~= 0 ]
  "événement du terminal qui produit cet accord"
  asEvent [ ^code + (mods * 16777216) ]
  "l'accord n'est distinct d'une autre touche qu'avec le protocole clavier kitty (Ctrl-M = Entrée,
   Ctrl-I = Tab, Ctrl-[ = Échap, ⌘)"
  needsKitty [ ^self isSuper or: [self isCtrl and: [#(109 105 91) includes: code]] ]
  KeyChord class >> codeNames [
    CodeNames isNil ifTrue: [
      CodeNames := Dictionary new.
      self names keysAndValuesDo: [:k :v | (#('Return' 'Esc' 'Del') includes: k) ifFalse: [CodeNames at: v put: k]]].
    ^CodeNames
  ]
  keyName [
    (self class codeNames at: code ifAbsent: [nil]) ifNotNil: [:k | ^k].
    "une lettre seule s'écrit telle quelle (d) ; avec un modificateur, en majuscule (Ctrl-D)"
    (code between: 97 and: 122) ifTrue: [^String with: (Character value: (mods = 0 ifTrue: [code] ifFalse: [code - 32]))].
    ^String fromCodePoints: (Array with: code)
  ]
  printOn: aStream [
    self isCtrl ifTrue: [aStream nextPutAll: 'Ctrl-'].
    self isAlt ifTrue: [aStream nextPutAll: 'Alt-'].
    self isShift ifTrue: [aStream nextPutAll: 'Shift-'].
    self isSuper ifTrue: [aStream nextPutAll: 'Super-'].
    aStream nextPutAll: self keyName
  ]
  displayString [ ^self printString ]
  = other [ ^(other isKindOf: KeyChord) and: [code = other code and: [mods = other mods]] ]
  hash [ ^code * 16 + mods ]
]

Object subclass: KeySequence [
  | chords |
  KeySequence class >> chords: anArray [ ^self new setChords: anArray asArray ]
  "'Ctrl-X Ctrl-S' : accords séparés par des blancs ; nil si l'un est illisible"
  KeySequence class >> parse: aString [
    | cs |
    cs := aString substrings collect: [:p | KeyChord parse: p].
    (cs isEmpty or: [cs anySatisfy: [:c | c isNil]]) ifTrue: [^nil].
    ^self chords: cs
  ]
  setChords: anArray [ chords := anArray ]
  chords [ ^chords ]
  size [ ^chords size ]
  first [ ^chords first ]
  isPrefixed [ ^chords size > 1 ]
  needsKitty [ ^chords anySatisfy: [:c | c needsKitty] ]
  printOn: aStream [ chords doWithIndex: [:c :i | i > 1 ifTrue: [aStream space]. aStream print: c] ]
  displayString [ ^self printString ]
  = other [ ^(other isKindOf: KeySequence) and: [chords = other chords] ]
  hash [ ^chords hash ]
]

"Commande nommée. Le bloc reçoit la cible de la couche qui l'exécute (bureau, application,
 fenêtre…) ; enabled / checked : blocs [:cible | booléen] (nil : toujours active, jamais cochée)"
Object subclass: Action [
  | name label help block enabled checked category shortcut visible group |
  Action class >> name: aSymbol label: aString do: aBlock [ ^self new setName: aSymbol label: aString do: aBlock ]
  Action class >> name: aSymbol label: aString help: helpString do: aBlock [
    ^(self name: aSymbol label: aString do: aBlock) help: helpString; yourself
  ]
  setName: aSymbol label: aString do: aBlock [ name := aSymbol asSymbol. label := aString. block := aBlock. help := '' ]
  name [ ^name ]
  label [ ^I18n ui: label ]
  label: aString [ label := aString ]
  help [ ^I18n ui: help ]
  help: aString [ help := aString ]
  category [ ^category ]
  category: aString [ category := aString ]
  block [ ^block ]
  enabled: aBlock [ enabled := aBlock ]
  checked: aBlock [ checked := aBlock ]
  "visible : bloc [:cible | booléen] ; une action invisible n'est ni dans les menus, ni dans la palette,
   ni exécutée par une touche (nil : toujours visible)"
  visible: aBlock [ visible := aBlock ]
  isVisibleFor: aTarget [ ^visible isNil or: [(visible value: aTarget) == true] ]
  isEnabledFor: aTarget [ ^(self isVisibleFor: aTarget) and: [enabled isNil or: [(enabled value: aTarget) == true]] ]
  isCheckedFor: aTarget [ ^checked notNil and: [(checked value: aTarget) == true] ]
  isCheckable [ ^checked notNil ]
  "exécute l'action pour aTarget ; rend vrai si elle a été exécutée (active)"
  runFor: aTarget [
    (self isEnabledFor: aTarget) ifFalse: [^false].
    block numArgs = 0 ifTrue: [block value] ifFalse: [block value: aTarget].
    ^true
  ]
  printOn: aStream [ aStream nextPutAll: 'Action '; print: name ]
]

"Ensemble d'actions par nom (celles d'un bureau, d'une application, d'une fenêtre)"
Object subclass: ActionSet [
  | actions order |
  ActionSet class >> new [ ^self basicNew setUp ]
  setUp [ actions := Dictionary new. order := OrderedCollection new ]
  add: anAction [
    (actions includesKey: anAction name) ifFalse: [order add: anAction name].
    actions at: anAction name put: anAction.
    ^anAction
  ]
  name: aSymbol label: aString do: aBlock [ ^self add: (Action name: aSymbol label: aString do: aBlock) ]
  at: aSymbol [ ^actions at: aSymbol asSymbol ifAbsent: [nil] ]
  includes: aSymbol [ ^actions includesKey: aSymbol asSymbol ]
  do: aBlock [ order do: [:n | aBlock value: (actions at: n)] ]
  asArray [ ^order asArray collect: [:n | actions at: n] ]
  size [ ^order size ]
  isEmpty [ ^order isEmpty ]
]

"accord -> nom d'action (Symbol), Action, ou Keymap (préfixe d'une séquence)"
Object subclass: Keymap [
  | name bindings printable order version seqCache |
  Registry := nil.
  Keymap class >> new [ ^self basicNew setName: nil ]
  Keymap class >> named: aName [ ^self basicNew setName: aName ]
  "keymaps partagées par nom (#desktop, #editor…) : celles que ~/.st/keys.st modifie"
  Keymap class >> registry [ Registry isNil ifTrue: [Registry := Dictionary new]. ^Registry ]
  Keymap class >> shared: aName [ ^self registry at: aName asSymbol ifAbsent: [self registry at: aName asSymbol put: (self named: aName asSymbol)] ]
  Keymap class >> shared: aName ifAbsent: aBlock [ ^self registry at: aName asSymbol ifAbsent: aBlock ]
  "~/.st/keys.st (ou aPath) évalué : (Keymap shared: #desktop) bind: 'Alt-Q' to: #quit… ; nil si
   tout va bien, sinon le message d'erreur"
  Keymap class >> loadUserBindings [
    | home |
    home := Fs getenv: 'HOME'.
    (home isNil or: [home isEmpty]) ifTrue: [^nil].
    ^self loadBindingsFrom: home , '/.st/keys.st'
  ]
  Keymap class >> loadBindingsFrom: aPath [
    (Fs exists: aPath) ifFalse: [^nil].
    ^[Compiler evaluate: (Fs read: aPath). nil] on: Error do: [:e | aPath , ' : ' , e messageText]
  ]
  setName: aName [ name := aName. bindings := Dictionary new. printable := 0. order := OrderedCollection new. version := 0 ]
  "change à chaque liaison ou retrait (caches : séquences par action, pied de page)"
  version [ ^version ]
  changed [ version := version + 1. seqCache := nil ]
  "lie-t-elle un caractère tapé sans modificateur ? (sinon le dispatcher n'a pas à voir la frappe)"
  bindsPrintable [ ^printable > 0 ]
  name [ ^name ]
  "lie la séquence (texte ou KeySequence, ou KeyChord) à une action (nom ou Action)"
  bind: aSequence to: anAction [
    | seq map |
    seq := self sequenceOf: aSequence.
    map := self.
    1 to: seq size - 1 do: [:i | | c sub |
      c := seq chords at: i.
      sub := map lookup: c.
      (sub isKindOf: Keymap) ifFalse: [sub := Keymap new. map basicBind: c to: sub].
      map := sub].
    map basicBind: seq chords last to: anAction.
    self changed.
    ^anAction
  ]
  unbind: aSequence [
    | seq map |
    seq := self sequenceOf: aSequence.
    map := self.
    1 to: seq size - 1 do: [:i | map := map lookup: (seq chords at: i). (map isKindOf: Keymap) ifFalse: [^nil]].
    self changed.
    ^map basicUnbind: seq chords last
  ]
  sequenceOf: x [
    | s |
    (x isKindOf: KeySequence) ifTrue: [^x].
    (x isKindOf: KeyChord) ifTrue: [^KeySequence chords: (Array with: x)].
    s := KeySequence parse: x.
    s isNil ifTrue: [^self error: 'raccourci illisible : ' , x printString].
    ^s
  ]
  basicBind: aChord to: v [
    (bindings includesKey: aChord) ifFalse: [
      order add: aChord.
      (self isPrintable: aChord) ifTrue: [printable := printable + 1]].
    bindings at: aChord put: v
  ]
  basicUnbind: aChord [
    ((bindings includesKey: aChord) and: [self isPrintable: aChord]) ifTrue: [printable := printable - 1].
    order remove: aChord ifAbsent: [nil].
    ^bindings removeKey: aChord ifAbsent: [nil]
  ]
  isPrintable: aChord [ ^(aChord mods bitAnd: 14) = 0 and: [Key isPrintable: aChord code] ]
  lookup: aChord [ ^bindings at: aChord ifAbsent: [nil] ]
  isEmpty [ ^bindings isEmpty ]
  "séquences et valeurs (action ou nom), préfixes dépliés, triées par écriture"
  bindingsDo: aBlock [ self bindingsDo: aBlock prefix: #() ]
  bindingsDo: aBlock prefix: chords [
    (bindings keys asArray sort: [:a :b | a printString <= b printString]) do: [:c | | v seq |
      v := bindings at: c.
      seq := chords , (Array with: c).
      (v isKindOf: Keymap)
        ifTrue: [v bindingsDo: aBlock prefix: seq]
        ifFalse: [aBlock value: (KeySequence chords: seq) value: v]]
  ]
  "séquences liées à l'action de ce nom, dans l'ordre des liaisons (la première est celle des menus)"
  sequencesFor: aName [
    seqCache isNil ifTrue: [
      seqCache := IdentityDictionary new.
      self orderedBindingsDo: [:seq :v | | n |
        n := (v isKindOf: Action) ifTrue: [v name] ifFalse: [v].
        (seqCache at: n ifAbsent: [seqCache at: n put: OrderedCollection new]) add: seq] prefix: #()].
    ^seqCache at: aName asSymbol ifAbsent: [#()]
  ]
  orderedBindingsDo: aBlock prefix: chords [
    order do: [:c | | v seq |
      v := bindings at: c.
      seq := chords , (Array with: c).
      (v isKindOf: Keymap)
        ifTrue: [v orderedBindingsDo: aBlock prefix: seq]
        ifFalse: [aBlock value: (KeySequence chords: seq) value: v]]
  ]
  printOn: aStream [ aStream nextPutAll: 'Keymap'. name isNil ifFalse: [aStream space; print: name] ]
]

"Couche du dispatcher : une keymap, la source de ses actions par nom (actionNamed:) et la cible
 qui les reçoit"
Object subclass: KeyLayer [
  | keymap owner application |
  KeyLayer class >> keymap: aKeymap owner: anObject [ ^self new setKeymap: aKeymap owner: anObject ]
  setKeymap: aKeymap owner: anObject [ keymap := aKeymap. owner := anObject ]
  "application qui a un processus (bureau qui tourne) : ses actions y sont exécutées"
  application: anApp [ application := anApp ]
  "exécute l'action (vrai si elle est active) ; dans le processus de l'application s'il y en a un"
  run: anAction [
    (application isNil or: [application isAsync not]) ifTrue: [^anAction runFor: owner].
    (anAction isEnabledFor: owner) ifFalse: [^false].
    application post: [anAction runFor: owner].
    ^true
  ]
  keymap [ ^keymap ]
  owner [ ^owner ]
  "Action d'une valeur de keymap (nom cherché chez le propriétaire)"
  actionFor: v [
    (v isKindOf: Action) ifTrue: [^v].
    (v isKindOf: Symbol) ifTrue: [^owner actionNamed: v].
    ^nil
  ]
]

"Résout les touches dans une pile de couches (la première l'emporte) et garde le préfixe en
 cours : handle: ev layers: → #handled (action exécutée), #pending (préfixe : attendre la suite),
 #unbound (rien de lié : l'événement suit son chemin habituel), #cancelled (préfixe suivi d'une
 touche non liée, ou Échap)"
Object subclass: KeyDispatcher [
  | pending pendingLayer typed lastAction lastMessage lastOwner |
  KeyDispatcher class >> new [ ^self basicNew reset ]
  reset [ pending := nil. pendingLayer := nil. typed := OrderedCollection new ]
  isPending [ ^pending notNil ]
  "accords déjà tapés d'une séquence en cours ('Ctrl-X -')"
  pendingText [ ^typed isEmpty ifTrue: [''] ifFalse: [(KeySequence chords: typed) printString , ' -'] ]
  lastAction [ ^lastAction ]
  "cible de la dernière action exécutée"
  lastOwner [ ^lastOwner ]
  lastMessage [ ^lastMessage ]
  handle: ev layers: layers [
    | chord |
    chord := KeyChord fromEvent: ev.
    lastMessage := nil.
    pending notNil ifTrue: [^self continue: chord].
    layers do: [:l | | v |
      v := l keymap isNil ifTrue: [nil] ifFalse: [l keymap lookup: chord].
      v notNil ifTrue: [
        (v isKindOf: Keymap) ifTrue: [pending := v. pendingLayer := l. typed := OrderedCollection with: chord. ^#pending].
        (self run: v in: l) ifTrue: [^#handled]]].
    ^#unbound
  ]
  continue: chord [
    | v |
    chord code = Key escape ifTrue: [self reset. lastMessage := 'Annulé'. ^#cancelled].
    v := pending lookup: chord.
    typed add: chord.
    v isNil ifTrue: [lastMessage := (KeySequence chords: typed) printString , ' : pas de commande'. self reset. ^#cancelled].
    (v isKindOf: Keymap) ifTrue: [pending := v. ^#pending].
    pending := nil.
    (self run: v in: pendingLayer) ifFalse: [lastMessage := (KeySequence chords: typed) printString , ' : commande inactive'].
    self reset.
    ^#handled
  ]
  run: v in: aLayer [
    | a |
    a := aLayer actionFor: v.
    a isNil ifTrue: [^false].
    lastAction := a.
    lastOwner := aLayer owner.
    ^aLayer run: a
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Compiler Dictionary Error Fs I18n IdentityDictionary Key Object OrderedCollection
  String Symbol"
