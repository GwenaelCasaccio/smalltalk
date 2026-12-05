"Browser placé dans un vat léger (plan des applications en vats légers, étape 5) : le système
 vivant par un environnement qui garde une capacité (complet ou en lecture seule) ; sans elle,
 la liste des classes, les globales, les senders et la compilation sont refusés"
Object subclass: BrowserVatProbe [
  probe [ ^1 ]
]
Eval [
  | try v done r inVat full ro bare |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  v := Vat forHostCode: 'browser'.
  done := Semaphore new.
  inVat := [:aBlock | r := nil. (v newProcess: [r := try value: aBlock. done signal]) resume. done wait. r].
  full := LiveEnvironment full.
  ro := LiveEnvironment readOnly.
  bare := LiveEnvironment default.
  {full name. ro name. full canModify. ro canModify. bare canModify. full capability kinds. ro capability kinds} printNl.
  (try value: [LiveEnvironment granted: (Capability system attenuateTo: #output)]) displayNl.
  (try value: [LiveEnvironment granted: nil]) displayNl.
  (inVat value: [LiveEnvironment full]) displayNl.
  '--- lecture' displayNl.
  (inVat value: [{bare classes size > 100. bare classNamed: 'BrowserVatProbe'. (bare sendersOf: #probe) size}]) printNl.
  (inVat value: [{full classes size > 100. full classNamed: 'BrowserVatProbe'. (full implementorsOf: #probe) size. ((full classNamed: 'Collection') subclasses size > 3)}]) printNl.
  (inVat value: [{ro classes size > 100. ((ro classNamed: 'BrowserVatProbe') sourceAt: #probe). (ro categories size > 3). (ro nonClassGlobalNames includes: 'Transcript')}]) printNl.
  '--- modification' displayNl.
  (inVat value: [((full classNamed: 'BrowserVatProbe') compile: 'probe [ ^2 ]' ifFail: [:e | e messageText]) printString]) displayNl.
  BrowserVatProbe new probe printNl.
  (inVat value: [(full classNamed: 'BrowserVatProbe') compile: 'probe [ ^ ' ifFail: [:e | 'erreur de compilation']]) displayNl.
  (inVat value: [(ro classNamed: 'BrowserVatProbe') compile: 'probe [ ^3 ]' ifFail: [:e | e messageText]]) displayNl.
  BrowserVatProbe new probe printNl.
  (inVat value: [(ro classNamed: 'BrowserVatProbe') removeSelector: #probe]) displayNl.
  (inVat value: [ro defineClass: 'BrowserVatNew' superclass: 'Object' instVarNames: #('a') classVars: #()]) displayNl.
  (inVat value: [full defineClass: 'BrowserVatNew' superclass: 'Object' instVarNames: #('a') classVars: #(). (full classNamed: 'BrowserVatNew') instVarNames]) printNl.
  (inVat value: [full classify: 'BrowserVatNew' under: 'Essais-Vat'. (full classNamed: 'BrowserVatNew') category]) printNl.
  (inVat value: [ro classify: 'BrowserVatNew' under: 'Autre']) displayNl.
  (inVat value: [full removeClassNamed: 'BrowserVatNew'. full classNamed: 'BrowserVatNew']) printNl.
  (Smalltalk includesKey: #BrowserVatNew) printNl.
  '--- révocation' displayNl.
  full capability revoke.
  (inVat value: [full classes size]) printNl.
  '--- le Browser placé dans un vat prend son environnement au rattachement' displayNl.
  Browser placement: #vat.
  [:d | | b |
    b := Browser openIn: d.
    {b environment == LiveEnvironment default. b environment canModify. b liveEnvironment == b environment} printNl.
    Browser readOnlyInVat: true.
    b := Browser openIn: d.
    {b environment canModify. b environment name} printNl.
    d windows copy do: [:w | d forceClose: w]] value: (Desktop on: (Screen width: 100 height: 30)).
  Browser readOnlyInVat: false.
  Browser placement: nil.
  Browser placement printNl.
  v stop
]
