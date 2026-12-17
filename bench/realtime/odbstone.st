"Base objet serveur, étape 2 (#286) : un coordinateur des commits (DbStone) servi par un nœud TCP,
 pour les bancs bench/odbwriters.sh et bench/odblatency.sh (ODB_SERVER=1). $ODB_DIR : la base ;
 $ODB_PORT : le port (47600). Écrit $ODB_DIR.ready quand il écoute, puis tourne jusqu'à ce
 qu'on l'arrête."
Eval [
  | stone node |
  stone := DbStone on: (Fs getenv: 'ODB_DIR').
  node := Node named: 'stone'.
  node service: [:peer | stone serviceFor: peer].
  node listenOn: ((Fs getenv: 'ODB_PORT') ifNil: ['47600']) asNumber.
  "prêt : un fichier (la sortie standard redirigée n'est vidée qu'à la fin)"
  Fs write: (Fs getenv: 'ODB_DIR') , '.ready' with: 'prêt'.
  Semaphore new wait
]
