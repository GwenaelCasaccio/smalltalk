"VmWorld démarré depuis des fichiers (plan des conteneurs en VM, étape 6a) : l'enfant refait son
 système Smalltalk à vide (noyau réduit du bac à sable des plans) et sert les demandes par une boucle
 écrite en Lisp ; green et natif"
Eval [ | w r k |
  #('' 'native') do: [:opts |
    w := VmWorld bootFrom: OutlineSandbox kernelFiles size: 8388608 options: opts.
    Transcript showCr: '--- ' , w placement.
    w isRaw printNl.
    (w evaluate: '3 + 4') printNl.
    (w evaluate: 'Transcript show: ''sortie''. #(1 #a ''b'' nil true)') printNl.
    w output printNl.
    "noyau réduit : pas d'outils du bureau, mais les plans"
    (w evaluate: 'Smalltalk includesKey: #Browser') printNl.
    (w evaluate: 'Smalltalk includesKey: #Outline') printNl.
    ([w evaluate: '1/0'] on: WorldError do: [:e | e messageText]) printNl.
    ([w evaluate: '1 +'] on: WorldError do: [:e | 'compilation']) printNl.
    (w evaluate: 'Object new') printNl.
    w load: 'Object subclass: VmwBz [ f [ ^42 ] ]'.
    (w evaluate: 'VmwBz new f') printNl.
    ([w load: 'Object subclass: VmwBad [ f [ ^ ] ]'] on: WorldError do: [:e | 'chargement en erreur']) printNl.
    ([w at: 'X'] on: WorldError do: [:e | 'pas de at:']) printNl.
    "budget"
    r := w evaluate: '| s | s := 0. 1 to: 300000 do: [:i | s := s + i]. s' budget: 100000.
    {r. w isSuspended} printNl.
    [r isNil] whileTrue: [r := w resume: 1000000].
    r printNl.
    "runtime memory quota (each new global's name takes some; symbols are heap objects), then sealed"
    w lispQuota: 20000.
    ([w evaluate: '1 to: 3000 do: [:i | Smalltalk at: (''vmwsym'' , i printString) asSymbol put: i]. 1'] on: WorldError do: [:e | e messageText]) printNl.
    w reset.
    w lispQuota: 0.
    w sealed: true.
    ([w load: 'Object subclass: VmwBq [ ]'] on: WorldError do: [:e | e messageText]) printNl.
    ([w evaluate: 'Object subclass: #VmwBq2'] on: WorldError do: [:e | 'refusé']) printNl.
    "remise à zéro : système neuf, scellé gardé"
    w reset.
    (w evaluate: 'Smalltalk includesKey: #VmwBz') printNl.
    ([w load: 'Object subclass: VmwBq [ ]'] on: WorldError do: [:e | e messageText]) printNl.
    w kill].
  "copie d'un modèle démarré depuis des fichiers : elle est du même genre"
  w := VmWorld bootFrom: OutlineSandbox kernelFiles size: 8388608.
  w evaluate: 'Smalltalk at: #VmwTpl put: 7'.
  w pause.
  r := VmWorld cloneOf: w.
  {r isRaw. r evaluate: 'VmwTpl * 6'} printNl.
  r kill. w kill.
  "an idle raw child does no work: a request served by its loop alone (seal, quota) left the
   message vector pending (interrupts are off there), so each later wait returned at once and the
   child spun until the next request (800 ms of virtual time per outline load under ST_GC_VERIFY)"
  w := VmWorld bootFrom: OutlineSandbox kernelFiles size: 8388608.
  w sealed: true.
  k := PoolMonitor sample.
  (Delay forMilliseconds: 200) wait.
  ((PoolMonitor sample instructionsOf: w id) - (k instructionsOf: w id) < 100000) printNl.
  (w evaluate: '6 * 7') printNl.
  w kill.
  "fichier absent"
  ([VmWorld bootFrom: #('99-absent.st') size: 8388608] on: WorldError do: [:e | 'absent']) printNl
]
