# Primitives, capacités et noms explicites

Ce guide décrit ce que le plan « sans globales, primitives explicites » ([journal](journal/explicite.md)) a rendu explicite, et comment s'en servir en écrivant du code du noyau, d'une application ou d'un vat.

## Primitives

- **Une primitive se déclare une fois**, dans `st/21-primtable.lisp` : numéro, nom unique, genre d'autorité (0 : calcul ou structure ; 1-9 : sortie, globales, compilation, processus, tas, système, terminal, runtime, conteneurs). Le source la désigne par son nom : `<primitive: #fsSys>`. Un numéro (`<primitive: 134>`) n'est plus accepté dans le noyau (`tests/explicit_ratchet.rs`) ; un numéro absent de la table est refusé par les deux compilateurs et à l'installation.
- **Qui peut l'écrire** : une primitive d'autorité ne s'installe qu'avec le miroir de structure racine (le compilateur de l'hôte, le chargeur) ; un vat ou une application qui compile sous un miroir atténué ne peut pas s'en donner une.
- **Lire la table** depuis le Smalltalk : `Primitive numberOf: #fsSys`, `Primitive nameOf: 134`, `Primitive genreNameOf: 134` (`#system`), `Primitive isFastPath: 1`, `Primitive all` ; `aCompiledMethod primitiveName`.
- **Primitives en objets** : `Primitive named: #fsSys` (ou `number: 134`) rend un objet (`number`, `name`, `genre`, `genreName`, `isAuthority`, `methods`, égal par numéro ; `Primitive declared`, `Primitive authority`). `p value: receveur withArguments: args` envoie le message de la méthode qui la porte pour ce receveur et ce nombre d'arguments : même résultat, même repli quand elle échoue, mêmes refus (vat, capacité) que l'appel direct ; `PrimitiveError` si le receveur ne la porte pas ou si une sous-classe en redéfinit le sélecteur sans elle. `p boundTo: aCapability` rend une `BoundPrimitive` : le droit d'appeler cette primitive-là seulement, sous `grant:` de la capacité, qui doit en permettre le genre à chaque appel (révoquée : refus ; genre 10 jamais lié). Aucune primitive de plus : tout passe par les méthodes existantes.
- **Ports de primitives** : `Primitive usePort: aPort during: [ … ]` confie au port les primitives d'autorité (genres 1 à 9) du processus et de ceux qu'il crée, même appelées directement : le runtime envoie au port `primitiveCall: aPrimitive receiver: r arguments: args` et sa réponse devient celle de la primitive ; `forward:receiver:arguments:` l'exécute (port d'en dessous, ou directement : le code d'un port qui répond ne lui revient pas). `aProcess imposePrimitivePort:` (processus neuf : il ne peut pas le retirer). Ports du noyau : `RecordingPort` (`Primitive record: [ … ]`), `StubPort` (`Primitive stub: #nom with: [:r :args | …] during: [ … ]`), `FilterPort` (noms ou genres permis, bloc de refus). Un port n'ajoute aucun droit (refus d'un vat, capacité, conteneur scellé restent) ; il ne doit pas rappeler, pendant qu'il répond, du code auquel il ne fait pas confiance.
- **Chemins rapides** : `==` pour tout receveur et `+ - * < > <= >= = ~=` sur deux SmallIntegers ne cherchent pas la méthode. Ces méthodes sont `<sealed>` : les redéfinir sans garder la primitive est refusé (« sealed method (fast path) ») au lieu d'être ignoré. `aCompiledMethod isSealed`.

## Capacités

Une primitive d'autorité appelée avec une `Capability` en **dernier argument** ne dépend que d'elle : le runtime vérifie que la capacité permet le genre et n'est pas révoquée, la retire et exécute la primitive ; sinon la primitive échoue et son repli la retrouve. Aucun test « qui suis-je ».

Les appels système passent tous par `Fs class>>primSys:…`, qui prend la capacité du processus, `Fs capability` :

```smalltalk
"tout ce que fait le bloc (et les processus qu'il crée) passe par cette capacité"
Fs useCapability: (Capability system attenuateTo: #output) during: [Fs read: '/etc/hosts'].
"→ FileError (EPERM) : la capacité ne permet pas #system"

"un double : tout objet qui répond à sys:a:b:dir:env: reçoit les appels, rien n'atteint le système"
Fs useCapability: monDouble during: [Fs read: '/etc/hosts'].
```

Sans capacité posée, c'est la racine de l'hôte ; un processus qui entre dans un vat léger ne l'emporte pas. Un `FileAccess` (accès d'un vat ou d'une application à certains répertoires) passe sa capacité en argument de la primitive.

## Unités du noyau

Chaque fichier de `st/kernel/` finit par la liste de ses noms libres :

```smalltalk
"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Capability Character …"
```

`tests/sunit/kernelunits.st` exige qu'elle soit exacte. Après avoir changé un fichier, le message du test donne les noms à ajouter ou à retirer ; `(KernelUnit named: '85-files.st') requiresComment` écrit le commentaire complet. `(KernelUnit named: …) provides`, `freeNames`.

## État commun et état par domaine

Une variable de classe modifiable est l'une de :
- une **constante** (valeur immuable, jamais réaffectée) ;
- un **`DomainLocal`** : une case par domaine (l'hôte, chaque vat léger), créée au premier usage ; `Cache value`, `Cache value: x`, `Cache ifAbsentPut: [...]` ;
- une variable **partagée déclarée** : `Foo class >> sharedVariables [ ^#(#Registre) ]`, placée **après** les déclarations de variables de classe du corps (une variable déclarée après une méthode deviendrait une globale).

`BindingInventory kernel undeclaredClassVariableNames` liste les autres ; leur nombre est un cliquet (`tests/sunit/inventory.st`).

## Noms inconnus

Un do-it (REPL, Workspace, shell, `Eval [ ]`, fichier chargé) est **interactif** : un nom inconnu y devient une globale (nil), comme avant. Le processus d'une application du bureau ou d'un vat ne l'est pas : `Behavior>>compile:` y refuse une méthode qui nomme une variable inconnue (`UndeclaredNameError`, « undeclared variable Foo »). `Compiler isInteractive`, `Compiler interactive: false during: [...]`.

## Noms de classes persistants

La base objet trouve une classe par `ClassRegistry classNamed:`, qui lit le nom canonique (`'Fs'`, ce que les bases existantes contiennent) ou le nom qualifié par l'unité qui la définit (`'85-files.st::Fs'`, `ClassRegistry qualifiedNameOf: Fs`).

## Inventaire

```smalltalk
BindingInventory kernel summary.       "comptes : services, état, variables de classe, primitives…"
BindingInventory kernel unboundGlobalNames.   "globales sans valeur nommées par le noyau : #()"
(BindingInventory kernel referencesTo: 'Fs') size.
```
