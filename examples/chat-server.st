"Serveur de discussion sans interface : st examples/chat-server.st
 Réglages par variables d'environnement :
   ST_CHAT_DIR       répertoire (comptes, canaux, journal, certificat) — défaut ~/.st/chat-server
   ST_CHAT_HOST      adresse d'écoute — défaut 0.0.0.0
   ST_CHAT_PORT      port (0 : choisi par le système) — défaut 7443
   ST_CHAT_OPEN      1 : inscription libre (les clients créent leur compte)
   ST_CHAT_ACCOUNTS  comptes à créer s'ils n'existent pas : 'alice:motdepasse bob:autre'
   ST_CHAT_PLAIN     1 : sans TLS (réseau de confiance seulement)
   ST_CHAT_DB        1 : données dans une base objet (sous-répertoire db) au lieu des fichiers
 Au démarrage, le fichier ready du répertoire contient « port empreinte » ; l'empreinte du
 certificat est à donner aux utilisateurs (leur client la demande à la première connexion)."
Eval [
  | srv env accounts |
  env := [:k :default | | v | v := Fs getenv: k. (v isNil or: [v isEmpty]) ifTrue: [default] ifFalse: [v]].
  srv := ChatServer new.
  srv directory: (env value: 'ST_CHAT_DIR' value: '~/.st/chat-server');
    host: (env value: 'ST_CHAT_HOST' value: '0.0.0.0');
    port: (env value: 'ST_CHAT_PORT' value: '7443') asInteger;
    openRegistration: (env value: 'ST_CHAT_OPEN' value: '0') = '1';
    tls: (env value: 'ST_CHAT_PLAIN' value: '0') ~= '1';
    database: (env value: 'ST_CHAT_DB' value: '0') = '1'.
  accounts := (env value: 'ST_CHAT_ACCOUNTS' value: '') substrings.
  accounts do: [:a | | i |
    i := a indexOf: $:.
    (i > 1 and: [(srv accountNames includes: (a copyFrom: 1 to: i - 1)) not])
      ifTrue: [srv addAccount: (a copyFrom: 1 to: i - 1) password: (a copyFrom: i + 1 to: a size)]].
  srv start.
  srv run
]
