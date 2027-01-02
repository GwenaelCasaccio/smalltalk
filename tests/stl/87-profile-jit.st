"Exact call counts from translated code (#764): a block activated by a translated method, a block
 called from a translated block and a method sent from a translated loop are counted like in the
 interpreter. Costs are sampled at the interrupt windows of translated code, so only the counts are
 compared."
Object subclass: ProfJitProbe [
  ProfJitProbe class >> times: n [ | b | b := []. n timesRepeat: b. ^n ]
  ProfJitProbe class >> nested: n [ | in out | in := [:x | x + 1]. out := [:x | in value: x]. 1 to: n do: [:i | out value: i]. ^n ]
  ProfJitProbe class >> leaf: x [ | y | y := x + 1. ^y * 2 ]
  ProfJitProbe class >> sends: n [ 1 to: n do: [:i | self leaf: i]. ^n ]
  ProfJitProbe class >> countsOf: aBlock [ | r d |
    r := Profiler spyOn: aBlock period: 1000 counts: true.
    d := r data.
    ^(d functions select: [:f | f name includesSubstring: 'ProfJitProbe'])
      collect: [:f | f name , ' ' , (d callsTo: f) printString] ]
  ProfJitProbe class >> translated: aSelector [ | j | j := (self class >> aSelector) instVarAt: 12. ^j isInteger and: [j < -1] ]
]
Eval [
  | run interpreted |
  run := [| out |
    out := OrderedCollection new.
    out addAll: (ProfJitProbe countsOf: [ProfJitProbe times: 2000]).
    out addAll: (ProfJitProbe countsOf: [ProfJitProbe nested: 2000]).
    out addAll: (ProfJitProbe countsOf: [ProfJitProbe sends: 2000]).
    out asSortedCollection asArray].
  Lisp swapGlobal: 'stjit-threshold' with: 0.
  interpreted := run value.
  interpreted do: [:l | Transcript showCr: l].
  Lisp swapGlobal: 'stjit-threshold' with: 1.
  ProfJitProbe class compile: 'leaf: x [ | y | y := x + 1. ^y * 2 ]'.
  #(#times: #nested: #sends:) do: [:s | ProfJitProbe class compile: (ProfJitProbe class >> s) source].
  3 timesRepeat: [ProfJitProbe times: 20; nested: 20; sends: 20].
  (#(#times: #nested: #sends: #leaf:) collect: [:s | ProfJitProbe translated: s]) printNl.
  (run value = interpreted) printNl.
  Lisp swapGlobal: 'stjit-threshold' with: (Lisp globalNamed: 'stjit-default-threshold') value
]
