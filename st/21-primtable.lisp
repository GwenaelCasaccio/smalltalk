; Table des primitives (plan « sans globales, primitives explicites », étape 1).
;
; La seule déclaration d'une primitive : son numéro (celui que garde une CompiledMethod, stable :
; images, JIT, cache compilé), son nom (écrit dans le source : `<primitive: #fsSys>`, résolu par les
; deux compilateurs), son groupe (la fonction run-primK! qui la fait, hors du contrat : détail du
; runtime ; vérifié par tests/sunit/primgroups.st) et son genre d'autorité (0 : sans autorité ; 1 à 9 : genre de capacité qui la
; rend dans un vat léger, 25-capability ; 10 : jamais rendue). Le refus dans un vat (24-vatsym) lit la
; colonne des genres. Les signatures de types restent dans 84-typesprims.st : elles sont
; propres à chaque méthode (une primitive sert parfois plusieurs sélecteurs).
;
; Une primitive nouvelle : une ligne ici (numéro suivant libre, nom unique, genre, groupe), son code
; dans le groupe run-primK! déclaré, sa méthode `<primitive: #nom>` et sa signature dans 84-typesprims.st.
;
; Genres : 0 sans autorité, 1 sortie (Transcript), 2 globales, 3 compilation et structure, 4 autres
; processus, 5 tout le tas, 6 appels système, 7 terminal et interruptions, 8 Lisp et profileur,
; 9 conteneurs, 10 administration des vats et des miroirs (jamais rendue).

(define prim-table-size 512)
(define prim-names-tab 0)
(define prim-genres-tab 0)
(define prim-by-name 0)
; groupe run-primK! de chaque primitive (1 à 11, 49-irq : prim-groups), 0 pour celles qu'aucun groupe
; ne fait (activation des blocs faite par do-prim!, marques d'on:do:, ensure:, ifCurtailed:, qui
; échouent toujours) ; prim-direct : le même groupe pour les primitives sans autorité (genre 0), appel
; direct depuis le code traduit (31-stjit : stjit-prim!), 0 pour les autres
(define prim-group 0)
(define prim-direct 0)

(define (prim-table-init!)
  (set! prim-names-tab (xmalloc (* 8 prim-table-size)))
  (set! prim-genres-tab (xmalloc prim-table-size))
  (let ((i 0))
    (while (< i prim-table-size)
      (aset! prim-names-tab i 0)
      (aset! u8 prim-genres-tab i 0)
      (set! i (+ i 1))))
  (set! prim-by-name (hash-new 1)))

(define (prim-def! n name genre group)
  (aset! prim-names-tab n name)
  (aset! u8 prim-genres-tab n genre)
  (aset! u8 prim-group n group)
  (if (= genre 0) (aset! u8 prim-direct n group))
  (hash-put! prim-by-name name n))

; numéro de la primitive nommée (chaîne C), 0 si le nom est inconnu
(define (prim-number-of name) (if (hash-has prim-by-name name) (hash-get prim-by-name name) 0))
; nom (chaîne C) de la primitive n, 0 si elle n'est pas déclarée
(define (prim-name-of n) (if (and (> n 0) (< n prim-table-size)) (aref prim-names-tab n) 0))
; genre d'autorité de la primitive n (0 : sans autorité ou pas déclarée)
(define (prim-genre-of n) (if (and (> n 0) (< n prim-table-size)) (& (aref u8 prim-genres-tab n) 127) 0))

