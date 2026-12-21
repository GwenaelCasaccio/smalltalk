"Scène de référence de PLAN-theming.md (étape 0) : le bureau natif sur l'écran simulé, à 1280 × 800,
 avec les fenêtres de bureau.html aux mêmes places. L'image est écrite en octets B G R x bruts dans
 le fichier nommé par SCENE_OUT (converti en PNG par compare.py), le thème vient de SCENE_THEME
 (platine ou nuit) et SCENE_MENUS (bar ou vertical). Lancé par design/ihm-native/outils/capture.sh :
 jamais dans les tests (la CLI écrit sur le vrai système de fichiers)."

Object subclass: ThemingScene [
  | device desktop settings |
  ThemingScene class >> env: aString default: d [ | v | v := Fs getenv: aString. ^(v isNil or: [v isEmpty]) ifTrue: [d] ifFalse: [v] ]
  run [
    settings := UiSettings new.
    settings variant: (self class env: 'SCENE_THEME' default: 'platine').
    settings menus: (self class env: 'SCENE_MENUS' default: 'bar').
    Application placement: #host.
    device := NativeCellDevice on: DisplaySession simulated settings: settings.
    device openTitle: 'Monolithe' columns: (device painter columnsFor: 1280) rows: (device painter rowsFor: 800).
    desktop := Desktop on: (Screen width: device columns height: device rows).
    desktop device: device.
    self openWindows.
    self settle.
    self write: (self class env: 'SCENE_OUT' default: '/tmp/scene.bgra').
    device close
  ]
  "les fenêtres de bureau.html, en cellules (7 × 17 px à l'échelle 1)"
  openWindows [
    | b |
    b := Browser openIn: desktop.
    self settle.
    b selectClass: OrderedCollection.
    b selList selectItem: #addAll:.
    self place: 'Navigateur' x: 14 y: 3 width: 103 height: 27.
    "le journal des maquettes, écrit dans le Transcript du bureau"
    desktop syncUI: [
      #('Noyau chargé (231 fichiers, 0,1 s)' 'Bureau prêt — 1280×800, échelle 1' 'Vat #2 « éditeur » démarré (vat léger)'
        'ObjectDB ouverte : plans.odb (1 842 objets)' 'Avertissement : addAll: redéfinie dans OrderedCollection'
        'GC : mineure 0,8 ms, ancien tas 27 Mo') do: [:l | desktop transcript nextPutAll: l; nl]].
    TranscriptTool openIn: desktop.
    self settle.
    self place: 'Transcript' x: 14 y: 32 width: 86 height: 15.
    Workspace openIn: desktop text: '"Quelques essais"
| items total |
items := OrderedCollection new.
items addAll: (1 to: 10); yourself.
total := items inject: 0 into: [:a :b | a + b].

(items select: [:x | x even]) collect: [:x | x squared]

#(#vat #lightVat #container) collect: [:k | DomainSpec preset: k]
items fooo'.
    self settle.
    self place: 'Workspace' x: 80 y: 16 width: 86 height: 23.
    self evaluateInWorkspace.
    "une fenêtre réduite en tuile du Dock, comme notes.txt des maquettes"
    desktop syncUI: [ | w |
      w := desktop open: (TextView new text: 'notes'; yourself) title: 'notes.txt'.
      desktop minimize: w.
      desktop activate: (desktop windows detect: [:x | x title startsWith: 'Workspace']).
      desktop message: ''].
    self settle.
    "comme les maquettes : le menu Évaluer ouvert, Afficher choisi ; menus de NeXT : le menu
     principal, le sous-menu Évaluer en cascade"
    "SCENE_MENU=0 : sans menu ouvert (pour voir ce qu'il cache)"
    (self class env: 'SCENE_MENU' default: '1') = '0' ifTrue: [^self].
    desktop syncUI: [
      desktop menuStyle == #vertical
        ifTrue: [ | m i |
          desktop openMenuBar.
          m := desktop overlay.
          i := (m entries collect: [:e | e key]) indexOf: 'Évaluer'.
          i > 0 ifTrue: [m select: i. m enter: (m entries at: i) value]]
        ifFalse: [desktop openAppMenu: 'Évaluer'].
      desktop overlay select: 2].
    self settle
  ]
  "comme les maquettes, pour de vrai : Do it des lignes 3 et 4, Print it des lignes 5 et 7 (résultats
   « → » insérés), vérification de « items fooo » (trait ondulé), la ligne de total choisie"
  evaluateInWorkspace [
    | ws ed |
    ws := desktop applications detect: [:a | a class == Workspace] ifNone: [^self].
    ed := ws editor.
    #(#(2 #doIt) #(3 #doIt) #(4 #printIt) #(7 #printIt)) do: [:p |
      ws sync: [ed clearSelection. ed row: p first col: 0. ws perform: p last].
      self settle].
    ws sync: [ | r |
      r := ed lineCount - 1.
      ws checkBeforeEvaluating: (ed lineAt: r) from: r.
      ed selectFrom: 4 col: 0 to: 4 col: (ed lineAt: 4) size].
    self settle
  ]
  "pose la fenêtre dont le titre commence par aString (bornes en cellules)"
  place: aString x: x y: y width: w height: h [
    desktop windows do: [:win |
      (win title startsWith: aString) ifTrue: [desktop syncUI: [win floatBounds: (Rect x: x y: y width: w height: h)]]].
    desktop relayout.
    self settle
  ]
  settle [
    5 timesRepeat: [(Delay forMilliseconds: 100) wait. desktop invalidate. desktop refresh]
  ]
  write: aPath [
    | f s |
    f := device painter form.
    s := String new: f bits size.
    s primReplaceFrom: 1 to: s size with: f bits startingAt: 1.
    Fs write: aPath with: s.
    Transcript showCr: 'scène ' , f width printString , ' × ' , f height printString , ' → ' , aPath
  ]
]

Eval [ ThemingScene new run ]
