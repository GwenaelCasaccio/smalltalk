"Galerie des composants du bureau (plan des applications, étape 10) : une application exemple qui
 montre les composants (contrôles, données, texte, graphiques, dialogues) dans des onglets, et qui
 sert de modèle pour écrire une application (docs/applications.md). Chargée après les conteneurs :
 le modèle propre des conteneurs ne la contient pas."
Application subclass: WidgetGallery [
  | window tabs events log progress spinner table tree status |
  WidgetGallery class >> appName [ ^'Galerie des composants' ]
  "dans un vat léger par défaut : ne demande rien"
  WidgetGallery class >> defaultPlacement [ ^#vat ]
  "classes montrées par la page des données : celles du système, ou dans un vat (où la liste est
   refusée) l'instantané pris au chargement du noyau"
  Snapshot := nil.
  WidgetGallery class >> takeSnapshot [ Snapshot := Smalltalk allClasses ]
  WidgetGallery class >> classes [
    | l |
    l := Smalltalk allClasses.
    ^(l isEmpty and: [Snapshot notNil]) ifTrue: [Snapshot] ifFalse: [l]
  ]
  WidgetGallery class >> subclassesOf: aClass [ ^self classes select: [:c | c superclass == aClass] ]
  WidgetGallery class >> appDescription [ ^'boutons, cases, listes, tableaux, arbres, graphiques, dialogues : exemples' ]
  WidgetGallery class >> appCategory [ ^'Développement' ]
  WidgetGallery class >> isSingleInstance [ ^true ]
  "onglets, dans l'ordre"
  WidgetGallery class >> pageNames [ ^#('Contrôles' 'Données' 'Texte' 'Graphiques' 'Dialogues') ]
  WidgetGallery class >> defineActions: a [
    super defineActions: a.
    self pageNames doWithIndex: [:n :i |
      ((a name: ('page' , i printString) asSymbol label: n do: [:g | g showPage: i]) category: 'Affichage'; yourself)
        checked: [:g | g page = i]].
    (a name: #notify label: 'Notification' do: [:g | g notify]) category: 'Démo'.
    (a name: #message label: 'Message…' do: [:g | g showMessage]) category: 'Démo'.
    (a name: #ask label: 'Question…' do: [:g | g askName]) category: 'Démo'.
    (a name: #form label: 'Formulaire…' do: [:g | g showForm]) category: 'Démo'.
    (a name: #progress label: 'Progression…' do: [:g | g runProgress]) category: 'Démo'.
    (a name: #clearLog label: 'Effacer le journal' do: [:g | g clearLog]) category: 'Démo'
  ]
  WidgetGallery class >> defineKeys: k [
    super defineKeys: k.
    1 to: self pageNames size do: [:i | k bind: 'Alt-' , i printString to: ('page' , i printString) asSymbol].
    k bind: 'Ctrl-X n' to: #notify.
    k bind: 'Ctrl-X m' to: #message.
    k bind: 'Ctrl-X f' to: #form.
    k bind: 'Ctrl-X p' to: #progress
  ]
  WidgetGallery class >> openIn: aDesktop [ ^(self launchIn: aDesktop) ]
  start [
    | root |
    events := 0.
    log := RichLog new.
    log maxLines: 200.
    tabs := TabbedContent new.
    tabs add: self controlsPage title: 'Contrôles'.
    tabs add: self dataPage title: 'Données'.
    tabs add: self textPage title: 'Texte'.
    tabs add: self chartsPage title: 'Graphiques'.
    tabs add: self dialogsPage title: 'Dialogues'.
    status := StatusBar new.
    root := Vertical new.
    root add: (Header new title: 'Galerie des composants'; subtitle: 'Alt-1…5 : onglets · Tab : composant suivant'; yourself) size: (Constraint fixed: 1).
    root add: tabs size: (Constraint fr: 3).
    root add: (Block on: log title: 'Événements') size: (Constraint fixed: 6).
    root add: status size: (Constraint fixed: 1).
    window := self open: root title: 'Galerie'.
    "fenêtre flottante presque plein écran"
    window floatBounds: (desktop area insetBy: 2).
    desktop relayout.
    window menuBlock: [self contextMenuEntries].
    window focusView: tabs tabs.
    self note: 'Galerie ouverte'
  ]
  window [ ^window ]
  tabs [ ^tabs ]
  log [ ^log ]
  table [ ^table ]
  tree [ ^tree ]
  progress [ ^progress ]
  page [ ^tabs tabs active ]
  showPage: i [ tabs select: i. desktop invalidate ]
  "une ligne du journal des événements (texte riche)"
  note: aString [
    events := events + 1.
    log write: '[muted]' , events printString , '[/muted] ' , aString.
    status left: aString.
    desktop invalidate
  ]
  clearLog [ log clear. events := 0. desktop invalidate ]

  "--- pages"
  controlsPage [
    | v sel radio input sw cb row |
    cb := Checkbox label: 'Activer'.
    cb on: #changed do: [:m | self note: 'Case : ' , m data printString].
    sw := Switch label: 'Mode sombre'.
    sw on: #changed do: [:m | self note: 'Interrupteur : ' , m data printString].
    radio := RadioSet options: #('petit' 'moyen' 'grand').
    radio on: #changed do: [:m | self note: 'Choix : ' , radio selectedOption].
    sel := Select options: #('rouge' 'vert' 'bleu').
    sel on: #changed do: [:m | self note: 'Liste : ' , sel selectedOption printString].
    input := Input new.
    input placeholder: 'un nombre (Entrée)'.
    input filter: [:c | c isDigit].
    input maxLength: 6.
    input validator: [:t | t isEmpty ifTrue: ['vide'] ifFalse: [nil]].
    input on: #submitted do: [:m | self note: 'Saisi : [b]' , m data , '[/b]'].
    progress := ProgressBar new total: 10; yourself.
    spinner := Spinner new.
    "une rangée par composant : libellé à largeur fixe, composant, hauteur fixe"
    v := Vertical new.
    row := [:label :view :h | | r |
      r := Horizontal new.
      r gap: 1.
      r add: (Label text: label) size: (Constraint fixed: 14).
      r add: view size: (Constraint fr: 1).
      v add: r size: (Constraint fixed: h)].
    row value: 'Bouton' value: self buttonsRow value: 1.
    row value: 'Case' value: cb value: 1.
    row value: 'Interrupteur' value: sw value: 1.
    row value: 'Choix' value: radio value: 3.
    row value: 'Liste' value: sel value: 1.
    row value: 'Saisie' value: input value: 1.
    row value: 'Progression' value: progress value: 1.
    row value: 'Activité' value: spinner value: 1.
    ^v
  ]
  buttonsRow [
    | h b |
    h := Horizontal new.
    h gap: 1.
    b := Button label: 'Plus' do: [progress advance: 1. spinner step. self note: 'Bouton : ' , progress percentText].
    b tooltip: 'avance la barre de progression'.
    h add: b size: (Constraint fixed: 8).
    b := Button label: 'Remettre' do: [progress value: 0. self note: 'Remis à zéro'].
    b variant: #warning.
    h add: b size: (Constraint fixed: 12).
    b := Button label: 'Inactif'.
    b disabled: true.
    h add: b size: (Constraint fixed: 11).
    ^h
  ]
  dataPage [
    | h classes |
    "allClasses et subclasses sont déjà triées par nom ; compter les méthodes sans trier les sélecteurs"
    classes := WidgetGallery classes.
    table := DataTable columns: #('Classe' 'Méthodes' 'Variables').
    (table columns at: 2) align: #right.
    (table columns at: 3) align: #right.
    table rowCount: [classes size] rowAt: [:i | | c n | c := classes at: i. n := 0. c selectorsAndMethodsDo: [:s :m | n := n + 1]. {c name. n. c instVarNames size}].
    table on: #selected do: [:m | self note: 'Tableau : ' , (m data at: 1)].
    tree := Tree roots: {Object} children: [:c | WidgetGallery subclassesOf: c].
    tree labelBlock: [:c | c name].
    tree leafBlock: [:c | (WidgetGallery subclassesOf: c) isEmpty].
    tree on: #selected do: [:m | self note: 'Arbre : ' , m data name].
    h := Horizontal new.
    h gap: 1.
    h add: (Block on: table title: 'DataTable (s : trier, + / - : largeur)') size: (Constraint fr: 3).
    h add: (Block on: tree title: 'Tree') size: (Constraint fr: 2).
    ^h
  ]
  textPage [
    | md |
    md := MarkdownViewer new.
    md markdown: self class sampleMarkdown.
    ^Block on: md title: 'MarkdownViewer'
  ]
  WidgetGallery class >> sampleMarkdown [
    ^'# Écrire une application

Une application est une sous-classe d''**Application** : ses commandes sont des *actions*,
ses raccourcis une *keymap*, ses menus viennent des catégories des actions.

## Les trois méthodes

- `defineActions:` : nom, libellé, catégorie (le menu), bloc
- `defineKeys:` : `''Ctrl-S''`, ou une séquence `''Ctrl-X Ctrl-S''`
- `start` : ouvre la fenêtre principale par `self open: vue title: ''…''`

```
Application register: MonApplication
```

> Voir docs/applications.md pour le guide complet.'
  ]
  chartsPage [
    | g sp bc ga cal |
    sp := Sparkline new.
    sp values: #(3 5 2 8 6 9 4 7 10 5 3 6).
    bc := BarChart new.
    bc data: {'lun' -> 4. 'mar' -> 7. 'mer' -> 2. 'jeu' -> 9. 'ven' -> 5}.
    ga := Gauge new.
    ga value: 64. ga label: 'disque'.
    cal := Calendar new.
    cal on: #selected do: [:m | self note: 'Date : ' , m data longString].
    g := Grid new.
    g columns: {Constraint fr: 1. Constraint fixed: 24}.
    g gap: 1.
    g add: (Block on: sp title: 'Sparkline').
    g add: ((Block on: cal title: 'Calendar') yourself).
    g add: (Block on: bc title: 'BarChart').
    g add: (Block on: ((Vertical new) add: ga size: (Constraint fixed: 1); add: (Label text: '') size: (Constraint fr: 1); yourself) title: 'Gauge').
    ^g
  ]
  dialogsPage [
    | v |
    v := Vertical new.
    v gap: 1.
    {'Message' -> [self showMessage].
     'Confirmation' -> [self confirmSomething].
     'Question' -> [self askName].
     'Formulaire' -> [self showForm].
     'Progression' -> [self runProgress].
     'Notification' -> [self notify]} do: [:a |
      v add: (Button label: a key do: a value) size: (Constraint fixed: 1)].
    v add: (RichLabel markup: '[muted]Un dialogue bloque la fenêtre et son application, pas le bureau.[/muted]') size: (Constraint fixed: 1).
    ^Block on: v title: 'Dialogues'
  ]

  "--- démonstrations"
  notify [
    desktop notify: 'Bonjour depuis la galerie' severity: #success ms: 3000.
    self note: 'Notification'
  ]
  showMessage [
    window alert: 'Un [b]message[/b] dans la fenêtre de l''application.' title: 'Message' severity: #info
      then: [:r | self note: 'Message fermé']
  ]
  confirmSomething [ window confirm: 'Continuer ?' then: [:r | self note: 'Confirmation : ' , r printString] ]
  askName [ window ask: 'Votre nom :' initial: 'Ada' then: [:s | self note: 'Bonjour [b]' , s , '[/b]'] ]
  showForm [
    | f |
    f := FormDialog title: 'Préférences'.
    f add: #name label: 'Nom' field: (Input new placeholder: 'obligatoire'; validator: [:t | t isEmpty ifTrue: ['obligatoire'] ifFalse: [nil]]; yourself).
    f add: #dark label: 'Sombre' field: (Checkbox label: '').
    f add: #size label: 'Taille' field: (Select options: #('petit' 'moyen' 'grand')).
    window openDialog: f then: [:r | self note: 'Formulaire : ' , (r at: #name) , ', ' , (r at: #size) printString]
  ]
  runProgress [
    window progress: 'Calcul' do: [:pd |
        pd total: 20.
        1 to: 20 do: [:i | pd isCancelled ifFalse: [pd value: i. (Delay forMilliseconds: 50) wait]].
        pd isCancelled ifTrue: [nil] ifFalse: [20]]
      then: [:r | self note: 'Progression : ' , (r isNil ifTrue: ['annulée'] ifFalse: ['terminée'])]
  ]
]

Eval [ WidgetGallery takeSnapshot ]

Eval [ Application register: WidgetGallery ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array BarChart Block Button Calendar Checkbox Constraint DataTable Delay FormDialog
  Gauge Grid Header Horizontal Input Label MarkdownViewer Object ProgressBar RadioSet RichLabel RichLog Select
  Smalltalk Sparkline Spinner StatusBar Switch TabbedContent Tree Vertical"
