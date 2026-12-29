"Dialogues dans l'application (plan des applications, étape 7) : un dialogue est modal à sa
 fenêtre — il est dessiné au-dessus d'elle et reçoit ses touches et sa souris ; le reste du bureau
 (autres fenêtres, F8, menus du bureau) reste utilisable. Toute vue qui répond à onClose:,
 handleKey:, handleMouse: et drawOn: peut servir (FileDialog aussi). Le résultat arrive par un
 bloc (then:), ou par la valeur rendue à un processus de calcul qui l'attend (answer).
 Dialog : titre, corps (composants), boutons ; MessageBox, ConfirmDialog, InputDialog, FormDialog,
 ProgressDialog."

Window extend [
  dialog [ ^self propertyAt: #dialog ]
  "ouvre aView en dialogue de la fenêtre ; aBlock reçoit son résultat (rien si annulé : nil)"
  openDialog: aView then: aBlock [
    self dialog isNil ifFalse: [^nil].
    self propertyAt: #dialog put: aView.
    aView parent: self.
    aView onClose: [:answer |
      self propertyAt: #dialog put: nil.
      aView parent: nil.
      desktop isNil ifFalse: [desktop invalidate].
      answer isNil ifFalse: [aBlock isNil ifFalse: [aBlock value: answer]]].
    (aView respondsTo: #dialogOpened:) ifTrue: [aView dialogOpened: self].
    self layoutDialog.
    desktop isNil ifFalse: [desktop invalidate].
    ^aView
  ]
  "bornes du dialogue (relatives au contenu), centré (taille préférée, ou 4/5 de la fenêtre)"
  layoutDialog [
    | d w h iw ih r |
    d := self dialog.
    d isNil ifTrue: [^self].
    iw := bounds width - 2 max: 1. ih := bounds height - 2 max: 1.
    w := (d preferredWidth ifNil: [iw * 4 // 5]) min: iw.
    h := (d preferredHeight ifNil: [ih * 4 // 5]) min: ih.
    r := Rect x: iw - w // 2 y: ih - h // 2 width: w height: h.
    d bounds = r ifFalse: [d bounds: r]
  ]
  drawDialogOn: c [
    | p |
    self layoutDialog.
    self dialog drawOn: (c sub: (self dialog bounds translateX: 1 y: 1)).
    "surimpression d'un composant du dialogue (liste, calendrier) : au-dessus de lui"
    p := self popup.
    p isNil ifFalse: [p drawOn: (c sub: (p bounds translateX: self contentX y: self contentY))]
  ]
  "m en coordonnées de la fenêtre ; hors du dialogue : ignoré (la fenêtre est bloquée)"
  dialogMouse: m [
    | d r hit |
    hit := self popupMouse: m.
    hit isNil ifFalse: [^hit first handleMouse: hit last].
    d := self dialog.
    r := d bounds translateX: 1 y: 1.
    (r containsX: m x y: m y) ifFalse: [^true].
    ^d handleMouse: (m translatedX: r x negated y: r y negated)
  ]
]

"Dialogue : cadre et titre, un corps (vue), une rangée de boutons. Tab / Maj-Tab passent d'un
 composant à l'autre, Entrée presse le bouton par défaut (sauf dans un composant qui la traite),
 Échap annule (résultat nil)."
View subclass: Dialog [
  | title body buttons focus onClose window answer done defaultButton severity |
  Dialog class >> title: aString body: aView [ ^self new setTitle: aString body: aView ]
  setTitle: aString body: aView [
    title := aString.
    body := aView. aView parent: self.
    buttons := OrderedCollection new.
    done := false.
    "Entrée dans un champ (Input, qui la garde pour lui) : le bouton par défaut"
    self on: #submitted do: [:m | m stop. defaultButton isNil ifFalse: [defaultButton press]]
  ]
  title [ ^title ]
  body [ ^body ]
  buttons [ ^buttons ]
  window [ ^window ]
  answer [ ^answer ]
  isDone [ ^done ]
  severity: aSymbol [ severity := aSymbol ]
  onClose: aBlock [ onClose := aBlock ]
  dialogOpened: aWindow [ window := aWindow. self focusFirst ]
  children [ ^(Array with: body) , buttons asArray ]
  "bouton dont la pression ferme le dialogue avec la valeur de aBlock (ou value)"
  addButton: aLabel value: anObject [ ^self addButton: aLabel do: [anObject] ]
  addButton: aLabel do: aBlock [
    | b |
    b := Button label: aLabel do: [self close: aBlock value].
    aLabel = 'Annuler' ifTrue: [b translationKey: #'dialog.cancel'].
    b parent: self.
    buttons add: b.
    defaultButton isNil ifTrue: [defaultButton := b].
    ^b
  ]
  default: aButton [ defaultButton := aButton ]
  "--- fermeture et résultat"
  close: aValue [
    done ifTrue: [^self].
    done := true.
    answer := aValue.
    onClose isNil ifFalse: [onClose value: aValue].
    self signalWaiters
  ]
  cancel [ self close: nil ]
  signalWaiters [ (self propertyAt: #sem) ifNotNil: [:s | s signal] ]
  "depuis un processus de calcul (pas l'interface) : attend le résultat"
  wait [
    | s |
    "sémaphore créé avant de tester done : une réponse qui arrive entre les deux le signale"
    s := (self propertyAt: #sem) ifNil: [self propertyAt: #sem put: Semaphore new].
    done ifTrue: [^answer].
    s wait.
    ^answer
  ]
  "--- mise en page"
  preferredWidth [
    | bw w |
    bw := buttons inject: 0 into: [:a :b | a + b preferredWidth + 1].
    w := body preferredWidth ifNil: [36].
    ^((w max: bw) max: (Utf8 columnsOf: title) + 6) + 4
  ]
  preferredHeight [ ^(body preferredHeight ifNil: [3]) + 4 + (buttons isEmpty ifTrue: [0] ifFalse: [1]) ]
  layout [
    | bh x |
    bh := buttons isEmpty ifTrue: [0] ifFalse: [1].
    body bounds: (Rect x: 2 y: 1 width: (bounds width - 4 max: 1) height: (bounds height - 3 - bh max: 1)).
    x := bounds width - 2.
    buttons reverseDo: [:b | x := x - b preferredWidth. b bounds: (Rect x: x y: bounds height - 2 width: b preferredWidth height: 1). x := x - 1]
  ]
  "--- focus"
  focusables [ ^(self children inject: OrderedCollection new into: [:acc :v | acc addAll: v focusableViews. acc]) ]
  focusView [ ^focus ]
  focusView: aView [
    focus isNil ifFalse: [focus focused: false].
    (window notNil and: [window popupOwner notNil and: [window popupOwner ~~ aView]]) ifTrue: [window closePopup].
    focus := aView.
    aView isNil ifFalse: [aView focused: true]
  ]
  focusFirst [ | fs | fs := self focusables. fs isEmpty ifFalse: [self focusView: fs first] ]
  cycleFocus: n [
    | fs i |
    fs := self focusables.
    fs isEmpty ifTrue: [^self].
    i := fs indexOf: focus.
    self focusView: (fs at: (i - 1 + n) \\ fs size + 1)
  ]
  "--- événements"
  handleKey: ev [
    | c |
    c := Key code: ev.
    c = Key escape ifTrue: [self cancel. ^true].
    (View focusMnemonic: ev in: self) ifTrue: [^true].
    (c = Key tab and: [Key shift: ev]) ifTrue: [self cycleFocus: -1. ^true].
    (c = Key tab and: [focus isNil or: [focus wantsTab not]]) ifTrue: [self cycleFocus: 1. ^true].
    (focus notNil and: [focus handleKey: ev]) ifTrue: [^true].
    (c = Key enter and: [defaultButton notNil]) ifTrue: [defaultButton press. ^true].
    ^true
  ]
  handleMouse: m [
    | v |
    v := self viewAtX: m x y: m y.
    v == self ifTrue: [^true].
    m isPress ifTrue: [v focusTarget ifNotNil: [:f | (f == self or: [f == window]) ifFalse: [self focusView: f]]].
    ^v handleMouse: (m translatedX: self absoluteX - v absoluteX y: self absoluteY - v absoluteY)
  ]
  "--- dessin"
  styleKind [ ^#block ]
  drawOn: c [
    | t a ta |
    t := self theme.
    a := t menu.
    ta := severity isNil ifTrue: [a + Attr bold] ifFalse: [(Theme current styleFor: severity state: #normal) attr + Attr bold].
    c fill: c bounds attr: a.
    c box: c bounds style: #double attr: a.
    c text: ' ' , title , ' ' x: 2 y: 0 width: (c width - 4 max: 0) attr: ta.
    body drawOn: (c sub: body bounds).
    buttons do: [:b | b drawOn: (c sub: b bounds)]
  ]
]

"--- dialogues prêts à l'emploi"
Dialog subclass: MessageBox [
  "message : texte (lignes), sévérité #info #success #warning #error, bouton OK (résultat true)"
  MessageBox class >> text: aString title: aTitle severity: aSymbol [
    | d |
    d := self title: aTitle body: (RichLabel markup: aString).
    d severity: (aSymbol == #info ifTrue: [nil] ifFalse: [aSymbol]).
    d addButton: 'OK' value: true.
    ^d
  ]
]

Dialog subclass: ConfirmDialog [
  "question : boutons (Associations libellé -> valeur), le premier par défaut"
  ConfirmDialog class >> text: aString title: aTitle buttons: assocs [
    | d |
    d := self title: aTitle body: (RichLabel markup: aString).
    assocs do: [:a | d addButton: a key value: a value].
    ^d
  ]
  ConfirmDialog class >> yesNo: aString title: aTitle [
    ^self text: aString title: aTitle buttons: {'Oui' -> #yes. 'Non' -> #no. 'Annuler' -> #cancel}
  ]
]

Dialog subclass: InputDialog [
  | input |
  "saisie d'une ligne : texte proposé (sélectionné), validation ; résultat = le texte"
  InputDialog class >> label: aLabel initial: aString title: aTitle [ ^self new setLabel: aLabel initial: aString title: aTitle ]
  setLabel: aLabel initial: aString title: aTitle [
    | v |
    input := Input new.
    input text: aString.
    aString isEmpty ifFalse: [input selectAll].
    input on: #submitted do: [:m | m stop. self submit].
    v := Vertical new.
    v add: (Label text: aLabel) size: (Constraint fixed: 1).
    v add: input size: (Constraint fixed: 1).
    self setTitle: aTitle body: v.
    self addButton: 'OK' do: [input text].
    self addButton: 'Annuler' do: [nil].
    ^self
  ]
  input [ ^input ]
  validator: aBlock [ input validator: aBlock ]
  submit [ input isValid ifTrue: [self close: input text] ]
  close: aValue [
    "OK refusé tant que le texte n'est pas valide"
    (aValue notNil and: [input isValid not]) ifTrue: [^self].
    super close: aValue
  ]
]

"formulaire : des champs nommés (libellé, composant : Input, Checkbox, Switch, Select, RadioSet…) ;
 résultat = Dictionary nom -> valeur (texte, booléen, option choisie)"
Dialog subclass: FormDialog [
  | fields grid |
  FormDialog class >> title: aTitle [ ^self new setUpTitle: aTitle ]
  setUpTitle: aTitle [
    fields := OrderedCollection new.
    "la mise en page d'un formulaire (FormLayout, 92-wypanels.st) : étiquettes de 14 colonnes, message
     sous un champ invalide"
    grid := FormLayout new.
    grid labelWidth: 14.
    self setTitle: aTitle body: grid.
    self addButton: 'OK' do: [self values].
    self addButton: 'Annuler' do: [nil].
    ^self
  ]
  add: aName label: aLabel field: aWidget [
    fields add: (Array with: aName with: aWidget).
    grid add: aName label: aLabel field: aWidget.
    ^aWidget
  ]
  field: aName [ ^(fields detect: [:f | (f at: 1) = aName] ifNone: [nil]) ifNotNil: [:f | f at: 2] ]
  valueOf: aWidget [
    (aWidget isKindOf: Input) ifTrue: [^aWidget text].
    (aWidget isKindOf: Checkbox) ifTrue: [^aWidget value].
    (aWidget isKindOf: Select) ifTrue: [^aWidget value].
    (aWidget isKindOf: RadioSet) ifTrue: [^aWidget selectedOption].
    (aWidget respondsTo: #value) ifTrue: [^aWidget value].
    ^nil
  ]
  values [ | d | d := Dictionary new. fields do: [:f | d at: (f at: 1) put: (self valueOf: (f at: 2))]. ^d ]
  preferredHeight [ ^(grid preferredHeightForWidth: 56) + 5 ]
  preferredWidth [ ^60 ]
  close: aValue [
    (aValue notNil and: [fields anySatisfy: [:f | ((f at: 2) isKindOf: Input) and: [(f at: 2) isValid not]]]) ifTrue: [^self].
    super close: aValue
  ]
]

"formulaire généré depuis les types des champs (types valeurs 7, 84-typesvaluesform.st) : une saisie
 par champ (case à cocher pour un booléen, case « vide » pour un champ | nil, champs d'un
 sous-formulaire en ligne : « owner.name ») ; chaque saisie est validée par son type au fil de la
 frappe ; OK rend l'objet construit (build: / with:), ou garde le dialogue ouvert avec le message"
FormDialog subclass: TypedFormDialog [
  | form status syncs |
  TypedFormDialog class >> typedTitle: aTitle [ | d | d := self new. d setUpTitle: aTitle. d setUpTyped. ^d ]
  setUpTyped [ syncs := OrderedCollection new ]
  form: aTypedForm [ form := aTypedForm ]
  form [ ^form ]
  status [ ^status ]
  addField: f [ self addField: f of: form prefix: '' ]
  addField: f of: aForm prefix: p [
    | w key empty |
    key := p , f name.
    f kind == #form ifTrue: [| sub |
      sub := aForm subformOf: f name.
      ^sub fields do: [:g | self addField: g of: sub prefix: key , '.']].
    f kind == #check
      ifTrue: [
        w := Checkbox label: '' value: (aForm textOf: f name) = 'true'.
        syncs add: [aForm text: w value printString for: f name]]
      ifFalse: [
        w := Input new.
        w text: (aForm textOf: f name).
        w validator: [:t | aForm text: t for: f name. aForm errorOf: f name].
        syncs add: [aForm text: w text for: f name]].
    self add: key label: key field: w.
    f isNullable ifTrue: [
      empty := Checkbox label: 'vide' value: (aForm textOf: f name) isEmpty.
      self add: key , '?' label: '' field: empty.
      syncs add: [empty value ifTrue: [aForm clear: f name]]].
    ^w
  ]
  "les saisies recopiées dans le formulaire"
  sync [ syncs do: [:b | b value] ]
  close: aValue [
    | obj |
    aValue isNil ifTrue: [^super close: nil].
    self sync.
    obj := [form apply] on: BuildError do: [:e | e return: e].
    (obj isKindOf: BuildError) ifTrue: [
      status isNil ifTrue: [status := self add: #status label: 'erreur' field: (Label text: '')].
      status text: obj messageText.
      self invalidate.
      ^self].
    done := true. answer := obj.
    onClose isNil ifFalse: [onClose value: obj].
    self signalWaiters
  ]
]

"progression d'un calcul : le bloc tourne dans un processus à part et reçoit le dialogue (value:,
 total:, label:, isCancelled) ; Annuler le marque annulé ; résultat = la valeur du bloc, ou nil
 s'il a été annulé"
Dialog subclass: ProgressDialog [
  | bar status cancelled process |
  ProgressDialog class >> title: aTitle [ ^self new setUpTitle: aTitle ]
  setUpTitle: aTitle [
    | v |
    bar := ProgressBar new.
    status := Label text: ''.
    cancelled := false.
    v := Vertical new.
    v add: status size: (Constraint fixed: 1).
    v add: bar size: (Constraint fixed: 1).
    self setTitle: aTitle body: v.
    self addButton: 'Annuler' do: [cancelled := true. nil].
    ^self
  ]
  bar [ ^bar ]
  status [ ^status ]
  preferredWidth [ ^50 ]
  isCancelled [ ^cancelled ]
  value: n [ self ui: [bar value: n] ]
  total: n [ self ui: [bar total: n] ]
  label: aString [ self ui: [status text: aString] ]
  ui: aBlock [
    (window isNil or: [window desktop isNil]) ifTrue: [^aBlock value].
    window application isNil ifTrue: [^window desktop deferUI: aBlock].
    window application post: aBlock
  ]
  "lance aBlock (reçoit le dialogue) dans un processus de calcul"
  run: aBlock [
    process := [| r |
      r := [aBlock value: self] on: Error do: [:e | self label: 'Erreur : ' , e messageText. nil].
      self ui: [self close: (cancelled ifTrue: [nil] ifFalse: [r])]] forkAt: Processor userBackgroundPriority.
    ^self
  ]
]

"--- raccourcis des fenêtres et des applications"
Window extend [
  alert: aString [ ^self alert: aString title: 'Message' severity: #info then: nil ]
  alert: aString title: aTitle severity: aSymbol then: aBlock [
    ^self openDialog: (MessageBox text: aString title: aTitle severity: aSymbol) then: aBlock
  ]
  "Oui / Non (Annuler = Échap) : aBlock reçoit true ou false"
  confirm: aString then: aBlock [
    ^self openDialog: (ConfirmDialog text: aString title: 'Question' buttons: {'Oui' -> true. 'Non' -> false}) then: aBlock
  ]
  ask: aLabel initial: aString then: aBlock [
    ^self openDialog: (InputDialog label: aLabel initial: aString title: 'Saisie') then: aBlock
  ]
  "boîte de dialogue des fichiers, modale à la fenêtre (93-filedialog.st)"
  chooseFile: aTitle in: aDir filter: aPattern then: aBlock [
    ^self openDialog: (FileDialog mode: #open title: aTitle dir: aDir name: '' filter: aPattern) then: aBlock
  ]
  chooseNewFile: aTitle initial: aPath then: aBlock [
    | p d n |
    (aPath isNil or: [aPath isEmpty]) ifTrue: [d := nil. n := ''] ifFalse: [
      p := Fs absolute: aPath.
      (Fs isDirectory: p) ifTrue: [d := p. n := ''] ifFalse: [d := Fs dirname: p. n := Fs basename: p.
        (Fs isDirectory: d) ifFalse: [d := nil. n := aPath]]].
    ^self openDialog: (FileDialog mode: #save title: aTitle dir: d name: n filter: nil) then: aBlock
  ]
  chooseDirectory: aTitle initial: aDir then: aBlock [
    ^self openDialog: (FileDialog mode: #directory title: aTitle dir: aDir name: '' filter: nil) then: aBlock
  ]
  progress: aTitle do: aBlock then: thenBlock [
    | d |
    d := ProgressDialog title: aTitle.
    self openDialog: d then: thenBlock.
    ^d run: aBlock
  ]
]

Application extend [
  "fenêtre qui porte les dialogues de l'application : l'active si elle est à elle, sinon la principale"
  dialogWindow [ | w | w := desktop active. ^(w notNil and: [w application == self]) ifTrue: [w] ifFalse: [self mainWindow] ]
  alertDialog: aString [ ^self dialogWindow alert: aString ]
  confirmDialog: aString then: aBlock [ ^self dialogWindow confirm: aString then: aBlock ]
  askDialog: aLabel initial: aString then: aBlock [ ^self dialogWindow ask: aLabel initial: aString then: aBlock ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Attr BuildError Button Checkbox Constraint Dictionary Error FileDialog FormLayout
  Fs Input Key Label OrderedCollection Processor ProgressBar RadioSet Rect RichLabel Select Semaphore Theme
  Utf8 Vertical View Window"
