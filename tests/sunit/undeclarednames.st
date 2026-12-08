"Un nom inconnu n'est plus une globale créée en silence hors d'un domaine interactif (étape 7 du plan
 « sans globales, primitives explicites »)."
Object subclass: UndeclaredProbe [
  | slot |
  Known := 3.
]
TestCase subclass: UndeclaredNamesTest [
  strictly: aBlock [ ^Compiler interactive: false during: aBlock ]
  testUnknownNameIsRefused [
    | e |
    e := self strictly: [[UndeclaredProbe compile: 'probe ^ZzNoSuchClassAnywhere new'. nil] on: UndeclaredNameError do: [:x | x]].
    (self expect: e) to beKindOf: UndeclaredNameError.
    (self expect: e messageText) to equal: 'line 1: undeclared variable ZzNoSuchClassAnywhere'.
    (self expect: (Smalltalk includesKey: #ZzNoSuchClassAnywhere)) to beFalse.
    (self expect: (UndeclaredProbe includesSelector: #probe)) to beFalse
  ]
  testIfFailReceivesTheError [
    | r |
    r := self strictly: [UndeclaredProbe compile: 'probe2 ^ZzNoSuchClassEither' ifFail: [:x | x messageText]].
    (self expect: r) to equal: 'line 1: undeclared variable ZzNoSuchClassEither'
  ]
  testKnownNamesCompile [
    | m |
    m := self strictly: [UndeclaredProbe compile: 'probe3 ^{OrderedCollection new. Known. slot}'].
    (self expect: m) to beKindOf: CompiledMethod.
    (self expect: UndeclaredProbe new probe3 size) to equal: 3.
    UndeclaredProbe removeSelector: #probe3
  ]
  "un do-it reste interactif : le nom devient une globale, comme avant"
  testDoItIsInteractive [
    (self expect: (self strictly: [Compiler isInteractive])) to beFalse.
    (self expect: (self strictly: [Compiler evaluate: 'Compiler isInteractive'])) to beTrue.
    (self expect: (self strictly: [Compiler evaluate: 'ZzDoItOnlyName'])) to beNil
  ]
  "par défaut (REPL, fichiers chargés, tests) : interactif"
  testDefaultIsInteractive [
    (self expect: Compiler isInteractive) to beTrue
  ]
  "le processus d'un vat léger n'est pas interactif"
  testVatIsNotInteractive [
    | vat |
    vat := Vat light.
    (self expect: (vat run: [Processor activeProcess environment at: #interactive ifAbsent: [nil]]) wait) to beFalse.
    vat stop
  ]
  "le noyau ne nomme aucune globale sans valeur"
  testKernelHasNoUnboundGlobal [
    <timeout: 120000>
    (self expect: (BindingInventory on: (BindingInventory kernelClasses reject: [:c | c == self class])) unboundGlobalNames) to equal: #()
  ]
]
