"Parallélisme de données (multicœur, étape 3 : #228 ; st/kernel/88-vmworldparallel.st) : les
 morceaux d'une collection faits dans des VM préchauffées depuis le modèle (ici dans la file
 déterministe du harnais) ; mêmes résultats qu'en séquentiel, dans l'ordre ; blocs clos seulement,
 retrouvés par leur texte ; la première erreur rompt l'opération."
Object subclass: ParHelper [
  | k |
  closedBlock [ ^[:x | | t | t := x * 10. [:y | y + t] value: 1] ]
  captures [ k := 3. ^[:x | x + k] ]
  usesSelf [ ^[:x | self foo: x] ]
  returns [ ^[:x | ^x] ]
  usesGlobal [ ^[:x | Float pi > x] ]
]
Eval [
  | w data seq |
  Processor timeSlice: 0.
  VmWorld makeTemplate.
  w := Workers new: 3.
  data := (1 to: 20) asArray.
  "chunks contigus, au plus un par VM"
  (w chunksOf: data) printNl.
  (w chunksOf: #(1 2)) printNl.
  "texte et clôture des blocs"
  ParHelper new closedBlock sourceText printNl.
  {ParHelper new closedBlock isClosed. ParHelper new captures isClosed. ParHelper new usesSelf isClosed.
   ParHelper new returns isClosed. ParHelper new usesGlobal isClosed} printNl.
  ((BlockSource of: ParHelper new captures) freeNames) asArray printNl.
  "mêmes résultats qu'en séquentiel, dans l'ordre"
  seq := data collect: [:x | x * x + 1].
  ((w collect: [:x | x * x + 1] over: data) = seq) printNl.
  (w collect: ParHelper new closedBlock over: #(1 2 3)) printNl.
  (w inject: 0 into: [:a :b | a + b] over: data) printNl.
  (w inject: 100 into: '[:a :b | a + b]' over: data) printNl.
  (w map: [:x | x printString size] reduce: [:a :b | a + b] over: data) printNl.
  (w collect: [:x | x] over: #()) printNl.
  (w inject: 7 into: [:a :b | a + b] over: #()) printNl.
  (w collect: [:s | s asUppercase] over: #('ab' 'cd' 'ef' 'gh')) printNl.
  "blocs refusés avant tout envoi"
  ([w collect: ParHelper new captures over: data] on: ParallelError do: [:e | e messageText]) printNl.
  ([w collect: [:a :b | a] over: data] on: ParallelError do: [:e | e messageText]) printNl.
  "la première erreur rompt l'opération ; le groupe est refait au prochain usage"
  ([w collect: [:x | 10 // (x - 5)] over: data] on: Error do: [:e | e class name]) printNl.
  (w collect: [:x | x + 1] over: #(1 2 3)) printNl.
  "par les collections (groupe partagé)"
  Workers defaultSize: 2.
  ((1 to: 6) parallelCollect: [:x | x * 2]) printNl.
  ((1 to: 100) parallelInject: 0 into: [:a :b | a + b]) printNl.
  ((1 to: 4) parallelMap: [:x | x * x] reduce: [:a :b | a + b]) printNl.
  (#(1 2 3) parallelDo: [:x | x]) printNl.
  w kill.
  Workers reset
]
"Rejeu (#231) : un groupe de répliques sur le groupe de fils (vrais fils, même dans le harnais) ;
 son journal se rejoue dans la file déterministe à l'identique (résultats et instructions par VM),
 erreur et recréation comprises ; un journal faussé est vu"
Eval [
  | w log x |
  w := Workers replicated: 3.
  (w collect: ParHelper new closedBlock over: #(1 2 3 4 5 6)) printNl.
  ([w collect: [:v | 10 // (v - 2)] over: #(1 2 3)] on: ParallelError do: [:e | e messageText]) printNl.
  (w inject: 0 into: [:a :b | a + b] over: (1 to: 30) asArray) printNl.
  log := w log.
  w kill.
  {log size. log requestCount. (log entriesAt: 1) first} printNl.
  ((log instructions collect: [:n | n > 0]) asSet asArray) printNl.
  log replay printNl.
  x := (log entriesAt: 2) detect: [:e | e ~~ #fresh].
  x at: 3 put: #faux.
  x at: 4 put: 1.
  log replay size printNl
]
