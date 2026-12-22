; JIT des méthodes Smalltalk (plan du JIT, étape 4) : une méthode chaude (activations comptées
; par activate!, sauts arrière par op-h-jump) est traduite en une fonction Lisp, compilée à
; chaud par le service de la VM (LISP_COMPILE) ; le JIT des instructions de la VM la compile ensuite
; en natif. Les contextes restent ceux de l'interpréteur (pile, temporaires, pc et sp dans le
; contexte : débogueur, exceptions, GC, processus inchangés) ; ce qui disparaît : le décodage et
; l'aiguillage de chaque bytecode, les opérandes relus, la fenêtre d'interruption de chaque bytecode
; (une par bloc de base), les accès à la pile par ip-sp (profondeur connue à la compilation).
;
; Fonction produite : machine à états sur ip-pc. Une clause par bloc de base (cible de saut, suite
; d'un saut ou d'un retour), découpé en segments aux points de reprise (après un envoi : un contexte
; activé y reviendra). Une entrée = un début de bloc ou un point de reprise ; ailleurs (contexte
; interrompu entre deux bytecodes avant la compilation) la fonction rend 0 sans rien faire et run!
; interprète un bytecode. Elle rend 1 dès qu'elle a avancé et que le contexte actif change (envoi
; activé, retour, interruption livrée, collecte qui l'a déplacé) ou que run! doit s'arrêter.
; ip-pc et ip-sp sont exacts à chaque appel de fonction du runtime (envoi, collecte, échec) et à
; chaque fenêtre d'interruption.

; entrées (activations, retours, sauts arrière) avant compilation ; 0 = JIT des méthodes coupé
(define stjit-default-threshold 10000)
(define stjit-threshold stjit-default-threshold)
; seuil demandé par le pilote (n + 1, 0 = défaut) : posé avant le chargement du noyau et de nouveau
; après une image (qui garde le seuil du lancement qui l'a écrite)
(define (stjit-configure! n)
  (set! stjit-threshold (if (> n 0) (- n 1) stjit-default-threshold)))

; opcode réservé (hors du jeu de bytecodes) et tampon de 64 Ko qui n'en contient que lui : ip-code
; d'une méthode compilée (ctx-cache!)
(define stjit-op 255)
(define stjit-trap 0)
; caches en ligne : zone de 1 Mo (+ la place de 256 cellules ; prise sur la mémoire Lisp) ; la zone d'une fonction compilée
; d'entrée e est à 4 (e - stjit-orig) modulo 1 Mo (stjit-orig : longueur du code d'origine). Le code
; produit ne contient donc aucune adresse propre à la VM : deux VM d'un même programme qui traduisent
; la même méthode produisent le même code, à l'adresse près (le JIT des instructions le partage)
(define stjit-arena 0)
(define stjit-orig 0)
(define stjit-arena-mask 1048575)
(define stjit-sites 0)
(define (stjit-trap-init!)
  (set! stjit-arena (xmalloc (+ stjit-arena-mask 1 8192)))
  (set! stjit-orig (sys 63 0 0 0 0))
  (set! stjit-trap (xmalloc 65536))
  ; mots dont chaque octet vaut 255 (stjit-op)
  (mem-fill! stjit-trap 8192 -1))
(stjit-trap-init!)

; contexte d'une méthode compilée devenu actif (ctx-cache!) : fetch! lit le tampon de stjit-op,
; dont le gestionnaire appelle le code compilé (aucun test par bytecode) ; pas dans un monde (le
; code compilé n'y sert pas : run! sans fenêtre d'interruption)
(define (stjit-enter! m)
  (set! ip-jit (- -2 (int-val (oop-at m m-jit))))
  (set! ip-code stjit-trap))

; appelle le code compilé fn (sans argument) : 0 hors d'une de ses entrées
(define (op-h-jit-run fn)
  (call fn))

; gestionnaire de stjit-op : le code compilé à ip-pc ; hors d'une de ses entrées (contexte arrêté
; entre deux bytecodes avant la compilation), un bytecode interprété depuis le vrai code
(define (op-h-jit)
  (set! ip-pc (- ip-pc 1))
  (if (= (op-h-jit-run ip-jit) 0)
      (let ((c ip-ctx) (moves gc-moves))
        (set! ip-code (+ (oop-at (oop-at ip-ctx c-method) m-code) 24))
        (call (aref op-table (fetch!)))
        ; même contexte (sans ctx-cache!) : la méthode reste compilée ; si des objets ont bougé,
        ; l'adresse de c a pu être reprise par un autre contexte : rien n'est supposé
        (if (and (= gc-moves moves) (= ip-ctx c)) (set! ip-code stjit-trap)))))