; primitives d'un chemin rapide qui ne fait pas de recherche (SEND_ARITH, 30-interp, et le JIT des
; méthodes : `==` pour tout receveur, + - * < > <= >= = ~= pour deux SmallIntegers) : une méthode qui
; les porte est scellée (22-verify : la remplacer ou la redéfinir dans une sous-classe sans la même
; primitive est refusé, au lieu d'être ignoré par le chemin rapide)
(define (prim-fast! n) (aset! u8 prim-genres-tab n (| (aref u8 prim-genres-tab n) 128)))
(define (prim-fast? n) (and (> n 0) (< n prim-table-size) (!= (& (aref u8 prim-genres-tab n) 128) 0)))

; primitives retirées : numéro et nom, écrits dans le contrat runtime ↔ image (« retired N nom ») ;
; la migration d'une image (88-imagezrecompile.st) remet à 0 le champ primitive d'une méthode qui
; en portait une : la méthode exécute son code de repli, comme si la primitive échouait toujours.
; Un numéro retiré n'est jamais redonné (une image plus ancienne le garde dans ses méthodes).
(define prim-retired 0)
(define (prim-retire! n name)
  (if (= prim-retired 0) (set! prim-retired (vec-new)))
  (vec-push! prim-retired n)
  (vec-push! prim-retired name))

(prim-table-init!)
; (au niveau principal : xmalloc rend une mémoire à zéro)
(set! prim-group (xmalloc prim-table-size))
(set! prim-direct (xmalloc prim-table-size))
(prim-def! 1 "smallIntegerAdd" 0 1)  ; SmallInteger>>+
(prim-def! 2 "smallIntegerSub" 0 1)  ; SmallInteger>>-
(prim-def! 3 "smallIntegerMul" 0 1)  ; SmallInteger>>*
(prim-def! 4 "smallIntegerFloorDiv" 0 1)  ; SmallInteger>>//
(prim-def! 5 "smallIntegerRem" 0 1)  ; SmallInteger>>\\
(prim-def! 6 "smallIntegerLt" 0 1)  ; SmallInteger>><
(prim-def! 7 "smallIntegerGt" 0 1)  ; SmallInteger>>>
(prim-def! 8 "smallIntegerLe" 0 1)  ; SmallInteger>><=
(prim-def! 9 "smallIntegerGe" 0 1)  ; SmallInteger>>>=
(prim-def! 10 "smallIntegerEq" 0 1)  ; SmallInteger>>=
(prim-def! 11 "smallIntegerNe" 0 1)  ; SmallInteger>>~=
(prim-def! 12 "smallIntegerBitAnd" 0 1)  ; SmallInteger>>bitAnd:
(prim-def! 13 "smallIntegerBitOr" 0 1)  ; SmallInteger>>bitOr:
(prim-def! 14 "smallIntegerBitXor" 0 1)  ; SmallInteger>>bitXor:
(prim-def! 15 "smallIntegerBitShift" 0 1)  ; SmallInteger>>bitShift:
(prim-def! 16 "smallIntegerQuo" 0 1)  ; SmallInteger>>quo:
(prim-def! 20 "objectIdentical" 0 1)  ; Object>>==
(prim-def! 21 "objectClass" 0 1)  ; Object>>class
(prim-def! 22 "objectBasicSize" 0 1)  ; Object>>basicSize
(prim-def! 23 "objectBasicAt" 0 1)  ; Object>>basicAt:
(prim-def! 24 "objectBasicAtPut" 0 1)  ; Object>>basicAt:put:
(prim-def! 27 "objectPerform" 0 1)  ; Object>>perform:
(prim-def! 28 "objectPerformWith" 0 1)  ; Object>>perform:with:
(prim-def! 29 "objectPerformWithWith" 0 1)  ; Object>>perform:with:with:
(prim-def! 30 "stringHash" 0 2)  ; String>>hash
(prim-def! 31 "stringEq" 0 2)  ; String>>=
(prim-def! 34 "stringAsSymbol" 0 2)  ; String>>asSymbol
(prim-def! 35 "symbolAsString" 0 2)  ; Symbol>>asString
(prim-def! 40 "classBasicNew" 0 1)  ; Class>>basicNew
(prim-def! 41 "classBasicNewSized" 0 1)  ; Class>>basicNew:
(prim-def! 50 "objectPutChar" 1 1)  ; Object>>primPutChar:
(prim-def! 51 "objectPrintInt" 1 1)  ; Object>>primPrintInt:
(prim-def! 52 "objectPutString" 1 2)  ; Object>>primPutString:
(prim-def! 60 "characterValue" 0 2)  ; Character class>>value:
(prim-def! 71 "classSuperclass" 0 2)  ; Class>>superclass
(prim-def! 72 "className" 0 2)  ; Class>>name
(prim-def! 73 "metaclassSoleInstance" 0 2)  ; Metaclass>>soleInstance
(prim-def! 74 "behaviorSubclassMirror" 3 2)  ; Behavior>>primSubclass:mirror:
(prim-def! 75 "classCanUnderstand" 0 2)  ; Class>>canUnderstand:
(prim-def! 77 "behaviorAddInstVarNamesMirror" 3 2)  ; Behavior>>primAddInstVarNames:mirror:
(prim-def! 80 "systemDictionaryAtPut" 2 2)  ; SystemDictionary>>at:put:
(prim-def! 81 "systemDictionaryAt" 2 2)  ; SystemDictionary>>at:
(prim-def! 82 "systemDictionaryIncludesKey" 2 2)  ; SystemDictionary>>includesKey:
(prim-def! 90 "objectError" 0 2)  ; Object>>primError:
(prim-def! 91 "objectDnu" 0 2)  ; Object>>primDnu:
(prim-def! 92 "objectBacktrace" 0 2)  ; Object>>primBacktrace
(prim-def! 93 "systemDictionaryGcAtOnce" 0 2)  ; SystemDictionary>>gcAtOnce
(prim-def! 95 "objectShallowCopy" 0 2)  ; Object>>shallowCopy
(prim-def! 96 "largePositiveIntegerBytesFromToWith" 0 2)  ; LargePositiveInteger>>primBytesFrom:to:with:startingAt:
(prim-def! 97 "objectIdentityHash" 0 2)  ; Object>>identityHash, ProxyHandler>>identityHashOf:
(prim-def! 100 "blockValue0" 0 0)  ; BlockClosure>>value
(prim-def! 101 "blockValue1" 0 0)  ; BlockClosure>>value:
(prim-def! 102 "blockValue2" 0 0)  ; BlockClosure>>value:value:
(prim-def! 103 "blockValue3" 0 0)  ; BlockClosure>>value:value:value:
(prim-def! 104 "blockValue4" 0 0)  ; BlockClosure>>value:value:value:value:
(prim-def! 110 "blockClosureNewProcess" 0 3)  ; BlockClosure>>primNewProcess
(prim-def! 111 "processResume" 0 3)  ; Process>>resume
(prim-def! 112 "processSuspend" 0 3)  ; Process>>suspend
(prim-def! 113 "processTerminate" 0 3)  ; Process>>primTerminate
(prim-def! 115 "processPriority" 0 3)  ; Process>>priority:
(prim-def! 116 "processSchedulerYield" 0 3)  ; ProcessScheduler>>yield
(prim-def! 117 "processSchedulerActiveProcess" 0 3)  ; ProcessScheduler>>activeProcess
(prim-def! 118 "semaphoreSignal" 0 3)  ; Semaphore>>signal
(prim-def! 119 "semaphoreWait" 0 3)  ; Semaphore>>wait
(prim-def! 120 "blockClosureOnDoHandler" 0 0)  ; BlockClosure>>onDo:handler:
(prim-def! 122 "contextUnwindValue" 0 3)  ; Context>>primUnwindValue:
(prim-def! 123 "blockClosureEnsure" 0 0)  ; BlockClosure>>ensure:
(prim-def! 124 "blockClosureIfCurtailed" 0 0)  ; BlockClosure>>ifCurtailed:
(prim-def! 125 "objectContext" 0 3)  ; Object>>primContext
(prim-def! 126 "contextReturnValue" 0 3)  ; Context>>primReturnValue:
(prim-def! 130 "terminalReadEvent" 7 3)  ; Terminal class>>primReadEvent
(prim-def! 131 "terminalFlush" 7 3)  ; Terminal class>>flush
(prim-def! 132 "terminalSizeCode" 7 3)  ; Terminal class>>sizeCode
(prim-def! 133 "systemDictionaryGlobalNames" 2 3)  ; SystemDictionary>>globalNames
(prim-def! 134 "fsSys" 6 3)  ; Fs class>>primSys:a:b:
(prim-def! 135 "fsFetch" 0 3)  ; Fs class>>primFetch
(prim-def! 136 "objectFail" 0 3)  ; Object>>primFail:
(prim-def! 140 "compilerCompileFor" 0 4)  ; Compiler class>>primCompile:for:
(prim-def! 141 "compiledMethodValueWithReceiver" 0 4)  ; CompiledMethod>>valueWithReceiver:
(prim-def! 142 "behaviorRemoveSelectorMirror" 3 4)  ; Behavior>>primRemoveSelector:mirror:
(prim-def! 143 "behaviorCompileMirror" 3 4)  ; Behavior>>primCompile:mirror:
(prim-def! 144 "objectInstVarAt" 0 4)  ; Object>>instVarAt:
(prim-def! 145 "objectInstVarAtPut" 0 4)  ; Object>>instVarAt:put:
(prim-def! 146 "objectInstSize" 0 4)  ; Object>>instSize
(prim-def! 148 "systemDictionaryAllClasses" 2 4)  ; SystemDictionary>>primAllClasses
(prim-def! 149 "systemDictionaryClassGeneration" 2 4)  ; SystemDictionary>>classGeneration
(prim-def! 150 "arrayFromToPut" 0 5)  ; Array>>primFrom:to:put:
(prim-def! 151 "screenTextAttrClip" 0 5)  ; Screen>>primText:x:y:attr:clip:max:pad:
(prim-def! 152 "screenRender" 0 5)  ; Screen>>primRender
(prim-def! 153 "screenFillValue" 0 5)  ; Screen>>primFill:value:
(prim-def! 154 "screenLinesFromWidth" 0 5)  ; Screen>>primLines:from:x:y:width:height:attr:mark:markAttr:clip:skip:ellipsis:
(prim-def! 155 "stringColumnsUpTo" 0 5)  ; String>>primColumnsUpTo:
(prim-def! 156 "stringByteIndexOfColumn" 0 5)  ; String>>primByteIndexOfColumn:
(prim-def! 157 "stringCompare" 0 4)  ; String>>primCompare:
(prim-def! 158 "systemDictionaryInterruptEnable" 7 6)  ; SystemDictionary>>primInterrupt:enable:
(prim-def! 159 "objectAtomicMask" 0 6)  ; Object>>primAtomicMask:
(prim-def! 160 "systemDictionaryInterruptKey" 7 6)  ; SystemDictionary>>primInterruptKey:
(prim-def! 161 "systemDictionaryRaise" 7 6)  ; SystemDictionary>>primRaise:
(prim-def! 162 "userInterruptInterrupted" 7 6)  ; UserInterrupt>>primInterrupted
(prim-def! 163 "systemExitQuit" 7 6)  ; SystemExit>>primQuit
(prim-def! 164 "processSchedulerTimeSlice" 7 3)  ; ProcessScheduler>>timeSlice:
(prim-def! 165 "processSchedulerIdle" 7 3)  ; ProcessScheduler>>primIdle
(prim-def! 166 "delaySchedule" 0 3)  ; Delay class>>primSchedule:
(prim-def! 167 "delayClock" 0 3)  ; Delay class>>clock
(prim-def! 168 "processPrepareTermination" 0 3)  ; Process>>primPrepareTermination
(prim-def! 169 "fsSysDir" 6 3)  ; Fs class>>primSys:a:b:dir:
(prim-def! 170 "stringNormalizePath" 0 3)  ; String>>primNormalizePath
(prim-def! 171 "processInject" 4 3)  ; Process>>primInject:
(prim-def! 172 "terminalInputReady" 0 3)  ; Terminal class>>primInputReady
(prim-def! 173 "terminalWaitInput" 7 3)  ; Terminal class>>primWaitInput:
(prim-def! 174 "processSchedulerMainProcess" 0 3)  ; ProcessScheduler>>mainProcess
(prim-def! 175 "terminalWakeInput" 7 3)  ; Terminal class>>primWakeInput
(prim-def! 176 "contextRestart" 4 4)  ; Context>>primRestart:
(prim-def! 177 "fsSysDirEnv" 6 3)  ; Fs class>>primSys:a:b:dir:env:
(prim-def! 178 "stringIndexOfSubstringStartingAt" 0 4)  ; String>>indexOfSubstring:startingAt:
(prim-def! 179 "highlighterScanState" 0 5)  ; Highlighter class>>primScan:state:
(prim-def! 180 "screenRecolorLineAttrs" 0 5)  ; Screen>>primRecolor:line:attrs:x:y:skip:width:clip:
(prim-def! 181 "modelEnvironmentParse" 0 4)  ; ModelEnvironment class>>primParse:
(prim-def! 182 "modelEnvironmentParseMethod" 0 4)  ; ModelEnvironment class>>primParseMethod:
(prim-def! 183 "modelClassMirrorCheckIvarsClassVars" 0 4)  ; ModelClassMirror class>>primCheck:ivars:classVars:globals:
(prim-def! 184 "behaviorOwnMethodAt" 0 4)  ; Behavior>>ownMethodAt:
(prim-def! 185 "behaviorClassVariablesMirror" 3 4)  ; Behavior>>primClassVariables:mirror:
(prim-def! 186 "behaviorReshapeMirror" 3 4)  ; Behavior class>>primReshape:mirror:
(prim-def! 187 "arrayBecomeForward" 5 4)  ; Array>>primBecomeForward:
(prim-def! 188 "systemDictionaryRemoveKeyMirror" 3 4)  ; SystemDictionary>>primRemoveKey:mirror:
(prim-def! 189 "heapWalkerWalkLimit" 5 4)  ; HeapWalker>>primWalk:limit:
(prim-def! 190 "processAllProcesses" 4 4)  ; Process class>>primAllProcesses
(prim-def! 200 "changesParseCommands" 0 4)  ; Changes class>>primParseCommands:
(prim-def! 205 "systemDictionaryLoadSourceMirror" 3 7)  ; SystemDictionary>>primLoadSource:mirror:
(prim-def! 207 "worldKernelSource" 0 7)  ; World class>>primKernelSource:
(prim-def! 208 "worldKernelNames" 0 7)  ; World class>>primKernelNames
(prim-def! 209 "systemDictionaryIsInContainer" 0 7)  ; SystemDictionary>>isInContainer
(prim-def! 210 "systemDictionaryLispMemory" 0 7)  ; SystemDictionary>>lispMemory
(prim-def! 211 "worldBootTemplateWanted" 0 7)  ; World class>>bootTemplateWanted
(prim-def! 212 "stringIndexOfSubstringIgnoringCase" 0 4)  ; String>>indexOfSubstringIgnoringCase:
(prim-def! 213 "objectDbWatch" 0 4)  ; Object>>primDbWatch:
(prim-def! 214 "objectDbIsWatched" 0 4)  ; Object>>dbIsWatched
(prim-def! 215 "objectDBTakeDirty" 0 4)  ; ObjectDB class>>primTakeDirty
(prim-def! 216 "objectDBDirtyCapacity" 0 4)  ; ObjectDB class>>primDirtyCapacity:
(prim-def! 217 "objectDBDirtyRaise" 0 4)  ; ObjectDB class>>primDirtyRaise:
(prim-def! 218 "stringHexToBytes" 0 4)  ; String>>hexToBytes
(prim-def! 219 "dbCodecFillBytesAt" 5 4)  ; DbCodec>>primFill:bytes:at:size:slots:format:empty:
(prim-def! 220 "dbCodecRefsOfSlotsFormat" 0 4)  ; DbCodec>>primRefsOf:slots:format:empty:
(prim-def! 221 "dbCodecEncodeIdSlots" 0 4)  ; DbCodec>>primEncode:id:slots:format:oids:empty:
(prim-def! 222 "dbCodecRefsInAtFields" 0 4)  ; DbCodec>>primRefsIn:at:fields:size:format:
(prim-def! 223 "integerPrintString" 0 4)  ; Integer>>printString:
(prim-def! 224 "arrayBSearchCountInner" 0 4)  ; Array>>primBSearch:count:inner:
(prim-def! 225 "integerReadFromRadix" 0 4)  ; Integer class>>readFrom:radix:
(prim-def! 226 "objectInstVarAtCompareAndSwapWith" 0 4)  ; Object>>instVarAt:compareAndSwap:with:
(prim-def! 227 "objectBasicAtCompareAndSwapWith" 0 4)  ; Object>>basicAt:compareAndSwap:with:
(prim-def! 228 "objectInstVarAtSwap" 0 4)  ; Object>>instVarAt:swap:
(prim-def! 229 "objectBasicAtSwap" 0 4)  ; Object>>basicAt:swap:
(prim-def! 230 "objectInstVarAtFetchAdd" 0 4)  ; Object>>instVarAt:fetchAdd:
(prim-def! 231 "objectBasicAtFetchAdd" 0 4)  ; Object>>basicAt:fetchAdd:
(prim-def! 233 "stringSpanMaskFrom" 0 4)  ; String>>primSpan:mask:from:to:
(prim-def! 234 "stringCountFromTo" 0 4)  ; String>>primCount:from:to:
(prim-def! 235 "stringSymbolFromTo" 0 4)  ; String>>primSymbolFrom:to:
(prim-def! 237 "stCompilerGlobalAtCreate" 0 4)  ; StCompiler class>>primGlobalAt:create:
(prim-def! 238 "behaviorInstallSelectorMirror" 3 4)  ; Behavior>>primInstall:selector:mirror:
(prim-def! 240 "stLoaderLoadErrorMessage" 0 4)  ; StLoader class>>primLoadError:message:
(prim-def! 241 "compilerUseSmalltalk" 0 4)  ; Compiler class>>primUseSmalltalk: (images de contrat 2)
(prim-def! 242 "compiledMethodRunWithReceiver" 3 4)  ; CompiledMethod>>primRunWithReceiver:
(prim-def! 243 "stLoaderQuitting" 0 4)  ; StLoader class>>primQuitting
(prim-def! 244 "compilerSourceLimit" 0 4)  ; Compiler class>>primSourceLimit
(prim-def! 245 "lispEnvironmentQueryWith" 8 8)  ; LispEnvironment class>>primQuery:with:
(prim-def! 250 "stringSplitNul" 0 8)  ; String>>primSplitNul
(prim-def! 251 "stringStatFieldsAtNamed" 0 8)  ; String>>primStatFieldsAt:named:
(prim-def! 252 "stringUtf8Info" 0 5)  ; String>>primUtf8Info:
(prim-def! 253 "stringCodePoints" 0 5)  ; String>>primCodePoints
(prim-def! 254 "stringFromCodePoints" 0 5)  ; String class>>primFromCodePoints:
(prim-def! 255 "stringUtf8Case" 0 5)  ; String>>primUtf8Case:
(prim-def! 256 "characterUnicode" 0 5)  ; Character>>primUnicode:
(prim-def! 257 "stringUtf8Reverse" 0 5)  ; String>>primUtf8Reverse
(prim-def! 258 "stringByteIndexOfCodePoint" 0 5)  ; String>>primByteIndexOfCodePoint:
(prim-def! 259 "stringCodePointAt" 0 5)  ; String>>primCodePointAt:
(prim-def! 260 "characterEq" 0 5)  ; Character>>=
(prim-def! 261 "stringCharStepBy" 0 5)  ; String>>primCharStep:by:
(prim-def! 262 "stringCommonPrefix" 0 5)  ; String>>primCommonPrefix:
(prim-def! 263 "stringCommonSuffix" 0 5)  ; String>>primCommonSuffix:
(prim-def! 264 "stringNewlinesFromTo" 0 5)  ; String>>primNewlinesFrom:to:
(prim-def! 265 "systemDictionaryGcStats" 0 2)  ; SystemDictionary>>primGcStats
(prim-def! 266 "systemDictionaryCompact" 0 2)  ; SystemDictionary>>compact
(prim-def! 267 "profilerStartCounts" 8 9)  ; Profiler class>>primStart:counts:
(prim-def! 268 "profilerStop" 8 9)  ; Profiler class>>primStop
(prim-def! 269 "profilerData" 8 9)  ; Profiler class>>primData
(prim-def! 270 "profilerIsRunning" 8 9)  ; Profiler class>>isRunning
(prim-def! 271 "screenBlitClip" 0 5)  ; Screen>>primBlit:x:y:clip:
(prim-def! 272 "vmWorldSpawn" 9 10)  ; VmWorld class>>primSpawn:
(prim-def! 273 "vmWorldSendBytes" 0 10)  ; VmWorld class>>primSend:bytes:
(prim-def! 274 "vmWorldReceive" 0 10)  ; VmWorld class>>primReceive:
(prim-def! 275 "vmWorldState" 0 10)  ; VmWorld class>>primState:
(prim-def! 276 "vmWorldKill" 0 10)  ; VmWorld class>>primKill:
(prim-def! 277 "vmWorldFailure" 0 10)  ; VmWorld class>>primFailure:
(prim-def! 278 "vmWorldBudget" 0 10)  ; VmWorld class>>primBudget:n:
(prim-def! 279 "vmWorldSeal" 9 10)  ; VmWorld class>>primSeal
(prim-def! 280 "vmWorldCompileRequest" 9 10)  ; VmWorld class>>primCompileRequest: (images de contrat 2)
(prim-def! 281 "vmWorldLispUsed" 0 10)  ; VmWorld class>>primLispUsed
(prim-def! 282 "vmWorldDie" 9 10)  ; VmWorld class>>primDie:
(prim-def! 283 "vmWorldBootSourcesSize" 9 10)  ; VmWorld class>>primBoot:sources:size:
(prim-def! 284 "wireEncode" 0 10)  ; Wire class>>encode:
(prim-def! 285 "wireDecode" 0 10)  ; Wire class>>decode:
(prim-def! 286 "weakRefNew" 0 10)  ; WeakRef class>>primNew:
(prim-def! 287 "weakRefGet" 0 10)  ; WeakRef class>>primGet:
(prim-def! 288 "weakRefFree" 0 10)  ; WeakRef class>>primFree:
(prim-def! 289 "weakRefFinalizer" 0 10)  ; WeakRef class>>primFinalizer:
(prim-def! 290 "weakRefClearedCount" 0 10)  ; WeakRef class>>clearedCount
(prim-def! 291 "vmWorldLinkWith" 9 10)  ; VmWorld class>>primLink:with:
(prim-def! 292 "debugSessionStopBlock" 0 10)  ; DebugSession class>>primStopBlock:
(prim-def! 293 "debugSessionStepContextFloor" 0 10)  ; DebugSession class>>primStep:context:floor:flags:
(prim-def! 294 "debugSessionRunToMethodFloor" 0 10)  ; DebugSession class>>primRunTo:method:floor:
(prim-def! 295 "debugSessionStopContext" 0 10)  ; DebugSession class>>primStopContext
(prim-def! 296 "debugSessionStepOff" 0 10)  ; DebugSession class>>primStepOff
(prim-def! 297 "arrayAllStringsMax" 0 10)  ; Array>>primAllStringsMax:
(prim-def! 298 "arrayBecome" 5 4)  ; Array>>primBecome:
(prim-def! 299 "systemOrganizerTakeLoaded" 0 4)  ; SystemOrganizer class>>primTakeLoaded
(prim-def! 300 "vmWorldVmOpArgs" 9 10)  ; VmWorld class>>primVmOp:args:
(prim-def! 301 "compiledMethodVerifyIn" 0 4)  ; CompiledMethod>>primVerifyIn:
(prim-def! 302 "objectIsReadOnlyObject" 0 4)  ; Object>>isReadOnlyObject
(prim-def! 303 "structureMirrorSystem" 10 4)  ; StructureMirror class>>primSystem
(prim-def! 304 "structureMirrorAttenuateTo" 10 4)  ; StructureMirror>>attenuateTo:
(prim-def! 305 "structureMirrorRevoke" 10 4)  ; StructureMirror>>revoke
(prim-def! 306 "structureMirrorAllows" 3 4)  ; StructureMirror>>allows:
(prim-def! 307 "structureMirrorUnsafeAtOfPut" 10 4)  ; StructureMirror>>unsafeAt:of:put:
(prim-def! 308 "structureMirrorUnsafeWriteCount" 10 4)  ; StructureMirror class>>unsafeWriteCount
(prim-def! 309 "processSetVat" 0 3)  ; Process>>primSetVat:
(prim-def! 310 "vatSymbolsImports" 0 4)  ; VatSymbols class>>imports:
(prim-def! 311 "vatSymbolsIntern" 0 4)  ; VatSymbols>>intern:
(prim-def! 312 "vatSetSymbols" 0 4)  ; Vat>>primSetSymbols:
(prim-def! 313 "symbolGlobalNamed" 0 4)  ; Symbol class>>globalNamed:
(prim-def! 314 "behaviorPrivateSubclassMirror" 0 4)  ; Behavior>>primPrivateSubclass:mirror:
(prim-def! 315 "processAllocBudget" 0 3)  ; Process>>primAllocBudget:
(prim-def! 316 "processAllocatedBytes" 0 3)  ; Process>>allocatedBytes
(prim-def! 317 "vatRetained" 10 4)  ; Vat class>>primRetained:
(prim-def! 318 "vatDenialLog" 0 4)  ; Vat class>>primDenialLog:
(prim-def! 319 "capabilitySystem" 0 4)  ; Capability class>>primSystem
(prim-def! 320 "floatAdd" 0 11)  ; Float>>+
(prim-def! 321 "floatSub" 0 11)  ; Float>>-
(prim-def! 322 "floatMul" 0 11)  ; Float>>*
(prim-def! 323 "floatDiv" 0 11)  ; Float>>/
(prim-def! 324 "floatLt" 0 11)  ; Float>><
(prim-def! 325 "floatGt" 0 11)  ; Float>>>
(prim-def! 326 "floatLe" 0 11)  ; Float>><=
(prim-def! 327 "floatGe" 0 11)  ; Float>>>=
(prim-def! 328 "floatEq" 0 11)  ; Float>>=
(prim-def! 329 "floatNe" 0 11)  ; Float>>~=
(prim-def! 330 "floatTruncated" 0 11)  ; Float>>truncated
(prim-def! 331 "integerAsFloat" 0 11)  ; Integer>>asFloat
(prim-def! 332 "floatPrintString" 0 11)  ; Float>>primPrintString
(prim-def! 333 "floatMath" 0 11)  ; Float>>primMath:
(prim-def! 334 "floatReadFrom" 0 11)  ; Float class>>readFrom:
(prim-def! 335 "floatBinWith" 0 11)  ; Float>>primBin:with:
(prim-def! 336 "floatHash" 0 11)  ; Float>>hash
(prim-def! 337 "integerDigitAddNegative" 0 11)  ; Integer>>primDigitAdd:negative:
(prim-def! 338 "integerDigitSubtractNegative" 0 11)  ; Integer>>primDigitSubtract:negative:
(prim-def! 339 "integerDigitMultiplyNegative" 0 11)  ; Integer>>primDigitMultiply:negative:
(prim-def! 340 "integerDigitDivideNegative" 0 11)  ; Integer>>primDigitDivide:negative:
(prim-def! 341 "integerDigitCompare" 0 11)  ; Integer>>primDigitCompare:
(prim-def! 342 "capabilityAttenuate" 0 4)  ; Capability>>primAttenuate:
(prim-def! 343 "capabilityRevoke" 0 4)  ; Capability>>revoke
(prim-def! 344 "capabilityMask" 0 4)  ; Capability>>primMask
(prim-def! 345 "capabilityGrant" 0 4)  ; Capability>>grant:
(prim-def! 346 "compiledMethodMarkVatCode" 0 4)  ; CompiledMethod>>primMarkVatCode
(prim-def! 347 "compiledMethodIsVatCode" 0 4)  ; CompiledMethod>>isVatCode
(prim-def! 348 "capabilityGranted" 0 4)  ; Capability class>>primGranted:
(prim-def! 349 "systemDictionaryGcStep" 0 2)  ; SystemDictionary>>primGcStep:
(prim-def! 350 "primitiveInfo" 0 4)  ; Primitive class>>primInfo:
; ports de primitives (26-ports, plan des primitives distantes, étape 2)
(prim-def! 351 "portCellDispatch" 0 4)  ; PortCell>>dispatch: (échoue toujours : repère du port qui répond)
(prim-def! 352 "portCellPush" 0 4)  ; PortCell class>>primPush:on:
(prim-def! 353 "portCellPop" 0 4)  ; PortCell class>>primPop:
(prim-def! 354 "portCellCurrent" 0 4)  ; PortCell class>>primCurrent
; profil des envois du JIT des méthodes (31-stjit, épique du JIT adaptatif) : genre 8, il désigne
; les classes vues par le code d'autres domaines
(prim-def! 355 "compiledMethodSendProfile" 8 4)  ; CompiledMethod>>sendProfile
; méthodes optimisées (32-optimized, épique du JIT adaptatif)
(prim-def! 356 "structureMirrorLinkOptimized" 10 4)  ; StructureMirror>>linkOptimized:for:dependencies:
(prim-def! 357 "compiledMethodOptimizedVersion" 3 4)
(prim-def! 358 "structureMirrorDeoptimize" 10 4)
(prim-def! 359 "structureMirrorOptimizerControl" 10 4)  ; CompiledMethod>>optimizedVersion
(prim-def! 360 "imageInstall" 10 4)  ; ImageLoader>>primInstall:roots:weak:source:
; mandataires (33-proxy, épique #259)
(prim-def! 361 "proxyNew" 0 4)  ; Proxy class>>primTarget:handler:
(prim-def! 362 "proxyTargetOf" 0 4)  ; ProxyHandler>>targetOf: (seulement ses propres mandataires)
(prim-def! 363 "proxyHandlerOf" 10 4)  ; Proxy class>>handlerOf:
; mots de 64 bits dans des octets (images : lecture et écriture des mots sans grand entier)
(prim-def! 364 "bytesWord64At" 0 2)  ; ArrayedCollection>>primWord64At:
(prim-def! 365 "bytesWord64AtPut" 0 2)  ; ArrayedCollection>>primWord64At:put:

; chemins rapides de SEND_ARITH : SmallInteger + - * < > <= >= = ~=, Object ==
(prim-fast! 1)
(prim-fast! 2)
(prim-fast! 3)
(prim-fast! 6)
(prim-fast! 7)
(prim-fast! 8)
(prim-fast! 9)
(prim-fast! 10)
(prim-fast! 11)
(prim-fast! 20)

; retirées à l'étape 7f de l'épique #299 (contrat 3) : oracles du compilateur Smalltalk (le
; compilateur du runtime ne sert plus qu'à l'étage 0 ; leur repli signale une erreur, comme avant
; pour un argument faux). Restent 241 (choix du compilateur) et 280 (demande compilée dans un enfant
; par le compilateur du runtime) que le noyau n'appelle plus : une image de contrat 2 s'en sert
; encore (repli de 241 : false, et ses do-its passeraient par une primitive refusée après le
; démarrage ; repli de 280 : « compilation impossible ») ; elles partiront avec le compilateur du
; runtime (étape 10)
(prim-retire! 232 "stScannerLispTokens")
(prim-retire! 236 "stParserLispDumpKindFlags")
(prim-retire! 239 "stCompilerLispCompileIn")
; contrat 5 (épique #299, étape 10h-4b-1) : sessions du débogueur Lisp (programme Lisp dans une VM
; imbriquée) retirées avec le langage ; le repli des méthodes d'une image d'avant signale une erreur
(prim-retire! 247 "lispLocalDebuggeeOpenNameHeap")
(prim-retire! 248 "lispLocalDebuggeeCommandText")
(prim-retire! 249 "lispLocalDebuggeeClose")
; contrat 6 (épique #299, étape 10h-4b-2) : compilation d'unités Lisp à chaud retirée avec le langage
; (Lisp evaluate:, load:named:, LispBrowser, extensions .lisp) ; le repli signale une erreur
(prim-retire! 246 "lispEnvironmentCompileNameLine")
