"Origines des any (épique #279, étape 0) : pour chaque paquet, la base de faits du paquet, puis
 la part des arguments et des variables d'instance sans déclaration qui valent any et pourquoi
 (TypeFacts>>anyOriginReport). Référence des étapes suivantes (inférence optimiste, types observés,
 usages). Paquets : PKGS=A,B,… (par défaut Agenda, Discussion, Tableur, Bureau-Composants) ;
 ANY_DETAIL=n : les n premières descriptions de chaque origine ; OPTIMISTIC=1 : aussi la base en
 mode proposition (étape 1 : ce qui n'est pas vu ne compte pas), seule puis avec les classes qui
 appellent le paquet si CALLERS=1 (TypeFacts class>>proposalsFor: ; long : 4 min pour Agenda). Lancer :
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
    (Fs getenv: 'OPTIMISTIC') = '1' ifTrue: [| g |
      t0 := Delay clock.
      g := TypeFacts package: p.
      g beOptimistic; run.
      ms := (Delay clock - t0) // 1000.
      Transcript showCr: '-- ' , p , ', mode proposition (faits : ' , ms printString , ' ms)'.
      Transcript show: g anyOriginReport.
      (Fs getenv: 'CALLERS') = '1' ifTrue: [
      t0 := Delay clock.
      g := TypeFacts proposalsFor: (TypecheckCommand classesOfPackage: p).
      g run.
      ms := (Delay clock - t0) // 1000.
      Transcript showCr: '-- ' , p , ', mode proposition avec les appelants (' , g callerCount printString , ' classes ; faits : ' , ms printString , ' ms)'.
      Transcript show: g anyOriginReport]].
    detail > 0 ifTrue: [| r |
      r := f anyOrigins at: 2.
      (r keys asArray sort; yourself) do: [:k |
        Transcript showCr: '  ' , k , ' :'.
        ((r at: k) first: (detail min: (r at: k) size)) do: [:d | Transcript showCr: '      ' , d]]]]
]
