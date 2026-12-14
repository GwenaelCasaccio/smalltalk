| r ok |
CorpusGate signal.
CorpusDone wait.
r := CorpusAppTest run.
ok := r passed size = r outcomes size and: [CorpusResult = 42 and: [CorpusData log asArray = #(#ensured)]].
Transcript showCr: 'corpus: ' , r passed size printString , '/' , r outcomes size printString , ' tests, resumed ' , CorpusResult printString , ' ' , CorpusData log asArray printString.
Fs sys: 75 a: (ok ifTrue: ['0'] ifFalse: ['1']) b: ''.
true
