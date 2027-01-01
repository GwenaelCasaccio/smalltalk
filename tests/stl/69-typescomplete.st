"Complétion par type (Tab dans une vue de code) : messages compris par le type du receveur (variable,
 envoi, littéral, classe ; union : ceux de tous les membres), un candidat inséré jusqu'au premier
 mot-clé, plusieurs : préfixe commun et liste dans la bulle ; sans receveur : noms visibles ; receveur
 any : rien ; sans nom commencé, Tab indente"
Object subclass: TcP [
  | n |
  TcP class >> classTypes [ <ivar: #n type: 'Integer'> ]
  tcFirst [ ^1 ]
  tcSecond: x with: y [ ^x ]
  tcThird [ ^'a' ]
]
TcP subclass: TcPxClass [
]
Eval [
  | d s ws br typeTab |
  s := Screen width: 100 height: 26.
  d := Desktop on: s.
  ws := Workspace openIn: d.
  typeTab := [:view :text | view text: text. view row: view lines size - 1 col: view lines last size. view handleKey: Key tab.
    view text displayNl. view tipText isNil ifFalse: [view tipText displayNl. view hideTip]].
  "un seul candidat"
  typeTab value: ws editor value: 'tcObj := TcP new. tcObj tcSe'.
  "plusieurs : préfixe commun, bulle"
  typeTab value: ws editor value: 'tcObj := TcP new. tcObj tcF'.
  typeTab value: ws editor value: 'tcObj := TcP new. tcObj tc'.
  "envoi en receveur : type de son résultat"
  typeTab value: ws editor value: 'tcObj := TcP new. tcObj tcThird asUpp'.
  "littéral, classe"
  typeTab value: ws editor value: '3 isZe'.
  typeTab value: ws editor value: 'TcP ne'.
  "noms visibles (début d'instruction, argument)"
  typeTab value: ws editor value: '| tcLocal | tcLocal := 3. tcLo'.
  "Prefix TcP, not Tc: kernel classes such as TcpConnection also start with Tc (88-nettcp.st); the
   test is about a local (TcPx) and a class (TcPxClass) being listed and their common prefix inserted"
  typeTab value: ws editor value: 'TcPx := 1. TcP'.
  "receveur any : aucune complétion"
  typeTab value: ws editor value: 'zzUnknownVar fo'.
  "pas de nom commencé : Tab indente"
  typeTab value: ws editor value: 'x '.
  "dans le Browser (pragmas cachés : positions ramenées)"
  br := Browser openIn: d.
  br selectClass: TcP.
  br selList selectItem: #tcFirst.
  br source text: 'tcFirst [
  ^n isZe
]'.
  br source row: 1 col: 9.
  br source handleKey: Key tab.
  br source text displayNl
]
