Object subclass: Animal [
  | name legs |
  Animal class >> named: aName [ | a | a := self basicNew. a setName: aName. ^a ]
  setName: aName [ name := aName. legs := 4 ]
  legs [ ^legs ]
  legs: n [ legs := n ]
  name [ ^name ]
  speak [ ^1 ]
  describe [ ^self speak + self legs ]
]

Animal subclass: Bird [
  | wings |
  setName: aName [ super setName: aName. self legs: 2. wings := 2 ]
  speak [ ^10 ]
  wings [ ^wings ]
  describe [ ^super describe + wings ]
]

Animal subclass: Dog [
  speak [ ^100 ]
]

Eval [
  | a b d |
  a := Animal named: 'cat'.
  b := Bird named: 'tweety'.
  d := Dog named: 'rex'.
  a describe primPrintInt: a describe.
  a primPutChar: 32.
  a primPrintInt: b describe.
  a primPutChar: 32.
  a primPrintInt: d describe.
  a primPutChar: 32.
  a primPrintInt: b wings.
  a primPutChar: 32.
  a primPrintInt: (a name basicSize).
  a primPutChar: 10
]

"extend et méthodes de classe"
Animal extend [
  double [ ^self describe * 2 ]
]
Animal class extend [
  legsOf: x [ ^x legs ]
]
Object subclass: Counter [
  | n |
  Total := 100.
  Counter class >> total [ ^Total ]
  Counter class >> bump [ Total := Total + 1. ^Total ]
  step [ n == nil ifTrue: [n := 0]. n := n + 1. Total := Total + 1. ^n ]
]
Eval [
  | c |
  c := Counter basicNew.
  c primPrintInt: (Bird named: 'x') double.
  c primPutChar: 32.
  c primPrintInt: (Animal legsOf: (Dog named: 'd')).
  c primPutChar: 32.
  c primPrintInt: Counter bump.
  c primPutChar: 32.
  c step. c step.
  c primPrintInt: Counter total.
  c primPrintInt: c step.
  c primPutChar: 10
]
