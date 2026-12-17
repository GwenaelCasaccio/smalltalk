Object subclass: DnuProxy [
  doesNotUnderstand: aMessage [ ^aMessage selector size + aMessage arguments size ]
]
Eval [ (DnuProxy new foo: 1) printNl. DnuProxy new bar printNl ]
