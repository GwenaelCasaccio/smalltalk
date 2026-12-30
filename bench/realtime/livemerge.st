"Research track #95: cost of a three-way merge of two branches of a live graph, in VM instructions,
 as a function of the graph size N and of the edits per side K (with tests/sunit/livemerge.st):
   st tests/sunit/livemerge.st bench/realtime/livemerge.st
 Each node links to the next one; one dictionary per 16 nodes. Edits change a slot of a node chosen at
 random on each side (a third of them a new node), so that some conflict."
Eval [
  | count sizes edits |
  count := [Fs sys: 74 a: '..' b: nil].
  ObjectDB primDirtyRaise: false.
  ObjectDB primDirtyCapacity: 200000.
  sizes := (Smalltalk at: #LmSizes ifAbsent: [#(1000 4000 16000)]).
  edits := #(10 100 1000).
  sizes do: [:n | | nodes root base t0 tb |
    nodes := (1 to: n) collect: [:i | LmNode new].
    1 to: n - 1 do: [:i | (nodes at: i) a: (nodes at: i + 1); b: i].
    1 to: n by: 16 do: [:i | (nodes at: i) c: (Dictionary new at: #k put: i; yourself)].
    root := LmNode a: (nodes at: 1) b: nil c: nil.
    t0 := count value.
    base := LmBase on: root.
    tb := count value - t0.
    edits do: [:k | #(#incremental #exhaustive) do: [:mode | | g a b m tbr tm |
      g := LmGen seed: k.
      ObjectDB primTakeDirty.
      t0 := count value.
      a := base branch: #ours. b := base branch: #theirs.
      tbr := count value - t0.
      ObjectDB primTakeDirty.
      1 to: k do: [:i | | o | o := a at: (g next: n) + 1. (o isKindOf: LmNode) ifTrue: [o b: ((g next: 3) = 1 ifTrue: [LmNode new] ifFalse: [g next: 1000])]].
      a collect.
      1 to: k do: [:i | | o | o := b at: (g next: n) + 1. (o isKindOf: LmNode) ifTrue: [o b: ((g next: 3) = 1 ifTrue: [LmNode new] ifFalse: [g next: 1000])]].
      b collect.
      m := LiveMerge ours: a theirs: b.
      mode == #exhaustive ifTrue: [m exhaustive].
      t0 := count value.
      m merge.
      tm := count value - t0.
      a release. b release. ObjectDB primTakeDirty.
      Transcript showCr: 'objects ' , base size printString , ' edits ' , k printString , ' ' , mode , ' merge ' , tm printString ,
        ' compared ' , (m stats at: #compared) printString , ' conflicts ' , m conflicts size printString ,
        ' walked ' , (m stats at: #walked) printString , ' | base ' , tb printString , ' two branches ' , tbr printString]]]
]
