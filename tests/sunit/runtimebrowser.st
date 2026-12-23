"Outils sur le runtime en Smalltalk système (épique #299, étape 9 : 99-xsystemztools.st) : miroirs
 des modules et des fonctions, navigateur du bureau qui modifie une fonction à chaud"
TestCase subclass: RuntimeBrowserTest [
  "(l'analyse d'un module du runtime coûte : #325)"
  RuntimeBrowserTest class >> defaultTimeoutMs [ ^600000 ]
  testModuleAndFunctionMirrors [
    <timeout: 3600000>
    | m f h |
    m := RuntimeModuleMirror named: #SysRtGc.
    (self expect: (RuntimeModuleMirror all collect: [:x | x name])) to equal: SysRuntime moduleNames.
    (self expect: m functions size > 150) to beTrue.
    f := m functionAt: #flLargest.
    (self expect: f printString) to equal: 'SysRtGc>>flLargest'.
    (self expect: f lispName) to equal: 'fl-largest'.
    "(fl-largest est changée puis rétablie par l'autre test : un renvoi la sert ensuite, patched)"
    (self expect: (m functionAt: #flTake:) state) to equal: #boot.
    (self expect: f signature) to equal: 'flLargest → Word'.
    (self expect: (f source startsWith: 'flLargest [')) to beTrue.
    "le Lisp d'origine n'existe que sous le lien depuis le Lisp (ST_BOOT_LINK=lisp, étape 10h-6)"
    SysLispTranslator hasRuntimeSources
      ifTrue: [(self expect: (f originalLisp startsWith: '(define (fl-largest)')) to beTrue]
      ifFalse: [(self expect: f originalLisp) to beNil].
    (self expect: (f callees collect: [:x | x printString])) to equal: #('SysRtGc>>flHead:' 'SysRtGc>>max:b:' 'SysRtGc>>oopSize:').
    "appelantes : fonctions des modules (miroirs du runtime) et fonctions Lisp"
    (self expect: ((m functionAt: #oldSkip:) callers includes: (m functionAt: #gcMinorInner:))) to beTrue.
    (self expect: (((m functionAt: #oldSkip:) callers collect: [:x | x printString]) includes: 'SysRtReflect>>heapWalkStep:f:lim:')) to beTrue.
    "(heap-first : fonction Lisp sous le lien depuis le Lisp, fonction d'un module depuis l'objet seul)"
    (self expect: (((m functionAt: #oldSkip:) callers collect: [:x | x name]) includes: 'heap-first')) to beTrue.
    h := m functionAt: #oopAt:i:.
    (self expect: h lispName) to beNil.
    (self expect: h state) to equal: #inlined.
    (self expect: h signature) to equal: 'oopAt:i: (o: Word, i: Word) → Word'.
    (self expect: (h callers includes: f)) to beFalse.
    (self expect: (RuntimeFunctionMirror named: 'fl-largest')) to equal: f.
    (self expect: (RuntimeFunctionMirror named: 'SysRtGc>>flHead:') selector) to equal: #flHead:.
    (self expect: (RuntimeFunctionMirror named: 'absente')) to beNil.
    (self expect: [RuntimeModuleMirror named: #SysRtNope]) to raise: SysCompileError
  ]
  "outil du bureau : modules, fonctions, source, Lisp d'origine, appelées ; puis une fonction du GC
   modifiée dans le texte et appliquée (Ctrl-S ; sans la validation dans des VM enfants, que
   tests/sunit/runtimepatch.st couvre), servie par sa nouvelle version, et rétablie"
  testBrowserShowsAndUpdatesAFunction [
    | d b gc f original |
    d := Desktop on: (Screen width: 120 height: 30).
    b := RuntimeBrowser openIn: d.
    gc := b modules items detect: [:m | m name = #SysRtGc].
    b modules selectItem: gc.
    (self expect: b listTitle) to equal: #SysRtGc.
    f := gc functionAt: #flLargest.
    b list selectItem: f.
    (self expect: (b text text startsWith: 'flLargest [')) to beTrue.
    (self expect: b statusText) to equal: 'SysRtGc>>flLargest · fl-largest · boot · flLargest → Word'.
    (self expect: b isEditable) to beTrue.
    b toggleLisp.
    (self expect: (b text text startsWith: (SysLispTranslator hasRuntimeSources ifTrue: ['(define (fl-largest)'] ifFalse: ['; (pas de Lisp d''origine']))) to beTrue.
    (self expect: b isEditable) to beFalse.
    b toggleLisp.
    b relatives: #callees label: 'appelées par'.
    (self expect: b listTitle) to equal: 'appelées par SysRtGc>>flLargest'.
    (self expect: b list items size) to equal: 3.
    b goBack.
    b goTo: 'fl-largest'.
    (self expect: b current) to equal: f.
    original := f source.
    b validating: false.
    b text text: (RuntimeUpdate text: original replacing: 'k := self flNbins - 1.' with: 'k := self flNbins - 1 + 0.').
    [b accept.
     (self expect: f state) to equal: #patched.
     (self expect: (b statusText includesSubstring: ' · patched · ')) to beTrue.
     (self expect: (LispEnvironment runtime call: 'fl-largest') > 0) to beTrue]
      ensure: [(SysRuntimePatch module: #SysRtGc method: original) install].
    "une erreur de types est rapportée, rien n'est changé"
    b text text: 'flLargest [
    <lisp: ''fl-largest''>
    ^Lisp at: ''st-nil''
  ]'.
    b accept.
    (self expect: (LispEnvironment runtime call: 'fl-largest') > 0) to beTrue
  ]
]

"points d'arrêt sur une fonction du runtime (chaque passage noté sans arrêter le runtime)"
TestCase subclass: RuntimeBreakpointTest [
  RuntimeBreakpointTest class >> defaultTimeoutMs [ ^600000 ]
  dnu [
    [3 zorkBlah] on: MessageNotUnderstood do: [:e | e return: 0].
    [nil zork: 4] on: MessageNotUnderstood do: [:e | e return: 0]
  ]
  "un point posé et suivi dans l'interpréteur : send-dnu-message! (SysRtInterp), deux passages,
   leurs arguments et l'appelante ; retiré, la fonction revient au renvoi et ne note plus rien"
  testBreakpointInTheInterpreter [
    | b hits |
    b := RuntimeBreakpoint on: 'send-dnu-message!'.
    (self expect: b function printString) to equal: 'SysRtInterp>>sendDnuMessage:argc:rcv:'.
    hits := b during: [self dnu].
    (self expect: hits size) to equal: 2.
    (self expect: (hits collect: [:h | h arguments at: 2])) to equal: #(0 1).
    (self expect: hits first arguments last) to equal: 3.
    (self expect: hits first caller name) to equal: 'send-dnu!'.
    (self expect: hits first line > 0) to beTrue.
    (self expect: b isInstalled) to beFalse.
    "retiré : l'entrée du nom Lisp saute de nouveau à la version compilée"
    (self expect: (RuntimeFunctionMirror named: 'send-dnu-message!') state) to equal: #patched.
    self dnu.
    RuntimeProbe drain.
    (self expect: b count) to equal: 2.
    (self expect: ((LispEnvironment runtime globalNamed: 'stjit-threshold') value) > 0) to beTrue
  ]
  testRefusals [
    (self expect: [RuntimeBreakpoint on: 'absente']) to raise: SysCompileError.
    (self expect: [RuntimeBreakpoint on: 'SysRtGc>>oopAt:i:']) to raise: SysCompileError
  ]
  "depuis le navigateur : b pose le point, la ligne d'état compte les passages, h les montre"
  testBrowserBreakpoint [
    | d b f |
    d := Desktop on: (Screen width: 120 height: 30).
    b := RuntimeBrowser openIn: d.
    b goTo: 'send-dnu-message!'.
    f := b current.
    b toggleBreak.
    (self expect: (b breakpointOf: f) isInstalled) to beTrue.
    self dnu.
    "l'appelant : la fonction Lisp send-dnu!, ou depuis l'objet seul (étape 10h-6) sa fonction de module"
    (self expect: (b hitsText splitLines select: [:l | (l includesSubstring: ' depuis send-dnu! ') or: [l includesSubstring: ' depuis SysRtInterp>>sendDnu:argc:rcv:']]) size) to equal: 2.
    (self expect: (b statusText includesSubstring: 'point d''arrêt : 2 passages')) to beTrue.
    b toggleBreak.
    (self expect: (b breakpointOf: f)) to beNil.
    (self expect: f state) to equal: #patched
  ]
]
