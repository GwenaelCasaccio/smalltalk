Object subclass: Proxy [
  doesNotUnderstand: aMessage [ ^aMessage selector size + aMessage arguments size ]
]
Eval [ (Proxy new foo: 1) printNl. Proxy new bar printNl ]
