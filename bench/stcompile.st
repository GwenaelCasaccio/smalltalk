"unités: 10 — compilation de méthodes par le compilateur écrit en Smalltalk (st/kernel/84-st*.st : scanner, parser, générateur)"
Object subclass: BenchStCompiled [ ]
Eval [
  Compiler useSmalltalk: true.
  1 to: 10 do: [:i | BenchStCompiled compile: 'm', i printString, ' [ | a b | a := 1. b := a + 2 * 3. ^(1 to: b) inject: 0 into: [:x :y | x + y] ]'].
  Compiler useSmalltalk: false ]
