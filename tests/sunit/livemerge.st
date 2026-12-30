"Research track #95 (epic #93), first prototype: three-way merge of two branches of a live object
 graph, with object identity, per-kind rules, reified conflicts and a cost that follows the modified
 objects (docs/journal/recherche/piste-95-systeme-versionne.md).

 LmBase numbers the versioned objects reachable from a root (the identity of an object from one
 branch to the other: H1). A branch (LmBranch) is a copy of that graph, standing in for a cloned
 world: each copy keeps the number of its base object. Its objects are watched with the object
 database's write barrier (the watched bit, prims objectDbWatch and objectDBTakeDirty): the first
 write into a watched object notes it, so the objects a branch modified come from the barrier's log,
 without a walk of the heap and without any new cost on the hot path (H3).

 LiveMerge merges branch B (theirs) into branch A (ours), object by object, with a rule derived from
 the kind of the object (H2): named and indexed slots for ordinary objects; entries for dictionaries
 (keys by value); members for sets; for ordered collections, removals and appended tails; content for
 strings. Atoms (nil, booleans, numbers, symbols, characters, classes, methods) are shared and never
 versioned. A position changed on both sides to different values is a conflict (LmConflict), left
 with our value; an object changed on one side that the merged graph no longer reaches is a
 #detached conflict. A class migration declared to the merge (migrate:to:with:) is applied to the
 base and to the other side before the slots are merged (H4).

 The #exhaustive mode compares every object of the base instead of those of the logs: it is the
 oracle of the tests (three full states compared). The prototype stays here, outside the kernel,
 until the track is validated."
Object subclass: LmRef [
  | id |
  LmRef class >> id: n [ ^self new setId: n ]
  setId: n [ id := n ]
  id [ ^id ]
  = other [ ^other class == LmRef and: [other id = id] ]
  hash [ ^id hash ]
  printOn: aStream [ aStream nextPut: $#; print: id ]
]

"an object created after the base on one side (side #ours or #theirs)"
Object subclass: LmNew [
  | side object |
  LmNew class >> side: s object: o [ ^self new setSide: s object: o ]
  setSide: s object: o [ side := s. object := o ]
  side [ ^side ]
  object [ ^object ]
  = other [ ^other class == LmNew and: [other side == side and: [other object == object]] ]
  hash [ ^object identityHash ]
  printOn: aStream [ aStream nextPutAll: 'new '; print: object class; nextPutAll: ' ('; print: side; nextPut: $) ]
]

"a missing dictionary entry, set member or slot"
Object subclass: LmAbsent [
  Default := LmAbsent new.
  LmAbsent class >> default [ ^Default ]
  printOn: aStream [ aStream nextPutAll: 'absent' ]
]

Object subclass: LmConflict [
  | kind id where base ours theirs |
  LmConflict class >> kind: k id: n where: w base: b ours: o theirs: t [ ^self new setKind: k id: n where: w base: b ours: o theirs: t ]
  setKind: k id: n where: w base: b ours: o theirs: t [ kind := k. id := n. where := w. base := b. ours := o. theirs := t ]
  kind [ ^kind ]
  id [ ^id ]
  where [ ^where ]
  base [ ^base ]
  ours [ ^ours ]
  theirs [ ^theirs ]
  "what the oracle compares: kind, object, position"
  key [ ^kind printString , ' ' , id printString , ' ' , where printString ]
  printOn: aStream [
    aStream print: kind; nextPutAll: ' conflict on '; print: where; nextPutAll: ' of #'; print: id;
      nextPutAll: ': base '; print: base; nextPutAll: ', ours '; print: ours; nextPutAll: ', theirs '; print: theirs
  ]
]

