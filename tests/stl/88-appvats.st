"Applications migrées dans des vats légers (plan des applications en vats légers, étape 4) :
 placements par défaut, vat pour du code de l'hôte (symboles de l'hôte, pas d'évaluation de texte),
 base objet lue dans un tel vat (become de la session par sa capacité), applications ouvertes sur
 un fichier ou un serveur : ce qu'on leur accorde"
Eval [
  | try v done r acc b d ed ag |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- placements' displayNl.
  ({TextEditor. WidgetGallery. DbTool. EvalHistoryTool. ChatTool. AgendaTool. Workspace. Browser. ShellTool. OutlineTool. TestRunnerTool}
    collect: [:c | c name , '=' , c placement]) printNl.
  {EvalHistoryTool vatFiles. ChatTool vatFiles} printNl.
  "un réglage par classe l'emporte, nil le retire"
  TextEditor placement: #host. TextEditor placement printNl.
  TextEditor placement: nil. TextEditor placement printNl.
  '--- vat pour du code de l''hôte' displayNl.
  v := Vat forHostCode: 'hôte'.
  {v isLight. v isForHostCode. v view. v symbols} printNl.
  (try value: [v evaluate: '3 + 4']) displayNl.
  done := Semaphore new.
  r := nil.
  (v newProcess: [r := {'meta' asSymbol == #meta. (try value: [Fs read: '/x'])}. done signal]) resume.
  done wait. r printNl.
  "(un vat léger ordinaire a sa table : le symbole est le sien)"
  [:lv | | p |
    p := lv newProcess: [r := ('zzunique' , 'sym') asSymbol == #zzuniquesym. done signal].
    p resume. done wait. r printNl. lv stop] value: (Vat light: 'v').
  '--- base objet lue dans le vat' displayNl.
  PlanBases path: '/reg/bases'.
  b := PlanBases current create: 'travail' in: '/plans/travail'.
  b add: (Outline title: 'Projet' do: [:x | x task: 'existante' do: [:y | y due: Date today]]).
  acc := FileAccess new. acc addRoot: '/plans' writable: true. acc addRoot: '/reg' writable: true.
  [:p | p environment at: #fileAccess put: acc. p resume] value: (v newProcess: [r := try value: [| t | t := PlanBases current named: 'travail'. {t name. (t outlineAt: 1) title. ((t outlineAt: 1) tasks collect: [:x | x title]) asArray}]. done signal]).
  done wait. r printNl.
  v stop.
  '--- ouvertes sur un fichier, un répertoire, un serveur' displayNl.
  Fs write: '/notes.txt' with: 'bonjour'.
  Fs mkdir: '/plansdir'.
  "(bureau arrêté : pas encore de processus ni de vat — isInVat faux ; l'accès est préparé avant,
   le test du bureau réel an_application_placed_in_a_vat les fait tourner)"
  d := Desktop on: (Screen width: 100 height: 30).
  ed := TextEditor openIn: d file: '/notes.txt'.
  {ed isInVat. ed appAccess roots. (ed appAccess isWritable: '/notes.txt'). (ed appAccess isWritable: '/autre.txt')} printNl.
  TextEditor grantedPaths printNl.
  TextEditor revokeAllPaths.
  ag := AgendaTool openIn: d directory: '/plansdir'.
  {ag isInVat. ag appAccess roots includes: '/plansdir'} printNl.
  "accorder demande une capacité #system (celle du dialogue, la racine de l'hôte)"
  (try value: [ed grantPath: '/etc' by: nil]) displayNl.
  (try value: [ed grantPath: '/etc' by: (Capability system attenuateTo: #output)]) displayNl.
  (ed appAccess roots includes: '/etc') printNl.
  d windows copy do: [:w | d forceClose: w]
]
