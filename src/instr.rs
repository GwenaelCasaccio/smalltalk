/// Instructions de la VM. Les opérandes sont immédiats.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Instr {
    Nop,
    Halt,
    Push(u64),
    Pop,
    Dup,
    /// Dépile une valeur et l'écrit (en i64) dans le buffer de sortie.
    Print,
    /// `valeur ->` : émet l'octet de poids faible comme caractère (voir `Vm::text`).
    PutChar,
    /// `-> événement` : attend une touche (voir `term`). `u64::MAX` (-1) = fin de l'entrée.
    /// Rend `term::KEY_SIGNAL` sans attendre si une interruption livrable est en attente
    /// (signal reçu pendant l'attente, par exemple).
    ReadKey,
    /// Vide les sorties en attente vers le terminal.
    Flush,
    /// `-> colonnes*65536 + lignes` du terminal.
    TermSize,
    /// Autorise la livraison des interruptions (drapeau IF = 1).
    Sti,
    /// Masque les interruptions (IF = 0). Au démarrage, IF = 0.
    Cli,
    /// `vecteur addr ->` : enregistre la fonction `addr` comme handler du vecteur (`addr = -1` le retire).
    /// Livraison (au début d'une instruction, si IF = 1) : la VM empile le n° de vecteur et fait
    /// `Call{addr, nargs: 1}`, IF passe à 0 ; le `Ret(n)` qui dépile ce cadre rétablit IF = 1 et jette
    /// ses valeurs de retour (le handler peut être une fonction ordinaire).
    SetHandler,
    /// `vecteur ->` : met l'interruption en attente (interruption logicielle).
    Raise,
    /// `événement ->` : touche d'interruption (0 = aucune). Quand IF est ouvert par `Sti`, la VM
    /// la cherche (sondage espacé) dans les touches en attente, la consomme et lève `SIGINT`.
    SetIrqKey,
    /// `n ->` : toutes les `n` instructions exécutées, le vecteur `vm::TICK` passe en attente
    /// (tranches de temps comptées en instructions : déterministe) ; `n = 0` désactive.
    SetQuantum,
    /// `-> µs` : horloge monotone (microsecondes depuis la création de la VM), ou horloge
    /// virtuelle (`Vm::set_virtual_clock`) qui n'avance que pendant `Idle`.
    Clock,
    /// `µs -> raison` : attend sans exécuter (`µs = -1` : sans délai). Raison : 0 délai écoulé,
    /// 1 entrée disponible, 2 interruption livrable en attente, 3 rien ne peut arriver (pas de
    /// terminal, plus de touches, aucune interruption ni délai).
    Idle,
    /// Comme `Idle` sans surveiller l'entrée (personne ne la lit) : raisons 0, 2 ou 3.
    IdleQuiet,
    /// `-> 0|1` : 1 si `ReadKey` rendrait un événement sans attendre (touche, ou fin de l'entrée).
    InputReady,
    /// `p1 l1 p2 l2 op -> statut` : appel système (voir `fs`). Sans système branché : `-ENOSYS`.
    Sys,
    /// Arrête l'exécution avec `VmError::Trap(code)` (assertions, `unreachable`).
    Trap(u64),

    // Arithmétique signée : `a b -> a op b` (b au sommet). Erreur sur overflow.
    Add,
    Sub,
    Mul,
    Div,
    Mod,
    /// Négation arithmétique (erreur sur i64::MIN).
    Neg,

    // Variantes overflow : `a b -> résultat_wrapping flag` (flag = 1 si overflow, au sommet).
    AddOvf,
    SubOvf,
    MulOvf,

    // Bits : `a b -> a op b`.
    And,
    Or,
    Xor,
    /// Non logique : 0 -> 1, sinon -> 0.
    Not,
    /// Décalages : `a n -> a op n`, n doit être < 64.
    Shl,
    /// Décalage à droite arithmétique.
    Shr,
    /// Décalage à droite logique.
    Shru,

    // Comparaisons signées : `a b -> (a op b) ? 1 : 0`.
    Eq,
    Neq,
    Gt,
    Gte,
    Lt,
    Lte,

    // Sauts : la cible est un index d'instruction. Les conditionnels dépilent la condition (0 = faux).
    Jump(u64),
    JmpIfTrue(u64),
    JmpIfFalse(u64),

    /// Réserve n cellules initialisées à 0 sur la pile.
    Alloc(u64),
    /// Libère n cellules (sans sortir du cadre courant).
    Free(u64),
    /// Lit/écrit la cellule `fp + k` (k >= 0 : locaux/temporaires ; k < 0 : arguments,
    /// -1 = dernier argument empilé, -nargs = premier).
    LoadLocal(i64),
    StoreLocal(i64),
    /// `addr -> valeur` : mot de 64 bits. Les adresses sont en **octets** (sans contrainte
    /// d'alignement) ; l'accès doit tenir entièrement sous `sp`.
    Load,
    /// `addr valeur ->` : mot de 64 bits.
    Store,
    /// `-> valeur` : mot de 64 bits à l'adresse `a` (en octets), comme `Push(a)` puis `Load`.
    LoadAbs(u64),
    /// `valeur ->` : écrit le mot à l'adresse `a` ; mêmes vérifications que `Store`.
    StoreAbs(u64),
    /// `a -> a + k` : comme `Push(k)` puis `Add` (dépassement : `Overflow`).
    AddImm(i64),
    /// `addr -> valeur` : 8/16/32 bits étendus par des zéros (`*U`) ou du signe (`*S`).
    Load8,
    Load16,
    Load32,
    Load8S,
    Load16S,
    Load32S,
    /// `addr valeur ->` : écrit les 8/16/32 bits de poids faible.
    Store8,
    Store16,
    Store32,
    /// Instructions de mémoire par blocs (une seule instruction de la VM, mêmes vérifications que
    /// `Load`/`Store` : chaque zone doit tenir sous `sp`, sinon `BadAddress`). Adresses et longueurs
    /// en octets, sauf mention contraire.
    /// `dst src n ->` : copie `n` octets (zones qui se chevauchent permises).
    MemCopy,
    /// `dst n mot ->` : écrit `mot` dans `n` mots de 64 bits consécutifs à partir de `dst`.
    MemFill,
    /// `a b n -> d` : 0 si les `n` premiers octets sont égaux, sinon `a[i] - b[i]` au premier
    /// octet qui diffère (comparaison non signée des octets).
    MemCmp,
    /// `a -> n` : nombre d'octets avant le premier octet nul (`BadAddress` s'il n'y en a pas
    /// sous `sp`).
    StrLen,
    /// `a n b m -> i` : position de la première occurrence des `m` octets de `b` dans les `n`
    /// octets de `a` (0 si `m = 0`), -1 si absente.
    MemFind,
    /// `a n -> h` : hachage djb2 des `n` octets (`h = (h * 33 + octet) mod 2^32`, départ 5381).
    MemHash,

    /// Opérations atomiques sur un mot de 64 bits : une seule instruction de la VM, donc jamais
    /// coupée par une interruption. Adresse en octets, **alignée sur 8** (`Misaligned`), le mot
    /// doit tenir sous `sp` (`BadAddress`). Toutes rendent l'ancienne valeur du mot.
    /// `adr attendu nouveau -> ancien` : écrit `nouveau` si le mot vaut `attendu`.
    Cas,
    /// `adr v -> ancien` : échange.
    Xchg,
    /// `adr delta -> ancien` : ajoute `delta` (i64 ; dépassement : `Overflow`, mot inchangé).
    FetchAdd,
    /// `adr masque -> ancien` : et / ou / ou exclusif bit à bit.
    FetchAnd,
    FetchOr,
    FetchXor,

    /// Appelle `addr` avec les `nargs` valeurs du sommet comme arguments.
    /// Empile ensuite `[adresse_retour, ancien_fp, nargs]` et `fp = sp`.
    Call {
        addr: u64,
        nargs: u64,
    },
    /// Retourne en conservant les `nret` valeurs du sommet ; supprime cadre et arguments,
    /// puis réempile les valeurs de retour pour l'appelant.
    Ret(u64),

    /// Comme `Call`, mais l'adresse est dépilée (elle est au sommet, au-dessus des arguments).
    CallIndirect {
        nargs: u64,
    },
}