; (après op-table-init! de 30-interp, chargé avant)
(aset! op-table stjit-op op-h-jit)
; taille maximale du code d'une méthode compilée (octets de bytecodes)
(define stjit-max-bytes 1500)
(define stjit-compiled 0)
; mise au point : chemin d'un fichier où ajouter le texte de chaque méthode compilée (0 : aucun)
(define stjit-dump 0)
; voie de la traduction (SysRtJit stjitCompile:) : 0 ou 1 émetteur direct (SysRtAsm,
; st/kernel/99-xsystemzruntime.st ; un texte refusé laisse la méthode à l'interpréteur), 2 la
; traduction du service de la VM (op 66) faite en plus et comparée (stjit-asm-diffs : traductions
; différentes ; stjit-asm-refused : textes refusés), 3 de même, arrêt au premier écart (harnais :
; ST_JIT_EMIT). Le Lisp ci-dessous (amorce) passe toujours par le service
(define stjit-emit 1)
(define stjit-asm-diffs 0)
(define stjit-asm-refused 0)
; émetteur direct : traduction ajoutée au code (entrée, ou -1 : texte refusé) ; vérification de la
; traduction du service (1 même code, 0 différent, -1 refusé). Le Lisp n'a pas d'émetteur direct :
; ces amorces refusent tout, le module SysRtAsm les remplace (return : pas inlinables, sinon le
; lien de l'objet de l'amorçage les garderait en Lisp)
(define (stjit-asm-run) (return -1))
(define (stjit-asm-verify e) (return -1))
(define (stjit-asm-text) (return 0))
; flot de jetons de l'émetteur direct (SysRtJit sj:, sjn: ; begin : 0 coupé, 1 jetons, 2 jetons et texte)
(define (stjit-asm-begin on) (return 0))
(define (stjit-asm-frag s) (return 0))
(define (stjit-asm-num n) (return 0))
(define (stjit-asm-mark) (return 0))
(define (stjit-asm-rewind m) (return 0))
(define stjit-failures 0)
(define stjit-buf 0)
(define stjit-text 0)
(define stjit-args 0)
(define stjit-strs 0)
(define stjit-lits 0)
(declare (gc-transient stjit-lits))
(define stjit-depth 0)
(define stjit-lead 0)
(define stjit-cap 0)
; blocs de la traduction (début, fin, rang du bloc qui commence à un pc, région d'un saut arrière) et
; régions des boucles (bloc de début, bloc de fin) : sauts arrière directs (épique #69, étape 2)
(define stjit-bs 0)
(define stjit-be 0)
(define stjit-bidx 0)
(define stjit-rb 0)
(define stjit-rs 0)
(define stjit-re 0)
(define stjit-base 0)
(define stjit-code 0)
; entrée du code compilé de la méthode du contexte actif (0 : interprétée), posée par ctx-cache!
(define ip-jit 0)

; jitState d'une méthode : nil (jamais activée) ; SmallInteger k ≥ 1 = activations (et sauts
; arrière) restant avant la compilation, décompté en ligne par activate! ; 0 = pas compilable ;
; -(e + 2) = compilée, entrée e. La méthode utilise son code dès sa traduction (le choix ne dépend
; pas du fil de compilation native : compte d'instructions et horloge virtuelle déterministes) ;
; JIT_HINT demande tout de suite son code natif.

; compte de départ : le seuil ; coupé (ou dans un monde, où le code compilé ne sert pas) : un compte
; qui n'arrive jamais à zéro
(define (stjit-start)
  (if (= stjit-threshold 0) (<< 1 60) stjit-threshold))

; le compte en ligne ne s'applique pas (j : nil, 1, 0 ou < 0) : premier compte, ou compilation
; quand le compte est fini ; entrée du code compilé, ou 0
(define (stjit-count! m j)
  (cond ((ptr? j) (oop-at-put! m m-jit (st-int (stjit-start))) 0)
        ((= j 3)
         (if (= stjit-threshold 0)
             (begin (oop-at-put! m m-jit (st-int (stjit-start))) 0)
             (stjit-compile! m)))
        (else 0)))

; saut arrière dans la méthode active (interprétée) : même compte ; compilée au seuil, utilisée
; tout de suite
(define (stjit-loop!)
  (let ((m (oop-at ip-ctx c-method)))
    (let ((j (oop-at m m-jit)))
      (if (and (& j 1) (> j 3))
          (ctx-at-put! m m-jit (- j 2))
          (let ((e (stjit-count! m j)))
            (if e (begin (set! ip-jit e) (set! ip-code stjit-trap))))))))

; envoi depuis le code compilé (littéral n° lit ; ic : cache en ligne du site, 0 pour super) :
; ip-pc / ip-sp exacts, point sûr, envoi ; vrai s'il faut rendre la main à run! (contexte changé,
; arrêt, ou ip-pc ailleurs qu'au point de reprise). Appel direct : si l'envoi a activé une méthode
; ou un bloc compilés (nouveau contexte dont nous sommes l'appelant), leur code est appelé tout de
; suite, sans repasser par run! ; s'il revient dans notre contexte au point de reprise, on
; continue ici (profondeur bornée par stjit-max-nest ; au-delà, run! reprend la main)
(define stjit-nest 0)
; demander tout de suite le code natif d'une méthode traduite (JIT_HINT) ; sinon le JIT des
; instructions la compile à son propre seuil
(define stjit-hint 1)
(define stjit-max-nest 100)
; --- profil des envois (épique du JIT adaptatif, étape 1) : pour chaque traduction, un Array du
; tas dans stjit-profiles (racine du GC ; rang dans stjit-prof-index, clé : entrée e du code
; traduit, comme jitState) : [e][nombre de sites n] puis, par site de cache en ligne i < n, 6 cases :
; pc de reprise de l'envoi, nombre de classes distinctes vues (5 : plus de 4, mégamorphe), 4 classes.
; Rempli par le chemin lent du cache en ligne (stjit-send!), qui voit chaque classe nouvelle d'un site
; au moins une fois depuis la dernière vidange du cache (collecte, modification de méthode) : le
; profil survit aux collectes. Une méthode redéfinie a une autre traduction, donc un profil neuf.
; Alloué à la traduction (oop-alloc ne collecte jamais) ; jamais rendu, comme le code traduit. Le
; code produit ne contient pas de rang (il reste le même d'une VM à l'autre, cache natif partagé) :
; le chemin lent retrouve le site par la cellule ic et l'entrée ej. Lu par CompiledMethod>>sendProfile
; (prim 355).
; profils tenus seulement quand l'optimiseur peut s'en servir (seuil non nul : opt-configure!, ou
; StructureMirror>>optimizerControl: #profile, tests) : sinon chaque traduction allouerait un
; Array jamais rendu (tas plus gros à parcourir, rythme des programmes changé, PR #61)
(define stjit-profiling 0)
(define stjit-profiles 0)
(define stjit-nprofiles 0)
(define stjit-prof-index 0)
(define stjit-site-pcs 0)
(define stjit-prof-site 6)
; décalage de la zone des caches en ligne de la traduction d'entrée e dans stjit-arena
(define (stjit-zone e) (& (* 4 (- e stjit-orig)) (- stjit-arena-mask 31)))
(define (stjit-prof-new! e)
  (let ((n stjit-sites) (p 0) (i 0))
    (if (= stjit-prof-index 0) (set! stjit-prof-index (hash-new 0)))
    (if (or (= stjit-profiles 0) (>= stjit-nprofiles (oop-size stjit-profiles)))
        (let ((a (array-new (if stjit-profiles (* 2 (oop-size stjit-profiles)) 1024))))
          (if stjit-profiles (copy-elements! a 0 stjit-profiles 0 stjit-nprofiles))
          (set! stjit-profiles a)))
    (set! p (array-new (+ 2 (* stjit-prof-site n))))
    (ctx-at-put! p 0 (st-int e))
    (ctx-at-put! p 1 (st-int n))
    (while (< i n)
      (ctx-at-put! p (+ 2 (* stjit-prof-site i)) (st-int (aref stjit-site-pcs i)))
      (ctx-at-put! p (+ 3 (* stjit-prof-site i)) (st-int 0))
      (set! i (+ i 1)))
    (oop-at-put! stjit-profiles stjit-nprofiles p)
    (hash-put! stjit-prof-index e stjit-nprofiles)
    (set! stjit-nprofiles (+ stjit-nprofiles 1))))
; après l'import d'une image préservée (image-install-prim!) : profils oubliés. Leurs Array (d'une
; classe Array de l'ancien monde) et les classes qu'ils notent gardaient tout l'ancien monde vivant,
; et ses contextes échappés passaient pour des gros objets jeunes (by?) ; les traductions d'avant
; n'ont plus de profil (prim 355 : nil), les suivantes en ont un neuf
(define (stjit-profiles-forget!)
  (set! stjit-profiles 0)
  (set! stjit-nprofiles 0)
  (set! stjit-prof-index 0))
; profil de la traduction d'entrée e, ou 0
(define (stjit-profile-at e)
  (if (and stjit-prof-index (hash-has stjit-prof-index e))
      (oop-at stjit-profiles (hash-get stjit-prof-index e))
      0))
; classe cls vue au site de cache ic de la traduction d'entrée ej
(define (stjit-prof-note! ej ic cls)
  (let ((p (stjit-profile-at ej)))
    (if p
        (let ((i (>> (- ic (+ stjit-arena (stjit-zone ej))) 5)) (b 0) (n 0) (j 0) (found 0))
          (if (and (>= i 0) (< i (int-val (oop-at p 1))))
              (begin
                (set! b (+ 2 (* stjit-prof-site i)))
                (set! n (int-val (oop-at p (+ b 1))))
                (while (and (< j n) (and (< j 4) (not found)))
                  (if (= (oop-at p (+ b (+ 2 j))) cls) (set! found 1))
                  (set! j (+ j 1)))
                (if (and (not found) (< n 5))
                    (begin
                      (if (< n 4) (oop-at-put! p (+ b (+ 2 n)) cls))
                      (ctx-at-put! p (+ b 1) (st-int (+ n 1)))))))))))
; profil de la méthode m (traduite : jitState = -(e + 2)), ou 0
(define (stjit-profile-of m)
  (let ((j (oop-at m m-jit)))
    (if (and (int? j) (< (int-val j) -1)) (stjit-profile-at (- -2 (int-val j))) 0)))

;  primitive atteinte par le cache en ligne : son groupe est appelé directement (sa table de sauts)
; quand elle est sans autorité (genre 0 : prim-direct, déclaré dans 21-primtable), sans transfert en
; cours ni conteneur scellé : mêmes effets que do-prim! puis run-prim-dispatch!, sans leurs
; contrôles. Les primitives de valeur des blocs (activées par do-prim!) n'ont pas de groupe, d'où le
; repli sur do-prim! ; le numéro vient d'une méthode vérifiée (numéro de la table
; des primitives, plus petit que prim-max)
(define (stjit-prim! p argc)
  (let ((g (aref u8 prim-direct p)))
    (if (and (> g 0) (not fwd-live) (not vmw-sealed))
        (call (aref prim-groups g) p argc)
        (do-prim! p argc))))

(define (stjit-send! lit argc super pc sp ic ej)
  (set! ip-pc pc)
  (set! ip-sp sp)
  (gc-check!)
  ; le sélecteur n'est lu qu'après le point sûr (une collecte le déplace), et seulement par les
  ; chemins qui en ont besoin (cache manqué, doesNotUnderstand:, envoi par l'interpréteur) : un
  ; succès du cache n'en a pas besoin (16 instructions par envoi)
  (let ((c ip-ctx) (moves gc-moves))
    (if ic
        (let ((rcv (oop-at c (- sp (+ argc 1)))) (m 0))
          (let ((cls (oop-class rcv)))
            ; cache en ligne ic = [classe][entrée ej][méthode][mc-epoch] (le cache global est vidé
            ; par toute modification de méthode et par la collecte : mc-epoch). La zone est partagée
            ; par adresse : deux traductions peuvent tomber sur la même cellule, mais une cellule et
            ; une entrée ej (celle qui a placé la zone, ib) désignent un seul site, donc un seul
            ; sélecteur ; un succès dit aussi que le site a déjà noté cette classe dans son profil
            (if (and (= (load ic) cls) (= (load (+ ic 8)) ej) (= (load (+ ic 24)) mc-epoch))
                (set! m (load (+ ic 16)))
                (begin
                  (set! m (lookup cls (oop-at ip-lits lit)))
                  (stjit-prof-note! ej ic cls)
                  (if (> m 0)
                      (begin (if (or (young? cls) (young? m)) (set! mc-young 1))
                             (store ic cls) (store (+ ic 8) ej) (store (+ ic 16) m) (store (+ ic 24) mc-epoch))))))
          ; comme send!
          (cond
            ((= m 0) (send-dnu! (oop-at ip-lits lit) argc rcv))
            ((= m -1) (fwd-fix-stack! (+ argc 1)) (send! (oop-at ip-lits lit) argc 0))
            (else
              (let ((p (meth-prim m)))
                (cond ((= p 0) (stjit-activate! m argc))
                      ((< p 0) (if (prof-counting?) (prof-call! m)) (quick! p argc rcv m))
                      ((begin (set! prim-method m) (if (prof-counting?) (prof-prim! m p argc) (stjit-prim! p argc))) 0)
                      ; primitive en échec : elle a pu collecter, la méthode est relue dans sa racine
                      (else (prim-failed! argc)))))))
        (send! (oop-at ip-lits lit) argc super))
    ; c est comparé par adresse au champ sender du nouveau contexte, que la collecte tient à jour : si c
    ; a bougé, ils diffèrent (pas d'appel direct) ; à la fin, une égalité de c avec ip-ctx ne vaut que
    ; si aucun objet n'a bougé (son adresse a pu être reprise par un autre contexte : run! reprend)
    ; ip-code : la méthode de c n'est plus compilée (version optimisée défaite, 32-optimized : piège
    ; de la désoptimisation posé par ctx-cache! au retour). Même contexte (primitive réussie, méthode
    ; rapide) : un seul test de ip-ctx
    (if (= ip-ctx c)
        (or run-done (!= ip-pc pc) (!= gc-moves moves) (!= ip-code stjit-trap))
        (begin
          (if (and (= ip-code stjit-trap) (not run-done) (< stjit-nest stjit-max-nest)
                   (= (oop-at ip-ctx c-sender) c))
              (begin
                (set! stjit-nest (+ stjit-nest 1))
                (call ip-jit)
                (set! stjit-nest (- stjit-nest 1))))
          ; l'appel direct a pu revenir à c
          (or run-done (!= ip-ctx c) (!= ip-pc pc) (!= gc-moves moves) (!= ip-code stjit-trap))))))

; SEND_SPECIAL depuis le code compilé : chemin rapide (30-interp : special-fast!), sinon comme
; stjit-send! ; après le chemin rapide, ip-pc est au point de reprise et le code continue
; Le verdict d'un chemin rapide réussi est posé dans la cellule du site (classe, entrée ej,
; primitive, mc-epoch) : le code traduit le lit sans chercher dans sp-cache. Jamais pendant les comptes
; du profileur, le pas à pas ou un transfert paresseux (qui vident les caches en commençant :
; mc-flush!), si bien que le code traduit ne relit pas ces drapeaux
(define (stjit-special! lit argc super pc sp ic ej)
  (set! ip-pc pc)
  (set! ip-sp sp)
  (if (or (= ic 0) (prof-counting?) (stepping?) fwd-live)
      (if (special-fast! lit argc) 0 (stjit-send! lit argc super pc sp ic ej))
      (let ((cls (oop-class (oop-at ip-ctx (- sp (+ argc 1))))))
        (let ((p (special-cached cls (oop-at ip-lits lit) argc)))
          ; verdict posé avant la primitive (cls n'est pas gardé à travers elle) et retiré si elle échoue
          (if p
              (begin
                (if (young? cls) (set! mc-young 1))
                (store ic cls) (store (+ ic 8) ej) (store (+ ic 16) p) (store (+ ic 24) mc-epoch)))
          (if (and p (run-prim! p argc))
              0
              ; la cellule peut garder le verdict d'un appel réussi : stjit-send! y prendrait le
              ; numéro de la primitive pour une méthode
              (begin (store ic 0) (stjit-send! lit argc super pc sp ic ej)))))))

;  activate! (méthode, pas un bloc) en une fois pour les envois du code compilé : contexte pris
; par ctx-alloc (recyclé ou alloué), arguments copiés d'un bloc, compte du JIT, contexte chargé ;
; mêmes effets qu'activate!
(define (stjit-activate! m argc)
  (if (prof-counting?) (prof-call! m))
  (let ((base (- ip-sp argc))
        (nt (+ (int-val (oop-at m m-nargs)) (int-val (oop-at m m-ntemps)))))
    (let ((n (+ c-fixed (+ nt (int-val (oop-at m m-stack)))))
          (rcv (oop-at ip-ctx (- base 1))))
      (let ((o 0))
        (ctx-alloc-into! o n)
        (set! ip-sp (- base 1))
        (ctx-save!)
        (ctx-at-put! o c-sender ip-ctx)
        (ctx-at-put! o c-pc 1)
        (ctx-at-put! o c-sp (st-int (+ c-fixed nt)))
        (ctx-at-put! o c-method m)
        (ctx-at-put! o c-rcv rcv)
        (ctx-at-put! o c-outer st-nil)
        (mem-copy! (+ o (* 8 (+ 3 c-fixed))) (+ ip-ctx (* 8 (+ 3 base))) (* 8 argc))
        (let ((j (oop-at m m-jit)))
          (if (and (& j 1) (> j 3))
              (ctx-at-put! m m-jit (- j 2))
              (if (> j -1) (stjit-count! m j) (if opt-threshold (opt-sample! m j)))))
        (set! ip-ctx o)
        (ctx-touch! o)
        (set! ip-pc 0)
        (set! ip-sp (+ c-fixed nt))
        ; ctx-cache! pour m (hôte : pas de monde)
        (set! ip-lits (oop-at m m-lits))
        (let ((j (oop-at m m-jit)))
          (if (< j -1)
              (begin (set! ip-jit (- -2 (int-val j))) (set! ip-code stjit-trap))
              (set! ip-code (+ (oop-at m m-code) 24))))))))

; saut conditionnel du code traduit sur une valeur qui n'est pas un booléen : comme l'interpréteur
; (must-be-boolean!, 30-interp) ; pc = le saut, sp = pile sans la valeur ; le contexte actif change
; (retour à run!), et au retour de mustBeBoolean le saut est refait depuis le vrai code
; repli d'INT_ARITH (32-optimized, étape 7) : opérandes écrits, l'envoi par l'interpréteur ; la
; traduction rend la main (contexte changé, ou primitive qui a répondu en place : op-h-jit interprète
; jusqu'à l'entrée suivante)
(define (sj-int-slow! x next d)
  (sj! " (set! ip-sp ") (sjn! (+ stjit-base d)) (sj! ") (stjit-int-slow! ") (sjn! x) (sj! " ") (sjn! next) (sj! ") (return 1)"))
(define (stjit-int-slow! x next)
  (set! ip-pc next)
  (gc-check!)
  (send! (cur-lit x) 1 0))
(define (stjit-nonbool! pc v sp)
  (set! ip-sp sp)
  (must-be-boolean! v pc))

; fragment de la traduction : au flot de jetons de l'émetteur direct (SysRtAsm, qui en garde le
; texte s'il le faut), et au texte de stjit-buf pour le stjit-compile! en Lisp de l'amorce
; (stjit-text), seul à passer par le service
(define (sj! s) (stjit-asm-frag s) (if stjit-text (sb-puts! stjit-buf s)))
(define (sjn! n) (stjit-asm-num n) (if stjit-text (sb-int! stjit-buf n)))

; --- pile symbolique du bloc en cours : genre et argument de chaque case (genre 0 : la valeur est
; dans le contexte) ; les autres genres sont des valeurs qu'aucun bytecode avant leur usage ne peut
; changer (les écritures et les envois matérialisent d'abord la pile)
(define sk-mem 0)
(define sk-self 1)
(define sk-int 2)
(define sk-nil 3)
(define sk-true 4)
(define sk-false 5)
(define sk-lit 6)
(define sk-temp 7)
(define sk-ivar 8)
(define sk-global 9)
; valeur dans le local Lisp y<i> (version structurée : résultat d'une opération arithmétique)
(define sk-reg 10)
(define stjit-nregs 16)
(define stjit-kind 0)
(define stjit-arg 0)
; --- temporaires en locaux dans les boucles (#65, réorientée) : dans une méthode sans bloc réel ni
; thisContext (stjit-tlocal), une temporaire lue plus souvent dans une région (boucle d'un saut arrière)
; qu'elle ne serait relue après ses envois est gardée dans le local Lisp tv<x> pendant la région : une
; lecture coûte une instruction de la VM au lieu de quatre. Le contexte reste exact (écriture des deux
; côtés) ; le local est relu à l'ouverture de la région et partout où les caches de la traduction le
; sont (sj-refresh! : après un appel au runtime qui a pu collecter ou laisser du code modifier le
; contexte). Une fenêtre d'interruption qui ne rend pas la main n'a rien laissé tourner (un changement de
; processus change ip-ctx, une collecte gc-moves). stjit-tc : nombre de régions ouvertes qui gardent la
; temporaire x ; stjit-treads : lectures de chaque temporaire dans une région
(define stjit-tlocal 0)
(define stjit-sitex 0)
(define stjit-tc 0)
(define stjit-treads 0)

(define (sj-kind i) (load u8 (+ stjit-kind i)))
(define (sj-set! i k x) (aset! u8 stjit-kind i k) (aset! stjit-arg i x))

; adresse de la case de pile de profondeur i
(define (sj-stk! i) (sj! "(+ c ") (sjn! (* 8 (+ 3 stjit-base i))) (sj! ")"))
(define (sj-temp! x) (sj! "(+ c ") (sjn! (* 8 (+ 3 c-fixed x))) (sj! ")"))
(define (sj-lit! x) (sj! "(load (+ l ") (sjn! (* 8 (+ x 3))) (sj! "))"))
; valeur de la case i
(define (sj-val! i)
  (let ((k (sj-kind i)) (x (aref stjit-arg i)))
    (cond ((= k sk-mem) (sj! "(load ") (sj-stk! i) (sj! ")"))
          ((= k sk-self) (sj! "s"))
          ((= k sk-int) (sjn! x))
          ((= k sk-nil) (sj! "st-nil"))
          ((= k sk-true) (sj! "st-true"))
          ((= k sk-false) (sj! "st-false"))
          ((= k sk-lit) (sj-lit! x))
          ((= k sk-temp) (if (sj-tcached? x) (begin (sj! "tv") (sjn! x)) (begin (sj! "(load ") (sj-temp! x) (sj! ")"))))
          ((= k sk-ivar) (sj! "(load (+ s ") (sjn! (* 8 (+ x 3))) (sj! "))"))
          ((= k sk-reg) (sj! "y") (sjn! i))
          (else (sj! "(load (+ ") (sj-lit! x) (sj! " 32))")))))
; écrit la case i dans le contexte
(define (sj-flush1! i)
  (if (!= (sj-kind i) sk-mem)
      (begin (sj! " (store ") (sj-stk! i) (sj! " ") (sj-val! i) (sj! ")") (sj-set! i sk-mem 0))))
; écrit les cases [0, n)
(define (sj-flush! n)
  (let ((i 0))
    (while (< i n) (sj-flush1! i) (set! i (+ i 1)))))
; caches de la traduction relus (après un appel au runtime qui a pu collecter) ; g : gc-moves au début
; du tour (fenêtres des régions : une collecte depuis, même pendant un envoi qui a relu les caches,
; fait seulement rendre la main une fois de trop)
(define (sj-refresh!) (sj! " (set! c ip-ctx) (set! l ip-lits) (set! s (load (+ c 56)))") (sj-treload-all!))
(define (sj-tcached? x) (and stjit-tlocal (load u8 (+ stjit-tc x))))
(define (sj-treload! x) (sj! " (set! tv") (sjn! x) (sj! " (load ") (sj-temp! x) (sj! "))"))
(define (sj-treload-all!)
  (if stjit-tlocal
      (let ((x 0) (n (- stjit-base c-fixed)))
        (while (< x n) (if (load u8 (+ stjit-tc x)) (sj-treload! x)) (set! x (+ x 1))))))
; temporaires gardées par la région des blocs j..i : delta +1 à l'ouverture (relues quand aucune région
; ouverte ne les gardait), -1 à la fermeture. Gardée : lue plus d'une fois par envoi ordinaire de la
; région, par tour (chaque envoi la relit, quatre instructions ; chaque lecture en gagne trois ; la
; lecture à l'ouverture de la région se fait une fois par boucle, pas par tour)
(define (sj-region-temps! j i delta)
  (if stjit-tlocal
      (let ((n (- stjit-base c-fixed)) (x 0) (sends 0) (pc (aref stjit-bs j)) (e (aref stjit-be i)) (op 0))
        (while (< x n) (aset! stjit-treads x 0) (set! x (+ x 1)))
        (while (< pc e)
          (set! op (sj-byte pc))
          (cond ((= op op-push-temp)
                 (let ((t (sj-byte (+ pc 1)))) (if (< t n) (aset! stjit-treads t (+ (aref stjit-treads t) 1)))))
                ((or (= op op-send) (= op op-super-send)) (set! sends (+ sends 1))))
          (set! pc (+ pc (op-length op))))
        (set! x 0)
        (while (< x n)
          (if (and (> (aref stjit-treads x) 0) (> (* 3 (aref stjit-treads x)) (* 4 sends)))
              (let ((c (load u8 (+ stjit-tc x))))
                (aset! u8 stjit-tc x (+ c delta))
                (if (and (> delta 0) (= c 0)) (sj-treload! x))))
          (set! x (+ x 1))))))
(define (sj-sync! pc d) (sj! " (set! ip-pc ") (sjn! pc) (sj! ") (set! ip-sp ") (sjn! (+ stjit-base d)) (sj! ")"))
; dans la traduction, le pc courant est le local pc ; ip-pc n'est écrit qu'aux fenêtres d'interruption,
; aux sorties et avant les fonctions du runtime qui le lisent. Un saut en avant reste dans le tour en
; cours (le bloc visé suit) : ip-sp n'est écrit que par un saut arrière (fin d'un tour ou d'une région,
; donc une fenêtre), à la profondeur d'arrivée, la même pour les deux cibles d'un saut conditionnel
(define (sj-goto! t _d) (sj! " (set! pc ") (sjn! t) (sj! ")"))
; pc de reprise après un envoi qui continue : la version structurée ne lit pas pc
(define (sj-next! next) (if (not stjit-structured) (begin (sj! " (set! pc ") (sjn! next) (sj! ")"))))
(define (sj-back-sp! from t d)
  (if (<= t from) (begin (sj! " (set! ip-sp ") (sjn! (+ stjit-base d)) (sj! ")"))))
(define (sj-outer! n)
  (if (= n 0)
      (sj! "c")
      (begin (sj! "(load (+ ") (sj-outer! (- n 1)) (sj! " 64))"))))
; envoi sans argument dont le cache en ligne désigne un accesseur (méthode rapide ^ivar, 30-interp :
; quick!) : le champ est lu sur place, sans stjit-send! ni quick! (≈ 250 instructions) ; mêmes gardes que
; le chemin rapide de SEND_SPECIAL (pas de profil compté, de pas à pas ni d'objet transféré). Un succès
; du cache dit que le site a déjà noté la classe dans son profil ; la classe du cache est celle du
; receveur, donc le champ existe. La cellule peut venir d'un autre site (zones partagées) : sa méthode
; est alors une autre, mais une méthode valable (même époque)
; site de cache en ligne de l'envoi qui reprend à next (le même pour les deux versions d'une boucle :
; structurée et machine à états), ou -1 au-delà de 256 sites
(define (sj-site! next)
  (let ((k (aref stjit-sitex next)))
    (cond ((> k 0) (- k 1))
          ((> stjit-sites 255) -1)
          (else
           (aset! stjit-site-pcs stjit-sites next)
           (set! stjit-sites (+ stjit-sites 1))
           (aset! stjit-sitex next stjit-sites)
           (- stjit-sites 1)))))
(define (sj-send! x argc super next d)
  (if (and (= argc 0) (not super) (>= (sj-site! next) 0))
      (begin
        (sj! " (let ((v 0) (r (load ") (sj-stk! (- d 1)) (sj! ")) (ic (+ ib ") (sjn! (* 32 (sj-site! next))) (sj! ")))")
        ; ordre des gardes : un envoi ordinaire échoue dès le genre de la méthode (époque d'abord : la
        ; méthode d'une cellule n'est lue que si la cellule est encore valable)
        (sj! " (if (= (load (+ ic 24)) mc-epoch)")
        (sj! " (let ((p (>> (load (+ (load (+ ic 16)) ") (sjn! (* 8 (+ m-prim 3))) (sj! ")) 1)))")
        (sj! " (if (and (< p ") (sjn! quick-self) (sj! ") (> p ") (sjn! quick-setter) (sj! ")")
        (sj! " (= (& r 7) 0) (= (load ic) (load r)) (= (load (+ ic 8)) ej) (not (or prof-counting step-proc fwd-live)))")
        (sj! " (set! v (load (+ r (* 8 (- ") (sjn! (+ 3 quick-getter)) (sj! " p))))))))")
        (sj! " (if v (begin (store ") (sj-stk! (- d 1)) (sj! " v) (set! pc ") (sjn! next) (sj! ")) (begin")
        (sj-send-via! "stjit-send!" x argc super next d)
        (sj! ")))"))
      (sj-send-via! "stjit-send!" x argc super next d)))
(define (sj-send-via! fname x argc super next d)
  (sj! " (if (") (sj! fname) (sj! " ") (sjn! x) (sj! " ") (sjn! argc) (sj! (if super " 1 " " 0 ")) (sjn! next) (sj! " ")
  (sjn! (+ stjit-base d)) (sj! " ")
  ; cache en ligne du site n : cellule de 32 octets à ib + 32 n (ib : zone de la fonction, voir
  ; stjit-arena) ; au-delà de 255 sites, pas de cache
  ; puis l'entrée de la traduction (ej : place la zone ib, désigne le profil)
  (cond (super (sj! "0"))
        ((< (sj-site! next) 0) (sj! "0"))
        (else (sj! "(+ ib ") (sjn! (* 32 (sj-site! next))) (sj! ")")))
  (sj! " ej) (return 1))")
  (sj-next! next)
  (sj-refresh!))

(define (sj-byte pc) (load u8 (+ stjit-code pc)))
(define (sj-addr pc) (load u16 (+ stjit-code pc)))

; profondeur de pile avant chaque bytecode (-1 : inatteignable), débuts de blocs (bit 1) et points
; de reprise (bit 2) ; 0 si la méthode ne se compile pas
(define (sj-depth-at pc) (aref stjit-depth pc))
(define (sj-set-depth! pc d)
  (let ((old (aref stjit-depth pc)))
    (cond ((< old 0) (aset! stjit-depth pc d) 1)
          ((= old d) 1)
          (else 0))))
(define (sj-lead! pc bit) (aset! u8 stjit-lead pc (| (load u8 (+ stjit-lead pc)) bit)))
(define (sj-lead pc) (load u8 (+ stjit-lead pc)))

(define (sj-analyze! len)
  (let ((pc 0) (d 0) (ok 1) (op 0) (n 0))
    (sj-lead! 0 1)
    (while (and ok (< pc len))
      (set! op (sj-byte pc))
      (if (or (>= op op-count) (= op op-irq-return) (= op op-discard-return))
          (set! ok 0)
          (begin
            (set! n (+ pc (op-length op)))
            (if (> n len) (set! ok 0))
            ; profondeur : celle venue d'un saut, sinon la suite
            (if (and ok (>= d 0)) (set! ok (sj-set-depth! pc d)))
            (set! d (sj-depth-at pc))
            (if (and ok (>= d 0))
                (let ((y (if (= (op-kind op) k-pair) (sj-byte (+ pc 2)) 0)))
                  (set! d (+ d (op-delta op y)))
                  (if (or (< d 0) (> d 250)) (set! ok 0))
                  (cond ((or (= op op-jump) (= op op-jump-false) (= op op-jump-true))
                         (let ((t (sj-addr (+ pc 1))))
                           (if (>= t len) (set! ok 0)
                               (begin
                                 (if (not (sj-set-depth! t d)) (set! ok 0))
                                 (sj-lead! t 1)
                                 (if (< n len) (sj-lead! n 1))
                                 (if (= op op-jump) (set! d -1))))))
                        ((or (= op op-return-top) (= op op-return-self) (= op op-block-return))
                         (if (< n len) (sj-lead! n 1))
                         (set! d -1))
                        ; retour non local : maison morte = envoi de cannotReturn:, dont la
                        ; valeur revient au BLOCK_RETURN qui suit (point de reprise)
                        ((or (= op op-send) (= op op-super-send) (= op op-send-arith) (= op op-send-special)
                             (= op op-return-home))
                         (if (< n len) (sj-lead! n 2)))
                        ; INT_ARITH : pas de point de reprise, sauf une comparaison suivie d'un saut
                        ; conditionnel (fusionnés comme pour SEND_ARITH ; le repli reprend au saut)
                        ((= op op-int-arith)
                         (if (and (< n len) (or (= (sj-byte n) op-jump-false) (= (sj-byte n) op-jump-true)))
                             (sj-lead! n 2))))))
            (set! pc n))))
    ok))

; chemin rapide de SEND_ARITH k (a, b : SmallIntegers tagués), valeur taguée ou 0 ; comparaisons
; données à part (sj-cond!)
; opérandes a et b d'une opération : écrits tels quels quand ils sont déjà un local ou une constante
; (stjit-ai, stjit-bi : leur profondeur), sinon liés par sj-ab-let! (le compilateur Lisp ne propage pas
; les copies : une let d'un local coûte deux instructions de la VM par opérande). a n'est pas écrit tel
; quel s'il est le local y où ira le résultat
(define stjit-ai -1)
(define stjit-bi -1)
(define (sj-simple? i)
  (let ((k (sj-kind i)))
    (or (= k sk-int) (= k sk-self) (and (= k sk-temp) (sj-tcached? (aref stjit-arg i))))))
(define (sj-ab-let! d extra)
  (set! stjit-ai (if (sj-simple? (- d 2)) (- d 2) -1))
  (set! stjit-bi (if (or (sj-simple? (- d 1)) (= (sj-kind (- d 1)) sk-reg)) (- d 1) -1))
  (if (and (>= stjit-ai 0) (>= stjit-bi 0) (= extra 0))
      (sj! " (begin")
      (begin
        (sj! " (let (")
        (if (< stjit-ai 0) (begin (sj! "(a ") (sj-val! (- d 2)) (sj! ")")))
        (if (< stjit-bi 0) (begin (sj! " (b ") (sj-val! (- d 1)) (sj! ")")))
        (if extra (sj! extra))
        (sj! ")"))))
(define (sj-A!) (if (< stjit-ai 0) (sj! "a") (sj-val! stjit-ai)))
(define (sj-B!) (if (< stjit-bi 0) (sj! "b") (sj-val! stjit-bi)))
; b - 1 (b SmallInteger tagué) : calculé ici pour une constante
(define (sj-B-1!)
  (if (and (>= stjit-bi 0) (= (sj-kind stjit-bi) sk-int))
      (sjn! (- (aref stjit-arg stjit-bi) 1))
      (begin (sj! "(- ") (sj-B!) (sj! " 1)"))))
(define (sj-arith! k)
  (cond ((= k 0) (sj! "(+? ") (sj-A!) (sj! " ") (sj-B-1!) (sj! " 0)"))
        ((= k 1) (sj! "(-? ") (sj-A!) (sj! " ") (sj-B-1!) (sj! " 0)"))
        ((= k 8) (sj! "(let ((t (*? (>> ") (sj-A!) (sj! " 1) ") (sj-B-1!) (sj! " 1))) (if (= t 1) 0 (| t 1)))"))
        (else (sj! "(if ") (sj-cond! k) (sj! " st-true st-false)"))))
(define (sj-cmp! op) (sj! "(") (sj! op) (sj! " ") (sj-A!) (sj! " ") (sj-B!) (sj! ")"))
(define (sj-cond! k)
  (cond ((= k 2) (sj-cmp! "<"))
        ((= k 3) (sj-cmp! ">"))
        ((= k 4) (sj-cmp! "<="))
        ((= k 5) (sj-cmp! ">="))
        ((= k 6) (sj-cmp! "="))
        ; == : transférés suivis (becomeForward: paresseux)
        ((= k 9) (sj! "(or ") (sj-cmp! "=") (sj! " (and fwd-live (fwd-same? ") (sj-A!) (sj! " ") (sj-B!) (sj! ")))"))
        (else (sj-cmp! "!="))))
(define (sj-compare? k) (and (>= k 2) (<= k 9) (!= k 8)))
; test « deux SmallIntegers » (une constante entière n'est pas testée) ; == n'en a pas besoin
(define (sj-ints! k d)
  (cond ((= k 9) (sj! "1"))
        ((= (sj-kind (- d 1)) sk-int) (sj! "(& ") (sj-A!) (sj! " 1)"))
        ((= (sj-kind (- d 2)) sk-int) (sj! "(& ") (sj-B!) (sj! " 1)"))
        (else (sj! "(& (& ") (sj-A!) (sj! " ") (sj-B!) (sj! ") 1)"))))
; opérandes du chemin lent : écrits dans le contexte s'ils n'y sont pas
(define (sj-spill-ab! d)
  (if (!= (sj-kind (- d 2)) sk-mem) (begin (sj! " (store ") (sj-stk! (- d 2)) (sj! " ") (sj-A!) (sj! ")")))
  (if (!= (sj-kind (- d 1)) sk-mem) (begin (sj! " (store ") (sj-stk! (- d 1)) (sj! " ") (sj-B!) (sj! ")"))))

; --- SEND_SPECIAL lit argc en ligne. La primitive attendue du sélecteur (sj-special-prim) est
; cherchée dans le verdict de l'interpréteur (sp-cache, 30-interp : même entrée, même génération
; mc-epoch) pour la classe du receveur ; si c'est elle, son effet est calculé ici (mêmes conditions
; de réussite que la primitive ; un cas qu'on ne traite pas en ligne donne 0) ; sinon (verdict
; absent ou autre, primitive qui échouerait, profileur, pas à pas, transfert paresseux) : pile écrite
; et stjit-special!, qui refait tout par le chemin de l'interpréteur ou envoie.
(define (sj-special-prim sel)
  (cond ((or (st-str= sel "at:") (st-str= sel "basicAt:")) 23)
        ((or (st-str= sel "at:put:") (st-str= sel "basicAt:put:")) 24)
        ((or (st-str= sel "size") (st-str= sel "basicSize")) 22)
        ((st-str= sel "class") 21)
        ((st-str= sel "\\\\") 5)
        ((st-str= sel "//") 4)
        ((st-str= sel "bitAnd:") 12)
        ((st-str= sel "bitOr:") 13)
        ((st-str= sel "bitXor:") 14)
        ((st-str= sel "bitShift:") 15)
        (else 0)))
; champs fixes de la classe k (class-fixed)
(define (sj-fixed!) (sj! "(>> (load (+ k ") (sjn! (* 8 (+ cls-fixed 3))) (sj! ")) 1)"))
; valeur de la primitive p (receveur r, classe k, arguments a b ; garde de sj-special! faite :
; receveur objet pour 22-24, deux SmallIntegers pour les opérations), ou 0
(define (sj-special-value! p)
  (cond ((= p 21) (sj! "k"))
        ((= p 22)
         (sj! "(let ((m (load (+ r 16)))) (| (<< (- (>> m 8) (if (= (& m 3) 1) 0 ")
         (sj-fixed!) (sj! ")) 1) 1))"))
        ((= p 23)
         (sj! "(if (or (not (& a 1)) (< a 3)) 0 (let ((m (load (+ r 16))) (n (>> a 1)))")
         (sj! " (cond ((= (& m 3) 0) (let ((f ") (sj-fixed!)
         (sj! ")) (if (<= n (- (>> m 8) f)) (load (+ r (<< (+ n f 2) 3))) 0)))")
         (sj! " ((= (& m 3) 1) (if (<= n (>> m 8)) (| (<< (load u8 (+ r (+ 23 n))) 1) 1) 0)) (else 0))))"))
        ((= p 24)
         ; pointeurs seulement ; objet surveillé ou gelé : par l'interpréteur (barrier!, refus)
         (sj! "(if (or (not (& a 1)) (< a 3)) 0 (let ((m (load (+ r 16))) (n (>> a 1)))")
         (sj! " (if (or (& m 3) (& m ") (sjn! (| meta-watched meta-frozen)) (sj! ")) 0 (let ((f ") (sj-fixed!)
         (sj! ")) (if (<= n (- (>> m 8) f)) (let ((q (+ r (<< (+ n f 2) 3)))) (store q b) (wb-at! r q b) b) 0)))))"))
        ((= p 12) (sj! "(& r a)"))
        ((= p 13) (sj! "(| r a)"))
        ((= p 14) (sj! "(| (^ r a) 1)"))
        (else (sj! "(prim-int ") (sjn! p) (sj! " (>> r 1) (>> a 1))"))))
(define (sj-special! x argc next d)
  (let ((p (sj-special-prim (oop-at stjit-lits x))) (base (- d (+ argc 1))) (i 0))
    (if (or (= p 0) (> argc 2))
        (begin (sj-flush! d) (sj-send-via! "stjit-special!" x argc 0 next d))
        (begin
          (sj-flush! base)
          (sj! " (let ((r ") (sj-val! base) (sj! ")")
          (if (> argc 0) (begin (sj! " (a ") (sj-val! (+ base 1)) (sj! ")")))
          (if (> argc 1) (begin (sj! " (b ") (sj-val! (+ base 2)) (sj! ")")))
          (sj! " (v 0))")
          ; garde selon la primitive : receveur objet (22-24), deux SmallIntegers (opérations), tout (class)
          (sj! " (if ")
          (cond ((>= p 22) (sj! "(= (& r 3) 0)"))
                ((= p 21) (sj! "1"))
                (else (sj! "(& (& r a) 1)")))
          (sj! " (let ((k ")
          (cond ((>= p 22) (sj! "(load r)"))
                ((= p 21) (sj! "(if (& r 3) (if (& r 1) cls-smallint cls-smallfloat) (load r))"))
                (else (sj! "cls-smallint")))
          (sj! ")")
          (if (>= (sj-site! next) 0)
              ; verdict du site, posé par stjit-special! : [classe][entrée ej][primitive][mc-epoch]
              ; (une méthode posée par stjit-send! n'est jamais un numéro de 1 à 24) ; profileur, pas
              ; à pas et transfert paresseux vident les caches (mc-flush!) et ne laissent pas reposer
              ; de verdict : ils ne sont pas relus ici
              (begin
                (sj! " (ic (+ ib ") (sjn! (* 32 (sj-site! next))) (sj! ")))")
                (sj! " (if (and (= (load ic) k) (= (load (+ ic 16)) ") (sjn! p)
                (sj! ") (= (load (+ ic 24)) mc-epoch) (= (load (+ ic 8)) ej)) (set! v ") (sj-special-value! p) (sj! "))))"))
              ; au-delà de 255 sites : ensemble de sp-cache (30-interp, deux voies), la voie 1 si la
              ; voie 0 est pour un autre couple
              (begin
                (sj! " (s1 ") (sj-lit! x) (sj! ")) (if (not (or prof-counting step-proc fwd-live)) (let ((e (+ sp-cache (<< (& (>> (^ k s1) 4) ") (sjn! (- sp-cache-size 1))
                (sj! ") 6)))) (if (or (!= (load e) k) (!= (load (+ e 8)) s1)) (set! e (+ e 32)))")
                (sj! " (if (and (= (load e) k) (= (load (+ e 8)) s1) (= (load (+ e 24)) mc-epoch) (= (load (+ e 16)) ")
                (sjn! p) (sj! ")) (set! v ") (sj-special-value! p) (sj! "))))))")))
          ; receveur et arguments écrits dans le contexte dans les deux cas : la pile reste celle de
          ; l'interpréteur (au-dessus de sp, une case garde la valeur de l'envoi, pas une plus ancienne
          ; que le GC et la mesure de la mémoire retenue des vats verraient encore)
          (set! i 0)
          (while (<= i argc)
            (if (!= (sj-kind (+ base i)) sk-mem)
                (begin (sj! " (store ") (sj-stk! (+ base i)) (sj! (if (= i 0) " r)" (if (= i 1) " a)" " b)")))))
            (set! i (+ i 1)))
          (sj! " (if v (begin (store ") (sj-stk! base) (sj! " v) (set! pc ") (sjn! next) (sj! ")) (begin")
          (sj-send-via! "stjit-special!" x argc 0 next d)
          (sj! ")))")
          (sj-set! base sk-mem 0)))))

; code d'un bytecode (profondeur d avant lui, `next` = pc suivant) ; 1 s'il termine le bloc par un
; saut ou un retour, 2 s'il a aussi fait le saut conditionnel qui le suit (fusion)
(define (sj-op! pc op d next e)
  (let ((x (if (>= (op-kind op) k-byte) (sj-byte (+ pc 1)) 0))
        (y (if (= (op-kind op) k-pair) (sj-byte (+ pc 2)) 0)))
    (cond ((= op op-push-self) (sj-set! d sk-self 0) 0)
          ((= op op-push-nil) (sj-set! d sk-nil 0) 0)
          ((= op op-push-true) (sj-set! d sk-true 0) 0)
          ((= op op-push-false) (sj-set! d sk-false 0) 0)
          ((= op op-push-lit)
           (let ((v (oop-at stjit-lits x)))
             (if (int? v) (sj-set! d sk-int v) (sj-set! d sk-lit x)))
           0)
          ((= op op-push-temp) (sj-set! d sk-temp x) 0)
          ((= op op-push-ivar) (sj-set! d sk-ivar x) 0)
          ((= op op-push-global) (sj-set! d sk-global x) 0)
          ((= op op-push-outer)
           (sj! " (store ") (sj-stk! d) (sj! " (load (+ ") (sj-outer! x) (sj! " ") (sjn! (* 8 (+ 3 c-fixed y))) (sj! ")))")
           (sj-set! d sk-mem 0)
           0)
          ((= op op-store-temp)
           (sj-flush! (- d 1))
           (if (sj-tcached? x)
               (begin (sj! " (set! tv") (sjn! x) (sj! " ") (sj-val! (- d 1)) (sj! ") (store ") (sj-temp! x) (sj! " tv") (sjn! x) (sj! ")"))
               (begin (sj! " (store ") (sj-temp! x) (sj! " ") (sj-val! (- d 1)) (sj! ")")))
           0)
          ((= op op-store-ivar)
           (sj-flush! (- d 1))
           (sj! " (if (& (load (+ s 16)) ") (sjn! (| meta-watched meta-frozen)) (sj! ") (begin (set! ip-pc pc) (barrier-hit! s))) (let ((v ")
           (sj-val! (- d 1)) (sj! ")) (store (+ s ") (sjn! (* 8 (+ x 3))) (sj! ") v) (wb-at! s (+ s ") (sjn! (* 8 (+ x 3))) (sj! ") v))")
           0)
          ((= op op-store-global)
           (sj-flush! (- d 1))
           (sj! " (let ((v ") (sj-val! (- d 1)) (sj! ") (a ") (sj-lit! x) (sj! ")) (store (+ a 32) v) (wb-at! a (+ a 32) v))")
           0)
          ((= op op-store-outer)
           (sj-flush! (- d 1))
           ; contexte englobant mémorisé (écriture sans barrière : ctx-touch!, 15-gc)
           (sj! " (let ((sjo ") (sj-outer! x) (sj! ")) (store (+ sjo ") (sjn! (* 8 (+ 3 c-fixed y))) (sj! ") ") (sj-val! (- d 1))
           (sj! ") (ctx-touch! sjo))")
           0)
          ((= op op-pop) 0)
          ((= op op-dup)
           (if (= (sj-kind (- d 1)) sk-mem)
               (begin (sj! " (store ") (sj-stk! d) (sj! " ") (sj-val! (- d 1)) (sj! ")") (sj-set! d sk-mem 0))
               (sj-set! d (sj-kind (- d 1)) (aref stjit-arg (- d 1))))
           0)
          ((or (= op op-send) (= op op-super-send))
           (sj-flush! d)
           (sj-send! x y (= op op-super-send) next d)
           0)
          ((= op op-send-special) (sj-special! x y next d) 0)
          ((or (= op op-send-arith) (= op op-int-arith))
           (let ((jop (if (< next e) (sj-byte next) 0)) (int (= op op-int-arith)))
             (sj-flush! (- d 2))
             (sj-ab-let! d 0)
             (if (and (sj-compare? y) (or (= jop op-jump-false) (= jop op-jump-true)) (not stjit-structured))
                 ; comparaison suivie d'un saut conditionnel : le saut est fait directement
                 (let ((t (sj-addr (+ next 1))) (f (+ next 3)))
                   (sj! " (if ") (sj-ints! y d) (sj! " (begin (if ") (sj-cond! y) (sj! " (set! pc ")
                   (sjn! (if (= jop op-jump-true) t f)) (sj! ") (set! pc ") (sjn! (if (= jop op-jump-true) f t))
                   (sj! "))") (sj-back-sp! next t (- d 2)) (sj! ") (begin")
                   (sj-spill-ab! d)
                   (if int (sj-int-slow! x next d) (sj-send! x 1 0 next d))
                   (sj! ")))")
                   (sj-set! (- d 2) sk-mem 0)
                   0)
                 (if (and stjit-structured (< (- d 2) stjit-nregs) (not int))
                     (begin
                       (sj! " (set! y") (sjn! (- d 2)) (sj! " (if ") (sj-ints! y d) (sj! " ") (sj-arith! y) (sj! " 0))")
                       (sj! " (if (not y") (sjn! (- d 2)) (sj! ") (begin")
                       (sj-spill-ab! d)
                       (sj-send! x 1 0 next d)
                       (sj! " (set! y") (sjn! (- d 2)) (sj! " (load ") (sj-stk! (- d 2)) (sj! "))")
                       (sj! ")))")
                       (sj-set! (- d 2) sk-reg 0)
                       0)
                     (begin
                       (sj! " (let ((r 0)) (if ") (sj-ints! y d) (sj! " (set! r ") (sj-arith! y) (sj! "))")
                       (sj! " (if r (begin (store ") (sj-stk! (- d 2)) (sj! " r) (set! pc ") (sjn! next) (sj! ")) (begin")
                       (sj-spill-ab! d)
                       (if int (sj-int-slow! x next d) (sj-send! x 1 0 next d))
                       (sj! "))))")
                       (sj-set! (- d 2) sk-mem 0)
                       0)))))
          ((or (= op op-return-top) (= op op-block-return))
           (sj! " (let ((v ") (sj-val! (- d 1)) (sj! "))") (sj-sync! next (- d 1)) (sj! " (finish-return! v) (return 1))") 1)
          ((= op op-return-self)
           (sj-sync! next d) (sj! " (finish-return! s) (return 1)") 1)
          ; retour non local : par l'interpréteur (pile écrite, ip-pc sur le BLOCK_RETURN qui suit) ;
          ; le contexte actif change toujours (maison, nonLocalReturn: ou cannotReturn:)
          ((= op op-return-home)
           (sj-flush! d)
           (sj-sync! next d)
           (sj! " (op-h-return-home) (return 1)") 1)
          ((= op op-jump)
           (sj-flush! d)
           (sj-goto! (sj-addr (+ pc 1)) d) (sj-back-sp! pc (sj-addr (+ pc 1)) d) 1)
          ((or (= op op-jump-false) (= op op-jump-true))
           (sj-flush! (- d 1))
           (sj! " (let ((v ") (sj-val! (- d 1)) (sj! ")) (cond ((= v ")
           (sj! (if (= op op-jump-false) "st-false" "st-true")) (sj! ") (set! pc ") (sjn! (sj-addr (+ pc 1)))
           (sj! ")) ((= v ") (sj! (if (= op op-jump-false) "st-true" "st-false")) (sj! ") (set! pc ") (sjn! next)
           (sj! ")) (else (stjit-nonbool! ") (sjn! pc) (sj! " v ") (sjn! (+ stjit-base (- d 1)))
           (sj! ") (return 1)))") (sj-back-sp! pc (sj-addr (+ pc 1)) (- d 1)) (sj! ")")
           1)
          ((= op op-push-block)
           (sj-flush! d)
           (sj-sync! next d)
           (sj! " (gc-check!)") (sj-refresh!)
           ; contexte capturé par la closure : jamais recyclé (ctx-escape!)
           (sj! " (store (+ c 16) (| (load (+ c 16)) ") (sjn! meta-escaped) (sj! "))")
           (sj! " (let ((k (oop-alloc cls-block ") (sjn! fmt-ptr)
           (sj! " 4))) (store (+ k 24) c) (store (+ k 32) ") (sj-lit! x)
           (sj! ") (store (+ k 40) s) (store ") (sj-stk! d) (sj! " k))")
           (sj-set! d sk-mem 0)
           0)
          ; bytecodes des méthodes optimisées (32-optimized)
          ((= op op-test-class)
           (sj! " (store ") (sj-stk! d) (sj! " (if (= (oop-class ") (sj-val! (- d 1)) (sj! ") ") (sj-lit! x)
           (sj! ") st-true st-false))")
           (sj-set! d sk-mem 0)
           0)
          ; contrôles en ligne (objet de pointeurs assez grand), sinon opt-ivar-at (défaut de l'optimiseur)
          ((= op op-push-ivar-of)
           (sj! " (store ") (sj-stk! d) (sj! " (let ((o (load ") (sj-temp! x)
           (sj! "))) (if (and (= (& o 7) 0) (= (& (load (+ o 16)) 3) 0) (< ") (sjn! y)
           (sj! " (>> (load (+ o 16)) 8))) (load (+ o ") (sjn! (+ 24 (* 8 y))) (sj! ")) (begin (set! ip-pc pc) (opt-ivar-at o ") (sjn! y) (sj! ")))))")
           (sj-set! d sk-mem 0)
           0)
          ((= op op-store-ivar-of)
           (sj-flush! (- d 1))
           (sj! " (set! ip-pc pc) (opt-ivar-at-put! (load ") (sj-temp! x) (sj! ") ") (sjn! y) (sj! " ") (sj-val! (- d 1)) (sj! ")")
           0)
          ((= op op-push-context)
           (sj! " (ctx-escape-chain! c) (store ") (sj-stk! d) (sj! " c)")
           (sj-set! d sk-mem 0)
           0)
          (else (sj! " (return 1)") 1))))

; bloc [s, e) : entrées = s et les points de reprise du bloc. Les blocs se suivent dans l'ordre du
; code, chacun gardé par un test de ip-pc : un bloc qui finit sur le suivant (ou saute en avant)
; continue dans le même tour, seuls les sauts arrière (et les entrées) repassent par le début de la
; boucle (fenêtre d'interruption ; entre deux blocs aussi pendant un profil) ; un tour où aucun bloc
; ne correspond rend la main (q nul)
(define (sj-block! s e)
  (let ((pc s) (ended 0) (op 0) (n 0) (resumes 0) (last s))
    (sj! "(if (or (= pc ") (sjn! s) (sj! ")")
    (set! pc (+ s 1))
    (while (< pc e)
      (if (= (sj-lead pc) 2) (begin (sj! " (= pc ") (sjn! pc) (sj! ")") (set! resumes 1)))
      (set! pc (+ pc 1)))
    (sj! ") (begin (set! q 1)")
    ; sans point de reprise, le bloc est entré à son début : pas de second test
    (if resumes (begin (sj! " (if (= pc ") (sjn! s) (sj! ") (begin")) (sj! " (if 1 (begin"))
    (sj-reset-stack! (sj-depth-at s))
    (set! pc s)
    (while (< pc e)
      (set! op (sj-byte pc))
      (set! n (+ pc (op-length op)))
      (if (and (> pc s) (= (sj-lead pc) 2))
          (begin
            (sj! ")) (if (= pc ") (sjn! pc) (sj! ") (begin")
            (sj-reset-stack! (sj-depth-at pc))))
      (set! ended (sj-op! pc op (sj-depth-at pc) n e))
      (set! last pc)
      (set! pc n))
    ; fin sans saut ni retour : bloc suivant (après un envoi, ip-pc y est déjà)
    (if (not ended)
        (begin (sj-flush! (sj-depth-at e)) (sj-goto! e (sj-depth-at e))))
    ; pendant un profil seulement, fenêtre d'interruption entre deux blocs (pile écrite, ip-pc à jour) :
    ; l'échantillon voit la ligne du bloc qui finit, comme avant les blocs enchaînés (étape 5) ; un
    ; changement de processus rend la main, les caches sont relus (collecte possible)
    (sj! ")) (if prof-on (begin (set! ip-pc pc) (set! ip-sp ") (sjn! (+ stjit-base (sj-exit-depth last e ended)))
    (sj! ") (sti) (cli) (if (!= ip-ctx c0) (return 1))")
    (sj-refresh!)
    (sj! "))))\n")))

; blocs atteignables dans l'ordre du code (stjit-bs, stjit-be) ; stjit-bidx : rang + 1 du bloc qui
; commence à un pc (0 : aucun) ; rend leur nombre
(define (sj-blocks! len)
  (let ((pc 0) (s 0) (nb 0) (i 0))
    (while (<= i len) (aset! stjit-bidx i 0) (set! i (+ i 1)))
    (while (< pc len)
      (set! s pc)
      (set! pc (+ pc (op-length (sj-byte pc))))
      (while (and (< pc len) (!= (load u8 (+ stjit-lead pc)) 1) (!= (load u8 (+ stjit-lead pc)) 3))
        (set! pc (+ pc (op-length (sj-byte pc)))))
      (if (>= (sj-depth-at s) 0)
          (begin
            (aset! stjit-bs nb s)
            (aset! stjit-be nb pc)
            (aset! stjit-bidx s (+ nb 1))
            (set! nb (+ nb 1)))))
    nb))

; une région par saut arrière qui finit un bloc (du bloc de sa cible à ce bloc), si elle s'emboîte
; avec les régions déjà retenues (disjointes ou l'une dans l'autre) ; sinon le saut repasse par le
; début de la fonction comme avant. stjit-rb : numéro + 1 de la région d'un bloc qui finit sur son
; saut arrière
(define (sj-regions! nb)
  (let ((i 0) (nr 0))
    (while (< i nb)
      (aset! stjit-rb i 0)
      (let ((pc (aref stjit-bs i)) (last 0) (e (aref stjit-be i)))
        (while (< pc e) (set! last pc) (set! pc (+ pc (op-length (sj-byte pc)))))
        (let ((op (sj-byte last)))
          (if (or (= op op-jump) (= op op-jump-false) (= op op-jump-true))
              (let ((t (sj-addr (+ last 1))))
                (if (and (<= t last) (> (aref stjit-bidx t) 0))
                    (let ((j (- (aref stjit-bidx t) 1)) (k 0) (ok 1))
                      (while (and ok (< k nr))
                        (let ((a (aref stjit-rs k)) (b (aref stjit-re k)))
                          (if (not (or (< i a) (> j b) (and (<= a j) (<= i b)) (and (<= j a) (<= b i))))
                              (set! ok 0)))
                        (set! k (+ k 1)))
                      (if ok
                          (begin
                            (aset! stjit-rs nr j)
                            (aset! stjit-re nr i)
                            (aset! stjit-rb i (+ nr 1))
                            (set! nr (+ nr 1))))))))))
      (set! i (+ i 1)))
    (set! stjit-nregions nr)))
(define stjit-nregions 0)

; --- boucles structurées (#65, réorientée : blocs enchaînés). Une région (boucle d'un saut arrière)
; entrée par sa tête a une seconde version, émise avant celle de la machine à états : des while et if
; Lisp tirés des bytecodes (formes des structures inlinées par les compilateurs : ifTrue:ifFalse:,
; ifTrue:, and:/or:, whileTrue:, to:do:, boucles emboîtées), sans pc à tester à chaque bloc ni fenêtre
; de profil. Sortie normale : pc à la fin de la région (la machine à états qui suit n'y trouve aucun de
; ses blocs). Tout ce qui rend la main (envoi, retour, booléen attendu, fenêtre d'interruption qui voit
; un autre contexte ou une collecte) écrit le contexte exact comme la machine à états : la reprise se
; fait par elle, au pc écrit. Une forme qu'on ne sait pas structurer abandonne la version (texte retiré,
; état rendu) : la machine à états seule, comme avant. Pas pendant un profil (fenêtres par bloc).
(define stjit-structured 0)
(define stjit-sfail 0)
(define stjit-rh 0)
(define stjit-rend 0)
(define stjit-nloops 0)
(define stjit-max-structured 800)
(define (sj-sbail!) (set! stjit-sfail 1))
; région dont la tête est pc (indice), ou -1
(define (sj-region-at pc)
  (let ((k 0) (r -1))
    (while (< k stjit-nregions)
      (if (= (aref stjit-rh k) pc) (set! r k))
      (set! k (+ k 1)))
    r))
; pile [0, d) écrite dans le contexte et oubliée (jonction)
(define (sj-sjoin! d) (sj-flush! d) (sj-reset-stack! d))
; fenêtre d'interruption d'un saut arrière vers la tête h (profondeur dh) : rend la main si un autre
; contexte est actif ou si une collecte a eu lieu (la machine à états reprend à h)
(define (sj-swindow! h dh)
  (sj! " (if (irq-wanted) (begin (set! ip-pc ") (sjn! h) (sj! ") (set! ip-sp ") (sjn! (+ stjit-base dh))
  (sj! ") (sti) (cli) (if (or (!= ip-ctx c0) (!= gc-moves g)) (return 1))))"))
; saut conditionnel à A (valeur au sommet, profondeur d avec elle) : (if (pris) PRIS NON-PRIS) ; le
; texte des deux branches est émis par l'appelant entre sj-scond! et sj-scond-end!
; mode rendu (1 : comparaison fusionnée, v vaut 0 ou 1, voir sj-sfuse!) à passer aux deux suivantes
(define stjit-fusedv 0)
(define (sj-scond! a op d)
  (sj-flush! (- d 1))
  (if stjit-fusedv
      (let ((fm stjit-fusedv))
        (set! stjit-fusedv 0)
        (sj! (if (= op op-jump-false) " (if (not v) (begin" " (if v (begin"))
        fm)
      (begin
        (sj! " (let ((v ") (sj-val! (- d 1)) (sj! "))")
        (sj! " (if (= v ") (sj! (if (= op op-jump-false) "st-false" "st-true")) (sj! ") (begin")
        0)))
(define (sj-sthen! op fm)
  (if fm (sj! ") (begin")
      (begin (sj! ") (if (= v ") (sj! (if (= op op-jump-false) "st-true" "st-false")) (sj! ") (begin"))))
(define (sj-scond-end! a d fm)
  (if fm (sj! (if (= fm 2) "))))" ")))"))
      (begin (sj! ") (begin (stjit-nonbool! ") (sjn! a) (sj! " v ") (sjn! (+ stjit-base (- d 1))) (sj! ") (return 1)))))"))))
; comparaison SEND_ARITH / INT_ARITH (pc, profondeur d) suivie du saut conditionnel à n : v vaut 1 ou 0
; (chemin rapide : la comparaison elle-même, en expression), ou le booléen rendu par l'envoi, ramené à
; 1 ou 0 (sinon mustBeBoolean par la machine à états) ; les let de a, b et v restent ouvertes jusqu'à
; sj-scond-end! (mode 2 : une de plus que le mode 1)
(define (sj-sfuse! pc op d n)
  (let ((x (sj-byte (+ pc 1))) (y (sj-byte (+ pc 2))))
    (sj-flush! (- d 2))
    (sj-ab-let! d 0)
    (sj! " (let ((v (if ") (sj-ints! y d) (sj! " ") (sj-cond! y) (sj! " (begin")
    (sj-spill-ab! d)
    (if (= op op-int-arith)
        (begin (sj-int-slow! x n d) (sj! " 0"))
        (begin
          (sj-send! x 1 0 n d)
          (sj! " (let ((u (load ") (sj-stk! (- d 2)) (sj! "))) (if (= u st-true) 1 (if (= u st-false) 0")
          (sj! " (begin (stjit-nonbool! ") (sjn! n) (sj! " u ") (sjn! (+ stjit-base (- d 2))) (sj! ") (return 1) 0))))")))
    (sj! "))))")
    (sj-set! (- d 2) sk-mem 0)
    (set! stjit-fusedv 2)))
; sortie de la boucle de rang k (sa variable w<k>) ; la boucle extérieure (k = 0) pose pc à sa fin
(define (sj-sexit! k t)
  (sj! " (set! w") (sjn! k) (sj! " 0)")
  (if (= k 0) (begin (sj! " (set! pc ") (sjn! t) (sj! ")"))))
; séquence [p, q) de la boucle de rang k (tête h, fin e) ; q = e : niveau du corps de la boucle, où
; une sortie et le saut arrière sont permis
(define (sj-sseq! p q k h e)
  (let ((pc p) (op 0) (n 0) (d 0) (done 0) (fm 0))
    (while (and (not done) (not stjit-sfail) (< pc q))
      (set! op (sj-byte pc))
      (set! n (+ pc (op-length op)))
      (set! d (sj-depth-at pc))
      (cond
        ((< d 0) (sj-sbail!))
        ; boucle emboîtée qui commence ici
        ((and (!= pc h) (>= (sj-region-at pc) 0))
         (let ((r (sj-region-at pc)))
           (if (> (aref stjit-rend r) q) (sj-sbail!)
               (begin
                 (set! pc (sj-sloop! (+ k 1) pc (aref stjit-rend r)))))))
        ((or (= op op-jump-false) (= op op-jump-true))
         (let ((t (sj-addr (+ pc 1))))
           (cond
             ; saut arrière conditionnel en fin de corps (whileTrue sans argument) : pris = un tour de plus
             ((and (= t h) (= n e) (= q e))
              (set! fm (sj-scond! pc op d)) (sj-sjoin! (- d 1)) (sj-swindow! h (sj-depth-at h))
              (sj-sthen! op fm) (sj-sexit! k e) (sj-scond-end! pc d fm) (set! done 1))
             ((<= t pc) (sj-sbail!))
             ; sortie de la boucle (au niveau du corps) : le reste de la séquence dans l'autre branche
             ((>= t q)
              (if (and (= t e) (= q e))
                  (begin
                    (set! fm (sj-scond! pc op d)) (sj-sjoin! (- d 1)) (sj-sexit! k t) (sj-sthen! op fm)
                    (sj-reset-stack! (- d 1))
                    (sj-sseq! n q k h e)
                    (sj-scond-end! pc d fm) (set! done 1))
                  (sj-sbail!)))
             ; ifTrue:ifFalse: (un JUMP en avant juste avant la cible) ou ifTrue: seul
             (else
              (let ((j (- t 3)) (f 0))
                (if (and (> j pc) (= (sj-byte j) op-jump) (> (sj-addr (+ j 1)) t) (<= (sj-addr (+ j 1)) q)
                         (= (sj-depth-at t) (- d 1)))
                    (set! f (sj-addr (+ j 1))))
                (set! fm (sj-scond! pc op d))
                (sj-sjoin! (- d 1))
                (if f
                    (begin
                      ; pris : la branche de t ; non pris : de n au JUMP
                      (sj-sseq! t f k h e) (sj-sjoin! (sj-depth-at f))
                      (sj-sthen! op fm)
                      (sj-reset-stack! (- d 1))
                      (sj-sseq! n j k h e) (sj-sjoin! (sj-depth-at f))
                      (sj-scond-end! pc d fm)
                      (sj-reset-stack! (sj-depth-at f))
                      (set! pc f))
                    (begin
                      (sj-sthen! op fm)
                      (sj-reset-stack! (- d 1))
                      (sj-sseq! n t k h e) (sj-sjoin! (sj-depth-at t))
                      (sj-scond-end! pc d fm)
                      (sj-reset-stack! (sj-depth-at t))
                      (set! pc t))))))))
        ; comparaison suivie d'un saut conditionnel qui n'est cible d'aucun saut : fusionnées
        ((and (or (= op op-send-arith) (= op op-int-arith)) (sj-compare? (sj-byte (+ pc 2))) (< n q)
              (or (= (sj-byte n) op-jump-false) (= (sj-byte n) op-jump-true))
              (= (& (sj-lead n) 1) 0) (= (sj-depth-at n) (- d 1)))
         (sj-sfuse! pc op d n)
         (set! pc n))
        ((= op op-jump)
         (let ((t (sj-addr (+ pc 1))))
           (cond ((and (= t h) (= n e) (= q e))
                  (sj-sjoin! d) (sj-swindow! h (sj-depth-at h)) (set! done 1))
                 (else (sj-sbail!)))))
        (else
         (if (sj-op! pc op d n q)
             ; retour : rien ne suit dans cette séquence
             (if (< n q) (sj-sbail!) (set! done 1))
             (set! pc n)))))
    ; fin de séquence sans saut : suite (jonction faite par l'appelant)
    (if (and (not done) (!= pc q)) (sj-sbail!))
    pc))
; boucle de rang k, de la tête h à la fin e : rend e
(define (sj-sloop! k h e)
  (if (>= k 8) (sj-sbail!)
      (begin
        (sj-sjoin! (sj-depth-at h))
        (sj! " (let ((w") (sjn! k) (sj! " 1)) (while w") (sjn! k)
        (sj-sseq! h e k h e)
        (sj! "))")
        (sj-reset-stack! (sj-depth-at e))))
  e)
; version structurée de la région r (avant sa machine à états) ; rien si elle ne se structure pas
(define (sj-structured! r)
  (let ((h (aref stjit-rh r)) (e (aref stjit-rend r)) (mark (sb-len stjit-buf)) (sites stjit-sites))
    (if (and (<= (- e h) stjit-max-structured) (>= (sj-depth-at e) 0))
        (begin
          (set! stjit-structured 1)
          (set! stjit-sfail 0)
          (sj! "\n(if (and (= pc ") (sjn! h) (sj! ") (not prof-on)) (begin (set! q 1)")
          (sj-reset-stack! (sj-depth-at h))
          (sj-sloop! 0 h e)
          (sj! "))\n")
          (set! stjit-structured 0)
          (if stjit-sfail
              (begin
                ; abandon : texte retiré, sites ajoutés oubliés
                (set-sbuf-len! stjit-buf mark)
                (aset! u8 (sbuf-data stjit-buf) mark 0)
                (while (> stjit-sites sites)
                  (set! stjit-sites (- stjit-sites 1))
                  (aset! stjit-sitex (aref stjit-site-pcs stjit-sites) 0))))))))

; texte des blocs : chaque région est une boucle (let ((rK 1)) (while rK (set! rK 0) blocs…)) ouverte
; avant son premier bloc (les plus grandes d'abord) et fermée après son dernier ; le saut arrière
; qui la finit y revient directement, après la fenêtre d'interruption (sans repasser par les tests
; des blocs qui précèdent ni par la fin de la fonction). Les blocs restent gardés par ip-pc : une
; entrée au milieu d'une région (point de reprise) trouve son bloc
(define (sj-emit-blocks! nb)
  (let ((i 0) (h 0))
    (while (< h stjit-nregions)
      (aset! stjit-rh h (aref stjit-bs (aref stjit-rs h)))
      (aset! stjit-rend h (aref stjit-be (aref stjit-re h)))
      (set! h (+ h 1)))
    (while (< i nb)
      ; ouvertures : régions qui commencent à i, de la plus grande à la plus petite
      (let ((done 0))
        (while (not done)
          (let ((k 0) (best -1))
            (while (< k stjit-nregions)
              (if (and (= (aref stjit-rs k) i) (>= (aref stjit-re k) 0)
                       (or (< best 0) (> (aref stjit-re k) (aref stjit-re best))))
                  (set! best k))
              (set! k (+ k 1)))
            (if (< best 0)
                (set! done 1)
                (begin
                  (sj! "(let ((r") (sjn! best) (sj! " 1))")
                  (sj-region-temps! i (aref stjit-re best) 1)
                  (sj-structured! best)
                  (sj! " (while r") (sjn! best) (sj! " (set! r") (sjn! best) (sj! " 0)\n")
                  ; marquée ouverte : rs = -1 - i (fermeture : re)
                  (aset! stjit-rs best (- -1 i)))))))
      (sj-block! (aref stjit-bs i) (aref stjit-be i))
      (if (> (aref stjit-rb i) 0)
          (let ((k (- (aref stjit-rb i) 1)))
            (sj! "(if (= pc ") (sjn! (aref stjit-bs (- -1 (aref stjit-rs k))))
            ; une collecte pendant la fenêtre (rare) : retour à run!, plutôt que relire c, l, s à chaque tour
            (sj! ") (begin (if (irq-wanted) (begin (set! ip-pc pc) (sti) (cli) (if (or (!= ip-ctx c0) (!= gc-moves g)) (return 1))))")
            (sj! " (set! r") (sjn! k) (sj! " 1)))\n")))
      ; fermetures : régions qui finissent à i
      (let ((k 0))
        (while (< k stjit-nregions)
          (if (= (aref stjit-re k) i)
              (begin (sj! "))\n") (sj-region-temps! (- -1 (aref stjit-rs k)) i -1)))
          (set! k (+ k 1))))
      (set! i (+ i 1)))))

; profondeur à la sortie d'un bloc (dernier bytecode `last`, fin `e`) : celle de la cible d'un saut,
; de l'arrivée d'un saut conditionnel (sa valeur ôtée) ou du bloc suivant ; un bloc qui finit par un
; retour ne passe pas par là
(define (sj-exit-depth last e ended)
  (let ((op (sj-byte last)))
    (cond ((not ended) (sj-depth-at e))
          ((= op op-jump) (sj-depth-at last))
          ((or (= op op-jump-false) (= op op-jump-true)) (- (sj-depth-at last) 1))
          (else 0))))

; début d'un segment : toute la pile est dans le contexte
(define (sj-reset-stack! d)
  (let ((i 0))
    (while (< i (+ d 1)) (sj-set! i sk-mem 0) (set! i (+ i 1)))))

(define (stjit-buffers! len)
  (if (= stjit-buf 0)
      (begin (set! stjit-buf (sb-new)) (set! stjit-args (sb-new)) (set! stjit-strs (xmalloc 64))))
  (if (> (+ len 1) stjit-cap)
      (begin
        (set! stjit-cap (* 2 (+ len 1)))
        (set! stjit-depth (xmalloc (* 8 stjit-cap)))
        (set! stjit-lead (xmalloc stjit-cap))
        (set! stjit-bs (xmalloc (* 8 stjit-cap)))
        (set! stjit-be (xmalloc (* 8 stjit-cap)))
        (set! stjit-bidx (xmalloc (* 8 stjit-cap)))
        (set! stjit-rb (xmalloc (* 8 stjit-cap)))
        (set! stjit-rs (xmalloc (* 8 stjit-cap)))
        (set! stjit-re (xmalloc (* 8 stjit-cap)))
        (set! stjit-sitex (xmalloc (* 8 stjit-cap)))
        (set! stjit-rh (xmalloc (* 8 stjit-cap)))
        (set! stjit-rend (xmalloc (* 8 stjit-cap)))))
  (if (= stjit-kind 0)
      (begin (set! stjit-kind (xmalloc 256)) (set! stjit-arg (xmalloc (* 8 256)))
             (set! stjit-tc (xmalloc 256)) (set! stjit-treads (xmalloc (* 8 256)))
             (set! stjit-site-pcs (xmalloc (* 8 256)))))
  (let ((i 0))
    (while (<= i len)
      (aset! stjit-depth i -1)
      (aset! stjit-sitex i 0)
      (aset! u8 stjit-lead i 0)
      (set! i (+ i 1)))))

; compile `m` : entrée (jitState posé), ou 0 (méthode marquée non compilable)
(define (stjit-compile! m)
  (let ((code (oop-at m m-code)) (len 0) (e 0) (nb 0))
    (set! len (oop-size code))
    (set! stjit-code (+ code 24))
    (if (or (= len 0) (> len stjit-max-bytes)) (return (stjit-fail! m)))
    (stjit-buffers! len)
    (if (not (sj-analyze! len)) (return (stjit-fail! m)))
    (set! stjit-base (+ c-fixed (+ (meth-nargs m) (meth-ntemps m))))
    (set! stjit-lits (oop-at m m-lits))
    (sb-reset! stjit-buf)
    (stjit-asm-begin 0)
    (set! stjit-text 1)
    (sj! "(define (stjit-f") (sjn! stjit-compiled)
    (set! stjit-sites 0)
    ; blocs atteignables et régions des boucles d'abord (les locaux de l'en-tête en dépendent)
    (set! nb (sj-blocks! len))
    (sj-regions! nb)
    (sj-tlocal-init! len)
    (sj! ")\n  (let ((c0 ip-ctx) (p 0) (q 0) (c 0) (l 0) (s 0) (g 0) (pc ip-pc)\n        (ej ip-jit)
        (ib (+ stjit-arena (stjit-zone ip-jit)))")
    (if stjit-tlocal
        (let ((x 0)) (while (< x (- stjit-base c-fixed)) (sj! " (tv") (sjn! x) (sj! " 0)") (set! x (+ x 1)))))
    (if (> stjit-nregions 0)
        (let ((x 0)) (while (< x stjit-nregs) (sj! " (y") (sjn! x) (sj! " 0)") (set! x (+ x 1)))))
    (sj! ")\n    (while 1\n     ")
    (sj-refresh!) (sj! " (set! g gc-moves)\n      (set! q 0)\n")
    (sj-emit-blocks! nb)
    (sj! "        (if (not q) (begin (set! ip-pc pc) (return p)))\n      (set! p 1)\n      (if (irq-wanted) (begin (set! ip-pc pc) (sti) (cli) (if (!= ip-ctx c0) (return 1)))))\n    0))\nstjit-f")
    (sjn! stjit-compiled)
    (sj! "\n")
    (set! stjit-text 0)
    (if stjit-dump (sys 13 stjit-dump (strlen stjit-dump) (sb-str stjit-buf) (sb-len stjit-buf)))
    (set! e (stjit-unit! (sb-str stjit-buf) (sb-len stjit-buf)))
    (if (< e 0)
        (begin
          ; mise au point : message du service après le texte refusé
          (if stjit-dump
              (let ((mlen (sys 20 0 0 0 0)) (msg 0))
                (set! msg (xmalloc (+ mlen 1)))
                (sys 21 msg mlen 0 0)
                (sys 13 stjit-dump (strlen stjit-dump) msg mlen)))
          (return (stjit-fail! m))))
    (set! e (call e))
    (if stjit-profiling (stjit-prof-new! e))
    (set! stjit-compiled (+ stjit-compiled 1))
    ; code natif demandé tout de suite (sans attendre le seuil du JIT des instructions)
    (if stjit-hint (sys 71 e 0 0 0))
    (oop-at-put! m m-jit (st-int (- -2 e)))
    e))

; temporaires en locaux permises : pas de bloc réel (un bloc écrit les temporaires de son contexte
; englobant) ni de thisContext, au plus 64 temporaires
(define (sj-tlocal-init! len)
  (let ((pc 0) (ok (and (> stjit-nregions 0) (<= (- stjit-base c-fixed) 64))) (op 0) (x 0))
    (while (and ok (< pc len))
      (set! op (sj-byte pc))
      (if (or (= op op-push-block) (= op op-push-context)) (set! ok 0))
      (set! pc (+ pc (op-length op))))
    (while (< x 256) (aset! u8 stjit-tc x 0) (set! x (+ x 1)))
    (set! stjit-tlocal ok)))

(define (stjit-fail! m)
  (set! stjit-failures (+ stjit-failures 1))
  (oop-at-put! m m-jit (st-int 0))
  0)

; LISP_COMPILE de l'unité (sans chaîne : tampon de 64 octets) ; ligne 0 = code seulement, rien
; dans les métadonnées de débogage (les outils du Lisp ne voient pas les méthodes traduites, qui ne
; changent donc pas sous leurs yeux) ; entrée de l'initialisation ou -1
; service de compilation de la VM : le stjit-compile! en Lisp de l'amorce, et la vérification de
; l'émetteur direct (voies 2 et 3 de stjit-emit) ; tampons faits au premier appel
(define (stjit-unit! src n)
  (if (= stjit-args 0) (begin (set! stjit-args (sb-new)) (set! stjit-strs (xmalloc 64))))
  (sb-reset! stjit-args)
  (sb-int! stjit-args stjit-strs)
  (sb-puts! stjit-args " 64 0 (stjit)")
  (let ((r (sys 66 src n (sb-str stjit-args) (sb-len stjit-args))))
    (if (< r 0) -1 r)))