"kinds of objects and their views (what the merge compares)"
Object subclass: LmKinds [
  LmKinds class >> kindOf: x [
    (x isNil or: [x == true or: [x == false]]) ifTrue: [^#atom].
    (x isNumber or: [x isSymbol or: [x isCharacter]]) ifTrue: [^#atom].
    (x isKindOf: Behavior) ifTrue: [^#atom].
    (x isKindOf: CompiledMethod) ifTrue: [^#atom].
    (x isKindOf: BlockClosure) ifTrue: [^#atom].
    x class == EmptySlot ifTrue: [^#atom].
    x isString ifTrue: [^#value].
    (x isKindOf: Dictionary) ifTrue: [^#dictionary].
    (x isKindOf: Set) ifTrue: [^#set].
    (x isKindOf: OrderedCollection) ifTrue: [^#sequence].
    ^#slots
  ]
  "objects of the implementation of a collection: copied with it, their writes are its writes"
  LmKinds class >> internalsOf: x kind: k [
    k == #dictionary ifTrue: [^Array with: (x instVarAt: 1) with: (x instVarAt: 2)].
    k == #set ifTrue: [^Array with: (x instVarAt: 1) with: ((x instVarAt: 1) instVarAt: 1) with: ((x instVarAt: 1) instVarAt: 2)].
    k == #sequence ifTrue: [^Array with: (x instVarAt: 1)].
    ^#()
  ]
  "the values x refers to, in a fixed order"
  LmKinds class >> refsOf: x kind: k [
    | r |
    r := OrderedCollection new.
    k == #slots ifTrue: [
      1 to: x instSize do: [:i | r add: (x instVarAt: i)].
      1 to: x basicSize do: [:i | r add: (x basicAt: i)]].
    k == #dictionary ifTrue: [x keysAndValuesDo: [:key :v | r add: key; add: v]].
    k == #set ifTrue: [x do: [:e | r add: e]].
    k == #sequence ifTrue: [x do: [:e | r add: e]].
    ^r
  ]
  "a copy whose implementation objects are copies too (Dictionary>>copy shares them)"
  LmKinds class >> copyOf: x kind: k [
    | c d |
    k == #value ifTrue: [^x copy].
    c := x shallowCopy.
    k == #dictionary ifTrue: [c instVarAt: 1 put: (x instVarAt: 1) copy. c instVarAt: 2 put: (x instVarAt: 2) copy].
    k == #set ifTrue: [
      d := (x instVarAt: 1) shallowCopy.
      d instVarAt: 1 put: ((x instVarAt: 1) instVarAt: 1) copy.
      d instVarAt: 2 put: ((x instVarAt: 1) instVarAt: 2) copy.
      c instVarAt: 1 put: d].
    k == #sequence ifTrue: [c instVarAt: 1 put: (x instVarAt: 1) copy].
    ^c
  ]
  "replaces in place every reference of c (a copy of kind k) by aBlock's answer for it"
  LmKinds class >> remap: c kind: k with: aBlock [
    | keys vals items |
    k == #slots ifTrue: [
      1 to: c instSize do: [:i | c instVarAt: i put: (aBlock value: (c instVarAt: i))].
      1 to: c basicSize do: [:i | c basicAt: i put: (aBlock value: (c basicAt: i))]].
    k == #dictionary ifTrue: [
      vals := c instVarAt: 2.
      1 to: vals size do: [:i | vals at: i put: (aBlock value: (vals at: i))]].
    k == #set ifTrue: [
      keys := (c instVarAt: 1) instVarAt: 1. vals := (c instVarAt: 1) instVarAt: 2.
      1 to: keys size do: [:i | (keys at: i) class == EmptySlot ifFalse: [keys at: i put: (aBlock value: (keys at: i)). vals at: i put: (keys at: i)]]].
    k == #sequence ifTrue: [
      items := c instVarAt: 1.
      1 to: items size do: [:i | items at: i put: (aBlock value: (items at: i))]].
    ^c
  ]
]

"the base: the versioned objects reachable from a root, numbered from 1 (the root)"
Object subclass: LmBase [
  | root objects ids kinds |
  LmBase class >> on: anObject [ ^self new setRoot: anObject ]
  setRoot: anObject [
    | queue i x k |
    root := anObject.
    objects := OrderedCollection new. kinds := OrderedCollection new. ids := IdentityDictionary new.
    queue := OrderedCollection with: anObject.
    i := 1.
    [i <= queue size] whileTrue: [
      x := queue at: i. i := i + 1.
      k := LmKinds kindOf: x.
      (k ~~ #atom and: [(ids includesKey: x) not]) ifTrue: [
        objects add: x. kinds add: k. ids at: x put: objects size.
        (LmKinds refsOf: x kind: k) do: [:y | queue add: y]]]
  ]
  root [ ^root ]
  size [ ^objects size ]
  at: id [ ^objects at: id ]
  kindAt: id [ ^kinds at: id ]
  idOf: x [ ^ids at: x ifAbsent: [nil] ]
  branch: aSymbol [ ^LmBranch new setBase: self side: aSymbol ]
]

"a copy of the base graph, as in a cloned world; writes into its objects are noted by the barrier"
Object subclass: LmBranch [
  | base side copies ids owners dirty overflow |
  setBase: aBase side: aSymbol [
    | k |
    base := aBase. side := aSymbol.
    copies := Array new: aBase size. ids := IdentityDictionary new. owners := IdentityDictionary new.
    1 to: aBase size do: [:id |
      copies at: id put: (LmKinds copyOf: (aBase at: id) kind: (aBase kindAt: id)).
      ids at: (copies at: id) put: id].
    1 to: aBase size do: [:id |
      k := aBase kindAt: id.
      LmKinds remap: (copies at: id) kind: k with: [:v | | n | n := aBase idOf: v. n isNil ifTrue: [v] ifFalse: [copies at: n]]].
    "watch last: copying wrote into the copies"
    1 to: aBase size do: [:id |
      k := aBase kindAt: id.
      (copies at: id) primDbWatch: true.
      (LmKinds internalsOf: (copies at: id) kind: k) do: [:o | owners at: o put: id. o primDbWatch: true]].
    dirty := Set new. overflow := false
  ]
  side [ ^side ]
  base [ ^base ]
  root [ ^copies at: 1 ]
  at: id [ ^copies at: id ]
  idOf: x [ ^ids at: x ifAbsent: [owners at: x ifAbsent: [nil]] ]
  "takes the barrier's log: the objects of this branch written since (log of pairs object, process)"
  collect [
    | log id |
    log := ObjectDB primTakeDirty.
    log isInteger ifTrue: [overflow := true. ^self].
    1 to: log size by: 2 do: [:i |
      id := self idOf: (log at: i).
      id isNil ifFalse: [dirty add: id]]
  ]
  "a write that the barrier does not see (become, reshape) is declared"
  touched: anObject [ dirty add: (self idOf: anObject) ]
  dirtyIds [ ^dirty ]
  overflowed [ ^overflow ]
  "a value of this branch as the merge compares it"
  refOf: v [
    | k n |
    k := LmKinds kindOf: v.
    k == #atom ifTrue: [^v].
    n := ids at: v ifAbsent: [nil].
    n isNil ifFalse: [^LmRef id: n].
    k == #value ifTrue: [^v copy].
    ^LmNew side: side object: v
  ]
  viewOf: id [ ^self viewOfObject: (copies at: id) kind: (base kindAt: id) refs: [:v | self refOf: v] ]
  viewOfObject: x kind: k refs: aBlock [
    | d |
    k == #value ifTrue: [^Array with: x class with: x copy].
    k == #dictionary ifTrue: [d := Dictionary new. x keysAndValuesDo: [:key :v | d at: key put: (aBlock value: v)]. ^Array with: x class with: d].
    k == #set ifTrue: [d := Set new. x do: [:e | d add: (aBlock value: e)]. ^Array with: x class with: d].
    k == #sequence ifTrue: [^Array with: x class with: (x asArray collect: [:e | aBlock value: e])].
    ^Array with: x class with: ((LmKinds refsOf: x kind: k) asArray collect: [:e | aBlock value: e])
  ]
  "watch bits removed (the branch is done)"
  release [
    1 to: copies size do: [:id |
      (copies at: id) primDbWatch: false.
      (LmKinds internalsOf: (copies at: id) kind: (base kindAt: id)) do: [:o | o primDbWatch: false]]
  ]
]

"base views read through the base numbering"
LmBase extend [
  refOf: v [
    | k n |
    k := LmKinds kindOf: v.
    k == #atom ifTrue: [^v].
    n := ids at: v ifAbsent: [nil].
    n isNil ifFalse: [^LmRef id: n].
    ^v copy
  ]
  viewOf: id [ ^LmBranch new viewOfObject: (objects at: id) kind: (kinds at: id) refs: [:v | self refOf: v] ]
]

Object subclass: LiveMerge [
  | base ours theirs mode conflicts migrations imported dropped changed stats writes |
  LiveMerge class >> ours: a theirs: b [ ^self new setOurs: a theirs: b ]
  setOurs: a theirs: b [
    ours := a. theirs := b. base := a base. mode := #incremental.
    conflicts := OrderedCollection new. migrations := Dictionary new. imported := IdentityDictionary new.
    dropped := false. changed := Dictionary new. stats := Dictionary new. writes := OrderedCollection new
  ]
  exhaustive [ mode := #exhaustive ]
  conflicts [ ^conflicts ]
  stats [ ^stats ]
  "a shape migration: objects of oldClass become objects of newClass; aBlock answers the new slot
   view (Array of refs) from the old one"
  migrate: oldClass to: newClass with: aBlock [ migrations at: oldClass name put: newClass -> aBlock ]
  "same value as the merge sees it"
  same: x as: y [ ^x class == y class and: [x = y] ]
  "merges theirs into ours; answers the conflicts (ours keeps its value where they are)"
  merge [
    | ids |
    (mode == #incremental and: [ours overflowed or: [theirs overflowed]]) ifTrue: [mode := #exhaustive].
    ids := mode == #exhaustive
      ifTrue: [(1 to: base size) asArray]
      ifFalse: [((ours dirtyIds copy addAll: theirs dirtyIds; yourself) asArray) asSortedCollection asArray].
    stats at: #compared put: ids size.
    ids do: [:id | self mergeObject: id].
    stats at: #walked put: 0.
    "reachability before the writes (who could reach what), then after"
    (dropped or: [mode == #exhaustive]) ifTrue: [self checkDetached: [writes do: [:w | self apply: w]]] ifFalse: [writes do: [:w | self apply: w]].
    stats at: #imported put: imported size.
    ^conflicts
  ]
  mergeObject: id [
    | k vb va vt ca ct m |
    k := base kindAt: id.
    vb := base viewOf: id. va := ours viewOf: id. vt := theirs viewOf: id.
    ca := (self viewsEqual: va and: vb) not. ct := (self viewsEqual: vt and: vb) not.
    (ca or: [ct]) ifFalse: [^self].
    changed at: id put: (Array with: ca with: ct).
    ct ifFalse: [^self noteDropped: vb merged: va kind: k].
    ca ifFalse: [self noteDropped: vb merged: vt kind: k. ^writes add: {vt. k. id. va}].
    (self viewsEqual: va and: vt) ifTrue: [^self noteDropped: vb merged: va kind: k].
    (va first ~~ vb first or: [vt first ~~ vb first]) ifTrue: [
      (self migrateBase: vb ours: va theirs: vt id: id) ifFalse: [^self].
      vb := self migrated: vb. va := self migrated: va. vt := self migrated: vt].
    m := Array with: va first with: (self merge: k id: id base: vb last ours: va last theirs: vt last).
    self noteDropped: vb merged: m kind: k.
    writes add: {m. k. id. va}
  ]
  apply: w [ self write: (w at: 1) kind: (w at: 2) into: (ours at: (w at: 3)) old: (w at: 4) ]
  "references the base had and the merge does not: something may have become unreachable"
  noteDropped: vb merged: m kind: k [
    | refs old new |
    k == #value ifTrue: [^self].
    old := k == #dictionary ifTrue: [vb last values] ifFalse: [vb last].
    new := k == #dictionary ifTrue: [m last values] ifFalse: [m last].
    refs := Set new.
    new do: [:v | v class == LmRef ifTrue: [refs add: v]].
    old do: [:v | (v class == LmRef and: [(refs includes: v) not]) ifTrue: [dropped := true]]
  ]
  viewsEqual: a and: b [
    | x y |
    a first == b first ifFalse: [^false].
    x := a last. y := b last.
    (x isKindOf: Dictionary) ifTrue: [
      x size = y size ifFalse: [^false].
      x keysAndValuesDo: [:key :v | ((y includesKey: key) and: [self same: v as: (y at: key)]) ifFalse: [^false]].
      ^true].
    (x isKindOf: Set) ifTrue: [x size = y size ifFalse: [^false]. x do: [:e | (y includes: e) ifFalse: [^false]]. ^true].
    x size = y size ifFalse: [^false].
    x isString ifTrue: [^x = y].
    1 to: x size do: [:i | (self same: (x at: i) as: (y at: i)) ifFalse: [^false]].
    ^true
  ]
  "a class changed on a side, both sides changed: merged only through a declared migration"
  migrateBase: vb ours: va theirs: vt id: id [
    | target ok |
    target := (migrations at: vb first name ifAbsent: [nil]) ifNotNil: [:a | a key].
    ok := (va first == vb first or: [va first == target]) and: [vt first == vb first or: [vt first == target]].
    ok ifFalse: [conflicts add: (LmConflict kind: #shape id: id where: #class base: vb first ours: va first theirs: vt first)].
    ^ok
  ]
  migrated: v [
    | a |
    a := migrations at: v first name ifAbsent: [^v].
    ^Array with: a key with: (a value value: v last)
  ]
  merge: k id: id base: b ours: a theirs: t [
    k == #dictionary ifTrue: [^self mergeEntries: id base: b ours: a theirs: t].
    k == #set ifTrue: [^self mergeMembers: id base: b ours: a theirs: t].
    k == #sequence ifTrue: [^self mergeSequence: id base: b ours: a theirs: t].
    k == #value ifTrue: [^self pick: id where: #content base: b ours: a theirs: t kind: #value].
    ^self mergeSlots: id base: b ours: a theirs: t
  ]
  pick: id where: w base: b ours: a theirs: t kind: c [
    (self same: a as: t) ifTrue: [^a].
    (self same: a as: b) ifTrue: [^t].
    (self same: t as: b) ifTrue: [^a].
    conflicts add: (LmConflict kind: c id: id where: w base: b ours: a theirs: t).
    ^a
  ]
  mergeSlots: id base: b ours: a theirs: t [
    | r |
    (a size = b size and: [t size = b size]) ifFalse: [
      conflicts add: (LmConflict kind: #shape id: id where: #size base: b size ours: a size theirs: t size). ^a].
    r := Array new: b size.
    1 to: b size do: [:i | r at: i put: (self pick: id where: i base: (b at: i) ours: (a at: i) theirs: (t at: i) kind: #slot)].
    ^r
  ]
  mergeEntries: id base: b ours: a theirs: t [
    | r keys v |
    r := Dictionary new. keys := Set new.
    {b. a. t} do: [:d | d keysDo: [:key | keys add: key]].
    keys do: [:key |
      v := self pick: id where: key base: (b at: key ifAbsent: [LmAbsent default]) ours: (a at: key ifAbsent: [LmAbsent default])
        theirs: (t at: key ifAbsent: [LmAbsent default]) kind: #entry.
      v == LmAbsent default ifFalse: [r at: key put: v]].
    ^r
  ]
  mergeMembers: id base: b ours: a theirs: t [
    | r all |
    r := Set new. all := Set new.
    {b. a. t} do: [:s | s do: [:e | all add: e]].
    "a member is in the result unless a side removed it; added on a side: kept"
    all do: [:e | ((b includes: e) and: [((a includes: e) and: [t includes: e]) not]) ifFalse: [
      ((a includes: e) or: [t includes: e]) ifTrue: [r add: e]]].
    ^r
  ]
  "both changed: each side must be the base with elements removed (order kept) and a tail of elements
   not in the base appended; anything else (moved, inserted in the middle) is a conflict"
  mergeSequence: id base: b ours: a theirs: t [
    | sa st keep r |
    (self viewsEqual: {nil. a} and: {nil. b}) ifTrue: [^t].
    (self viewsEqual: {nil. t} and: {nil. b}) ifTrue: [^a].
    sa := self split: a base: b. st := self split: t base: b.
    (sa isNil or: [st isNil]) ifTrue: [
      conflicts add: (LmConflict kind: #sequence id: id where: #order base: b ours: a theirs: t). ^a].
    keep := (1 to: b size) select: [:i | ((sa first includes: i) and: [st first includes: i])].
    r := OrderedCollection new.
    keep do: [:i | r add: (b at: i)].
    r addAll: sa last; addAll: st last.
    ^r asArray
  ]
  "{indices of b kept. tail} or nil"
  split: s base: b [
    | j kept i |
    kept := Set new. j := 1. i := 1.
    [i <= s size and: [j <= b size and: [self memberOf: (s at: i) in: b from: j]]] whileTrue: [
      [(self same: (b at: j) as: (s at: i))] whileFalse: [j := j + 1].
      kept add: j. j := j + 1. i := i + 1].
    i to: s size do: [:x | (self memberOf: (s at: x) in: b from: 1) ifTrue: [^nil]].
    ^Array with: kept with: (s copyFrom: i to: s size)
  ]
  memberOf: x in: b from: j [ j to: b size do: [:i | (self same: (b at: i) as: x) ifTrue: [^true]]. ^false ]
  "writes the merged view m ({class. content}) into our object x where it differs from our view old"
  write: m kind: k into: x old: old [
    | c v new |
    c := m last. v := old last.
    k == #value ifTrue: [1 to: x size do: [:i | x at: i put: (c at: i)]. ^self].
    k == #dictionary ifTrue: [
      v keysDo: [:key | (c includesKey: key) ifFalse: [x removeKey: key]].
      c keysAndValuesDo: [:key :e | ((v includesKey: key) and: [self same: e as: (v at: key)]) ifFalse: [x at: key put: (self resolve: e)]].
      ^self].
    k == #set ifTrue: [
      v do: [:e | (c includes: e) ifFalse: [x remove: (self resolve: e)]].
      c do: [:e | (v includes: e) ifFalse: [x add: (self resolve: e)]].
      ^self].
    k == #sequence ifTrue: [
      [x isEmpty] whileFalse: [x removeFirst].
      c do: [:e | x add: (self resolve: e)].
      ^self].
    m first == x class ifFalse: [
      "a migrated object: a new instance of the new class takes the identity of ours"
      new := m first basicNew.
      1 to: c size do: [:i | new instVarAt: i put: (self resolve: (c at: i))].
      x becomeForward: new.
      ^self].
    1 to: c size do: [:i | (self same: (c at: i) as: (v at: i)) ifFalse: [
      i <= x instSize
        ifTrue: [x instVarAt: i put: (self resolve: (c at: i))]
        ifFalse: [x basicAt: i - x instSize put: (self resolve: (c at: i))]]]
  ]
  "an object of ours for a merged value"
  resolve: v [
    v class == LmRef ifTrue: [^ours at: v id].
    v class == LmNew ifTrue: [v side == ours side ifTrue: [^v object]. ^self import: v object].
    ^v
  ]
  "an object created on their side, copied into ours with its references translated"
  import: o [
    | k c |
    ^imported at: o ifAbsent: [
      k := LmKinds kindOf: o.
      c := LmKinds copyOf: o kind: k.
      imported at: o put: c.
      LmKinds remap: c kind: k with: [:v | self resolve: (theirs refOf: v)].
      c]
  ]
  "the base ids reached from aBranch's root (its new objects walked through, once)"
  reachedIn: aBranch [
    | seen seenNew queue i x n |
    seen := Set new. seenNew := IdentitySet new. queue := OrderedCollection with: aBranch root. i := 1.
    [i <= queue size] whileTrue: [
      x := queue at: i. i := i + 1.
      n := aBranch idOf: x.
      n notNil
        ifTrue: [(seen includes: n) ifFalse: [
          seen add: n.
          (LmKinds refsOf: x kind: (base kindAt: n)) do: [:y | queue add: y]]]
        ifFalse: [((LmKinds kindOf: x) ~~ #atom and: [(seenNew includes: x) not]) ifTrue: [
          seenNew add: x.
          (LmKinds refsOf: x kind: (LmKinds kindOf: x)) do: [:y | queue add: y]]]].
    stats at: #walked put: (stats at: #walked) + seen size + seenNew size.
    ^seen
  ]
  "an object changed on a side, still reached on that side, that the merged graph does not reach:
   the other side's edits (or the two together) detached it. An object its own side detached is
   garbage, not a conflict. The sides are walked before the writes, the merged graph after."
  checkDetached: writeBlock [
    | beforeOurs beforeTheirs after |
    beforeOurs := self reachedIn: ours.
    beforeTheirs := self reachedIn: theirs.
    writeBlock value.
    after := self reachedIn: ours.
    (changed keys asSortedCollection: [:p :q | p <= q]) do: [:id | | by |
      by := changed at: id.
      ((after includes: id) not and: [((by at: 1) and: [beforeOurs includes: id]) or: [(by at: 2) and: [beforeTheirs includes: id]]])
        ifTrue: [conflicts add: (LmConflict kind: #detached id: id where: #object base: nil ours: (by at: 1) theirs: (by at: 2))]]
  ]
]

Object subclass: LmNode [
  | a b c |
  LmNode class >> a: x b: y c: z [ ^self new a: x; b: y; c: z; yourself ]
  a [ ^a ] b [ ^b ] c [ ^c ]
  a: x [ a := x ] b: x [ b := x ] c: x [ c := x ]
]
Object subclass: LmPointV1 [
  | x y |
  x [ ^x ] y [ ^y ]
  x: v [ x := v ] y: v [ y := v ]
]
Object subclass: LmPointV2 [
  | x y z |
  x [ ^x ] y [ ^y ] z [ ^z ]
  x: v [ x := v ] y: v [ y := v ] z: v [ z := v ]
]

"a small deterministic generator (the random scenarios must replay the same way twice)"
Object subclass: LmGen [
  | s |
  LmGen class >> seed: n [ ^self new setSeed: n ]
  setSeed: n [ s := n ]
  next: n [ s := (s * 1103515245 + 12345) \\ 2147483648. ^(s // 65536) \\ n + 1 ]
]

"random graphs and random edits for the oracle test"
Object subclass: LmRandom [
  LmRandom class >> graph: g [
    | objs root |
    objs := OrderedCollection new.
    1 to: 12 do: [:i | objs add: LmNode new].
    1 to: 3 do: [:i | objs add: Dictionary new].
    1 to: 2 do: [:i | objs add: Set new].
    1 to: 2 do: [:i | objs add: OrderedCollection new].
    objs add: 'abcdef' copy; add: 'uvwxyz' copy; add: (Array new: 4).
    objs do: [:o | 1 to: 3 do: [:k | self fill: o with: objs gen: g]].
    root := LmNode a: (Array withAll: (objs copyFrom: 1 to: 8)) b: (objs at: 13) c: (objs at: 16).
    ^root
  ]
  LmRandom class >> valueFrom: objs gen: g [
    | r |
    r := g next: 3.
    r = 1 ifTrue: [^g next: 4].
    r = 2 ifTrue: [^#(#red #green #blue nil) at: (g next: 4)].
    ^objs at: (g next: objs size)
  ]
  LmRandom class >> fill: o with: objs gen: g [
    | k |
    k := LmKinds kindOf: o.
    k == #slots ifTrue: [o isArray
      ifTrue: [o at: (g next: o size) put: (self valueFrom: objs gen: g)]
      ifFalse: [o instVarAt: (g next: 3) put: (self valueFrom: objs gen: g)]].
    k == #dictionary ifTrue: [(g next: 4) = 1
      ifTrue: [o removeKey: (#(#k1 #k2 #k3 #k4) at: (g next: 4)) ifAbsent: [nil]]
      ifFalse: [o at: (#(#k1 #k2 #k3 #k4) at: (g next: 4)) put: (self valueFrom: objs gen: g)]].
    k == #set ifTrue: [(g next: 3) = 1 ifTrue: [o remove: (g next: 6) ifAbsent: [nil]] ifFalse: [o add: (g next: 6)]].
    k == #sequence ifTrue: [| r | r := g next: 4.
      r = 1 ifTrue: [o isEmpty ifFalse: [o removeFirst]].
      r = 2 ifTrue: [o addFirst: (self valueFrom: objs gen: g)].
      r > 2 ifTrue: [o add: (self valueFrom: objs gen: g)]].
    k == #value ifTrue: [o at: (g next: o size) put: ('abcxyz' at: (g next: 6))]
  ]
  "n random edits of a branch; a third of the values are new nodes"
  LmRandom class >> edit: aBranch times: n gen: g [
    | objs o |
    objs := (1 to: aBranch base size) collect: [:id | aBranch at: id].
    objs := objs asOrderedCollection.
    1 to: n do: [:i |
      (g next: 4) = 1 ifTrue: [objs add: (LmNode a: (objs at: (g next: objs size)) b: (g next: 3) c: nil)].
      o := objs at: (g next: aBranch base size).
      self fill: o with: objs gen: g]
  ]
]

TestCase subclass: LiveMergeTest [
  | oldCapacity oldRaise |
  LiveMergeTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [
    oldRaise := ObjectDB primDirtyRaise: false.
    oldCapacity := ObjectDB primDirtyCapacity: 100000.
    ObjectDB primTakeDirty
  ]
  tearDown [
    ObjectDB primTakeDirty.
    ObjectDB primDirtyCapacity: oldCapacity.
    ObjectDB primDirtyRaise: oldRaise
  ]
  "merges what theirs: did into what ours: did, from the graph setup answers; mode #incremental or
   #exhaustive; answers {merge. our root}"
  run: setup ours: oursBlock theirs: theirsBlock mode: mode with: configure [
    | base a b m |
    base := LmBase on: setup value.
    a := base branch: #ours. b := base branch: #theirs.
    ObjectDB primTakeDirty.
    oursBlock value: a root value: a. a collect.
    theirsBlock value: b root value: b. b collect.
    m := LiveMerge ours: a theirs: b.
    mode == #exhaustive ifTrue: [m exhaustive].
    configure value: m.
    m merge.
    a release. b release.
    ObjectDB primTakeDirty.
    ^Array with: m with: a root
  ]
  run: setup ours: oursBlock theirs: theirsBlock [ ^self run: setup ours: oursBlock theirs: theirsBlock with: [:m | ] ]
  "the merge, checked against the exhaustive merge (oracle: the three states compared whole)"
  run: setup ours: oursBlock theirs: theirsBlock with: configure [
    | r o |
    r := self run: setup ours: oursBlock theirs: theirsBlock mode: #incremental with: configure.
    o := self run: setup ours: oursBlock theirs: theirsBlock mode: #exhaustive with: configure.
    (self expect: (self keysOf: r first)) to equal: (self keysOf: o first).
    (self expect: (self dump: r last)) to equal: (self dump: o last).
    ^r
  ]
  keysOf: aMerge [ ^(aMerge conflicts collect: [:c | c key]) asSortedCollection asArray ]
  kindsOf: aMerge [ ^(aMerge conflicts collect: [:c | c kind]) asArray ]
  "a canonical text of a graph (objects numbered in walk order; sets hold atoms)"
  dump: root [ | s | s := WriteStream on: String new. self dump: root on: s seen: IdentityDictionary new. ^s contents ]
  dump: x on: s seen: seen [
    | k |
    k := LmKinds kindOf: x.
    k == #atom ifTrue: [^s print: x].
    k == #value ifTrue: [^s print: x].
    (seen includesKey: x) ifTrue: [^s nextPut: $@; print: (seen at: x)].
    seen at: x put: seen size + 1.
    s nextPutAll: x class name; nextPut: ${.
    k == #dictionary ifTrue: [
      (x keys asSortedCollection: [:p :q | p printString <= q printString]) do: [:key | s print: key; nextPutAll: '->'. self dump: (x at: key) on: s seen: seen. s space]].
    k == #set ifTrue: [(x asArray collect: [:e | e printString]) asSortedCollection do: [:e | s nextPutAll: e; space]].
    (k == #sequence or: [k == #slots]) ifTrue: [(LmKinds refsOf: x kind: k) do: [:e | self dump: e on: s seen: seen. s space]].
    s nextPut: $}
  ]
  pair [ ^[LmNode a: (LmNode a: 1 b: 2 c: nil) b: (LmNode a: 3 b: 4 c: nil) c: nil] ]

  testDisjointSlotsMerge [
    | r |
    r := self run: self pair ours: [:root :br | root a b: 20] theirs: [:root :br | root b a: 30].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: r last a b) to equal: 20.
    (self expect: r last b a) to equal: 30
  ]
  testSameValueOnBothSidesIsNoConflict [
    | r |
    r := self run: self pair ours: [:root :br | root a a: 9] theirs: [:root :br | root a a: 9].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: r last a a) to equal: 9
  ]
  testSameSlotTwoValuesIsAConflict [
    | r c |
    r := self run: self pair ours: [:root :br | root a a: 5] theirs: [:root :br | root a a: 6].
    (self expect: (self kindsOf: r first)) to equal: #(#slot).
    c := r first conflicts first.
    (self expect: c where) to equal: 1.
    (self expect: c base) to equal: 1.
    (self expect: c ours) to equal: 5.
    (self expect: c theirs) to equal: 6.
    (self expect: r last a a) to equal: 5.
    (self expect: c printString) to equal: '#slot conflict on 1 of #2: base 1, ours 5, theirs 6'
  ]
  "objects created on both sides, with a cycle and a reference to a base object: theirs is copied in"
  testNewObjectsOnBothSides [
    | r n |
    r := self run: self pair
      ours: [:root :br | root c: (LmNode a: #mine b: root a c: nil)]
      theirs: [:root :br | n := LmNode a: #theirs b: root b c: nil. n c: n. root b c: n].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: r last c a) to equal: #mine.
    (self expect: r last c b == r last a) to beTrue.
    n := r last b c.
    (self expect: n a) to equal: #theirs.
    (self expect: n c == n) to beTrue.
    (self expect: n b == r last b) to beTrue
  ]
  testNewObjectsInTheSameSlotConflict [
    | r |
    r := self run: self pair ours: [:root :br | root c: LmNode new] theirs: [:root :br | root c: LmNode new].
    (self expect: (self kindsOf: r first)) to equal: #(#slot)
  ]
  testDictionaryEntries [
    | r d |
    r := self run: [LmNode a: (Dictionary new at: #k put: 1; at: #z put: 2; at: #s put: 0; yourself) b: nil c: nil]
      ours: [:root :br | root a at: #x put: 10; at: #s put: 1. 1 to: 20 do: [:i | root a at: i put: i]]
      theirs: [:root :br | root a at: #y put: 11; removeKey: #z; at: #s put: 2].
    (self expect: (self kindsOf: r first)) to equal: #(#entry).
    (self expect: r first conflicts first where) to equal: #s.
    d := r last a.
    (self expect: (d at: #x)) to equal: 10.
    (self expect: (d at: #y)) to equal: 11.
    (self expect: (d at: 20)) to equal: 20.
    (self expect: (d includesKey: #z)) to beFalse.
    (self expect: (d at: #s)) to equal: 1
  ]
  "string keys are compared by value, as the dictionary does"
  testDictionaryStringKeys [
    | r |
    r := self run: [LmNode a: (Dictionary new at: 'one' put: 1; yourself) b: nil c: nil]
      ours: [:root :br | root a at: 'two' put: 2]
      theirs: [:root :br | root a at: 'one' put: 11].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: (r last a at: 'one')) to equal: 11.
    (self expect: (r last a at: 'two')) to equal: 2
  ]
  testSetMembers [
    | r |
    r := self run: [LmNode a: (Set new add: 1; add: 2; add: 3; yourself) b: nil c: nil]
      ours: [:root :br | root a add: 4; remove: 1]
      theirs: [:root :br | root a add: 5; remove: 2; add: 4].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: (r last a asArray asSortedCollection asArray)) to equal: #(3 4 5)
  ]
  testSequenceRemovalsAndTails [
    | r |
    r := self run: [LmNode a: (OrderedCollection new add: 1; add: 2; add: 3; yourself) b: nil c: nil]
      ours: [:root :br | root a removeFirst. root a add: 4]
      theirs: [:root :br | root a remove: 3. root a add: 5].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: r last a asArray) to equal: #(2 4 5)
  ]
  testSequenceReorderedOnBothSidesConflicts [
    | r |
    r := self run: [LmNode a: (OrderedCollection new add: 1; add: 2; add: 3; yourself) b: nil c: nil]
      ours: [:root :br | root a addFirst: 0]
      theirs: [:root :br | root a removeFirst. root a add: 1].
    (self expect: (self kindsOf: r first)) to equal: #(#sequence).
    (self expect: r last a asArray) to equal: #(0 1 2 3)
  ]
  testStringContent [
    | r |
    r := self run: [LmNode a: 'hello' copy b: 'world' copy c: nil]
      ours: [:root :br | root a at: 1 put: $j]
      theirs: [:root :br | root b at: 1 put: $W. root a at: 1 put: $c].
    (self expect: (self kindsOf: r first)) to equal: #(#value).
    (self expect: r last a) to equal: 'jello'.
    (self expect: r last b) to equal: 'World'
  ]
  testIndexedSlots [
    | r |
    r := self run: [LmNode a: (Array new: 3) b: nil c: nil]
      ours: [:root :br | root a at: 1 put: #x]
      theirs: [:root :br | root a at: 3 put: #z].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: r last a) to equal: #(#x nil #z)
  ]
  "an object modified on one side and dropped on the other"
  testModifiedAndDetached [
    | r |
    r := self run: self pair ours: [:root :br | root b: nil] theirs: [:root :br | root b a: 99].
    (self expect: (self kindsOf: r first)) to equal: #(#detached).
    (self expect: r first conflicts first id) to equal: 3.
    (self expect: (r first stats at: #walked)) to beAtLeast: 1
  ]
  "modified and dropped by the same side: garbage, not a conflict"
  testDetachedByItsOwnSideIsGarbage [
    | r |
    r := self run: self pair ours: [:root :br | root b a: 99. root b: nil] theirs: [:root :br | root a a: 5].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: r last b) to beNil
  ]
  "dropped where it was, still reached from elsewhere: no conflict"
  testMovedIsNotDetached [
    | r |
    r := self run: self pair ours: [:root :br | root c: root b. root b: nil] theirs: [:root :br | root b a: 99].
    (self expect: r first conflicts isEmpty) to beTrue.
    (self expect: r last c a) to equal: 99
  ]
  "no reference dropped: no walk of the graph"
  testNoDropNoWalk [
    | r |
    r := self run: self pair ours: [:root :br | root a a: 7] theirs: [:root :br | root b b: 8].
    (self expect: (r first stats at: #walked)) to equal: 0.
    (self expect: (r first stats at: #compared)) to equal: 2
  ]
  "a shape change on one side (a migration), slot changes on the other"
  shapeScenario: declare [
    ^self run: [LmNode a: (LmPointV1 new x: 1; y: 2; yourself) b: nil c: nil]
      ours: [:root :br | root a x: 10]
      theirs: [:root :br | | p | p := LmPointV2 new x: root a x; y: root a y; z: 3; yourself. br touched: root a. root a becomeForward: p]
      with: [:m | declare ifTrue: [m migrate: LmPointV1 to: LmPointV2 with: [:v | Array with: (v at: 1) with: (v at: 2) with: 0]]]
  ]
  testShapeMigrationMerges [
    | r p |
    r := self shapeScenario: true.
    (self expect: r first conflicts isEmpty) to beTrue.
    p := r last a.
    (self expect: p class) to beIdenticalTo: LmPointV2.
    (self expect: p x) to equal: 10.
    (self expect: p y) to equal: 2.
    (self expect: p z) to equal: 3
  ]
  testShapeWithoutMigrationConflicts [
    | r |
    r := self shapeScenario: false.
    (self expect: (self kindsOf: r first)) to equal: #(#shape).
    (self expect: r last a class) to beIdenticalTo: LmPointV1.
    (self expect: r last a x) to equal: 10
  ]
  "the barrier misses a become: without touched: the migration is lost (why the hook is needed)"
  testBecomeIsNotSeenByTheBarrier [
    | r |
    r := self run: [LmNode a: (LmPointV1 new x: 1; y: 2; yourself) b: nil c: nil]
      ours: [:root :br | root b: 5]
      theirs: [:root :br | root a becomeForward: (LmPointV2 new x: 1; y: 2; z: 3; yourself)]
      mode: #incremental with: [:m | ].
    (self expect: r last a class) to beIdenticalTo: LmPointV1
  ]
  "random graphs and random edits on both sides: the merge driven by the barrier's logs finds the same
   conflicts and the same result as the exhaustive merge"
  testRandomEditsAgreeWithTheOracle [
    | total |
    total := 0.
    1 to: 40 do: [:seed | | g r |
      g := nil.
      r := self run: [g := LmGen seed: seed. LmRandom graph: g]
        ours: [:root :br | LmRandom edit: br times: (g next: 6) gen: g]
        theirs: [:root :br | LmRandom edit: br times: (g next: 6) gen: g].
      total := total + r first conflicts size].
    (self expect: total) to beAtLeast: 1
  ]
]
