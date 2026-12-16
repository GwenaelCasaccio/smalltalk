"Origines des any (épique #279, étape 0) : pour chaque paquet, la base de faits du paquet, puis
 la part des arguments et des variables d'instance sans déclaration qui valent any et pourquoi
 (TypeFacts>>anyOriginReport). Référence des étapes suivantes (inférence optimiste, types observés,
 usages). Paquets : PKGS=A,B,… (par défaut Agenda, Discussion, Tableur, Bureau-Composants) ;
 ANY_DETAIL=n : les n premières descriptions de chaque origine. Lancer :
 ./target/release/st bench/realtime/anyorigins.st (temps réel ; n'écrit aucun fichier)."
Eval [
  | pkgs detail |
  pkgs := Fs getenv: 'PKGS'.
  pkgs := (pkgs isNil or: [pkgs isEmpty]) ifTrue: [#('Agenda' 'Discussion' 'Tableur' 'Bureau-Composants')] ifFalse: [(pkgs splitOn: $,) asArray].
  detail := (Fs getenv: 'ANY_DETAIL') ifNil: [0] ifNotNil: [:s | s isEmpty ifTrue: [0] ifFalse: [s asNumber]].
  pkgs do: [:p | | f t0 ms |
    t0 := Delay clock.
    f := TypeFacts package: p.
    f run.
    ms := (Delay clock - t0) // 1000.
    Transcript showCr: '== ' , p , ' (faits : ' , ms printString , ' ms)'.
    Transcript show: f anyOriginReport.
    detail > 0 ifTrue: [| r |
      r := f anyOrigins at: 2.
      (r keys asArray sort; yourself) do: [:k |
        Transcript showCr: '  ' , k , ' :'.
        ((r at: k) first: (detail min: (r at: k) size)) do: [:d | Transcript showCr: '      ' , d]]]]
]
