"État par domaine (82-domainlocal.st) et variables partagées déclarées."
TestCase subclass: DomainLocalTest [
  testHostValue [
    | d |
    d := DomainLocal new.
    (self expect: d value) to beNil.
    d value: 3.
    (self expect: d value) to equal: 3.
    (self expect: (d ifAbsentPut: [4])) to equal: 3.
    (self expect: d size) to equal: 1
  ]
  testIfAbsentPut [
    | d |
    d := DomainLocal new.
    (self expect: (d ifAbsentPut: [7])) to equal: 7.
    (self expect: d value) to equal: 7
  ]
  "un vat léger a sa case : il ne voit pas la valeur de l'hôte, et la sienne ne passe pas à l'hôte"
  testEachVatHasItsOwnValue [
    | d vat r |
    d := DomainLocal new.
    d value: #host.
    vat := Vat light.
    r := (vat run: [| before | before := d value. d value: #vat. {before. d value}]) wait.
    (self expect: r) to equal: #(nil #vat).
    (self expect: d value) to equal: #host.
    (self expect: (vat run: [d value]) wait) to equal: #vat.
    (self expect: d size) to equal: 2.
    vat stop
  ]
  "deux vats ne se voient pas non plus"
  testTwoVats [
    | d a b |
    d := DomainLocal new.
    a := Vat light. b := Vat light.
    (a run: [d value: 1]) wait.
    (b run: [d value: 2]) wait.
    (self expect: (a run: [d value]) wait) to equal: 1.
    (self expect: (b run: [d value]) wait) to equal: 2.
    (self expect: d value) to beNil.
    a stop. b stop
  ]
  "le journal des clés sans traduction est propre au domaine"
  testI18nMissingKeysPerDomain [
    | vat r |
    I18n text: #'domainlocal.host.only'.
    vat := Vat light.
    r := (vat run: [I18n text: #'domainlocal.vat.only'. I18n missingKeys]) wait.
    (self expect: (r includes: #'domainlocal.vat.only')) to beTrue.
    (self expect: (r includes: #'domainlocal.host.only')) to beFalse.
    (self expect: (I18n missingKeys includes: #'domainlocal.vat.only')) to beFalse.
    (self expect: (I18n missingKeys includes: #'domainlocal.host.only')) to beTrue.
    vat stop
  ]
  testDeclaredSharedVariables [
    (self expect: (Desktop sharedVariables includes: #Current)) to beTrue.
    (self expect: Object sharedVariables) to equal: #().
    (self expect: (BindingInventory on: {Desktop}) undeclaredClassVariableNames) to equal: #()
  ]
]
