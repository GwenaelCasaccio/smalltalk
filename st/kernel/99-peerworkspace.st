"Outils réseau 6 (épique #149, #144) : l'application « Workspace sur un pair », attachée au service
 qu'un pair offre (NodePeer>>root). Chaque ligne est évaluée ici, comme le corps d'un bloc
 [:service | …] appliqué à la FarRef du service : les messages à service sont des envois
 lointains (des promesses), le reste est du code local. Le pair ne reçoit que des messages à son
 service : jamais un accès au nœud au-delà (un pair n'a que le service qu'on lui offre).
 Une promesse est montrée en attente, puis sa valeur ou sa raison quand elle est résolue (sans
 jamais attendre : le bureau ne bloque pas). Une valeur lointaine est décrite par son miroir, sans
 envoi. i inspecte le dernier résultat (FarRef, promesse : pair, état, attentes, sans envoi)."

Application subclass: PeerWorkspace [
  | window output input peerRef count results |
  PeerWorkspace class >> appName [ ^'Workspace sur un pair' ]
  PeerWorkspace class >> appDescription [ ^'évaluer des envois lointains vers le service offert par un pair' ]
  PeerWorkspace class >> appCategory [ ^'Conteneurs' ]
  PeerWorkspace class >> defineActions: a [
    super defineActions: a.
    ((a name: #inspectResult label: 'Inspecter le dernier résultat' do: [:t | t inspectLast]) category: 'Pair'; yourself).
    ((a name: #clearOutput label: 'Effacer' do: [:t | t clear]) category: 'Pair'; yourself)
  ]
  PeerWorkspace class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-I' to: #inspectResult.
    k bind: 'Ctrl-L' to: #clearOutput
  ]
  PeerWorkspace class >> openOn: aNodePeer in: aDesktop [
    ^self runNew: [:app | app attachTo: aDesktop; openOn: aNodePeer] in: aDesktop
  ]
  openOn: aNodePeer [
    peerRef := aNodePeer.
    count := 0.
    results := OrderedCollection new.
    output := TextView new.
    output readOnly: true.
    input := LineInput new.
    input onAccept: [:src | self evaluate: src].
    window := self open: ((SplitView vertical: {output. input}) weights: #(1 -1); yourself) title: 'Workspace sur ' , (aNodePeer remoteName ifNil: ['un pair']).
    window menuBlock: [self contextMenuEntries].
    window focusView: input.
    output text: 'Service de ' , (aNodePeer remoteName ifNil: ['?']) , ' : « service » dans chaque ligne (ex. service ping). Ctrl-I inspecter le dernier résultat.' , String lf.
    ^self
  ]
  window [ ^window ]
  output [ ^output ]
  input [ ^input ]
  peer [ ^peerRef ]
  "les résultats, du premier au dernier"
  results [ ^results asArray ]
  log: aString [
    output text: output text , aString , String lf.
    output moveToEnd.
    desktop invalidate
  ]
  clear [ output text: ''. desktop invalidate ]
  "décrit une valeur sans la déclencher (mandataire : par son miroir)"
  describe: v [ ^ToolEval print: v max: 200 ]
  evaluate: aString [
    | src r blk k v |
    src := aString trimSeparators.
    src isEmpty ifTrue: [^self].
    input text: ''.
    count := count + 1.
    k := count.
    self log: k printString , '> ' , src.
    peerRef isAlive ifFalse: [^self log: '   pair perdu : ' , peerRef downReason displayString].
    r := ToolEval evaluate: '[:service | ' , src , ']' for: nil live: (WriteStream on: String new).
    (r at: 1) ifFalse: [^self log: '   erreur : ' , (r at: 2) displayString].
    blk := r at: 2.
    v := [blk value: peerRef root] on: Error do: [:e | ^self log: '   erreur : ' , (ToolEval describe: e)].
    results addLast: v.
    (Promise isPromise: v) ifFalse: [^self log: '   ' , (self describe: v)].
    self log: '   promesse #' , k printString , ' en attente'.
    v then: [:x | self post: [self log: '#' , k printString , ' → ' , (self describe: x)]]
      catch: [:e | self post: [self log: '#' , k printString , ' rompue : ' , (self describeReason: e)]]
  ]
  describeReason: e [
    (e isKindOf: Exception) ifTrue: [^ToolEval describe: e].
    ^self describe: e
  ]
  inspectLast [
    results isEmpty ifTrue: [^desktop message: 'Aucun résultat'].
    Inspector inspect: results last in: desktop
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array Error Exception Inspector LineInput OrderedCollection Promise SplitView String TextView ToolEval
  WriteStream"
