"Boîte de dialogue des fichiers du bureau (overlay modal, au centre de l'écran) : ouvrir un fichier
 (#open), enregistrer sous (#save), choisir un répertoire (#directory). Un dossier courant, la liste
 de ses entrées (répertoires d'abord, '..' pour remonter, filtre par motif), un champ « Nom ».
 Clavier : la frappe va au champ Nom ; Entrée y accepte le nom (ou un chemin relatif au dossier,
 absolu, ~ ; un répertoire y entre, un motif * ? devient le filtre) ; ↑↓ / Tab passent à la liste,
 où Entrée ouvre un répertoire ou choisit un fichier, Retour arrière remonte ; Tab dans le champ
 complète le nom ; Ctrl-H montre les fichiers cachés ; Échap annule. Souris : clic, double-clic
 (clic sur l'élément choisi), molette. Enregistrer sur un fichier existant demande confirmation
 (o/n). onClose: reçoit le chemin absolu choisi, ou nil."
View subclass: FileDialog [
  | mode title dir filter hidden list name focus message confirming onClose mustExist requester inBox closing |
  "powerbox (plan des applications en vats légers, étape 3) : le dialogue lit les répertoires sous
   une capacité à lui (#system, prise au chargement), même pour une application placée dans un vat ;
   sa réponse est rendue hors de ce grant:, et le chemin choisi est accordé (et mémorisé) à
   l'application qui l'a demandé (Application>>grantPath:)"
  Powerbox := nil.
  FileDialog class >> initPowerbox [ (Powerbox isNil and: [Capability system notNil]) ifTrue: [Powerbox := Capability system attenuateTo: #system] ]
  FileDialog class >> mode: aSymbol title: aString dir: aDir name: aName filter: aPattern [
    ^self new setMode: aSymbol title: aString dir: aDir name: aName filter: aPattern
  ]
  "aBlock (code du dialogue : lire des répertoires) avec le droit de la powerbox ; une réponse
   (close:) pendant ce temps est rendue après"
  powerbox: aBlock [
    | r c |
    (Powerbox isNil or: [inBox == true]) ifTrue: [^aBlock value].
    inBox := true. closing := nil.
    r := [Powerbox grant: aBlock] ensure: [inBox := false].
    c := closing. closing := nil.
    c isNil ifFalse: [self close: c first].
    ^r
  ]
  setMode: aSymbol title: aString dir: aDir name: aName filter: aPattern [
    requester := Application current.
    mode := aSymbol. title := aString. filter := aPattern. hidden := false. mustExist := aSymbol ~= #save.
    list := ListView new.
    list displayBlock: [:e | self labelOf: e].
    list onSelect: [:e | self selected: e].
    list onOpen: [:e | self openEntry: e].
    name := LineInput new.
    name bounds: (Rect x: 0 y: 0 width: 80 height: 1).
    message := ''.
    self dir: (aDir isNil ifTrue: [Fs cwd] ifFalse: [Fs absolute: aDir]).
    self setName: (aName ifNil: ['']).
    self focusName
  ]
  "--- état"
  mode [ ^mode ]
  title [ ^title ]
  "compatibilité avec l'invite (tests, outils) : libellé et champ de saisie"
  label [ ^title ]
  input [ ^name ]
  dir [ ^dir ]
  filter [ ^filter ]
  list [ ^list ]
  nameField [ ^name ]
  message [ ^message ]
  showsHidden [ ^hidden ]
  isConfirming [ ^confirming notNil ]
  focusIsList [ ^focus == list ]
  "faut-il un fichier (#open) ou un répertoire (#directory) existant ? (oui par défaut ; non : un
   nouveau répertoire, à créer par l'appelant)"
  mustExist: aBoolean [ mustExist := aBoolean ]
  onClose: aBlock [ onClose := aBlock ]
  canFocus [ ^true ]
  setName: aString [
    name text: aString.
    aString isEmpty ifTrue: [name moveToEnd] ifFalse: [name selectAll]
  ]
  focusName [ focus := name. name focused: true. list focused: false ]
  focusList [
    focus := list. list focused: true. name focused: false.
    (list selection = 0 and: [list items notEmpty]) ifTrue: [list selection: 1]
  ]
  "--- dossier et entrées"
  dir: aPath [
    dir := aPath.
    message := ''.
    list items: (self powerbox: [self entries]).
    list selection: 0
  ]
  entries [
    | es dirs files |
    es := [FileEntry entriesIn: dir hidden: hidden] on: Error do: [:e | message := e messageText. #()].
    dirs := (es select: [:e | e isDirectory]) asArray sort: [:a :b | a name <= b name]; yourself.
    files := (es reject: [:e | e isDirectory]) asArray.
    mode = #directory ifTrue: [files := #()].
    filter isNil ifFalse: [files := files select: [:e | Glob match: filter name: e name]].
    files := files asArray sort: [:a :b | a name <= b name]; yourself.
    ^(dir = '/' ifTrue: [#()] ifFalse: [Array with: #parent]) , dirs , files
  ]
  labelOf: e [
    e == #parent ifTrue: [^'  ../'].
    e isDirectory ifTrue: [^'  ' , e name , '/'].
    ^'  ' , e name , (String new: (40 - e name size max: 2) withAll: $ ) , (self sizeString: e size)
  ]
  sizeString: n [
    n < 1024 ifTrue: [^n printString , ' o'].
    n < 1048576 ifTrue: [^(n // 1024) printString , ' Ko'].
    ^(n // 1048576) printString , ' Mo'
  ]
  refresh [ | sel | sel := list selectedItem. list items: (self powerbox: [self entries]). sel isNil ifFalse: [list selectItem: sel] ]
  toggleHidden [ hidden := hidden not. self refresh ]
  goUp [
    | old |
    dir = '/' ifTrue: [^self].
    old := dir.
    self dir: (Fs dirname: dir).
    list items doWithIndex: [:e :i | (e ~~ #parent and: [e path = old]) ifTrue: [list selection: i]]
  ]
  "--- choix"
  selected: e [
    (e isNil or: [e == #parent]) ifTrue: [^self].
    (e isDirectory not or: [mode = #directory]) ifTrue: [self setName: e name]
  ]
  openEntry: e [
    e isNil ifTrue: [^self].
    e == #parent ifTrue: [^self goUp].
    e isDirectory ifTrue: [^self dir: e path].
    self accept: e path
  ]
  "chemin d'un texte saisi : absolu, ~, ou relatif au dossier"
  resolve: aString [
    ((aString startsWith: '/') or: [aString startsWith: '~']) ifTrue: [^Fs absolute: aString].
    ^Fs absolute: (Fs join: dir with: aString)
  ]
  acceptName [
    | t p |
    t := name text trimSeparators.
    t isEmpty ifTrue: [
      mode = #directory ifTrue: [^self accept: dir].
      focus == list ifTrue: [^self openEntry: list selectedItem].
      ^message := 'Donner un nom de fichier'].
    ((t includes: $*) or: [t includes: $?]) ifTrue: [filter := t. self setName: ''. ^self refresh].
    p := self resolve: t.
    (Fs isDirectory: p) ifTrue: [
      mode = #directory ifTrue: [^self accept: p].
      self setName: ''.
      ^self dir: p].
    ^self accept: p
  ]
  accept: aPath [
    | parent |
    mode = #directory ifTrue: [
      (Fs isDirectory: aPath) ifTrue: [^self close: aPath].
      (Fs exists: aPath) ifTrue: [^message := 'Pas un répertoire : ' , aPath].
      mustExist ifTrue: [^message := 'Répertoire absent : ' , aPath].
      (Fs isDirectory: (Fs dirname: aPath)) ifFalse: [^message := 'Répertoire absent : ' , (Fs dirname: aPath)].
      ^self close: aPath].
    (Fs isDirectory: aPath) ifTrue: [^self dir: aPath].
    parent := Fs dirname: aPath.
    (Fs isDirectory: parent) ifFalse: [^message := 'Répertoire absent : ' , parent].
    (mustExist and: [(Fs exists: aPath) not]) ifTrue: [^message := 'Fichier absent : ' , aPath].
    (mode = #save and: [Fs exists: aPath]) ifTrue: [
      confirming := aPath.
      ^message := 'Remplacer ' , (Fs basename: aPath) , ' ? (o/n)'].
    self close: aPath
  ]
  close: answer [
    inBox == true ifTrue: [closing := {answer}. ^self].
    (answer notNil and: [requester notNil]) ifTrue: [requester grantPath: answer by: Powerbox].
    onClose isNil ifFalse: [onClose value: answer]
  ]
  "complète le nom par le plus long préfixe commun des entrées qui commencent par lui"
  complete [
    | t cands common |
    t := name text.
    cands := (list items reject: [:e | e == #parent]) select: [:e | e name startsWith: t].
    cands isEmpty ifTrue: [^false].
    common := cands first name.
    cands do: [:e | | n i |
      n := e name. i := 0.
      [i < common size and: [i < n size and: [(common at: i + 1) = (n at: i + 1)]]] whileTrue: [i := i + 1].
      common := common copyFrom: 1 to: i].
    (cands size = 1 and: [cands first isDirectory]) ifTrue: [self setName: ''. self dir: cands first path. ^true].
    name text: common. name moveToEnd.
    list selectItem: cands first.
    message := cands size = 1 ifTrue: [''] ifFalse: [cands size printString , ' possibilités'].
    ^true
  ]
  "--- clavier, souris (sous la powerbox : lire les répertoires, vérifier le chemin choisi)"
  handleKey: ev [ ^self powerbox: [self boxedKey: ev] ]
  handleMouse: m [ ^self powerbox: [self boxedMouse: m] ]
  boxedKey: ev [
    | c |
    c := Key code: ev.
    confirming notNil ifTrue: [| p |
      p := confirming.
      confirming := nil.
      (c = 111 or: [c = 121 or: [c = 79 or: [c = 89]]]) ifTrue: [self close: p. ^true].
      message := ''.
      ^true].
    c = Key escape ifTrue: [self close: nil. ^true].
    ((Key ctrl: ev) and: [c = 104]) ifTrue: [self toggleHidden. ^true].
    focus == list ifTrue: [^self listKey: ev code: c].
    c = Key enter ifTrue: [self acceptName. ^true].
    (c = Key tab and: [Key isPlain: ev]) ifTrue: [self complete ifFalse: [self focusList]. ^true].
    (c = Key up or: [c = Key down]) ifTrue: [self focusList. ^true].
    (c = Key tab) ifTrue: [self focusList. ^true].
    message := ''.
    name handleKey: ev.
    ^true
  ]
  listKey: ev code: c [
    c = Key tab ifTrue: [self focusName. ^true].
    c = Key backspace ifTrue: [self goUp. ^true].
    c = Key left ifTrue: [self goUp. ^true].
    c = Key right ifTrue: [| e | e := list selectedItem. (e notNil and: [e ~~ #parent and: [e isDirectory]]) ifTrue: [self dir: e path]. ^true].
    c = Key enter ifTrue: [self openEntry: list selectedItem. ^true].
    ((Key isPlain: ev) and: [c >= 32 and: [c < 1114112 and: [c ~= 127]]]) ifTrue: [
      "taper un nom : le champ reprend la main"
      self focusName.
      self setName: ''.
      name handleKey: ev.
      ^true].
    list handleKey: ev.
    ^true
  ]
  listRect [ ^Rect x: 1 y: 3 width: (bounds width - 2 max: 1) height: (bounds height - 7 max: 1) ]
  nameRow [ ^bounds height - 3 ]
  boxedMouse: m [
    | r |
    r := self listRect.
    (r containsX: m x y: m y) ifTrue: [
      (m isPress and: [m isLeft]) ifTrue: [self focusList].
      ^list handleMouse: (m translatedX: r x negated y: r y negated)].
    (m y = self nameRow and: [m isPress]) ifTrue: [self focusName].
    ^true
  ]
  "--- dessin"
  drawOn: c [
    | t r w lbl hint |
    t := self theme.
    c fill: c bounds attr: t normal.
    c box: c bounds style: #double title: title attr: t normal.
    c text: ' Dossier : ' , dir x: 1 y: 1 width: c width - 2 attr: t status.
    c text: (filter isNil ifTrue: ['  (tous les fichiers)'] ifFalse: ['  filtre : ' , filter]) ,
        (hidden ifTrue: ['  · cachés'] ifFalse: ['']) x: 1 y: 2 width: c width - 2 attr: (Attr fg: 8).
    r := self listRect.
    list bounds: r.
    list drawOn: (c sub: r).
    list items isEmpty ifTrue: [c text: '  (vide)' x: r x y: r y attr: (Attr fg: 8)].
    c fill: (Rect x: 1 y: c height - 4 width: c width - 2 height: 1) code: 9472 attr: t normal.
    lbl := mode = #directory ifTrue: [' Répertoire : '] ifFalse: [' Nom : '].
    c text: lbl x: 1 y: self nameRow attr: t normal.
    w := Utf8 columnsOf: lbl.
    name bounds: (Rect x: 1 + w y: self nameRow width: (c width - 2 - w max: 1) height: 1).
    hint := message isEmpty
      ifTrue: [mode = #open
        ifTrue: [' Entrée ouvrir · Tab liste, compléter · ⌫ parent · Ctrl-H cachés · Échap']
        ifFalse: [' Entrée valider · Tab liste, compléter · ⌫ parent · Ctrl-H cachés · Échap']]
      ifFalse: [' ' , message].
    c text: hint x: 1 y: c height - 2 width: c width - 2 attr: (message isEmpty ifTrue: [Attr fg: 8] ifFalse: [t status]).
    "le champ en dernier : il place le curseur du terminal"
    focus == name ifTrue: [name scrollToCursor].
    name drawOn: (c sub: name bounds)
  ]
]

Eval [ FileDialog initPowerbox ]

Desktop extend [
  "--- boîtes de dialogue des fichiers : aBlock reçoit le chemin absolu choisi (rien si annulée)"
  openFileDialog: aDialog then: aBlock [
    | w h b |
    self isCompositor ifFalse: [b := self appBlock: aBlock. ^self deferUI: [self openFileDialog: aDialog then: b]].
    damage := #all.
    w := (screen width * 4 // 5 max: 40) min: screen width.
    h := (screen height * 4 // 5 max: 12) min: screen height.
    overlay := aDialog.
    overlay bounds: (Rect x: screen width - w // 2 y: screen height - h // 2 width: w height: h).
    overlay onClose: [:answer |
      overlay := nil.
      damage := #all.
      answer isNil ifFalse: [aBlock value: answer]]
  ]
  "fichier existant à ouvrir, dans aDir (nil : répertoire courant), motif aPattern (nil : tous)"
  chooseFile: aTitle in: aDir filter: aPattern then: aBlock [
    self openFileDialog: (FileDialog mode: #open title: aTitle dir: aDir name: '' filter: aPattern) then: aBlock
  ]
  "fichier à écrire : aPath = chemin proposé (dossier et nom ; nil ou vide : répertoire courant)"
  chooseNewFile: aTitle initial: aPath then: aBlock [
    | d n |
    (aPath isNil or: [aPath isEmpty])
      ifTrue: [d := nil. n := '']
      ifFalse: [| p |
        p := Fs absolute: aPath.
        (Fs isDirectory: p)
          ifTrue: [d := p. n := '']
          ifFalse: [d := Fs dirname: p. n := Fs basename: p.
            (Fs isDirectory: d) ifFalse: [d := nil. n := aPath]]].
    self openFileDialog: (FileDialog mode: #save title: aTitle dir: d name: n filter: nil) then: aBlock
  ]
  "répertoire existant"
  chooseDirectory: aTitle initial: aDir then: aBlock [
    self openFileDialog: (FileDialog mode: #directory title: aTitle dir: aDir name: '' filter: nil) then: aBlock
  ]
  "répertoire existant ou à créer (aName proposé dans aDir)"
  chooseNewDirectory: aTitle in: aDir name: aName then: aBlock [
    | dlg |
    dlg := FileDialog mode: #directory title: aTitle dir: aDir name: aName filter: nil.
    dlg mustExist: false.
    self openFileDialog: dlg then: aBlock
  ]
]

"dans une fenêtre (Window>>chooseFile:… de 93-dialogs.st) : 4/5 de la fenêtre"
FileDialog extend [
  preferredWidth [ ^nil ]
  preferredHeight [ ^nil ]
  dialogOpened: aWindow [ ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Attr Capability Desktop Error FileEntry Fs Glob Key LineInput ListView Rect
  String Utf8 View"
