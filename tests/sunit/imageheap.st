"Graphe d'objets d'une image préservée (épique #70, étape 2 ; st/kernel/88-imageheap.st) : le
 système vivant écrit (ImageWriter), puis lu hors ligne par des miroirs (ImageHeap, ImageInspector),
 sans l'exécuter ; mêmes classes, méthodes, sources et processus que le système démarré ; codage des
 immédiats ; octets forgés : ImageFormatError."
TestCase subclass: ImageHeapTest [
  Inspector := nil.
  Live := nil.
  ImageHeapTest class >> defaultTimeoutMs [ ^1200000 ]
  "image du système vivant, écrite une fois pour la classe"
  inspector [
    | p |
    Inspector isNil ifTrue: [
      (Fs exists: '/imageheap') ifFalse: [Fs mkdir: '/imageheap'].
      p := '/imageheap/kernel.stimage'.
      Smalltalk gcAtOnce.
      Live := self liveProcessPriorities.
      ImageWriter snapshot writeTo: p replacing: true.
      Inspector := ImageInspector read: p].
    ^Inspector
  ]

  testImmediates [
    #(0 1 -1 1073741823 -1073741824) , {SmallInteger maxVal. SmallInteger minVal} do: [:n |
      (self expect: (ImageWords smallIntegerValue: (ImageWords smallInteger: n))) to equal: n].
    (self expect: (ImageWords smallInteger: -1)) to equal: 18446744073709551615.
    (self expect: (ImageWords bitsOf: 1.0)) to equal: 16r3FF0000000000000.
    (self expect: (ImageWords bitsOf: -2.5)) to equal: 16rC004000000000000.
    (self expect: (ImageWords bitsOf: -0.0)) to equal: 16r8000000000000000.
    (self expect: (ImageWords bitsOf: Float infinity)) to equal: 16r7FF0000000000000.
    (self expect: (ImageWords bitsOf: 4.9e-324)) to equal: 1.
    #(1.0 -2.5 0.1 3.141592653589793 1.0e300 -1.0e-300 4.9e-324 2.2250738585072014e-308 1.7976931348623157e308) do: [:x |
      (self expect: (ImageWords floatFromBits: (ImageWords bitsOf: x))) to equal: x].
    #(1.0 -2.5 0.1 0.0 1.0e10 -3.0e-5) do: [:x |
      (self expect: ((ImageWords immediateFloat: (ImageWords bitsOf: x)) bitAnd: 7)) to equal: 2.
      (self expect: (ImageWords floatOfImmediate: (ImageWords immediateFloat: (ImageWords bitsOf: x)))) to equal: x]
  ]
  testSameClassesAsTheLiveSystem [
    (self expect: self inspector classNames) to equal: (Smalltalk allClasses collect: [:c | c name asString]) asArray sort
  ]
  testSameMethodsAndSources [
    | c |
    c := self inspector heap classNamed: 'OrderedCollection'.
    (self expect: c selectors) to equal: (OrderedCollection selectors asArray collect: [:s | s asString]) sort.
    (self expect: c instVarNames asArray) to equal: (OrderedCollection allInstVarNames collect: [:s | s asString]) asArray.
    (self expect: c superclass name) to equal: OrderedCollection superclass name asString.
    (self expect: (self inspector methodSource: 'OrderedCollection>>addFirst:')) to equal: (OrderedCollection >> #addFirst:) source.
    (self expect: (self inspector methodSource: 'ImageWriter class>>base')) to equal: (ImageWriter class >> #base) source.
    (self expect: ((c methodAt: 'addFirst:') numArgs)) to equal: 1.
    (self expect: (c methodAt: 'addFirst:') printString) to equal: 'OrderedCollection>>addFirst:'
  ]
  "les processus vivants, sauf celui qui a écrit l'image (terminé dans l'image) et les minuteurs des
   attentes bornées (waitTimeoutMs:, priorité la plus haute) : ils naissent et meurent autour de chaque
   test, l'image peut avoir celui d'un test d'avant"
  liveProcessPriorities [
    ^((Process allProcesses reject: [:p | p == Processor activeProcess or: [p priority = Processor highestPriority]]) collect: [:p | p priority]) asArray sort
  ]
  "comparés aux processus vivants au moment où l'image a été écrite (par le premier test qui s'en
   sert) : un processus d'un autre test (priorité 4) pouvait naître ou finir entre l'écriture et ce
   test, selon le rythme (ST_JIT_THRESHOLD=1)"
  testSameProcesses [
    | image |
    image := (self inspector processes reject: [:p | p priority = Processor highestPriority]) collect: [:p | p priority].
    (self expect: image asArray sort) to equal: Live.
    (self expect: (self inspector processes allSatisfy: [:p | p contexts notEmpty])) to equal: true
  ]
  testInstanceCounts [
    (self expect: (self inspector instanceCountOf: 'Metaclass')) to equal: Smalltalk allClasses size.
    (self expect: (self inspector instanceCountOf: 'NoSuchClass')) to equal: 0
  ]
  testReport [
    | r |
    r := self inspector report.
    (self expect: (r includesSubstring: 'kind: preserved')) to equal: true.
    (self expect: (r includesSubstring: 'classes: ' , Smalltalk allClasses size printString)) to equal: true
  ]
  "octets forgés : erreur du format seulement"
  testForgedObjects [
    | f h |
    f := ImageFile new.
    f header at: 'base' put: '4096'.
    f section: 'objects' put: (String new: 40).
    f section: 'roots' put: (String new: ImageContract current rootNames size * 8).
    (self expect: [ImageHeap on: (ImageFile fromBytes: f contents)]) to raise: ImageFormatError.
    f section: 'roots' put: 'short'.
    (self expect: [ImageHeap on: (ImageFile fromBytes: f contents)]) to raise: ImageFormatError withMessage: 'image: bad roots section'.
    f header at: 'base' put: '3'.
    (self expect: [ImageHeap on: (ImageFile fromBytes: f contents)]) to raise: ImageFormatError withMessage: 'image: bad base address'.
    h := ImageFile new.
    (self expect: [ImageHeap on: (ImageFile fromBytes: h contents)]) to raise: ImageFormatError withMessage: 'image: no objects section'
  ]
]
