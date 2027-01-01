"Browser façon navigateur internet : endroits, historique (précédent / suivant), adresse, volets
 repliables (historique, modifications, résultats), journal des modifications, recherche"
Object subclass: Pt [
  | x y |
  x: ax y: ay [ x := ax. y := ay ]
  x [ ^x ]
  sum [ ^x + y ]
]
Pt subclass: Pt3 [
  | z |
  zed [ ^z ]
]

Eval [
  | env l h br d s ctrl alt typeIn labels j m mb waitSearch row x |
  env := LiveEnvironment default.
  ctrl := [:c | Key withCtrl: c value].
  alt := [:c | Key withAlt: c value].
  typeIn := [:str | (Utf8 decode: str) do: [:c | d handleEvent: c]].
  "recherche : calcul à part (ToolJob), le résultat arrive par la file"
  waitSearch := [:q | [br lastSearch notNil and: [br lastSearch query = q]] whileFalse: [(Delay forMilliseconds: 50) wait]].
  "--- endroits"
  l := BrowserLocation parse: 'Pt class>>new' in: env.
  l label printNl.
  l isMeta printNl.
  l selector printNl.
  (BrowserLocation parse: ' Pt >> sum ' in: env) label printNl.
  (BrowserLocation parse: 'Pt' in: env) selector printNl.
  (BrowserLocation parse: 'Pt toto' in: env) printNl.
  (BrowserLocation parse: 'Pt>>sum' in: env) isValid printNl.
  (BrowserLocation parse: 'Pt>>absente' in: env) isValid printNl.
  (BrowserLocation parse: 'Absente' in: env) isValid printNl.
  ((BrowserLocation parse: 'Pt>>sum' in: env) = (BrowserLocation parse: 'Pt >> sum' in: env)) printNl.
  ((BrowserLocation parse: 'Pt>>sum' in: env) = (BrowserLocation parse: 'Pt class>>sum' in: env)) printNl.
  "--- historique"
  h := BrowserHistory new.
  #('Pt' 'Pt>>sum' 'Pt>>sum' 'Pt>>x') do: [:a | h visit: (BrowserLocation parse: a in: env)].
  (h entries collect: [:e | e label]) asArray printNl.
  h back label printNl.
  h back label printNl.
  h back printNl.
  h canForward printNl.
  h forward label printNl.
  "une visite après un retour oublie le suivant"
  h visit: (BrowserLocation parse: 'Pt3' in: env).
  h canForward printNl.
  (h backList collect: [:e | e label]) asArray printNl.
  (h entries collect: [:e | e label]) asArray printNl.

  "--- Browser : chaque choix est une visite"
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  CodeChanges live clear.
  br := Browser openIn: d.
  br selectClass: Pt.
  br selList selectItem: #sum.
  br selList selectItem: #x.
  br selectClass: Pt3.
  br location label printNl.
  (br history entries collect: [:e | e label]) asArray printNl.
  "précédent / suivant : Alt-, / Alt-. (pas de nouvelle visite)"
  d handleEvent: (alt value: $,).
  br location label printNl.
  br source text printNl.
  d handleEvent: (alt value: $,).
  br location label printNl.
  d handleEvent: (alt value: $.).
  br location label printNl.
  br history size printNl.
  "la barre montre l'endroit"
  d draw.
  (s lines detect: [:x | x includesSubstring: '◀'] ifNone: [nil]) trimSeparators printNl.
  "--- champ du haut (InputBar) : Ctrl-L le focalise, l'adresse courante sélectionnée"
  d handleEvent: (ctrl value: $l).
  br address isActive printNl.
  (br window focusView == br address field) printNl.
  br address field selectedText printNl.
  typeIn value: 'Pt class'.
  d draw.
  (s lines detect: [:x | x includesSubstring: '◀'] ifNone: [nil]) trimSeparators printNl.
  d handleEvent: Key enter.
  br location label printNl.
  br sideList selection printNl.
  "Entrée rend le focus à la vue d'avant"
  br address isActive printNl.
  (br window focusView == br classList) printNl.
  "Échap : rien ne change"
  d handleEvent: (ctrl value: $l).
  typeIn value: 'Pt3'.
  d handleEvent: Key escape.
  br location label printNl.
  br address isActive printNl.
  "ni une adresse valide : le texte est cherché"
  d handleEvent: (ctrl value: $l).
  typeIn value: 'Nulle>>part'.
  d handleEvent: Key enter.
  waitSearch value: 'Nulle>>part'.
  br location label printNl.
  (br pane: #results) title printNl.
  br hidePane: #results.
  d handleEvent: (ctrl value: $l).
  typeIn value: 'Pt3>>zed'.
  d handleEvent: Key enter.
  br source text printNl.
  "Tab complète : préfixe commun, puis chaque candidat ; après >> les sélecteurs"
  d handleEvent: (ctrl value: $l).
  typeIn value: 'Pt'.
  d handleEvent: Key tab.
  br address text printNl.
  d handleEvent: Key tab.
  br address text printNl.
  d handleEvent: Key escape.
  d handleEvent: (ctrl value: $l).
  typeIn value: 'Pt>>x'.
  d handleEvent: Key tab.
  br address text printNl.
  d handleEvent: Key tab.
  br address text printNl.
  d handleEvent: Key tab.
  br address text printNl.
  d handleEvent: Key enter.
  br location label printNl.
  (br completionsFor: 'Pt class>>') printNl.
  (br completionsFor: 'Rien>>') printNl.
  "un clic sur l'adresse l'active ; un clic ailleurs la désactive"
  d draw.
  row := (1 to: s lines size) detect: [:i | (s lines at: i) includesSubstring: '◀'].
  x := (s lines at: row) indexOfSubstring: br location label.
  "colonne (les lignes sont en UTF-8)"
  x := Utf8 columnsOf: ((s lines at: row) copyFrom: 1 to: x - 1).
  d handleEvent: (MouseEvent encode: 0 action: 0 x: x + 1 y: row - 1 mods: 0).
  d handleEvent: (MouseEvent encode: 0 action: 1 x: x + 1 y: row - 1 mods: 0).
  br address isActive printNl.
  br address field selectedText printNl.
  br window focusView: br classList.
  br address isActive printNl.

  "--- volet historique : Alt-H l'ouvre et le focalise ; Entrée y navigue"
  br shownPanes printNl.
  d handleEvent: (alt value: $h).
  br shownPanes printNl.
  ((br window focusView) == (br pane: #history) list) printNl.
  (br pane: #history) list labels first printNl.
  (br pane: #history) title printNl.
  d draw.
  ((s lines detect: [:x | x includesSubstring: 'Historique ('] ifNone: [nil]) notNil) printNl.
  (br pane: #history) list selection: 3.
  d handleEvent: Key enter.
  br location label printNl.
  (br pane: #history) list labels first printNl.
  "Alt-H quand le volet a le focus : il se cache"
  (br window focusView: (br pane: #history) list).
  d handleEvent: (alt value: $h).
  br shownPanes printNl.
  (br window focusView == br classList) printNl.
  "plusieurs volets à la fois, dans un ordre fixe"
  br showPane: #results; showPane: #history.
  br shownPanes printNl.
  br togglePane: #results.
  br shownPanes printNl.
  br hidePane: #history.
  br shownPanes printNl.

  "--- modifications : journal de la session (le Browser, mais aussi compile: ailleurs)"
  br goToAddress: 'Pt>>sum'.
  br source text: 'sum [ ^x + y + 1 ]'.
  d handleEvent: (ctrl value: $s).
  Pt compile: 'triple [ ^x * 3 ]'.
  Pt removeSelector: #triple.
  j := CodeChanges live.
  (j entries collect: [:e | e change label]) asArray printNl.
  j entries first timeString printNl.
  j entries first change displayText printNl.
  j entries first change oldText printNl.
  "le volet le lit (le plus récent d'abord), et se met à jour au dessin"
  d handleEvent: (alt value: $c).
  (br pane: #changes) list labels printNl.
  Pt compile: 'half [ ^x // 2 ]'.
  d draw.
  (br pane: #changes) list labels first printNl.
  (br pane: #changes) title printNl.
  "Entrée : y aller ; méthode supprimée : sa classe"
  (br pane: #changes) list selection: 1.
  d handleEvent: Key enter.
  br location label printNl.
  br window focusView: (br pane: #changes) list.
  (br pane: #changes) list selection: 2.
  d handleEvent: Key enter.
  br location label printNl.
  "d : la différence dans une fenêtre en lecture seule"
  br window focusView: (br pane: #changes) list.
  (br pane: #changes) list selection: 4.
  d handleEvent: $d value.
  d active title printNl.
  d active content text printNl.
  d close: d active.
  "export en changeset (relu par ChangeList fromCommands:)"
  Fs mkdir: '/nav'. Fs chdir: '/nav'.
  br exportChangesTo: 'mods.st'.
  d message printNl.
  ((ChangeList fromCommands: (Fs read: '/nav/mods.st')) changes collect: [:c | c kind]) asArray printNl.
  "classes : définition (Deployer) et suppression"
  Deployer new defineClass: 'NavTmp' superclass: 'Object' instVarNames: #('a') classVars: #().
  Deployer new defineClass: 'NavTmp' superclass: 'Object' instVarNames: #('a' 'b') classVars: #().
  Deployer new removeClass: (Smalltalk at: #NavTmp).
  ((j entries last: 3) collect: [:e | e change label]) asArray printNl.
  (j entries at: j size - 1) change displayText printNl.
  "menus"
  (br class menuBar includes: 'Affichage') printNl.
  ((br menuEntriesFor: 'Affichage') collect: [:a | a key]) printNl.
  ((br menuEntriesFor: 'Modifications') collect: [:a | a key]) printNl.
  br clearChanges.
  typeIn value: 'o'.
  j isEmpty printNl.

  "--- recherche"
  ((BrowserSearch in: env query: 'Pt') classes collect: [:x | x label]) printNl.
  ((BrowserSearch in: env query: 'Pt>>') methods collect: [:x | x label]) printNl.
  ((BrowserSearch in: env query: 'Pt>>s*') methods collect: [:x | x label]) printNl.
  ((BrowserSearch in: env query: 'Pt3>>ze') methods collect: [:x | x label]) printNl.
  (((BrowserSearch in: env query: '#zed') methods) collect: [:x | x label]) printNl.
  (((BrowserSearch in: env query: '/x // 2') methods) collect: [:x | x label]) printNl.
  (BrowserSearch in: env query: 'zzqqzz') size printNl.
  "casse : ignorée pour un texte en minuscules (primitive 212, et son repli)"
  ('nextPutAll:' indexOfSubstringIgnoringCase: 'PUTALL') printNl.
  ('abc' indexOfSubstringIgnoringCase: 'abcd') printNl.
  ('aXbxc' indexOfSubstringIgnoringCase: 'xC') printNl.
  ('' indexOfSubstringIgnoringCase: '') printNl.
  (((BrowserSearch in: env query: 'pt3') classes) collect: [:x | x label]) printNl.
  (((BrowserSearch in: env query: 'PT3') classes) collect: [:x | x label]) printNl.
  ((BrowserSearch in: env query: 'nextputall') methods anySatisfy: [:x | x label = 'WriteStream>>nextPutAll:']) printNl.
  "Ctrl-F : le volet Résultats s'ouvre"
  d handleEvent: (ctrl value: $f).
  br address label printNl.
  br address text printNl.
  "en mode recherche, même une adresse valide est cherchée"
  typeIn value: 'Pt3'.
  d handleEvent: Key enter.
  br window title printNl.
  waitSearch value: 'Pt3'.
  br window title printNl.
  br address label printNl.
  br shownPanes printNl.
  (br pane: #results) list labels printNl.
  (br pane: #results) title printNl.
  "un clic sur un résultat y va ; un en-tête ne fait rien"
  (br pane: #results) list selection: 2.
  (br pane: #results) list open.
  br location label printNl.
  (br pane: #results) list selection: 1.
  (br pane: #results) list open.
  br location label printNl.
  "senders / implementors dans le volet"
  br goToAddress: 'Pt>>x'.
  br searchImplementors.
  "the count depends on every implementor of #x in the kernel: only its form and Pt>>x are checked"
  ((br pane: #results) title startsWith: 'Implementors de x (') printNl.
  ((br pane: #results) list labels includes: 'Pt>>x') printNl.
  (br goToAddress: 'Pt>>half') printNl.
  br searchSenders.
  (br pane: #results) title printNl.
  "--- un modèle a son propre journal"
  m := ModelEnvironment named: 'nav'.
  m base: env.
  m load: 'Object subclass: Foo [ bar [ ^1 ] ]' unit: 'Foo.st'.
  m journal isEmpty printNl.
  mb := Browser openIn: d on: m.
  mb goToAddress: 'Foo>>bar'.
  mb source text: 'bar [ ^2 ]'.
  mb accept.
  (m journal entries collect: [:e | e change label]) asArray printNl.
  m journal entries first change displayText printNl.
  CodeChanges live isEmpty printNl.
  (BrowserSearch in: m query: 'ba') methods printNl
]
