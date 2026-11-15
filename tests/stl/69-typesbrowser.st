"Browser : pragmas de typage cachés du source et réécrits à la compilation (après la ligne
 d'en-tête, ou juste après le [ d'une méthode sur une ligne) ; volet Types (Alt-Y) : résultat,
 arguments, temporaires avec type déclaré ou inféré ; typer depuis le volet (compilé tout de suite si
 le texte n'a pas changé) ; accepter les types inférés ; marques et bulles aux lignes du texte affiché ;
 « Montrer les pragmas de types »"
Object subclass: TbP [
  total: items [
    <arg: #items type: 'Array<Integer>'>
    <returns: 'Integer'>
    | sum |
    sum := 0.
    items do: [:e | sum := sum + e].
    ^sum
  ]
  plain [
    | t |
    t := 3.
    ^t printString
  ]
  one [ <returns: 'Integer'> ^1 ]
  other [ <primitive: 60> ^nil ]
]
Eval [
  | d s br src rows row show repl |
  show := [:x | x displayNl].
  repl := [:t :a :b | | i | i := t indexOfSubstring: a. (t copyFrom: 1 to: i - 1) , b , (t copyFrom: i + a size to: t size)].
  s := Screen width: 120 height: 34.
  d := Desktop on: s.
  br := Browser openIn: d.
  br selectClass: TbP.
  src := br source.
  "--- affichage sans pragmas"
  br selList selectItem: #total:.
  src text displayNl.
  br typeEdit annotations pragmaLines printNl.
  (br sourceToCompile: src text) displayNl.
  "--- volet Types"
  br showPane: #types.
  d draw.
  (br pane: #types) title displayNl.
  (br pane: #types) list labels do: show.
  "bulle depuis le texte affiché : le type déclaré, à la bonne ligne"
  src row: 2 col: 2.
  src toggleTypeTip.
  src tipText displayNl.
  src hideTip.
  "typer le temporaire depuis le volet : compilé tout de suite (texte inchangé)"
  row := (br pane: #types) list items detect: [:r | r isString not and: [r name = 'sum']].
  br setType: 'Integer' for: row.
  d message displayNl.
  (TbP sourceCodeAt: #total:) displayNl.
  src text displayNl.
  d draw.
  (br pane: #types) list labels do: show.
  "type invalide : refusé"
  br setType: 'Array<' for: row.
  d message displayNl.
  "--- accepter les types inférés"
  br selList selectItem: #plain.
  d draw.
  (br pane: #types) list labels do: show.
  br acceptInferredTypes.
  d message displayNl.
  (TbP sourceCodeAt: #plain) displayNl.
  src text displayNl.
  "--- méthode sur une ligne"
  br selList selectItem: #one.
  src text displayNl.
  src text: 'one [ ^1 + 1 ]'.
  br accept.
  (TbP sourceCodeAt: #one) displayNl.
  src text displayNl.
  "--- un problème : marqué à la ligne du texte affiché"
  br selList selectItem: #total:.
  src text: (repl value: src text value: '^sum' value: '^sum printString').
  br accept.
  d message displayNl.
  src problemRows asArray printNl.
  (src lines at: (src problemRows asArray first) + 1) displayNl.
  (TbP sourceCodeAt: #total:) displayNl.
  "texte modifié : le type est noté, compilé au Ctrl-S"
  src text: (repl value: src text value: '^sum printString' value: '^sum').
  d draw.
  row := (br pane: #types) list items detect: [:r | r isString not and: [r kind == #result]].
  br setType: 'Integer | nil' for: row.
  d message displayNl.
  br accept.
  (TbP sourceCodeAt: #total:) displayNl.
  "pragma qui n'est pas de typage : gardé dans le texte"
  br selList selectItem: #other.
  src text displayNl.
  "--- montrer les pragmas"
  br toggleTypePragmas.
  br selList selectItem: #total:.
  src text displayNl.
  br typeEdit printNl.
  br toggleTypePragmas.
  br selList selectItem: #total:.
  br typeEdit isNil printNl
]
