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

    /// `-> fp` : pointeur de cadre courant (en cellules ; 0 dans le cadre principal).
    Fp,

    /// Flottants IEEE 754 64 bits : les valeurs sont les bits du double dans un mot (`f64::to_bits`).
    /// `a b -> a op b` ; IEEE (NaN, infinis), jamais d'erreur.
    FAdd,
    FSub,
    FMul,
    FDiv,
    /// `a -> -a`
    FNeg,
    /// Comparaisons IEEE (`a b -> 0|1` ; fausses si un opérande est NaN).
    FLt,
    FLte,
    FEq,
    /// `n -> f` : entier (i64) vers flottant (arrondi au plus proche).
    IToF,
    /// `f -> n` : flottant vers entier, tronqué vers zéro ; NaN ou hors de i64 : `Overflow`.
    FToI,
    /// `k x -> f(x)` : 0 sqrt, 1 sin, 2 cos, 3 tan, 4 asin, 5 acos, 6 atan, 7 exp, 8 ln, 9 log10,
    /// 10 floor, 11 ceil, 12 round (moitié loin de zéro), 13 trunc ; autre k : `Overflow`.
    FMath,
    /// `k a b -> f(a, b)` : 0 pow, 1 atan2, 2 reste (signe de a) ; autre k : `Overflow`.
    FBin,
    /// `f adr -> n` : écriture la plus courte de f qui se relit à l'identique (`1.5`, `1e300`,
    /// `NaN`, `inf`, `-0.0`), au plus 32 octets écrits à `adr` (sous `sp`), n = longueur.
    FToText,
    /// `adr n -> f` : lecture d'un flottant (texte décimal, `e` pour l'exposant, `inf`, `NaN`) ;
    /// texte invalide : `u64::MAX` (un NaN qu'aucune lecture ne produit).
    TextToF,
    /// `i ->` : table de sauts. Si `0 <= i < n` (i64), continue à l'instruction `ip + 1 + i`, sinon à
    /// `ip + 1 + n` (`ip` : celle-ci). Les `n` instructions qui suivent sont d'habitude des `Jump`
    /// (forme `case` du Lisp) ; le JIT en fait un `br_table`.
    JumpTable(u64),
    /// `-> 0|1` : 1 si un vecteur géré est en attente (un `Sti` maintenant le livrerait), 0 sinon ;
    /// déterministe (signaux et notifications sont mis en attente par le chemin lent de la VM) ; elle
    /// sonde la touche d'interruption comme `Sti`. Une boucle qui ouvre une fenêtre d'interruption à chaque tour la teste d'abord (comme
    /// le sondage d'un point sûr d'un JIT) : `(if (irq-wanted) (begin … (sti) (cli) …))`.
    IrqWanted,
}
/// Nombre d'opcodes de l'encodage (`Instr::encode`).
pub const OPCODES: u64 = 94;

impl Instr {
    /// Encodage stable en trois mots `[opcode, a, b]` (opérandes absents = 0 ; `LoadLocal`,
    /// `StoreLocal` : `a` = i64 bit à bit ; `Call` : `a` = adresse, `b` = nargs). Les opcodes
    /// suivent l'ordre de déclaration et ne doivent jamais changer (code lu par le programme
    /// lui-même : `fs::CODE_READ`, désassembleur Lisp).
    pub fn encode(self) -> [u64; 3] {
        use Instr::*;
        match self {
            Nop => [0, 0, 0],
            Halt => [1, 0, 0],
            Push(a) => [2, a, 0],
            Pop => [3, 0, 0],
            Dup => [4, 0, 0],
            Print => [5, 0, 0],
            PutChar => [6, 0, 0],
            ReadKey => [7, 0, 0],
            Flush => [8, 0, 0],
            TermSize => [9, 0, 0],
            Sti => [10, 0, 0],
            Cli => [11, 0, 0],
            SetHandler => [12, 0, 0],
            Raise => [13, 0, 0],
            SetIrqKey => [14, 0, 0],
            SetQuantum => [15, 0, 0],
            Clock => [16, 0, 0],
            Idle => [17, 0, 0],
            IdleQuiet => [18, 0, 0],
            InputReady => [19, 0, 0],
            Sys => [20, 0, 0],
            Trap(a) => [21, a, 0],
            Add => [22, 0, 0],
            Sub => [23, 0, 0],
            Mul => [24, 0, 0],
            Div => [25, 0, 0],
            Mod => [26, 0, 0],
            Neg => [27, 0, 0],
            AddOvf => [28, 0, 0],
            SubOvf => [29, 0, 0],
            MulOvf => [30, 0, 0],
            And => [31, 0, 0],
            Or => [32, 0, 0],
            Xor => [33, 0, 0],
            Not => [34, 0, 0],
            Shl => [35, 0, 0],
            Shr => [36, 0, 0],
            Shru => [37, 0, 0],
            Eq => [38, 0, 0],
            Neq => [39, 0, 0],
            Gt => [40, 0, 0],
            Gte => [41, 0, 0],
            Lt => [42, 0, 0],
            Lte => [43, 0, 0],
            Jump(a) => [44, a, 0],
            JmpIfTrue(a) => [45, a, 0],
            JmpIfFalse(a) => [46, a, 0],
            Alloc(a) => [47, a, 0],
            Free(a) => [48, a, 0],
            LoadLocal(k) => [49, k as u64, 0],
            StoreLocal(k) => [50, k as u64, 0],
            Load => [51, 0, 0],
            Store => [52, 0, 0],
            Load8 => [53, 0, 0],
            Load16 => [54, 0, 0],
            Load32 => [55, 0, 0],
            Load8S => [56, 0, 0],
            Load16S => [57, 0, 0],
            Load32S => [58, 0, 0],
            Store8 => [59, 0, 0],
            Store16 => [60, 0, 0],
            Store32 => [61, 0, 0],
            MemCopy => [62, 0, 0],
            MemFill => [63, 0, 0],
            MemCmp => [64, 0, 0],
            StrLen => [65, 0, 0],
            MemFind => [66, 0, 0],
            MemHash => [67, 0, 0],
            Cas => [68, 0, 0],
            Xchg => [69, 0, 0],
            FetchAdd => [70, 0, 0],
            FetchAnd => [71, 0, 0],
            FetchOr => [72, 0, 0],
            FetchXor => [73, 0, 0],
            Call { addr, nargs } => [74, addr, nargs],
            Ret(a) => [75, a, 0],
            CallIndirect { nargs } => [76, nargs, 0],
            Fp => [77, 0, 0],
            FAdd => [78, 0, 0],
            FSub => [79, 0, 0],
            FMul => [80, 0, 0],
            FDiv => [81, 0, 0],
            FNeg => [82, 0, 0],
            FLt => [83, 0, 0],
            FLte => [84, 0, 0],
            FEq => [85, 0, 0],
            IToF => [86, 0, 0],
            FToI => [87, 0, 0],
            FMath => [88, 0, 0],
            FBin => [89, 0, 0],
            FToText => [90, 0, 0],
            TextToF => [91, 0, 0],
            JumpTable(n) => [92, n, 0],
            IrqWanted => [93, 0, 0],
        }
    }

