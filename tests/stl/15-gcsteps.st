"Collecte complète par tranches (Smalltalk gc, prim 349) : le processus peut être préempté entre
 deux tranches ; ce qui était mort à l'appel est libéré au retour ; deux collectes en même temps"
Object subclass: GsHelper [
  GsHelper class >> weakToGarbage [ ^WeakRef on: (Array new: 100) ]
]
Eval [ | w running saw p r c0 sem n |
  "mort à l'appel : libéré au retour"
  w := GsHelper weakToGarbage.
  Smalltalk gc.
  w value printNl.
  "un processus plus prioritaire réveillé par un Delay passe pendant la collecte"
  running := false. saw := nil.
  p := [(Delay forMilliseconds: 1) wait. saw := running] newProcess.
  p priority: Processor activePriority + 1.
  p resume.
  running := true.
  Smalltalk gc.
  running := false.
  (Delay forMilliseconds: 5) wait.
  saw printNl.
  "tranches bornées (la remarque, fin du marquage, reste d'un bloc ; la plus longue grandit avec le
   noyau : 3,4 millions d'instructions, 4,7 sous ST_GC_STEP=200 ST_GC_YOUNG=65536 en décembre 2026)"
  r := Profiler spyOn: [Smalltalk gc] period: 100000.
  ((r longestPrimitives detect: [:x | x key = 'SystemDictionary>>primGcStep:']) value < 6000000) printNl.
  ((r callsTo: 'SystemDictionary>>primGcStep:') > 5) printNl.
  "deux collectes en même temps : chacune finit, une collecte complète comptée pour chacune"
  c0 := Smalltalk gcStats at: #collections.
  sem := Semaphore new. n := 0.
  2 timesRepeat: [[Smalltalk gc. n := n + 1. sem signal] fork].
  sem wait. sem wait.
  {n. ((Smalltalk gcStats at: #collections) - c0) >= 2} printNl.
  (Lisp evaluate: '(heap-verify)') printNl.
  "d'un seul bloc"
  c0 := Smalltalk gcStats at: #collections.
  Smalltalk gcAtOnce.
  ((Smalltalk gcStats at: #collections) = (c0 + 1)) printNl
]
