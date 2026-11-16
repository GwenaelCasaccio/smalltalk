"Applications du bureau : classe Application, registre, premier plan, actions et keymap de
 l'application (couche entre fenêtre et bureau), fin avec la dernière fenêtre, instance unique"
Application subclass: CounterApp [
  | count log |
  CounterApp class >> appName [ ^'Compteur' ]
  CounterApp class >> appDescription [ ^'compte les appuis' ]
  CounterApp class >> appCategory [ ^'Démo' ]
  CounterApp class >> defineActions: a [
    super defineActions: a.
    a name: #increment label: 'Incrémenter' do: [:app | app increment].
    (a name: #reset label: 'Remettre à zéro' do: [:app | app reset]) enabled: [:app | app count > 0]
  ]
  CounterApp class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-I' to: #increment.
    k bind: 'Ctrl-X r' to: #reset.
    "l'application l'emporte sur le bureau (F8 = fenêtre suivante)"
    k bind: 'F8' to: #increment
  ]
  start [
    super start.
    count := 0. log := OrderedCollection new.
    self open: (Label text: 'compteur') title: 'Compteur'
  ]
  count [ ^count ]
  log [ ^log ]
  increment [ count := count + 1 ]
  reset [ count := 0 ]
  activated [ log add: #activated ]
  deactivated [ log add: #deactivated ]
  stopped [ log add: #stopped ]
]
Application subclass: SoloApp [
  SoloApp class >> isSingleInstance [ ^true ]
  start [ super start. self open: (Label text: 'solo') title: 'Solo' ]
]
Eval [ | d app app2 other solo n |
  d := Desktop on: (Screen width: 80 height: 24).
  Application register: CounterApp.
  Application register: SoloApp.
  (Application descriptorNamed: 'Compteur') description printNl.
  (Application descriptorNamed: 'Compteur') category printNl.
  (Application descriptorNamed: 'Compteur') initial printNl.
  ((Desktop tools collect: [:a | a key]) includes: 'Compteur') printNl.
  "lancement : une instance, sa fenêtre, au premier plan"
  app := d launch: 'Compteur'.
  (app isKindOf: CounterApp) printNl.
  app mainWindow title printNl.
  (app mainWindow application == app) printNl.
  (d activeApplication == app) printNl.
  app log printNl.
  "raccourcis de l'application : Ctrl-I, séquence Ctrl-X r, F8 (masque celui du bureau)"
  d handleEvent: (Key withCtrl: $i value).
  d handleEvent: (Key function: 8).
  app count printNl.
  d handleEvent: (Key withCtrl: $x value).
  d handleEvent: $r value.
  app count printNl.
  "action inactive (count = 0) : la séquence est annoncée inactive"
  d handleEvent: (Key withCtrl: $x value).
  d handleEvent: $r value.
  d message printNl.
  "une fenêtre sans application : premier plan perdu (deactivated)"
  other := d open: (Label text: 'x') title: 'Autre'.
  d activeApplication printNl.
  app log printNl.
  "F8 n'est plus à l'application : fenêtre suivante (le bureau)"
  d handleEvent: (Key function: 8).
  d active title printNl.
  (d activeApplication == app) printNl.
  app log printNl.
  "deuxième instance : autre fenêtre, autre application"
  app2 := d launch: CounterApp.
  (app2 == app) printNl.
  d applications size printNl.
  "instance unique : relancer ramène l'existante"
  solo := d launch: 'SoloApp'.
  d activate: other.
  ((d launch: 'SoloApp') == solo) printNl.
  d active title printNl.
  "fermer la dernière fenêtre termine l'application"
  d close: app mainWindow.
  app isAppRunning printNl.
  app log last printNl.
  (d applications includes: app) printNl.
  "quitter l'application ferme toutes ses fenêtres"
  app2 open: (Label text: 'deux') title: 'Compteur 2'.
  n := d windows size.
  app2 requestQuit.
  (d windows size = (n - 2)) printNl.
  app2 isAppRunning printNl.
  "application inconnue"
  d launch: 'Nulle'.
  d message printNl.
  Application unregister: 'Compteur'. Application unregister: 'SoloApp' ]
