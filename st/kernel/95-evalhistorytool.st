"Application « Historique des évaluations » (plan de l'historique du Workspace, étape 4) : tout
 l'historique (89-evalhistory.st) dans un tableau — évaluations récentes, textes évalués (un par
 texte, avec le nombre de fois) ou sessions — triable par date, contenu ou nombre (clic sur l'en-tête,
 s), filtré par une saisie, avec le détail de la ligne choisie. Entrée : ouvrir dans un Workspace (une
 session : son brouillon, et la session reprise) ; i : insérer dans le dernier Workspace ; r :
 renommer une session ; Ctrl-R : relire."
Application subclass: EvalHistoryTool [
  | window view filter table detail status rows names |
  EvalHistoryTool class >> appName [ ^'Historique des évaluations' ]
  EvalHistoryTool class >> appDescription [ ^'évaluations du Workspace : par date, contenu, nombre ; sessions à rouvrir' ]
  EvalHistoryTool class >> appCategory [ ^'Développement' ]
  EvalHistoryTool class >> isSingleInstance [ ^true ]
  "dans un vat léger par défaut : la base de l'historique seulement"
  EvalHistoryTool class >> defaultPlacement [ ^#vat ]
  EvalHistoryTool class >> vatFiles [ ^{EvalHistory defaultPath} ]
  "vues, dans l'ordre"
  EvalHistoryTool class >> viewNames [ ^#(#evals #texts #sessions) ]
  EvalHistoryTool class >> viewLabels [ ^#('Évaluations' 'Textes évalués' 'Sessions') ]
  EvalHistoryTool class >> defineActions: a [
    super defineActions: a.
    self viewNames doWithIndex: [:v :i |
      ((a name: v label: (self viewLabels at: i) do: [:t | t showView: v]) category: 'Affichage'; yourself)
        checked: [:t | t view == v]].
    (a name: #reload label: 'Relire' do: [:t | t reload]) category: 'Affichage'.
    (a name: #openRow label: 'Ouvrir dans un Workspace' do: [:t | t openSelected]) category: 'Historique'.
    (a name: #insertRow label: 'Insérer dans le dernier Workspace' do: [:t | t insertSelected]) category: 'Historique'.
    ((a name: #renameSession label: 'Renommer la session…' do: [:t | t renameSelected]) category: 'Historique'; yourself)
      enabled: [:t | t selectedSession notNil].
    ((a name: #pinSession label: 'Épingler la session' do: [:t | t pinSelected]) category: 'Historique'; yourself)
      enabled: [:t | t selectedSession notNil];
      checked: [:t | t selectedSession notNil and: [t selectedSession isPinned]].
    (a name: #deleteRow label: 'Effacer…' do: [:t | t deleteSelected]) category: 'Nettoyage'.
    (a name: #purge label: 'Purger les sessions anciennes…' do: [:t | t purge]) category: 'Nettoyage'.
    (a name: #compact label: 'Compacter la base' do: [:t | t compact]) category: 'Nettoyage'.
    (a name: #clearAll label: 'Tout effacer…' do: [:t | t clearAll]) category: 'Nettoyage'.
    ((a name: #toggleHistory label: 'Garder l''historique' do: [:t | t toggleHistory]) category: 'Historique'; yourself)
      checked: [:t | EvalHistory enabled]
  ]
  EvalHistoryTool class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Alt-1' to: #evals.
    k bind: 'Alt-2' to: #texts.
    k bind: 'Alt-3' to: #sessions.
    k bind: 'Ctrl-R' to: #reload.
    k bind: 'Alt-I' to: #insertRow.
    k bind: 'Delete' to: #deleteRow
  ]
  EvalHistoryTool class >> openIn: aDesktop [ ^self launchIn: aDesktop ]
  start [
    | root |
    view := #evals.
    filter := Input new.
    filter placeholder: 'filtrer (texte évalué)…'.
    filter on: #changed do: [:m | self refresh].
    filter on: #submitted do: [:m | window focusView: table].
    table := DataTable columns: #().
    table on: #selected do: [:m | self openSelected].
    table on: #highlighted do: [:m | self showDetail].
    detail := TextView new.
    detail readOnly: true.
    status := StatusBar new.
    root := Vertical new.
    root add: filter size: (Constraint fixed: 1).
    root add: table size: (Constraint fr: 3).
    root add: (Block on: detail title: 'Détail') size: (Constraint fr: 2).
    root add: status size: (Constraint fixed: 1).
    window := self open: root title: 'Historique des évaluations'.
    window menuBlock: [self contextMenuEntries].
    window onKey: [:ev | self handleToolKey: ev].
    window focusView: table.
    self refresh
  ]
  window [ ^window ]
  table [ ^table ]
  filter [ ^filter ]
  detail [ ^detail ]
  view [ ^view ]
  rows [ ^rows ]
  history [ ^EvalHistory default ]
  activated [ super activated. table isNil ifFalse: [self refresh] ]
  "lettres actives quand le tableau a le focus : i insérer, r renommer, p épingler, d effacer"
  handleToolKey: ev [
    window focusView == table ifFalse: [^false].
    (Key isPlain: ev) ifFalse: [^false].
    (Key code: ev) = $i value ifTrue: [self insertSelected. ^true].
    (Key code: ev) = $r value ifTrue: [self renameSelected. ^true].
    (Key code: ev) = $p value ifTrue: [self pinSelected. ^true].
    (Key code: ev) = $d value ifTrue: [self deleteSelected. ^true].
    ^false
  ]
  "--- nettoyage (étape 5)"
  "valeur de aBlock appliqué à l'historique, puis relu ; erreur dans la ligne d'état"
  change: aBlock [
    | h r |
    (h := self history) isNil ifTrue: [^self message: 'Historique coupé'].
    r := [aBlock value: h] on: Error do: [:e | self refresh. ^self message: 'Erreur : ' , e messageText].
    self refresh.
    ^r
  ]
  pinSelected [
    | s |
    (s := self selectedSession) isNil ifTrue: [^self message: 'Choisir une session (Alt-3)'].
    self change: [:h | s isPinned ifTrue: [h unpin: s id] ifFalse: [h pin: s id]].
    self message: (s isPinned ifTrue: ['Session détachée : '] ifFalse: ['Session épinglée (jamais purgée) : ']) , s name
  ]
  "efface la ligne choisie : une évaluation, toutes celles d'un texte, ou une session et les siennes"
  deleteSelected [
    | r q |
    (r := self selected) isNil ifTrue: [^self].
    q := (r isKindOf: EvalSession)
      ifTrue: ['Effacer la session « ' , r name , ' » et ses ' , r count printString , ' évaluations ?']
      ifFalse: [(r isKindOf: EvalText)
        ifTrue: ['Effacer les ' , r count printString , ' évaluations de ce texte ?']
        ifFalse: ['Effacer cette évaluation ?']].
    desktop confirm: q then: [:ok | ok ifTrue: [| n |
      n := self change: [:h |
        (r isKindOf: EvalSession)
          ifTrue: [h removeSession: r id]
          ifFalse: [(r isKindOf: EvalText) ifTrue: [h removeText: r text] ifFalse: [h removeEval: r id]]].
      n isNil ifFalse: [self message: n printString , ' évaluation(s) effacée(s)']]]
  ]
  purge [
    desktop prompt: 'Purger les sessions non épinglées inutilisées depuis (jours) : ' initial: '90' then: [:t | | n r |
      n := t trimSeparators asNumber.
      (n isNil or: [n < 0])
        ifTrue: [self message: 'Nombre de jours invalide']
        ifFalse: [
          r := self change: [:h | h purgeOlderThanDays: n].
          r isNil ifFalse: [self message: (r at: 1) printString , ' session(s), ' , (r at: 2) printString , ' évaluation(s) purgée(s)']]]
  ]
  compact [
    | r |
    r := self change: [:h | h compact].
    r isNil ifFalse: [self message: 'Base compactée : ' , (r at: 2) printString , ' → ' , (r at: 3) printString , ' octets']
  ]
  clearAll [
    desktop confirm: 'Effacer tout l''historique des évaluations ?' then: [:ok | ok ifTrue: [| n |
      n := self change: [:h | h clear].
      n isNil ifFalse: [self message: n printString , ' évaluation(s) effacée(s)']]]
  ]
  showView: aSymbol [ view := aSymbol. self refresh ]
  reload [ self refresh. self message: 'Historique relu' ]
  toggleHistory [
    EvalHistory enabled: EvalHistory enabled not.
    self refresh
  ]
  message: aString [ status left: aString. status invalidate ]
  statusText [ ^status left ]
  "--- contenu"
  columnsFor: aSymbol [
    aSymbol == #evals ifTrue: [^{
      (DataColumn title: 'Date') key: [:e | e timeString]; width: 16; yourself.
      (DataColumn title: 'Session') key: [:e | self sessionName: e session]; width: 16; yourself.
      (DataColumn title: '') key: [:e | self markOf: e]; width: 1; yourself.
      (DataColumn title: 'Texte') key: [:e | self oneLine: e text]; yourself.
      (DataColumn title: 'Résultat') key: [:e | self oneLine: (e result ifNil: [''])]; width: 20; yourself}].
    aSymbol == #texts ifTrue: [^{
      (DataColumn title: 'Dernière fois') key: [:t | EvalHistory timeString: t last]; width: 16; yourself.
      (DataColumn title: 'Fois') key: [:t | t count]; align: #right; width: 5; yourself.
      (DataColumn title: 'Texte') key: [:t | self oneLine: t text]; yourself}].
    ^{
      (DataColumn title: 'Utilisée') key: [:s | EvalHistory timeString: s used]; width: 16; yourself.
      (DataColumn title: '') key: [:s | s isPinned ifTrue: ['●'] ifFalse: ['']]; width: 1; yourself.
      (DataColumn title: 'Session') key: [:s | s name]; width: 24; yourself.
      (DataColumn title: 'Évaluations') key: [:s | s count]; align: #right; width: 11; yourself.
      (DataColumn title: 'Brouillon') key: [:s | self oneLine: s draft]; yourself}
  ]
  "première ligne, … s'il y en a d'autres"
  oneLine: aString [
    | l |
    aString isNil ifTrue: [^''].
    l := aString splitLines.
    l isEmpty ifTrue: [^''].
    ^l size > 1 ifTrue: [l first , ' …'] ifFalse: [l first]
  ]
  markOf: anEntry [
    anEntry status == #ok ifTrue: [^'✓'].
    anEntry status == #error ifTrue: [^'✗'].
    ^'■'
  ]
  sessionName: anId [
    anId isNil ifTrue: [^''].
    ^(self sessionNames at: anId ifAbsent: [nil]) ifNil: [anId printString]
  ]
  "n° de session -> nom, relu à chaque rafraîchissement"
  sessionNames [ ^names ifNil: [names := Dictionary new] ]
  "rangées de la vue, filtrées (sous-chaîne du texte, casse ignorée si en minuscules)"
  rowsFor: aSymbol history: h [
    | q low r match |
    q := filter text trimSeparators.
    low := q = q asLowercase.
    match := [:s | q isEmpty or: [s notNil and: [(low ifTrue: [s indexOfSubstringIgnoringCase: q] ifFalse: [s indexOfSubstring: q]) > 0]]].
    aSymbol == #evals ifTrue: [^(h recent: 1000) select: [:e | match value: e text]].
    aSymbol == #texts ifTrue: [^(q isEmpty ifTrue: [h textsBy: #recent] ifFalse: [h search: q]) asArray].
    r := h sessions.
    ^r select: [:s | (match value: s name) or: [match value: s draft]]
  ]
  refresh [
    | h keep |
    table isNil ifTrue: [^self].
    keep := table selectedRow.
    h := self history.
    names := Dictionary new.
    h isNil
      ifTrue: [rows := #()]
      ifFalse: [
        rows := [h sessions do: [:s | names at: s id put: s name].
          self rowsFor: view history: h] on: Error do: [:e | self message: 'Historique : ' , e messageText. #()]].
    table columns: (self columnsFor: view).
    table rows: rows.
    keep isNil ifFalse: [
      rows doWithIndex: [:r :i | (self sameRow: r as: keep) ifTrue: [table moveTo: i]]].
    self showDetail.
    self message: (h isNil
      ifTrue: ['Historique coupé (Historique ▸ Garder l''historique)']
      ifFalse: [(self class viewLabels at: (self class viewNames indexOf: view)) , ' : ' , rows size printString
        , '  ·  Entrée ouvrir · i insérer · r renommer · Alt-1/2/3 vues'])
  ]
  sameRow: a as: b [
    a class == b class ifFalse: [^false].
    (a isKindOf: EvalText) ifTrue: [^a text = b text].
    ^a id = b id
  ]
  "--- ligne choisie"
  selected [ ^table isNil ifTrue: [nil] ifFalse: [table selectedRow] ]
  selectedSession [ | s | s := self selected. ^(s isKindOf: EvalSession) ifTrue: [s] ifFalse: [nil] ]
  "texte à ouvrir ou insérer : le texte évalué, ou le brouillon d'une session"
  textOf: aRow [ ^(aRow isKindOf: EvalSession) ifTrue: [aRow draft] ifFalse: [aRow text] ]
  detailOf: r [
    | w nl |
    nl := String with: (Character value: 10).
    w := WriteStream on: String new.
    (r isKindOf: EvalSession) ifTrue: [
      w nextPutAll: 'Session '; print: r id; nextPutAll: ' : '; nextPutAll: r name; nextPutAll: nl.
      w nextPutAll: 'créée '; nextPutAll: (EvalHistory timeString: r created); nextPutAll: ', utilisée ';
        nextPutAll: (EvalHistory timeString: r used); nextPutAll: ', '; print: r count; nextPutAll: ' évaluations'; nextPutAll: nl; nextPutAll: nl.
      w nextPutAll: (r draft isEmpty ifTrue: ['(pas de brouillon)'] ifFalse: [r draft]).
      ^w contents].
    (r isKindOf: EvalText) ifTrue: [
      w print: r count; nextPutAll: ' fois, de '; nextPutAll: (EvalHistory timeString: r first);
        nextPutAll: ' à '; nextPutAll: (EvalHistory timeString: r last); nextPutAll: nl; nextPutAll: nl; nextPutAll: r text.
      ^w contents].
    w nextPutAll: r timeString; nextPutAll: '  '; nextPutAll: r kind; nextPutAll: '  '; nextPutAll: r status.
    r micros isNil ifFalse: [w nextPutAll: '  '; print: r micros // 1000; nextPutAll: ' ms'].
    w nextPutAll: '  session '; nextPutAll: (self sessionName: r session); nextPutAll: nl; nextPutAll: nl.
    w nextPutAll: r text; nextPutAll: nl.
    r result isNil ifFalse: [
      w nextPutAll: nl; nextPutAll: (r isOk ifTrue: ['=> '] ifFalse: ['Erreur : ']); nextPutAll: r result.
      r resultClass isNil ifFalse: [w nextPutAll: '  ('; nextPutAll: r resultClass; nextPutAll: ')']].
    (r output notNil and: [r output notEmpty]) ifTrue: [w nextPutAll: nl; nextPutAll: nl; nextPutAll: 'Sortie :'; nextPutAll: nl; nextPutAll: r output].
    ^w contents
  ]
  showDetail [
    | r |
    detail isNil ifTrue: [^self].
    r := self selected.
    detail text: (r isNil ifTrue: [''] ifFalse: [self detailOf: r])
  ]
  "Entrée : un Workspace avec le texte ; pour une session, son brouillon et la session reprise"
  openSelected [
    | r |
    (r := self selected) isNil ifTrue: [^self].
    (r isKindOf: EvalSession)
      ifTrue: [Workspace openIn: desktop session: r]
      ifFalse: [Workspace openIn: desktop text: r text]
  ]
  "le Workspace ouvert le plus récemment (nil s'il n'y en a pas)"
  lastWorkspace [ ^desktop applications reverse detect: [:a | a isKindOf: Workspace] ifNone: [nil] ]
  insertSelected [
    | r ws t |
    (r := self selected) isNil ifTrue: [^self].
    t := self textOf: r.
    (ws := self lastWorkspace) isNil ifTrue: [^Workspace openIn: desktop text: t].
    ws post: [ws insertText: t].
    ws mainWindow isNil ifFalse: [desktop activate: ws mainWindow]
  ]
  renameSelected [
    | s |
    (s := self selectedSession) isNil ifTrue: [^self message: 'Choisir une session (Alt-3)'].
    desktop prompt: 'Nom de la session : ' initial: s name then: [:n |
      n trimSeparators isEmpty ifFalse: [
        self history ifNotNil: [:h | h rename: s id to: n trimSeparators. h sync].
        self refresh]]
  ]
]

Application register: EvalHistoryTool.

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Block Character Constraint DataColumn DataTable Dictionary Error EvalHistory
  EvalSession EvalText Input Key StatusBar String TextView Vertical Workspace WriteStream"
