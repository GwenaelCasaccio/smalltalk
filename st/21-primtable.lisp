; Table des primitives (plan « sans globales, primitives explicites », étape 1).
;
; La seule déclaration d'une primitive : son numéro (celui que garde une CompiledMethod, stable :
; images, JIT, cache compilé), son nom (écrit dans le source : `<primitive: #fsSys>`, résolu par les
; deux compilateurs) et son genre d'autorité (0 : sans autorité ; 1 à 9 : genre de capacité qui la
; rend dans un vat léger, 25-capability ; 10 : jamais rendue). Le refus dans un vat (24-vatsym) lit la
; colonne des genres. Les signatures de types restent dans 84-typesprims.st : elles sont
; propres à chaque méthode (une primitive sert parfois plusieurs sélecteurs).
;
; Une primitive nouvelle : une ligne ici (numéro suivant libre, nom unique, genre), son code dans un
; groupe run-primK!, sa méthode `<primitive: #nom>` et sa signature dans 84-typesprims.st.
;
; Genres : 0 sans autorité, 1 sortie (Transcript), 2 globales, 3 compilation et structure, 4 autres
; processus, 5 tout le tas, 6 appels système, 7 terminal et interruptions, 8 Lisp et profileur,
; 9 conteneurs, 10 administration des vats et des miroirs (jamais rendue).

(define prim-table-size 512)
(define prim-names-tab 0)
(define prim-genres-tab 0)
(define prim-by-name 0)

(define (prim-table-init!)
  (set! prim-names-tab (xmalloc (* 8 prim-table-size)))
  (set! prim-genres-tab (xmalloc prim-table-size))
  (let ((i 0))
    (while (< i prim-table-size)
      (aset! prim-names-tab i 0)
      (aset! u8 prim-genres-tab i 0)
      (set! i (+ i 1))))
  (set! prim-by-name (hash-new 1)))

