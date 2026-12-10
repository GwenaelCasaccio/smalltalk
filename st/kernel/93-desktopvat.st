"Bureau et code compilé pour un vat (plan des applications en vats légers, étape 9).
 - DesktopFacet : facette étroite du bureau donnée au code d'un vat (une valeur de sa vue, qu'il
   atteint par une référence légère : chaque message est un tour de l'hôte) — message dans la barre
   d'état, texte dans une fenêtre ; rien d'autre (pas de Window, pas de Desktop : on ne sort pas par
   le graphe), révocable.
 - VatExtensions : extensions de l'utilisateur dans un vat léger ($HOME/.st/extensions/vat/*.st,
   chargées par st après celles de l'hôte) : chaque fichier est un module (VatModule : définitions
   et extensions de classes, pas d'Eval) instancié dans le vat « extensions », dont la vue standard
   contient Bureau (la facette) ; une classe du module qui répond à startExtension (côté classe) est
   démarrée dans un tour du vat. Le code d'une extension ne voit que sa vue : ni fichiers, ni
   globales du système, ni compilation de classes de l'hôte.
 - GrantsTool : application « Isolation des applications » (initiale libre dans le menu des applications) : placement des applications (hôte ou vat) et
   chemins accordés par le dialogue des fichiers (révocables)."
"service du bureau derrière la facette (jamais donné tel quel à un vat)"
Object subclass: DesktopService [
  | label recent |
  DesktopService class >> label: aString [ ^self new setLabel: aString ]
  setLabel: aString [ label := aString. recent := OrderedCollection new ]
  "derniers textes reçus (20 au plus : mise au point, tests)"
  recent [ ^recent asArray ]
  note: aString [ recent add: aString. recent size > 20 ifTrue: [recent removeFirst] ]
  desktop [ ^Desktop current ]
  "message dans la barre d'état du bureau (rien sans bureau)"
  message: t [
    | d |
    self note: t.
    d := self desktop.
    d isNil ifFalse: [d deferUI: [d message: label , ' : ' , t]].
    ^nil
  ]
  "texte dans une fenêtre (éditeur, document sans fichier)"
  show: t title: n [
    | d |
    self note: n , ' : ' , t.
    d := self desktop.
    d isNil ifFalse: [d deferUI: [| e | e := TextEditor openIn: d. e sync: [e setText: t name: label , ' : ' , n]]].
    ^nil
  ]
]

"facette du bureau (plan des domaines, étape 1) : un bord sur le service, deux sélecteurs (ceux
 de DesktopService), arguments vérifiés (des chaînes, bornées) ; le vat reçoit son mandataire
 (proxy)"
Edge subclass: DesktopFacet [
  | service |
  DesktopFacet class >> selectors [ ^#(#message: #show:title:) ]
  DesktopFacet class >> label: aString [
    | s |
    s := DesktopService label: aString.
    ^(self on: s allowing: self selectors) setService: s
  ]
  setService: s [ service := s. self check: [:sel :args | args collect: [:x | self checkText: x]] ]
  "les arguments viennent d'un vat (copiés à la frontière) : vérifiés, bornés"
  checkText: x [
    x isString ifFalse: [^CapabilityError new signal: 'a desktop facet takes strings'].
    ^x size > 100000 ifTrue: [x copyFrom: 1 to: 100000] ifFalse: [x]
  ]
  recent [ ^service recent ]
  message: aString [ ^self proxy message: aString ]
  show: aString title: aTitle [ ^self proxy show: aString title: aTitle ]
  printOn: aStream [ aStream nextPutAll: 'a DesktopFacet('; print: service recent size; nextPut: $) ]
]

