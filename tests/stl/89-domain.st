"Domaines (plan des domaines, étape 5) : un seul protocole sur les préréglages hostCode, lightVat,
 vat, container (et host) ; supports:, réglages et limites refusés, erreurs communes"
Eval [
  | try specs d r slice |
  slice := Processor timeSlice: 0.
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- préréglages' displayNl.
  DomainSpec presets printNl.
  (DomainSpec presets collect: [:p | (DomainSpec preset: p) settings at: #memory]) printNl.
  (try value: [DomainSpec preset: #module]) displayNl.
  (try value: [DomainSpec preset: #autre]) displayNl.
  '--- réglages et limites' displayNl.
  (try value: [DomainSpec vat at: #edge put: #direct]) displayNl.
  (try value: [DomainSpec lightVat at: #memory put: #separate]) displayNl.
  (try value: [DomainSpec lightVat at: #couleur put: 1]) displayNl.
  (try value: [DomainSpec container maxMemory: 1000]) displayNl.
  (try value: [DomainSpec lightVat maxMs: 1000]) displayNl.
  (try value: [DomainSpec lightVat options: 'limit=1']) displayNl.
  (try value: [DomainSpec vat view: VatView standard]) displayNl.
  (DomainSpec lightVat maxMemory: 1000000; limits) printNl.
  '--- un même protocole' displayNl.
  specs := {DomainSpec hostCode name: 'hc'; yourself.
    DomainSpec lightVat name: 'lv'; maxProcesses: 10; yourself.
    DomainSpec vat name: 'v'; yourself.
    DomainSpec container name: 'c'; maxOutput: 4096; yourself}.
  specs do: [:s |
    d := Domain spawn: s.
    Transcript showCr: d printString.
    Transcript showCr: '  supports ' , (#(#blocks #evaluate #offer #suspend #symbols #priority #stop) select: [:k | d supports: k]) printString.
    (d supports: #evaluate)
      ifTrue: [Transcript showCr: '  3 + 4 = ' , (d evaluate: '3 + 4') wait printString]
      ifFalse: [Transcript showCr: '  ' , (try value: [d evaluate: '3 + 4'])].
    (d supports: #blocks)
      ifTrue: [Transcript showCr: '  bloc ' , (d run: [6 * 7]) wait printString]
      ifFalse: [Transcript showCr: '  ' , (try value: [d run: [6 * 7]])].
    "#ready ou #running selon le rythme (une VM à part peut encore démarrer ou répondre)"
    Transcript showCr: '  vivant ' , (#(#ready #running) includes: d state) printString.
    Transcript showCr: '  rapport ' , (d report keys asSortedCollection: [:a :b | a <= b]) asArray printString.
    d stop.
    Transcript showCr: '  arrêté ' , d isDead printString].
  '--- erreurs du vat après l arrêt' displayNl.
  d := Domain spawn: (DomainSpec lightVat name: 'mort'; yourself).
  d stop.
  r := [(d evaluate: '1') wait] on: BrokenPromise do: [:x | x reason class name].
  r printNl.
  '--- hôte et domaine courant' displayNl.
  Domain host printNl.
  {Domain current preset. Domain host supports: #stop} printNl.
  (try value: [Domain host stop]) displayNl.
  (try value: [Domain spawn: DomainSpec host]) displayNl.
  d := Domain spawn: (DomainSpec lightVat name: 'cur'; yourself).
  (d run: [Domain current preset]) wait printNl.
  d stop.
  '--- unités liées dans un domaine' displayNl.
  d := Domain spawn: (DomainSpec lightVat name: 'mod'; yourself).
  r := d link: (VatModule named: 'dm' source: 'Object subclass: DmPt [ DmPt class >> two [ ^2 ] ]').
  {r classNames. (d evaluate: 'DmPt two + 1') wait. Smalltalk includesKey: #DmPt} printNl.
  d stop.
  d := Domain spawn: (DomainSpec container name: 'cmod'; yourself).
  d link: (Unit named: 'dc' source: 'Object subclass: DcPt [ DcPt class >> three [ ^3 ] ]').
  {(d evaluate: 'DcPt three * 2') wait. Smalltalk includesKey: #DcPt} printNl.
  d stop.
  d := Domain spawn: (DomainSpec hostCode name: 'hcm'; yourself).
  (try value: [d link: (Unit named: 'x' source: '')]) displayNl.
  d stop.
  '--- placement des applications' displayNl.
  Application placement: #hostCode.
  {Application placement. Application domainPreset} printNl.
  Application placement: DomainSpec host.
  {Application placement. Application domainPreset} printNl.
  (try value: [Application placement: DomainSpec lightVat]) displayNl.
  Application placement: nil.
  '--- hiérarchie des erreurs' displayNl.
  {VatError superclass. VatGone superclass. WorldError superclass. DomainError superclass} printNl.
  Processor timeSlice: slice
]