(define (prim-def! n name genre)
  (aset! prim-names-tab n name)
  (aset! u8 prim-genres-tab n genre)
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
(prim-def! 1 "smallIntegerAdd" 0)  ; SmallInteger>>+
(prim-def! 2 "smallIntegerSub" 0)  ; SmallInteger>>-
(prim-def! 3 "smallIntegerMul" 0)  ; SmallInteger>>*
(prim-def! 4 "smallIntegerFloorDiv" 0)  ; SmallInteger>>//
(prim-def! 5 "smallIntegerRem" 0)  ; SmallInteger>>\\
(prim-def! 6 "smallIntegerLt" 0)  ; SmallInteger>><
(prim-def! 7 "smallIntegerGt" 0)  ; SmallInteger>>>
(prim-def! 8 "smallIntegerLe" 0)  ; SmallInteger>><=
(prim-def! 9 "smallIntegerGe" 0)  ; SmallInteger>>>=
(prim-def! 10 "smallIntegerEq" 0)  ; SmallInteger>>=
(prim-def! 11 "smallIntegerNe" 0)  ; SmallInteger>>~=
(prim-def! 12 "smallIntegerBitAnd" 0)  ; SmallInteger>>bitAnd:
(prim-def! 13 "smallIntegerBitOr" 0)  ; SmallInteger>>bitOr:
(prim-def! 14 "smallIntegerBitXor" 0)  ; SmallInteger>>bitXor:
(prim-def! 15 "smallIntegerBitShift" 0)  ; SmallInteger>>bitShift:
(prim-def! 16 "smallIntegerQuo" 0)  ; SmallInteger>>quo:
(prim-def! 20 "objectIdentical" 0)  ; Object>>==
(prim-def! 21 "objectClass" 0)  ; Object>>class
(prim-def! 22 "objectBasicSize" 0)  ; Object>>basicSize
(prim-def! 23 "objectBasicAt" 0)  ; Object>>basicAt:
(prim-def! 24 "objectBasicAtPut" 0)  ; Object>>basicAt:put:
(prim-def! 27 "objectPerform" 0)  ; Object>>perform:
(prim-def! 28 "objectPerformWith" 0)  ; Object>>perform:with:
(prim-def! 29 "objectPerformWithWith" 0)  ; Object>>perform:with:with:
(prim-def! 30 "stringHash" 0)  ; String>>hash
(prim-def! 31 "stringEq" 0)  ; String>>=
(prim-def! 34 "stringAsSymbol" 0)  ; String>>asSymbol
(prim-def! 35 "symbolAsString" 0)  ; Symbol>>asString
(prim-def! 40 "classBasicNew" 0)  ; Class>>basicNew
(prim-def! 41 "classBasicNewSized" 0)  ; Class>>basicNew:
(prim-def! 50 "objectPutChar" 1)  ; Object>>primPutChar:
(prim-def! 51 "objectPrintInt" 1)  ; Object>>primPrintInt:
(prim-def! 52 "objectPutString" 1)  ; Object>>primPutString:
(prim-def! 60 "characterValue" 0)  ; Character class>>value:
(prim-def! 71 "classSuperclass" 0)  ; Class>>superclass
(prim-def! 72 "className" 0)  ; Class>>name
(prim-def! 73 "metaclassSoleInstance" 0)  ; Metaclass>>soleInstance
(prim-def! 74 "behaviorSubclassMirror" 3)  ; Behavior>>primSubclass:mirror:
(prim-def! 75 "classCanUnderstand" 0)  ; Class>>canUnderstand:
(prim-def! 77 "behaviorAddInstVarNamesMirror" 3)  ; Behavior>>primAddInstVarNames:mirror:
(prim-def! 80 "systemDictionaryAtPut" 2)  ; SystemDictionary>>at:put:
(prim-def! 81 "systemDictionaryAt" 2)  ; SystemDictionary>>at:
(prim-def! 82 "systemDictionaryIncludesKey" 2)  ; SystemDictionary>>includesKey:
(prim-def! 90 "objectError" 0)  ; Object>>primError:
(prim-def! 91 "objectDnu" 0)  ; Object>>primDnu:
(prim-def! 92 "objectBacktrace" 0)  ; Object>>primBacktrace
(prim-def! 93 "systemDictionaryGcAtOnce" 0)  ; SystemDictionary>>gcAtOnce
(prim-def! 95 "objectShallowCopy" 0)  ; Object>>shallowCopy
(prim-def! 96 "largePositiveIntegerBytesFromToWith" 0)  ; LargePositiveInteger>>primBytesFrom:to:with:startingAt:
(prim-def! 97 "objectIdentityHash" 0)  ; Object>>identityHash, ProxyHandler>>identityHashOf:
(prim-def! 100 "blockValue0" 0)  ; BlockClosure>>value
(prim-def! 101 "blockValue1" 0)  ; BlockClosure>>value:
(prim-def! 102 "blockValue2" 0)  ; BlockClosure>>value:value:
(prim-def! 103 "blockValue3" 0)  ; BlockClosure>>value:value:value:
(prim-def! 104 "blockValue4" 0)  ; BlockClosure>>value:value:value:value:
(prim-def! 110 "blockClosureNewProcess" 0)  ; BlockClosure>>primNewProcess
(prim-def! 111 "processResume" 0)  ; Process>>resume
(prim-def! 112 "processSuspend" 0)  ; Process>>suspend
(prim-def! 113 "processTerminate" 0)  ; Process>>primTerminate
(prim-def! 115 "processPriority" 0)  ; Process>>priority:
(prim-def! 116 "processSchedulerYield" 0)  ; ProcessScheduler>>yield
(prim-def! 117 "processSchedulerActiveProcess" 0)  ; ProcessScheduler>>activeProcess
(prim-def! 118 "semaphoreSignal" 0)  ; Semaphore>>signal
(prim-def! 119 "semaphoreWait" 0)  ; Semaphore>>wait
(prim-def! 120 "blockClosureOnDoHandler" 0)  ; BlockClosure>>onDo:handler:
(prim-def! 122 "contextUnwindValue" 0)  ; Context>>primUnwindValue:
(prim-def! 123 "blockClosureEnsure" 0)  ; BlockClosure>>ensure:
(prim-def! 124 "blockClosureIfCurtailed" 0)  ; BlockClosure>>ifCurtailed:
(prim-def! 125 "objectContext" 0)  ; Object>>primContext
(prim-def! 126 "contextReturnValue" 0)  ; Context>>primReturnValue:
(prim-def! 130 "terminalReadEvent" 7)  ; Terminal class>>primReadEvent
(prim-def! 131 "terminalFlush" 7)  ; Terminal class>>flush
(prim-def! 132 "terminalSizeCode" 7)  ; Terminal class>>sizeCode
(prim-def! 133 "systemDictionaryGlobalNames" 2)  ; SystemDictionary>>globalNames
(prim-def! 134 "fsSys" 6)  ; Fs class>>primSys:a:b:
(prim-def! 135 "fsFetch" 0)  ; Fs class>>primFetch
(prim-def! 136 "objectFail" 0)  ; Object>>primFail:
(prim-def! 140 "compilerCompileFor" 0)  ; Compiler class>>primCompile:for:
(prim-def! 141 "compiledMethodValueWithReceiver" 0)  ; CompiledMethod>>valueWithReceiver:
(prim-def! 142 "behaviorRemoveSelectorMirror" 3)  ; Behavior>>primRemoveSelector:mirror:
(prim-def! 143 "behaviorCompileMirror" 3)  ; Behavior>>primCompile:mirror:
(prim-def! 144 "objectInstVarAt" 0)  ; Object>>instVarAt:
(prim-def! 145 "objectInstVarAtPut" 0)  ; Object>>instVarAt:put:
(prim-def! 146 "objectInstSize" 0)  ; Object>>instSize
(prim-def! 148 "systemDictionaryAllClasses" 2)  ; SystemDictionary>>primAllClasses
(prim-def! 149 "systemDictionaryClassGeneration" 2)  ; SystemDictionary>>classGeneration
(prim-def! 150 "arrayFromToPut" 0)  ; Array>>primFrom:to:put:
(prim-def! 151 "screenTextAttrClip" 0)  ; Screen>>primText:x:y:attr:clip:max:pad:
(prim-def! 152 "screenRender" 0)  ; Screen>>primRender
(prim-def! 153 "screenFillValue" 0)  ; Screen>>primFill:value:
(prim-def! 154 "screenLinesFromWidth" 0)  ; Screen>>primLines:from:x:y:width:height:attr:mark:markAttr:clip:skip:ellipsis:
(prim-def! 155 "stringColumnsUpTo" 0)  ; String>>primColumnsUpTo:
(prim-def! 156 "stringByteIndexOfColumn" 0)  ; String>>primByteIndexOfColumn:
(prim-def! 157 "stringCompare" 0)  ; String>>primCompare:
(prim-def! 158 "systemDictionaryInterruptEnable" 7)  ; SystemDictionary>>primInterrupt:enable:
(prim-def! 159 "objectAtomicMask" 0)  ; Object>>primAtomicMask:
(prim-def! 160 "systemDictionaryInterruptKey" 7)  ; SystemDictionary>>primInterruptKey:
(prim-def! 161 "systemDictionaryRaise" 7)  ; SystemDictionary>>primRaise:
(prim-def! 162 "userInterruptInterrupted" 7)  ; UserInterrupt>>primInterrupted
(prim-def! 163 "systemExitQuit" 7)  ; SystemExit>>primQuit
(prim-def! 164 "processSchedulerTimeSlice" 7)  ; ProcessScheduler>>timeSlice:
(prim-def! 165 "processSchedulerIdle" 7)  ; ProcessScheduler>>primIdle
(prim-def! 166 "delaySchedule" 0)  ; Delay class>>primSchedule:
(prim-def! 167 "delayClock" 0)  ; Delay class>>clock
(prim-def! 168 "processPrepareTermination" 0)  ; Process>>primPrepareTermination
(prim-def! 169 "fsSysDir" 6)  ; Fs class>>primSys:a:b:dir:
(prim-def! 170 "stringNormalizePath" 0)  ; String>>primNormalizePath
(prim-def! 171 "processInject" 4)  ; Process>>primInject:
(prim-def! 172 "terminalInputReady" 0)  ; Terminal class>>primInputReady
(prim-def! 173 "terminalWaitInput" 7)  ; Terminal class>>primWaitInput:
(prim-def! 174 "processSchedulerMainProcess" 0)  ; ProcessScheduler>>mainProcess
(prim-def! 175 "terminalWakeInput" 7)  ; Terminal class>>primWakeInput
(prim-def! 176 "contextRestart" 4)  ; Context>>primRestart:
(prim-def! 177 "fsSysDirEnv" 6)  ; Fs class>>primSys:a:b:dir:env:
(prim-def! 178 "stringIndexOfSubstringStartingAt" 0)  ; String>>indexOfSubstring:startingAt:
(prim-def! 179 "highlighterScanState" 0)  ; Highlighter class>>primScan:state:
(prim-def! 180 "screenRecolorLineAttrs" 0)  ; Screen>>primRecolor:line:attrs:x:y:skip:width:clip:
(prim-def! 181 "modelEnvironmentParse" 0)  ; ModelEnvironment class>>primParse:
(prim-def! 182 "modelEnvironmentParseMethod" 0)  ; ModelEnvironment class>>primParseMethod:
(prim-def! 183 "modelClassMirrorCheckIvarsClassVars" 0)  ; ModelClassMirror class>>primCheck:ivars:classVars:globals:
(prim-def! 184 "behaviorOwnMethodAt" 0)  ; Behavior>>ownMethodAt:
(prim-def! 185 "behaviorClassVariablesMirror" 3)  ; Behavior>>primClassVariables:mirror:
(prim-def! 186 "behaviorReshapeMirror" 3)  ; Behavior class>>primReshape:mirror:
(prim-def! 187 "arrayBecomeForward" 5)  ; Array>>primBecomeForward:
(prim-def! 188 "systemDictionaryRemoveKeyMirror" 3)  ; SystemDictionary>>primRemoveKey:mirror:
(prim-def! 189 "heapWalkerWalkLimit" 5)  ; HeapWalker>>primWalk:limit:
(prim-def! 190 "processAllProcesses" 4)  ; Process class>>primAllProcesses
(prim-def! 200 "changesParseCommands" 0)  ; Changes class>>primParseCommands:
(prim-def! 205 "systemDictionaryLoadSourceMirror" 3)  ; SystemDictionary>>primLoadSource:mirror:
(prim-def! 207 "worldKernelSource" 0)  ; World class>>primKernelSource:
(prim-def! 208 "worldKernelNames" 0)  ; World class>>primKernelNames
(prim-def! 209 "systemDictionaryIsInContainer" 0)  ; SystemDictionary>>isInContainer
(prim-def! 210 "systemDictionaryLispMemory" 0)  ; SystemDictionary>>lispMemory
(prim-def! 211 "worldBootTemplateWanted" 0)  ; World class>>bootTemplateWanted
(prim-def! 212 "stringIndexOfSubstringIgnoringCase" 0)  ; String>>indexOfSubstringIgnoringCase:
(prim-def! 213 "objectDbWatch" 0)  ; Object>>primDbWatch:
(prim-def! 214 "objectDbIsWatched" 0)  ; Object>>dbIsWatched
(prim-def! 215 "objectDBTakeDirty" 0)  ; ObjectDB class>>primTakeDirty
(prim-def! 216 "objectDBDirtyCapacity" 0)  ; ObjectDB class>>primDirtyCapacity:
(prim-def! 217 "objectDBDirtyRaise" 0)  ; ObjectDB class>>primDirtyRaise:
(prim-def! 218 "stringHexToBytes" 0)  ; String>>hexToBytes
(prim-def! 219 "dbCodecFillBytesAt" 5)  ; DbCodec>>primFill:bytes:at:size:slots:format:empty:
(prim-def! 220 "dbCodecRefsOfSlotsFormat" 0)  ; DbCodec>>primRefsOf:slots:format:empty:
(prim-def! 221 "dbCodecEncodeIdSlots" 0)  ; DbCodec>>primEncode:id:slots:format:oids:empty:
(prim-def! 222 "dbCodecRefsInAtFields" 0)  ; DbCodec>>primRefsIn:at:fields:size:format:
(prim-def! 223 "integerPrintString" 0)  ; Integer>>printString:
(prim-def! 224 "arrayBSearchCountInner" 0)  ; Array>>primBSearch:count:inner:
(prim-def! 225 "integerReadFromRadix" 0)  ; Integer class>>readFrom:radix:
(prim-def! 226 "objectInstVarAtCompareAndSwapWith" 0)  ; Object>>instVarAt:compareAndSwap:with:
(prim-def! 227 "objectBasicAtCompareAndSwapWith" 0)  ; Object>>basicAt:compareAndSwap:with:
(prim-def! 228 "objectInstVarAtSwap" 0)  ; Object>>instVarAt:swap:
(prim-def! 229 "objectBasicAtSwap" 0)  ; Object>>basicAt:swap:
(prim-def! 230 "objectInstVarAtFetchAdd" 0)  ; Object>>instVarAt:fetchAdd:
(prim-def! 231 "objectBasicAtFetchAdd" 0)  ; Object>>basicAt:fetchAdd:
(prim-def! 233 "stringSpanMaskFrom" 0)  ; String>>primSpan:mask:from:to:
(prim-def! 234 "stringCountFromTo" 0)  ; String>>primCount:from:to:
(prim-def! 235 "stringSymbolFromTo" 0)  ; String>>primSymbolFrom:to:
(prim-def! 237 "stCompilerGlobalAtCreate" 0)  ; StCompiler class>>primGlobalAt:create:
(prim-def! 238 "behaviorInstallSelectorMirror" 3)  ; Behavior>>primInstall:selector:mirror:
(prim-def! 240 "stLoaderLoadErrorMessage" 0)  ; StLoader class>>primLoadError:message:
(prim-def! 241 "compilerUseSmalltalk" 0)  ; Compiler class>>primUseSmalltalk: (images de contrat 2)
(prim-def! 242 "compiledMethodRunWithReceiver" 3)  ; CompiledMethod>>primRunWithReceiver:
(prim-def! 243 "stLoaderQuitting" 0)  ; StLoader class>>primQuitting
(prim-def! 244 "compilerSourceLimit" 0)  ; Compiler class>>primSourceLimit
(prim-def! 245 "lispEnvironmentQueryWith" 8)  ; LispEnvironment class>>primQuery:with:
(prim-def! 246 "lispEnvironmentCompileNameLine" 8)  ; LispEnvironment class>>primCompile:name:line:
(prim-def! 247 "lispLocalDebuggeeOpenNameHeap" 8)  ; LispLocalDebuggee class>>primOpen:name:heap:stack:
(prim-def! 248 "lispLocalDebuggeeCommandText" 8)  ; LispLocalDebuggee class>>primCommand:text:
(prim-def! 249 "lispLocalDebuggeeClose" 8)  ; LispLocalDebuggee class>>primClose:
(prim-def! 250 "stringSplitNul" 0)  ; String>>primSplitNul
(prim-def! 251 "stringStatFieldsAtNamed" 0)  ; String>>primStatFieldsAt:named:
(prim-def! 252 "stringUtf8Info" 0)  ; String>>primUtf8Info:
(prim-def! 253 "stringCodePoints" 0)  ; String>>primCodePoints
(prim-def! 254 "stringFromCodePoints" 0)  ; String class>>primFromCodePoints:
(prim-def! 255 "stringUtf8Case" 0)  ; String>>primUtf8Case:
(prim-def! 256 "characterUnicode" 0)  ; Character>>primUnicode:
(prim-def! 257 "stringUtf8Reverse" 0)  ; String>>primUtf8Reverse
(prim-def! 258 "stringByteIndexOfCodePoint" 0)  ; String>>primByteIndexOfCodePoint:
(prim-def! 259 "stringCodePointAt" 0)  ; String>>primCodePointAt:
(prim-def! 260 "characterEq" 0)  ; Character>>=
(prim-def! 261 "stringCharStepBy" 0)  ; String>>primCharStep:by:
(prim-def! 262 "stringCommonPrefix" 0)  ; String>>primCommonPrefix:
(prim-def! 263 "stringCommonSuffix" 0)  ; String>>primCommonSuffix:
(prim-def! 264 "stringNewlinesFromTo" 0)  ; String>>primNewlinesFrom:to:
(prim-def! 265 "systemDictionaryGcStats" 0)  ; SystemDictionary>>primGcStats
(prim-def! 266 "systemDictionaryCompact" 0)  ; SystemDictionary>>compact
(prim-def! 267 "profilerStartCounts" 8)  ; Profiler class>>primStart:counts:
(prim-def! 268 "profilerStop" 8)  ; Profiler class>>primStop
(prim-def! 269 "profilerData" 8)  ; Profiler class>>primData
(prim-def! 270 "profilerIsRunning" 8)  ; Profiler class>>isRunning
(prim-def! 271 "screenBlitClip" 0)  ; Screen>>primBlit:x:y:clip:
(prim-def! 272 "vmWorldSpawn" 9)  ; VmWorld class>>primSpawn:
(prim-def! 273 "vmWorldSendBytes" 0)  ; VmWorld class>>primSend:bytes:
(prim-def! 274 "vmWorldReceive" 0)  ; VmWorld class>>primReceive:
(prim-def! 275 "vmWorldState" 0)  ; VmWorld class>>primState:
(prim-def! 276 "vmWorldKill" 0)  ; VmWorld class>>primKill:
(prim-def! 277 "vmWorldFailure" 0)  ; VmWorld class>>primFailure:
(prim-def! 278 "vmWorldBudget" 0)  ; VmWorld class>>primBudget:n:
(prim-def! 279 "vmWorldSeal" 9)  ; VmWorld class>>primSeal
(prim-def! 280 "vmWorldCompileRequest" 9)  ; VmWorld class>>primCompileRequest: (images de contrat 2)
(prim-def! 281 "vmWorldLispUsed" 0)  ; VmWorld class>>primLispUsed
(prim-def! 282 "vmWorldDie" 9)  ; VmWorld class>>primDie:
(prim-def! 283 "vmWorldBootSourcesSize" 9)  ; VmWorld class>>primBoot:sources:size:
(prim-def! 284 "wireEncode" 0)  ; Wire class>>encode:
(prim-def! 285 "wireDecode" 0)  ; Wire class>>decode:
(prim-def! 286 "weakRefNew" 0)  ; WeakRef class>>primNew:
(prim-def! 287 "weakRefGet" 0)  ; WeakRef class>>primGet:
(prim-def! 288 "weakRefFree" 0)  ; WeakRef class>>primFree:
(prim-def! 289 "weakRefFinalizer" 0)  ; WeakRef class>>primFinalizer:
(prim-def! 290 "weakRefClearedCount" 0)  ; WeakRef class>>clearedCount
(prim-def! 291 "vmWorldLinkWith" 9)  ; VmWorld class>>primLink:with:
(prim-def! 292 "debugSessionStopBlock" 0)  ; DebugSession class>>primStopBlock:
(prim-def! 293 "debugSessionStepContextFloor" 0)  ; DebugSession class>>primStep:context:floor:flags:
(prim-def! 294 "debugSessionRunToMethodFloor" 0)  ; DebugSession class>>primRunTo:method:floor:
(prim-def! 295 "debugSessionStopContext" 0)  ; DebugSession class>>primStopContext
(prim-def! 296 "debugSessionStepOff" 0)  ; DebugSession class>>primStepOff
(prim-def! 297 "arrayAllStringsMax" 0)  ; Array>>primAllStringsMax:
(prim-def! 298 "arrayBecome" 5)  ; Array>>primBecome:
(prim-def! 299 "systemOrganizerTakeLoaded" 0)  ; SystemOrganizer class>>primTakeLoaded
(prim-def! 300 "vmWorldVmOpArgs" 9)  ; VmWorld class>>primVmOp:args:
(prim-def! 301 "compiledMethodVerifyIn" 0)  ; CompiledMethod>>primVerifyIn:
(prim-def! 302 "objectIsReadOnlyObject" 0)  ; Object>>isReadOnlyObject
(prim-def! 303 "structureMirrorSystem" 10)  ; StructureMirror class>>primSystem
(prim-def! 304 "structureMirrorAttenuateTo" 10)  ; StructureMirror>>attenuateTo:
(prim-def! 305 "structureMirrorRevoke" 10)  ; StructureMirror>>revoke
(prim-def! 306 "structureMirrorAllows" 3)  ; StructureMirror>>allows:
(prim-def! 307 "structureMirrorUnsafeAtOfPut" 10)  ; StructureMirror>>unsafeAt:of:put:
(prim-def! 308 "structureMirrorUnsafeWriteCount" 10)  ; StructureMirror class>>unsafeWriteCount
(prim-def! 309 "processSetVat" 0)  ; Process>>primSetVat:
(prim-def! 310 "vatSymbolsImports" 0)  ; VatSymbols class>>imports:
(prim-def! 311 "vatSymbolsIntern" 0)  ; VatSymbols>>intern:
(prim-def! 312 "vatSetSymbols" 0)  ; Vat>>primSetSymbols:
(prim-def! 313 "symbolGlobalNamed" 0)  ; Symbol class>>globalNamed:
(prim-def! 314 "behaviorPrivateSubclassMirror" 0)  ; Behavior>>primPrivateSubclass:mirror:
(prim-def! 315 "processAllocBudget" 0)  ; Process>>primAllocBudget:
(prim-def! 316 "processAllocatedBytes" 0)  ; Process>>allocatedBytes
(prim-def! 317 "vatRetained" 10)  ; Vat class>>primRetained:
(prim-def! 318 "vatDenialLog" 0)  ; Vat class>>primDenialLog:
(prim-def! 319 "capabilitySystem" 0)  ; Capability class>>primSystem
(prim-def! 320 "floatAdd" 0)  ; Float>>+
(prim-def! 321 "floatSub" 0)  ; Float>>-
(prim-def! 322 "floatMul" 0)  ; Float>>*
(prim-def! 323 "floatDiv" 0)  ; Float>>/
(prim-def! 324 "floatLt" 0)  ; Float>><
(prim-def! 325 "floatGt" 0)  ; Float>>>
(prim-def! 326 "floatLe" 0)  ; Float>><=
(prim-def! 327 "floatGe" 0)  ; Float>>>=
(prim-def! 328 "floatEq" 0)  ; Float>>=
(prim-def! 329 "floatNe" 0)  ; Float>>~=
(prim-def! 330 "floatTruncated" 0)  ; Float>>truncated
(prim-def! 331 "integerAsFloat" 0)  ; Integer>>asFloat
(prim-def! 332 "floatPrintString" 0)  ; Float>>primPrintString
(prim-def! 333 "floatMath" 0)  ; Float>>primMath:
(prim-def! 334 "floatReadFrom" 0)  ; Float class>>readFrom:
(prim-def! 335 "floatBinWith" 0)  ; Float>>primBin:with:
(prim-def! 336 "floatHash" 0)  ; Float>>hash
(prim-def! 337 "integerDigitAddNegative" 0)  ; Integer>>primDigitAdd:negative:
(prim-def! 338 "integerDigitSubtractNegative" 0)  ; Integer>>primDigitSubtract:negative:
(prim-def! 339 "integerDigitMultiplyNegative" 0)  ; Integer>>primDigitMultiply:negative:
(prim-def! 340 "integerDigitDivideNegative" 0)  ; Integer>>primDigitDivide:negative:
(prim-def! 341 "integerDigitCompare" 0)  ; Integer>>primDigitCompare:
(prim-def! 342 "capabilityAttenuate" 0)  ; Capability>>primAttenuate:
(prim-def! 343 "capabilityRevoke" 0)  ; Capability>>revoke
(prim-def! 344 "capabilityMask" 0)  ; Capability>>primMask
(prim-def! 345 "capabilityGrant" 0)  ; Capability>>grant:
(prim-def! 346 "compiledMethodMarkVatCode" 0)  ; CompiledMethod>>primMarkVatCode
(prim-def! 347 "compiledMethodIsVatCode" 0)  ; CompiledMethod>>isVatCode
(prim-def! 348 "capabilityGranted" 0)  ; Capability class>>primGranted:
(prim-def! 349 "systemDictionaryGcStep" 0)  ; SystemDictionary>>primGcStep:
(prim-def! 350 "primitiveInfo" 0)  ; Primitive class>>primInfo:
; ports de primitives (26-ports, plan des primitives distantes, étape 2)
(prim-def! 351 "portCellDispatch" 0)  ; PortCell>>dispatch: (échoue toujours : repère du port qui répond)
(prim-def! 352 "portCellPush" 0)  ; PortCell class>>primPush:on:
(prim-def! 353 "portCellPop" 0)  ; PortCell class>>primPop:
(prim-def! 354 "portCellCurrent" 0)  ; PortCell class>>primCurrent
; profil des envois du JIT des méthodes (31-stjit, épique du JIT adaptatif) : genre 8, il désigne
; les classes vues par le code d'autres domaines
(prim-def! 355 "compiledMethodSendProfile" 8)  ; CompiledMethod>>sendProfile
; méthodes optimisées (32-optimized, épique du JIT adaptatif)
(prim-def! 356 "structureMirrorLinkOptimized" 10)  ; StructureMirror>>linkOptimized:for:dependencies:
(prim-def! 357 "compiledMethodOptimizedVersion" 3)
(prim-def! 358 "structureMirrorDeoptimize" 10)
(prim-def! 359 "structureMirrorOptimizerControl" 10)  ; CompiledMethod>>optimizedVersion
(prim-def! 360 "imageInstall" 10)  ; ImageLoader>>primInstall:roots:weak:source:
; mandataires (33-proxy, épique #259)
(prim-def! 361 "proxyNew" 0)  ; Proxy class>>primTarget:handler:
(prim-def! 362 "proxyTargetOf" 0)  ; ProxyHandler>>targetOf: (seulement ses propres mandataires)
(prim-def! 363 "proxyHandlerOf" 10)  ; Proxy class>>handlerOf:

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