Object subclass: VatExtensions [
  TheVat := nil.
  Facet := nil.
  Loaded := nil.
  "sélecteurs de la facette que le code des extensions peut envoyer"
  VatExtensions class >> facetSelectors [ ^DesktopFacet selectors ]
  VatExtensions class >> facet [ ^Facet ifNil: [Facet := DesktopFacet label: 'extension'] ]
  "le vat des extensions (créé par l'hôte au premier chargement)"
  VatExtensions class >> vat [
    | view |
    (TheVat isNil or: [TheVat isDead]) ifTrue: [
      Processor activeProcess vat isNil ifFalse: [^VatError signal: 'extensions are loaded by the host'].
      view := VatView standard.
      view allowAll: self facetSelectors.
      view at: #Bureau put: self facet proxy.
      TheVat := Vat light: 'extensions' view: view.
      Loaded := OrderedCollection new].
    ^TheVat
  ]
  loaded [ ^Loaded ]
  VatExtensions class >> loaded [ ^Loaded isNil ifTrue: [#()] ifFalse: [(Loaded collect: [:a | a key]) asArray] ]
  "charge un module (texte, nom) ; rend l'instanciation (ModuleInstance) ; LinkError si le texte
   n'est pas un module ou nomme ce que la vue ne donne pas"
  VatExtensions class >> load: aSource named: aName [
    | m inst sel |
    m := VatModule named: aName source: aSource.
    inst := self vat instantiate: m.
    Loaded add: aName -> inst.
    "(une erreur du démarrage rompt la promesse du tour, sans arrêter le vat)"
    "(sélecteur du module : symbole de la table du vat)"
    sel := self vat symbolFor: #startExtension.
    inst classes do: [:c | (c class canUnderstand: sel) ifTrue: [self vat run: [c perform: sel]]].
    ^inst
  ]
  "arrête le vat des extensions et révoque leur facette"
  VatExtensions class >> reset [
    TheVat isNil ifFalse: [TheVat stop].
    Facet isNil ifFalse: [Facet revoke].
    TheVat := nil. Facet := nil. Loaded := nil
  ]
]

Application subclass: GrantsTool [
  | window list rows |
  GrantsTool class >> appName [ ^'Isolation des applications' ]
  GrantsTool class >> appDescription [ ^'applications dans l''hôte, un vat ou leur VM ; fichiers accordés par le dialogue' ]
  "libellé d'un placement (colonne de la liste)"
  GrantsTool class >> labelOf: aPlacement [
    aPlacement == #vat ifTrue: [^'[vat]   '].
    aPlacement == #vm ifTrue: [^'[VM]    '].
    ^'[hôte]  '
  ]
  "placement suivant (Espace) : hôte, vat léger, VM à part"
  GrantsTool class >> nextPlacement: aPlacement [
    aPlacement == #host ifTrue: [^#vat].
    aPlacement == #vat ifTrue: [^#vm].
    ^#host
  ]
  GrantsTool class >> appCategory [ ^'Système' ]
  GrantsTool class >> isSingleInstance [ ^true ]
  GrantsTool class >> defineActions: a [
    super defineActions: a.
    (a name: #toggle label: 'Placer dans l''hôte, un vat ou sa VM' do: [:t | t toggleSelected]) category: 'Autorisations'.
    (a name: #revoke label: 'Retirer le chemin accordé' do: [:t | t revokeSelected]) category: 'Autorisations'.
    (a name: #refresh label: 'Actualiser' do: [:t | t refresh]) category: 'Autorisations'
  ]
  GrantsTool class >> defineKeys: k [ super defineKeys: k. k bind: 'Space' to: #toggle. k bind: 'Delete' to: #revoke ]
  list [ ^list ]
  start [
    list := ListView new.
    list displayBlock: [:r | r first].
    window := self open: list title: 'Isolation des applications'.
    self refresh.
    window focusView: list
  ]
  "lignes : #(texte #placement classe) pour chaque application inscrite, puis #(texte #path classe chemin)"
  rows [
    | r |
    r := OrderedCollection new.
    (Application registry asArray sort: [:a :b | a name <= b name]) do: [:desc | | c |
      c := desc appClass.
      r add: {(GrantsTool labelOf: c placement) , desc name. #placement. c}.
      c grantedPaths do: [:p | r add: {'          ↳ ' , p. #path. c. p}]].
    ^r asArray
  ]
  refresh [
    | i |
    i := list selection.
    rows := self rows.
    list items: rows.
    list selection: (((i ifNil: [1]) min: rows size) max: 1)
  ]
  toggleSelected [
    | r c |
    r := list selectedItem.
    (r isNil or: [(r at: 2) ~~ #placement]) ifTrue: [^desktop message: 'Choisir une application'].
    c := r at: 3.
    c placement: (GrantsTool nextPlacement: c placement).
    self refresh.
    desktop message: c appName , ' : ' , (c placement == #vat
      ifTrue: ['dans un vat (au prochain lancement)']
      ifFalse: [c placement == #vm ifTrue: ['dans sa VM (au prochain lancement)'] ifFalse: ['dans l''hôte (au prochain lancement)']])
  ]
  revokeSelected [
    | r |
    r := list selectedItem.
    (r isNil or: [(r at: 2) ~~ #path]) ifTrue: [^desktop message: 'Choisir un chemin accordé'].
    (r at: 3) revokePath: (r at: 4).
    self refresh.
    desktop message: 'Retiré : ' , (r at: 4)
  ]
]

"(inscrite dans le menu des applications après les vats légers : 99-vattool.st)"

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array CapabilityError Desktop Edge ListView Object OrderedCollection Processor
  TextEditor Vat VatError VatModule VatView"
