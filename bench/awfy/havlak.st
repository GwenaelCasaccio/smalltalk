"Are We Fast Yet benchmark Havlak (loop recognition, after Robert Hundt's 'Loop Recognition in
 C++/Java/Go/Scala'), ported from its SOM version. MIT licence: see bench/awfy/LICENSE.

 The inner-iteration count is the number of dummy loop searches; AWFY's expected results are
 used. Licences: AWFY's MIT and, for the loop finder, Google's Apache 2.0 notice (see
 bench/awfy/LICENSE). A basic block is a dictionary key: its hash is its name
 (SOM's customHash)."

Object subclass: AwfyBasicBlock [
  | inEdges outEdges name |
  AwfyBasicBlock class >> new: name [ ^self new init: name ]
  init: aName [ inEdges := AwfyVector new: 2. outEdges := AwfyVector new: 2. name := aName ]
  inEdges [ ^inEdges ]
  outEdges [ ^outEdges ]
  numPred [ ^inEdges size ]
  addOutEdge: to [ outEdges append: to ]
  addInEdge: from [ inEdges append: from ]
  hash [ ^name ]
]

Object subclass: AwfyBasicBlockEdge [
  | from to |
  AwfyBasicBlockEdge class >> for: cfg from: fromName to: toName [ ^self new init: cfg from: fromName to: toName ]
  init: cfg from: fromName to: toName [
    from := cfg createNode: fromName.
    to := cfg createNode: toName.
    from addOutEdge: to.
    to addInEdge: from.
    cfg addEdge: self ]
]

Object subclass: AwfyControlFlowGraph [
  | basicBlockMap startNode edgeList |
  AwfyControlFlowGraph class >> new [ ^super new init ]
  init [ basicBlockMap := AwfyVector new. edgeList := AwfyVector new ]
  createNode: name [ | node |
    "Names are 0-based as in AWFY's Java version (1-based in SOM): stored at name + 1."
    (basicBlockMap at: name + 1) notNil
      ifTrue: [node := basicBlockMap at: name + 1]
      ifFalse: [node := AwfyBasicBlock new: name. basicBlockMap at: name + 1 put: node].
    self numNodes = 1 ifTrue: [startNode := node].
    ^node ]
  addEdge: edge [ edgeList append: edge ]
  numNodes [ ^basicBlockMap size ]
  startBasicBlock [ ^startNode ]
  basicBlocks [ ^basicBlockMap ]
]

Object subclass: AwfySimpleLoop [
  | counter depthLevel parent isRoot nestingLevel header isReducible basicBlocks children |
  AwfySimpleLoop class >> basicBlock: bb reducible: isReducible [ ^self new init: bb reducible: isReducible ]
  init: aBB reducible: aBoolean [
    isReducible := aBoolean.
    parent := nil.
    isRoot := false.
    nestingLevel := 0.
    depthLevel := 0.
    basicBlocks := AwfyIdentitySet new.
    children := AwfyIdentitySet new.
    header := aBB.
    aBB notNil ifTrue: [basicBlocks add: aBB] ]
  addNode: bb [ basicBlocks add: bb ]
  addChildLoop: loop [ children add: loop ]
  children [ ^children ]
  parent [ ^parent ]
  parent: val [ parent := val. parent addChildLoop: self ]
  isRoot [ ^isRoot ]
  setIsRoot [ isRoot := true ]
  counter: val [ counter := val ]
  nestingLevel [ ^nestingLevel ]
  nestingLevel: level [ nestingLevel := level. level = 0 ifTrue: [self setIsRoot] ]
  depthLevel: level [ depthLevel := level ]
]

Object subclass: AwfyLoopStructureGraph [
  | root loops loopCounter |
  AwfyLoopStructureGraph class >> new [ ^super new init ]
  init [
    loopCounter := 0.
    loops := AwfyVector new.
    root := AwfySimpleLoop basicBlock: nil reducible: true.
    root nestingLevel: 0.
    root counter: loopCounter.
    loopCounter := loopCounter + 1.
    loops append: root ]
  createNewLoop: bb reducible: isReducible [ | loop |
    loop := AwfySimpleLoop basicBlock: bb reducible: isReducible.
    loop counter: loopCounter.
    loopCounter := loopCounter + 1.
    loops append: loop.
    ^loop ]
  calculateNestingLevel [
    loops forEach: [:liter | liter isRoot ifFalse: [liter parent isNil ifTrue: [liter parent: root]]].
    self calculateNestingLevelRec: root depth: 0 ]
  calculateNestingLevelRec: loop depth: depth [
    loop depthLevel: depth.
    loop children forEach: [:liter |
      self calculateNestingLevelRec: liter depth: depth + 1.
      loop nestingLevel: (loop nestingLevel max: 1 + liter nestingLevel)] ]
  numLoops [ ^loops size ]
]

Object subclass: AwfyUnionFindNode [
  | parent bb dfsNumber loop |
  initNode: aBB dfs: aDfsNumber [ parent := self. bb := aBB. dfsNumber := aDfsNumber. loop := nil ]
  findSet [ | nodeList node |
    nodeList := AwfyVector new.
    node := self.
    [node ~~ node parent] whileTrue: [
      node parent ~~ node parent parent ifTrue: [nodeList append: node].
      node := node parent].
    "Path compression, all nodes' parents point to the 1st level parent (AWFY: the receiver's)."
    nodeList forEach: [:iter | iter union: parent].
    ^node ]
  union: basicBlock [ parent := basicBlock ]
  parent [ ^parent ]
  bb [ ^bb ]
  dfsNumber [ ^dfsNumber ]
  loop [ ^loop ]
  loop: aLoop [ loop := aLoop ]
]

Object subclass: AwfyHavlakLoopFinder [
  | cfg lsg nonBackPreds backPreds number maxSize header type last nodes |
  AwfyHavlakLoopFinder class >> cfg: cfg lsg: lsg [ ^self new init: cfg lsg: lsg ]
  init: aCfg lsg: aLsg [
    cfg := aCfg.
    lsg := aLsg.
    nonBackPreds := AwfyVector new.
    backPreds := AwfyVector new.
    number := AwfyIdentityDictionary new.
    maxSize := 0 ]
  unvisited [ ^2147483647 ]
  maxNonBackPreds [ ^32 * 1024 ]
  isAncestor: w v: v [ ^w <= v and: [v <= (last at: w)] ]
  doDFS: currentNode current: current [ | lastId outerBlocks |
    (nodes at: current) initNode: currentNode dfs: current.
    number at: currentNode put: current.
    lastId := current.
    outerBlocks := currentNode outEdges.
    1 to: outerBlocks size do: [:i | | target |
      target := outerBlocks at: i.
      (number at: target) = self unvisited ifTrue: [lastId := self doDFS: target current: lastId + 1]].
    last at: current put: lastId.
    ^lastId ]
  initAllNodes [
    cfg basicBlocks forEach: [:bb | number at: bb put: self unvisited].
    self doDFS: cfg startBasicBlock current: 1 ]
  identifyEdges: size [
    1 to: size do: [:w | | nodeW |
      header at: w put: 1.
      type at: w put: #BBNonHeader.
      nodeW := (nodes at: w) bb.
      nodeW
        ifNil: [type at: w put: #BBDead]
        ifNotNil: [self processEdges: nodeW w: w]] ]
  processEdges: nodeW w: w [
    nodeW numPred > 0 ifTrue: [
      nodeW inEdges forEach: [:nodeV | | v |
        v := number at: nodeV.
        v ~= self unvisited ifTrue: [
          (self isAncestor: w v: v)
            ifTrue: [(backPreds at: w) append: v]
            ifFalse: [(nonBackPreds at: w) add: v]]]] ]
  findLoops [ | size |
    cfg startBasicBlock ifNil: [^self].
    size := cfg numNodes.
    nonBackPreds removeAll.
    backPreds removeAll.
    number removeAll.
    size > maxSize ifTrue: [
      header := Array new: size.
      type := Array new: size.
      last := Array new: size.
      nodes := Array new: size.
      maxSize := size].
    1 to: size do: [:i |
      nonBackPreds append: AwfySet new.
      backPreds append: AwfyVector new.
      nodes at: i put: AwfyUnionFindNode new].
    self initAllNodes.
    self identifyEdges: size.
    header at: 1 put: 1.
    size to: 1 by: -1 do: [:w | | nodePool nodeW |
      nodePool := AwfyVector new.
      nodeW := (nodes at: w) bb.
      nodeW ifNotNil: [ | workList |
        self stepD: w nodePool: nodePool.
        workList := AwfyVector new.
        nodePool forEach: [:niter | workList append: niter].
        nodePool size ~= 0 ifTrue: [type at: w put: #BBReducible].
        [workList isEmpty] whileFalse: [ | x nonBackSize |
          x := workList removeFirst.
          nonBackSize := (nonBackPreds at: x dfsNumber) size.
          nonBackSize > self maxNonBackPreds ifTrue: [^self].
          self stepEProcessNonBackPreds: w nodePool: nodePool workList: workList x: x].
        (nodePool size > 0 or: [(type at: w) = #BBSelf]) ifTrue: [ | loop |
          loop := lsg createNewLoop: nodeW reducible: (type at: w) ~= #BBIrreducible.
          self setLoopAttributes: w nodePool: nodePool loop: loop]]] ]
  stepEProcessNonBackPreds: w nodePool: nodePool workList: workList x: x [
    (nonBackPreds at: x dfsNumber) forEach: [:iter | | y ydash |
      y := nodes at: iter.
      ydash := y findSet.
      (self isAncestor: w v: ydash dfsNumber)
        ifFalse: [
          type at: w put: #BBIrreducible.
          (nonBackPreds at: w) add: ydash dfsNumber]
        ifTrue: [
          ydash dfsNumber ~= w ifTrue: [
            (nodePool hasSome: [:e | e == ydash]) ifFalse: [
              workList append: ydash.
              nodePool append: ydash]]]] ]
  setLoopAttributes: w nodePool: nodePool loop: loop [
    (nodes at: w) loop: loop.
    nodePool forEach: [:node |
      header at: node dfsNumber put: w.
      node union: (nodes at: w).
      node loop
        ifNotNil: [node loop parent: loop]
        ifNil: [loop addNode: node bb]] ]
  stepD: w nodePool: nodePool [
    (backPreds at: w) forEach: [:v |
      v ~= w
        ifTrue: [nodePool append: (nodes at: v) findSet]
        ifFalse: [type at: w put: #BBSelf]] ]
]

Object subclass: AwfyLoopTesterApp [
  | cfg lsg |
  AwfyLoopTesterApp class >> new [ ^super new init ]
  init [ cfg := AwfyControlFlowGraph new. lsg := AwfyLoopStructureGraph new. cfg createNode: 0 ]
  buildDiamond: start [ | bb0 |
    bb0 := start.
    AwfyBasicBlockEdge for: cfg from: bb0 to: bb0 + 1.
    AwfyBasicBlockEdge for: cfg from: bb0 to: bb0 + 2.
    AwfyBasicBlockEdge for: cfg from: bb0 + 1 to: bb0 + 3.
    AwfyBasicBlockEdge for: cfg from: bb0 + 2 to: bb0 + 3.
    ^bb0 + 3 ]
  buildConnect: start end: end [ AwfyBasicBlockEdge for: cfg from: start to: end ]
  buildStraight: start n: n [
    0 to: n - 1 do: [:i | self buildConnect: start + i end: start + i + 1].
    ^start + n ]
  buildBaseLoop: from [ | header diamond1 d11 diamond2 footer |
    header := self buildStraight: from n: 1.
    diamond1 := self buildDiamond: header.
    d11 := self buildStraight: diamond1 n: 1.
    diamond2 := self buildDiamond: d11.
    footer := self buildStraight: diamond2 n: 1.
    self buildConnect: diamond2 end: d11.
    self buildConnect: diamond1 end: header.
    self buildConnect: footer end: from.
    footer := self buildStraight: footer n: 1.
    ^footer ]
  main: numDummyLoops loop: findLoopIterations p: parLoops p: pparLoops p: ppparLoops [
    self constructSimpleCFG.
    self addDummyLoops: numDummyLoops.
    self constructCFG: parLoops p: pparLoops p: ppparLoops.
    self findLoops: lsg.
    1 to: findLoopIterations do: [:i | self findLoops: AwfyLoopStructureGraph new].
    lsg calculateNestingLevel.
    ^Array with: lsg numLoops with: cfg numNodes ]
  constructCFG: parLoops p: pparLoops p: ppparLoops [ | n |
    n := 2.
    1 to: parLoops do: [:parlooptrees |
      cfg createNode: n + 1.
      self buildConnect: 2 end: n + 1.
      n := n + 1.
      1 to: pparLoops do: [:i | | top bottom |
        top := n.
        n := self buildStraight: n n: 1.
        1 to: ppparLoops do: [:j | n := self buildBaseLoop: n].
        bottom := self buildStraight: n n: 1.
        self buildConnect: n end: top.
        n := bottom].
      self buildConnect: n end: 1] ]
  addDummyLoops: numDummyLoops [ 1 to: numDummyLoops do: [:dummyloop | self findLoops: lsg] ]
  findLoops: loopStructure [ (AwfyHavlakLoopFinder cfg: cfg lsg: loopStructure) findLoops ]
  constructSimpleCFG [
    cfg createNode: 0.
    self buildBaseLoop: 0.
    cfg createNode: 1.
    AwfyBasicBlockEdge for: cfg from: 0 to: 2 ]
]

AwfyBenchmark subclass: AwfyHavlak [
  innerBenchmarkLoop: innerIterations [
    ^self verify: (AwfyLoopTesterApp new main: innerIterations loop: 50 p: 10 p: 10 p: 5) for: innerIterations ]
  verify: result for: innerIterations [ | expected |
    expected := #(15000 46602 1500 6102 150 2052 15 1647 1 1605).
    (result at: 2) = 5213 ifFalse: [^false].
    1 to: expected size by: 2 do: [:i | (expected at: i) = innerIterations ifTrue: [^(result at: 1) = (expected at: i + 1)]].
    Transcript showCr: 'no verification result for ', innerIterations printString, ', result is ', result printString.
    ^false ]
]
