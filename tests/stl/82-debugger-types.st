"Débogueur et types : ligne d'analyse (doesNotUnderstand prévu par le vérificateur, ou non avec le
 type statique du receveur ; autre erreur : problèmes de la ligne) ; variables avec leur type statique
 et ⚠ si la valeur ne le respecte pas ; bulles de types dans le source du cadre"
Object subclass: DtP [
  | n |
  bad [ | t | t := 3. ^t foo ]
  untyped: x [ ^x bar ]
  typed: x [ <arg: #x type: 'Integer'> ^x zork ]
  divide [ ^1 / 0 ]
  inBlock [ ^#(1) collect: [:e | e frob] ]
]
Eval [
  | s d run dbg |
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  run := [:blk | | r | r := nil. blk on: Error do: [:ex |
    dbg := Debugger new setException: ex desktop: d.
    dbg open.
    r := dbg].
    r].
  dbg := run value: [DtP new bad].
  dbg analysis text displayNl.
  dbg varList labels do: [:l | l displayNl].
  dbg sourceView row: 0 col: 9.
  dbg sourceView toggleTypeTip.
  dbg sourceView tipText displayNl.
  d close: dbg window.
  dbg := run value: [DtP new untyped: 'texte'].
  dbg analysis text displayNl.
  d close: dbg window.
  "valeur qui ne respecte pas le type déclaré"
  dbg := run value: [DtP new typed: 'pas un entier'].
  dbg analysis text displayNl.
  dbg varList labels do: [:l | l displayNl].
  d close: dbg window.
  dbg := run value: [DtP new divide].
  dbg analysis text displayNl.
  d close: dbg window.
  dbg := run value: [DtP new inBlock].
  dbg analysis text displayNl.
  dbg varList labels do: [:l | l displayNl].
  d close: dbg window.
  "do-it"
  dbg := run value: [Compiler evaluate: '| q | q := 4. q blah'].
  dbg analysis text displayNl.
  d close: dbg window
]
