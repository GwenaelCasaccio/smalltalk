"Accès aux fichiers, programmes et réseau d'un processus d'un vat léger (FileAccess, plan des
 applications en vats légers, étape 3) : racines en lecture ou écriture, chemins hors des racines,
 .. , renommer, programmes, réseau, environnement, révocation, seul l'hôte crée et élargit"
Eval [
  | try v done r inVat acc acc2 |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  Fs mkdir: '/docs'. Fs mkdir: '/docs/sub'. Fs mkdir: '/lecture'. Fs mkdir: '/autre'.
  Fs write: '/docs/a.txt' with: 'A'.
  Fs write: '/lecture/b.txt' with: 'B'.
  Fs write: '/autre/c.txt' with: 'C'.
  acc := FileAccess new.
  acc addRoot: '/docs' writable: true.
  acc addRoot: '/lecture' writable: false.
  acc printString printNl.
  v := Vat light: 'fichiers'.
  done := Semaphore new.
  "aBlock dans un processus du vat, avec l'accès a (nil : aucun)"
  inVat := [:a :aBlock | | p |
    r := nil.
    p := v newProcess: [r := try value: aBlock. done signal].
    a isNil ifFalse: [p environment at: #fileAccess put: a].
    p resume. done wait. r].
  '--- sans accès : refusé' displayNl.
  (inVat value: nil value: [Fs read: '/docs/a.txt']) displayNl.
  '--- racines' displayNl.
  (inVat value: acc value: [Fs read: '/docs/a.txt']) displayNl.
  (inVat value: acc value: [Fs write: '/docs/sub/n.txt' with: 'N'. Fs read: '/docs/sub/n.txt']) displayNl.
  (inVat value: acc value: [Fs read: '/lecture/b.txt']) displayNl.
  (inVat value: acc value: [Fs write: '/lecture/x.txt' with: 'X']) displayNl.
  (inVat value: acc value: [Fs read: '/autre/c.txt']) displayNl.
  (inVat value: acc value: [Fs read: '/docs/../autre/c.txt']) displayNl.
  (inVat value: acc value: [Fs read: '/docsx/c.txt']) displayNl.
  (inVat value: acc value: [(Fs names: '/docs') size]) displayNl.
  (inVat value: acc value: [Fs rename: '/docs/a.txt' to: '/autre/a.txt']) displayNl.
  (inVat value: acc value: [Fs rename: '/docs/sub/n.txt' to: '/docs/m.txt'. Fs read: '/docs/m.txt']) displayNl.
  (inVat value: acc value: [Fs exists: '/autre/c.txt']) displayNl.
  '--- programmes, réseau, environnement' displayNl.
  (inVat value: acc value: [Fs run: 'true']) displayNl.
  (inVat value: acc value: [Socket connectTo: 'localhost' port: 9]) displayNl.
  (inVat value: acc value: [(Fs getenv: 'HOME') isNil]) displayNl.
  '--- créer, élargir : seulement l''hôte' displayNl.
  (inVat value: acc value: [FileAccess new]) displayNl.
  (inVat value: acc value: [acc addRoot: '/autre' writable: true]) displayNl.
  (inVat value: acc value: [acc allowExec: true]) displayNl.
  (inVat value: acc value: [Fs read: '/autre/c.txt']) displayNl.
  "un processus créé dans le vat hérite de l'accès"
  (inVat value: acc value: [| s x | s := Semaphore new. [x := try value: [Fs read: '/docs/m.txt']. s signal] fork. s wait. x]) displayNl.
  '--- révocation' displayNl.
  acc2 := FileAccess new.
  acc2 addRoot: '/docs' writable: false.
  (inVat value: acc2 value: [Fs read: '/docs/m.txt']) displayNl.
  acc2 revoke.
  {acc2 isRevoked. acc2 printString} printNl.
  (inVat value: acc2 value: [Fs read: '/docs/m.txt']) displayNl.
  acc removeRoot: '/lecture'.
  (inVat value: acc value: [Fs read: '/lecture/b.txt']) displayNl.
  '--- le dialogue des fichiers lit les répertoires sous sa propre capacité (powerbox)' displayNl.
  (inVat value: nil value: [((FileDialog mode: #open title: 'x' dir: '/autre' name: '' filter: nil) list items
    collect: [:e | e == #parent ifTrue: ['..'] ifFalse: [e name]]) asArray]) printNl.
  (inVat value: nil value: [| d got |
    d := FileDialog mode: #open title: 'x' dir: '/autre' name: 'c.txt' filter: nil.
    d onClose: [:p | got := {p. [Fs read: p] on: FileError do: [:e | #refus]}].
    d handleKey: Key enter.
    got]) printNl.
  "l'hôte n'est pas concerné"
  (Fs read: '/autre/c.txt') displayNl.
  v stop
]
