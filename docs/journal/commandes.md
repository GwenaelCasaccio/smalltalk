# Commandes externes `!…!` dans le shell

Plan du 2026-12-07 (7 étapes, 0 à 6), pas commencé ; révisé le même jour deux fois (lancement immédiat et échec qui lève ; réservé au shell). Il est issu d'une discussion avec l'utilisateur sur le « sucre de ligne de commande ». But : lancer un programme sans guillemets ni mots-clés, `!git status!`, `!ls -lh /tmp!`, `!cp @{src} @{dest}/backup/!`, **dans le shell seulement** (REPL et shell du bureau). **Smalltalk ne change pas** : méthodes, Workspace, fichiers `.st`, Browser et compilateurs ignorent cette syntaxe.

## Étape 0 : conception (décisions prises avec l'utilisateur)

### Pistes écartées
- **Deviner le mode** (une ligne qui ne compile pas est réécrite en commande) : implicite, et une faute de frappe pourrait lancer un programme. Beaucoup de lignes de shell sont d'ailleurs du Smalltalk syntaxiquement valide (`ls /tmp` = `ls / tmp`, `rm -rf x` = `rm - rf x`) ; seule la compilation échoue, sur les noms non déclarés.
- **`cmd ls -- '/tmp'`** (sélecteur binaire, sans changer la grammaire) : guère plus court que `run command: 'ls' args: #('/tmp')`. Restent les apostrophes autour de chaque argument, et `--` veut déjà dire « fin des options » en shell.
- **Un jeton dans les deux compilateurs** (à la PEP 701 de Python), même réservé au shell par une option de compilation : les deux compilateurs, la liste de sélecteurs en commun, `STL_COMPILER=smalltalk` et le fuzz du compilateur, pour une syntaxe que Smalltalk n'a pas. Une réécriture de la ligne suffit, puisque la syntaxe ne vit que dans le shell, qui a déjà ses propres outils (`ShellLineScanner`, complétion, coloration).
- **Lancement au besoin** (une commande qui ne démarre que quand on l'affiche ou lui envoie un message) : `!make!. !make install!.` ne tournerait jamais, et `x := !date!` tournerait en retard. C'est le pire piège pour un programme qui a un effet.

### Syntaxe (règle « bête et méchante »)
- `!` ouvre une commande, **le premier `!` non échappé la ferme**. `!` n'est pas un caractère d'opérateur Smalltalk (`binary-char?`, `st/60-lexer.lisp`) : hors chaînes, commentaires et `$!`, aucune ligne de Smalltalk valide n'en contient.
- **Interpolation `@{…}`** : un tableau Smalltalk `{…}` ordinaire, évalué dans le contexte de la ligne (variables de session, temporaires de la ligne), puis **étalé en arguments**. Chaque élément du tableau donne :
  - une chaîne ou un symbole : un argument ;
  - un nombre : son `printString` ;
  - un `FileEntry` : son chemin ;
  - une collection : ses éléments (un seul niveau) ;
  - tout autre objet : une erreur (pas de `displayString` implicite).

  Collé à du texte, `@{x}/backup/` prolonge le mot, et doit alors donner une seule valeur (« un seul mot attendu »). **Une valeur n'est jamais redécoupée ni développée** (pas de motif, pas de `~`) : pas d'injection, contrairement au `$var` du shell. C'est le modèle des t-strings (PEP 750), de zx et de Bun shell.
- **Échappements** : `\!`, `\@`, `\\`. Un `\` suivi d'autre chose reste un `\` (`!grep '\d+' f!` marche tel quel). Un `@` seul est littéral (`user@host`) ; seul `@{` est spécial. `{` et `}` seuls sont littéraux (`find -exec {} ;`, `awk '{print $1}'`). **Piège à documenter** : la syntaxe `@{` de git (`stash@{0}`, `HEAD@{1}`, `@{u}`) s'écrit `stash\@{0}`.
- **Apostrophes** : elles groupent des mots (`-m 'deux mots'`) et un mot entre apostrophes n'est pas développé. Elles ne protègent ni `!` ni `@{` (la règle reste bête).
- `|`, `>`, `&&`, `;` et `&` à l'intérieur de `!…!` sont des arguments comme les autres. Le `&` de fin de ligne, après la commande, garde son sens (arrière-plan).

### Sens
- **Toujours le programme externe**, cherché dans le PATH, lancé sans shell par l'op `EXEC` avec une liste d'arguments, dans le répertoire du processus Smalltalk. `ls` (commande du noyau, objets cliquables) et `!ls -lh!` (`/bin/ls`, texte) sont deux choses distinctes, et c'est voulu.
- `cd`, `export`, `source` ne sont pas des programmes. C'est normal : l'erreur peut suggérer la commande du noyau (« `cd` n'est pas un programme : `cd to: '..'` »).
- On enchaîne avec `==>` (`!git log --oneline! ==> grep: 'fix' ==> count`) ; le vrai shell reste `sh run:`.
- **Développement d'un mot nu (hors apostrophes, hors valeur)** :
  - `*`, `?` et `[…]` par `Glob`, relativement au répertoire du processus ;
  - `~` et `~/` en tête de mot par `HOME` du processus ;
  - un motif sans correspondance est une erreur (« aucun fichier pour *.tmp », comme zsh), et non un mot gardé tel quel comme dans bash : `!rm *.tmp!` ne doit pas recevoir `*.tmp` ;
  - pas de `$VAR` : on écrit `@{env at: 'HOME'}`.
- **Lancement immédiat** : une commande écrite est lancée tout de suite et rend son `ProcessResult`.
- **Échec = statut non nul → `CommandFailed`** (sous-classe de `RunError`, qui porte le `ProcessResult` ; message `make : statut 2` suivi des dernières lignes de la sortie). Les instructions suivantes de la ligne ne tournent pas : c'est le `set -e` et le `&&` du shell, par les exceptions et l'enchaînement des instructions (la « monade » proposée par l'utilisateur). Au shell, le bloc montre l'erreur et la sortie, sans débogueur (`ToolEval`). Avec `#debugErrors` (« Relancer dans le débogueur »), « Reprendre » continue avec le résultat en échec et « Recommencer » relance la commande. `run command:args:` garde son comportement (jamais d'erreur sur le statut).
- **Messages lus avant le lancement** : envoyés *directement* après `!…!`, ils sont reconnus par la réécriture, qui n'ajoute alors pas le lancement immédiat. La liste fixe vit dans la grammaire de la ligne :
  - `tty` : `!vim f! tty` (`EXEC_TTY`) ;
  - `stream` : `!tail -f x.log! stream ==> first: 10` (source de pipe ; statut du producteur vérifié à la fin du pipe, l'équivalent de `pipefail`) ;
  - `stdin: texte` ;
  - `env: {'CC' -> 'clang'}` (le `CC=clang make` du shell, par `EXEC_ENV` ; l'environnement de base est celui du processus) ;
  - `argv` : les mots, sans rien lancer ;
  - `succeeded` : un booléen, ne lève jamais (`!grep -q x f! succeeded ifTrue: […]`) ;
  - `result` : le `ProcessResult` quel que soit le statut (`diff`, `grep` sans correspondance, `test`) ;
  - `ifSucceeded: […]`, `ifFailed: […]` : combinateurs à blocs (l'argument d'un message est évalué avant l'envoi, d'où les blocs), qui ne lèvent pas.

  Ils se combinent sur un objet qui n'est pas encore lancé : `!make! env: {…}; succeeded` ou `(!make! env: {…}) succeeded`. Seul le premier compte pour la réécriture ; les suivants sont des messages ordinaires de `ExternalCommand`, qui rend `self` tant qu'elle n'est pas lancée.
- **Sortie au fil de l'eau** : `Fs exec:` ne recopie la sortie au fur et à mesure que si `#liveOutput` est posé, et seul le ShellTool le pose (`94-shelltool.st`). Le REPL doit aussi le poser pendant l'évaluation, sinon `!make!` reste muet jusqu'à la fin. Une sortie déjà affichée n'est pas répétée (`markEchoed`).
- **Limites** : la sortie gardée en mémoire est bornée (au-delà : erreur qui suggère `stream`) ; stderr reste fusionné avec la sortie (option `merge`), une variante séparée est notée comme limite.

### Partage du travail
- **Réécriture de la ligne, dans le shell seulement** : une `Grammar` `ShellLine` (`83-grammar.st`) lit la ligne entière. Les parties Smalltalk sont opaques ; elle n'y reconnaît que les chaînes, les commentaires, `$x` et les accolades, assez pour ne pas se tromper de `!`. Elle rend du Smalltalk ordinaire :
  - `!cp @{src} @{dest}/backup/! ==> count` → `(ExternalCommand parts: {'cp '. {src}. ' '. {dest}. '/backup/'}) run ==> count` ;
  - `!vim f! tty` → `(ExternalCommand parts: {'vim f'}) tty`, sans `run`.

  Le texte littéral devient une chaîne aux apostrophes doublées, échappements décodés ; le contenu de `@{…}` est recopié tel quel. Aucune injection possible.
- **Invariant** : une ligne sans `!` hors chaînes, commentaires et `$!` ressort **identique**. Le Smalltalk tapé au shell ne peut pas changer de sens.
- **Positions d'erreur** : la réécriture garde une table des positions produites vers les positions d'origine ; une erreur de compilation dans `@{…}` est montrée sur la ligne tapée.
- **Un seul point d'entrée**, `ShellSyntax expand: ligne` (→ texte à compiler et table, ou `ShellSyntaxError`), appelé par `Shell readInput` (REPL) et `Shell runInBackground:`, et par le ShellTool avant `ToolEval` (`94-shelltool.st:165` et `767`). L'historique, l'en-tête du bloc, « Modifier » et « Relancer » gardent la ligne tapée.
- **À l'exécution, une seconde `Grammar`**, `CommandWords`, sur **entrée structurée** : les caractères des morceaux, entrecoupés d'objets valeur. Elle s'occupe du découpage en mots, des apostrophes, du collage, et repère les mots nus à développer. L'analyse des morceaux littéraux est gardée par `ExternalCommand`. Les deux grammaires servent aussi à la complétion et à la coloration du shell, et se fuzzent seules.
- Ni les compilateurs, ni la VM, ni les JIT ne changent.

### Plateformes et bacs à sable
- **Page web** : pas de programmes. Erreur claire par une méthode de `Platform` (« pas de programmes externes dans le navigateur ») plutôt qu'un échec de `EXEC`.
- **Shell d'un conteneur, d'un vat léger ou d'un monde scellé** (WorldTool, sessions) : `EXEC` y est déjà refusé (`vat-deny`, `vmw-sealed-denied?`) ; vérifier que l'erreur est la bonne. `ExternalCommand` reste dans le noyau réduit (`OutlineSandbox kernelFiles`) si un shell peut y tourner, sinon la ligne réécrite donnerait « undefined variable ExternalCommand ».

### À vérifier avant l'étape 1
- Où passe la ligne entre la lecture et l'évaluation au REPL : `Shell readInput` → `st-repl!` (`bg-line?` sur `_in`, `85-repl.lisp`) → `runInBackground:`. La réécriture doit garder le `&` final et la ligne tapée pour l'affichage.
- `Shell isIncomplete:` compte les crochets et les apostrophes : `!echo it's!` ou `!echo {!` le feraient passer à tort en saisie sur plusieurs lignes. Il doit se fonder sur `ShellLine` (dans `!…!`, seuls `@{…}` et le `!` fermant comptent).
- Les variables de session et les temporaires de la ligne restent visibles dans `@{…}` après réécriture (même texte, même contexte de compilation).

## Étape 1 : grammaire de la ligne et réécriture
- `ShellLine` (sous-classe de `Grammar`) et `ShellSyntax expand:` : parties Smalltalk opaques, commandes `!…!`, échappements, `@{…}` (accolades imbriquées, chaînes et commentaires à l'intérieur), messages lus avant le lancement, table des positions. Erreurs (`ShellSyntaxError`) : « `!` fermant attendu », « `}` attendu ».
- `Shell isIncomplete:` fondé sur `ShellLine` : un `!` ou un `@{` non fermé passe en saisie sur plusieurs lignes.
- Tests SUnit purs (`tests/sunit/shellsyntax.st`) :
  - invariant d'identité (lignes du noyau et des tests sans `!`, `!` dans les chaînes, les commentaires et `$!`) ;
  - `\!` `\@` `\\`, `\` seul ;
  - `@{}` vide, `@{ {a. b} }`, `@{'a!'}`, `@{"!" x}` ;
  - plusieurs commandes sur une ligne, commande suivie de `==>`, d'une cascade, d'un des messages de la liste, de `&` ;
  - erreurs et positions rapportées sur la ligne tapée ; apostrophes et accolades déséquilibrées dans `!…!` (`it's`, `{`).

**Fait** (2026-12-07) : `st/kernel/95-shellcmd.st` (`ShellSyntaxError`, `ShellLineGrammar`, `ShellSyntax`), `Shell isIncomplete:` délègue à `ShellSyntax isIncomplete:` (le décompte des crochets s'applique au texte réécrit). Écarts au plan :
- la grammaire s'appelle `ShellLineGrammar` : `ShellLine` est déjà la ligne cliquable du shell (`96-shellactions.st`) ;
- pas de table des positions : les erreurs de compilation sont données par ligne, et la réécriture garde les sauts de ligne (le texte d'une commande sur plusieurs lignes reste dans sa chaîne littérale) ; les erreurs de `ShellSyntax` donnent la ligne de la ligne tapée ;
- une commande peut être imbriquée dans une interpolation (`!a @{!b!}!`).

Audit : 44 méthodes du système contiennent un `!` (chaînes, commentaires, `$!`), toutes ressortent identiques (test `testKernelSourcesAreUnchanged`). Coût (temps réel, CLI) : ces 62 Ko sont réécrits en 1,5 s, autant que `StParser parseMethod:` sur les mêmes sources (1,2 s), soit quelques millisecondes pour une ligne tapée ; une ligne sans `!` ne passe pas par la grammaire. Tests : `tests/sunit/shellsyntax.st`.

## Étape 2 : grammaire des mots
- `CommandWords` (sous-classe de `Grammar`, entrée structurée) : rend une liste de mots, chaque mot étant une suite de parties (texte nu, texte entre apostrophes, valeur). Erreurs : apostrophe non fermée, valeur de plusieurs éléments collée à un mot, valeur non convertible.
- Tests SUnit purs : blancs multiples, tabulations et sauts de ligne, mots vides `''`, apostrophes collées (`a'b c'd` = un mot), valeurs en tête, en fin et au milieu d'un mot, collections vides (aucun argument), `SmallInteger maxVal`, grands entiers, flottants.

**Fait** (2026-12-07) : `CommandWords` (grammaire totale sur entrée structurée), `CommandWord` (`arguments` : étalement ou collage ; `bareText` : seul cas développé ensuite), `CommandPart` (`bare`, `quoted`, `value`). Une interpolation entre apostrophes reste une valeur (`--name='@{x}'`), conformément à la règle bête ; une fraction devient `3/4` (pas son `printString` `(3/4)`). Tests : `tests/sunit/commandwords.st`.

## Étape 3 : `ExternalCommand`
- `parts:` (garde les morceaux), `argv` (développement par `Glob` et `~` au moment du lancement, dans le répertoire du processus), `run` (op `EXEC` avec la liste d'arguments ; statut non nul → `CommandFailed`, reprenable et recommençable), `succeeded`, `result`, `ifSucceeded:`, `ifFailed:`. Erreurs de lancement distinctes : programme introuvable (avec la suggestion pour `cd`, `export` et `source`), permission refusée, répertoire courant disparu ; plateforme web par `Platform`. Sortie bornée.
- Branchement de `ShellSyntax expand:` dans le REPL et le ShellTool ; le REPL pose `#liveOutput` pendant l'évaluation ; sortie déjà affichée non répétée.
- Tests sous `MemFs` (programmes simulés `echo`, `cat`, `printenv`, `true`, `false`) : motifs avec et sans correspondance, motif entre apostrophes non développé, valeur jamais développée (`@{'*'}`), `~`, répertoire du processus, statut non nul qui arrête les instructions suivantes de la ligne, `succeeded` et `result` qui ne lèvent pas, `ifSucceeded:`/`ifFailed:`, erreurs de lancement, sortie trop grande, refus dans un vat léger. `tests/shell.rs` : `!echo a b!` au REPL, ligne tapée dans l'historique et l'en-tête du bloc, sortie au fil de l'eau.

**Fait** (2026-12-07) :
- `ExternalCommand` (sous-classe de `Command`, `95-shellcmd.st`) : `parts:`, `words`, `argv`, `stdin:`, `env:` (avant le lancement, sinon `RunError`), `result` (une seule fois), `run` (= `value`), `succeeded`, `ifSucceeded:`, `ifFailed:` (bloc à zéro ou un argument, le `ProcessResult`), `printOn:` sans lancer (`!echo x!`). `CommandFailed` (sous-classe de `RunError`, reprenable, `result`) : message `false : statut 1` suivi des cinq dernières lignes de la sortie si elle n'a pas déjà été montrée ; avant de signaler, `run` oublie le lancement, si bien que recommencer le cadre dans le débogueur relance la commande.
- Développement : seulement un mot fait d'une seule partie nue ; `~` et `~/…` par `HOME` ; motif dans le dernier élément du chemin (limite de `Glob expand:`, qui ne montre les noms cachés qu'à un motif commençant par `.`), chemins triés ; aucun fichier → `RunError` « aucun fichier pour … ».
- Erreurs de lancement : `programme introuvable : x` (ENOENT et absent du PATH), `cd n'est pas un programme (commande d'un shell Unix) : cd to: '…'` (aussi `export`, `unset`, `source`, `alias`, `exit`), `permission refusée : x` ; `Platform>>runsPrograms` (faux pour `WebPlatform`) → « pas de programmes externes sur cette plateforme (web) ».
- Branchement : `ToolEval evaluateShell:for:live:` (réécrit puis évalue ; une commande non fermée est l'erreur de la ligne) pour les blocs du shell du bureau et ceux du REPL en arrière-plan ; `Shell readInput` rend le texte réécrit (`Shell expandTyped:`) et garde la ligne tapée (`Shell typed`), reprise par `recordResult:` et `runInBackground:` (l'historique a toujours eu la ligne tapée).
- Sortie au fil de l'eau : le REPL pose `#shellEcho` dans l'environnement de son processus, lu par `ExternalCommand>>echoing` avec `Fs echoing` (shell du bureau) ; une sortie déjà montrée n'est pas répétée (`markEchoed`, `isSilentResult`). `run line:` garde son comportement au REPL.
- Écarts au plan : **la sortie n'est pas bornée** (`Fs exec:` garde déjà toute la sortie du job ; la borner demande de changer `Job`, noté comme limite : `stream` pour une sortie illimitée) ; une apostrophe dans un argument s'écrit `@{'it''s'}` (la règle n'a pas d'échappement pour `'`), et `!echo it's!` est refusé au lancement (« apostrophe non fermée »), sans faire attendre une suite au REPL.
- Tests : `tests/sunit/externalcommand.st` (MemFs : lancement, interpolation, arrêt de la ligne, reprise, messages lus avant le lancement, motifs, répertoire du processus, `~`, erreurs, plate-forme web, `ToolEval`, shell du bureau), `tests/shell.rs` (`repl_runs_external_commands`, `repl_external_commands_continue_until_closed`, `repl_external_commands_run_in_the_background`).

## Étape 4 : variantes
- `tty` (`EXEC_TTY`), `stream` (source de pipe ; ajouter `run stream: prog args:`, qui ne prend aujourd'hui qu'une ligne ; statut du producteur vérifié à la fin du pipe), `stdin:`, `env:` (`EXEC_ENV` pour ce seul lancement), et leurs combinaisons. Une variante envoyée après le lancement est une erreur claire.
- Ctrl-C (job interruptible, comme `run`), `!make! &` en arrière-plan, résultat et échec dans les blocs du ShellTool, « Relancer dans le débogueur » (`#debugErrors` : « Reprendre », « Recommencer »).
- Tests : `tests/shell.rs` (REPL : `&`, interruption, arrêt à la première commande qui échoue), `tests/tui.rs` (shell du bureau : bloc, statut, ligne cliquable du `ProcessResult`, débogueur).

**Fait** (2026-12-07) : `tty` (`Fs execTty:`, `CommandFailed` si le statut n'est pas 0, `stdin:` refusé), `stream` (`Job launch:options:` puis `PipeStage`, entrée donnée puis fermée), tous deux refusés sur une commande déjà lancée (« commande déjà lancée : … ») ; combinaisons `env:` + `stdin:` + `result`/`run`/`succeeded`. Écart au plan : **pas de `pipefail`** pour `stream` : une étape qui s'arrête tôt (`first: 10`) arrête le programme, qui finit alors en échec (`tail -f` tué) ; vérifier le statut à la fin du pipe signalerait ces fins normales. Ctrl-C arrête une commande comme un `run` (job interruptible) et la ligne s'arrête. « Reprendre » est testé par `resume:` (la ligne continue avec le résultat en échec) ; « Recommencer » relance la commande parce que `run` oublie le lancement avant de signaler. Tests : `tests/sunit/externalcommand.st` (`testTty`, `testStream`, `testCombinations`), `tests/shell.rs` (`ctrl_c_interrupts_an_external_command`), `tests/tui.rs` (`the_desktop_shell_runs_external_commands` : sortie dans le bloc, ligne tapée en en-tête, échec ✗ sans débogueur).

## Étape 5 : outils du shell
- Coloration du shell (REPL et ShellTool ; `Highlighter`, prim 179 et `scanSlow:`, sans toucher la coloration du Workspace et du Browser) : la commande entière, les interpolations colorées comme du Smalltalk.
- `ShellCompleter` / `ShellLineScanner` : dans `!…!`, le premier mot est complété par les programmes du PATH, les suivants par les chemins sans apostrophes ; dans `@{…}`, complétion Smalltalk.
- Aide (`:help`, `run help`), Assistant.
- Tests : `tests/sunit/shellcomplete.st`, `tests/shell.rs`, `tests/tui.rs`.

**Fait** (2026-12-07) :
- `ShellLineGrammar` note les commandes et les interpolations (`![self open: …]`, `close:` : une construction ouverte n'est jamais défaite, la grammaire étant totale) ; `ShellSyntax spansOf:` (positions en octets, `#(genre début fin)`, constructions encore ouvertes jusqu'à la fin), `openAtEnd:` (la plus intérieure non fermée), `highlight:` (Smalltalk par `Highlighter`, commandes en cyan, leurs interpolations en Smalltalk).
- REPL : la ligne en cours (`LineEditor>>redraw`) et `:history` sont colorées par `ShellSyntax highlight:`.
- Complétion (`ShellCompleter>>shellCompletion:ifNone:`, commune au REPL et au shell du bureau) : dans une commande ouverte, premier mot = programmes du PATH (`programCompletion:start:stop:`), mots suivants = chemins sans apostrophes ; un chemin qui contient un blanc, `'`, `!`, `@` ou `\` est inséré en interpolation `@{'…'}` ; dans une interpolation, la complétion Smalltalk de son texte.
- Aide : `:help` (ligne « Programmes ») et `run help` (`!prog a b!`).
- Écart au plan : **pas de coloration dans le shell du bureau** : sa saisie (`LineInput`) n'a jamais été colorée (la coloration des `TextView` passe par la primitive 179 ligne par ligne) ; l'Assistant n'a pas d'entrée (`:help` suffit pour l'instant).
- Tests : `tests/sunit/shellsyntax.st` (`testSpans`, `testHighlight`), `tests/sunit/shellcomplete.st` (`testExternalCommands`), `tests/shell.rs` (`repl_colors_external_commands_and_completes_programs`).

## Étape 6 : documentation, fuzz
- Guide (section du shell dans `docs/`, avec la syntaxe, les échappements, le piège de git et les différences avec bash), entrée dans `shell.md` du journal, règle dans `AGENTS.md` (syntaxe réservée au shell ; `ShellSyntax expand:` seul point d'entrée).
- Cibles du fuzzer Smalltalk (`99-zfuzz.st`) pour `ShellLine` (invariant d'identité, positions dans les bornes, seule erreur possible `ShellSyntaxError`) et `CommandWords` ; non-régression dans `tests/sunit/fuzzregressions.st`.
- Variante `ST_JIT_THRESHOLD=1` des tests du shell ; `./bench/check.sh` inchangé (rien sur un chemin chronométré).

**Fait** (2026-12-07) :
- Guide [`docs/shell.md`](../shell.md) (règles, messages lus avant le lancement, pièges : `stash\@{0}`, `@{'it''s'}`, différences avec bash) ; entrée dans [shell.md](shell.md) du journal ; règle dans `AGENTS.md`.
- Cible `shell` de notre fuzzer (`tests/fuzz.rs`, `shell_smoke` en CI ; `./fuzz/run.sh shell`) : la réécriture ne lève que `ShellSyntaxError` et seulement sur une ligne incomplète, une ligne sans commande ressort identique, une ligne avec commande change, la réécriture est idempotente, les positions repérées sont dans la ligne, les mots d'une commande ne lèvent que `ShellSyntaxError`. Écart au plan : la cible est dans `tests/fuzz.rs` comme les autres (pas dans `99-zfuzz.st`, qui n'est que le pilote). Campagne de 120 s : aucun constat, donc pas de non-régression à ajouter.
- Variantes : suites `shell*`, `commandwords`, `externalcommand` sous `ST_JIT_THRESHOLD=1` et `STL_COMPILER=smalltalk`, `tests/shell.rs` sous `ST_JIT_THRESHOLD=1` ; `./bench/check.sh` sans régression.