    /// Inverse de `encode` (None : opcode inconnu, ou opérande inutilisé non nul).
    pub fn decode(w: [u64; 3]) -> Option<Instr> {
        use Instr::*;
        let [op, a, b] = w;
        let i = match op {
            0 => Nop,
            1 => Halt,
            2 => Push(a),
            3 => Pop,
            4 => Dup,
            5 => Print,
            6 => PutChar,
            7 => ReadKey,
            8 => Flush,
            9 => TermSize,
            10 => Sti,
            11 => Cli,
            12 => SetHandler,
            13 => Raise,
            14 => SetIrqKey,
            15 => SetQuantum,
            16 => Clock,
            17 => Idle,
            18 => IdleQuiet,
            19 => InputReady,
            20 => Sys,
            21 => Trap(a),
            22 => Add,
            23 => Sub,
            24 => Mul,
            25 => Div,
            26 => Mod,
            27 => Neg,
            28 => AddOvf,
            29 => SubOvf,
            30 => MulOvf,
            31 => And,
            32 => Or,
            33 => Xor,
            34 => Not,
            35 => Shl,
            36 => Shr,
            37 => Shru,
            38 => Eq,
            39 => Neq,
            40 => Gt,
            41 => Gte,
            42 => Lt,
            43 => Lte,
            44 => Jump(a),
            45 => JmpIfTrue(a),
            46 => JmpIfFalse(a),
            47 => Alloc(a),
            48 => Free(a),
            49 => LoadLocal(a as i64),
            50 => StoreLocal(a as i64),
            51 => Load,
            52 => Store,
            53 => Load8,
            54 => Load16,
            55 => Load32,
            56 => Load8S,
            57 => Load16S,
            58 => Load32S,
            59 => Store8,
            60 => Store16,
            61 => Store32,
            62 => MemCopy,
            63 => MemFill,
            64 => MemCmp,
            65 => StrLen,
            66 => MemFind,
            67 => MemHash,
            68 => Cas,
            69 => Xchg,
            70 => FetchAdd,
            71 => FetchAnd,
            72 => FetchOr,
            73 => FetchXor,
            74 => Call { addr: a, nargs: b },
            75 => Ret(a),
            76 => CallIndirect { nargs: a },
            77 => Fp,
            78 => FAdd,
            79 => FSub,
            80 => FMul,
            81 => FDiv,
            82 => FNeg,
            83 => FLt,
            84 => FLte,
            85 => FEq,
            86 => IToF,
            87 => FToI,
            88 => FMath,
            89 => FBin,
            90 => FToText,
            91 => TextToF,
            92 => JumpTable(a),
            93 => IrqWanted,
            _ => return None,
        };
        (i.encode() == w).then_some(i)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Une instruction de chaque opcode (opérandes non nuls quand elle en a).
    fn all() -> Vec<Instr> {
        (0..OPCODES)
            .map(|op| {
                [[op, 5, 2], [op, 5, 0], [op, 0, 0]]
                    .into_iter()
                    .find_map(Instr::decode)
                    .unwrap_or_else(|| panic!("opcode {op}"))
            })
            .collect()
    }

    #[test]
    fn encoding_round_trips_for_every_opcode() {
        let all = all();
        for (op, i) in all.iter().enumerate() {
            assert_eq!(i.encode()[0], op as u64);
            assert_eq!(Instr::decode(i.encode()), Some(*i));
        }
        // mnémoniques distincts : chaque variante a son opcode
        let names: alloc::collections::BTreeSet<String> =
            all.iter().map(|i| i.to_string().split(' ').next().unwrap().to_string()).collect();
        assert_eq!(names.len(), OPCODES as usize);
        // opérandes négatifs, adresses complètes
        for i in [
            Instr::LoadLocal(-3),
            Instr::Push(u64::MAX),
            Instr::Call { addr: u64::MAX, nargs: 7 },
        ] {
            assert_eq!(Instr::decode(i.encode()), Some(i));
        }
        assert_eq!(Instr::Fp.encode(), [77, 0, 0]);
        // opcode inconnu, opérande inutilisé non nul
        assert_eq!(Instr::decode([OPCODES, 0, 0]), None);
        assert_eq!(Instr::decode([0, 1, 0]), None);
        assert_eq!(Instr::decode([2, 1, 1]), None);
    }
}
