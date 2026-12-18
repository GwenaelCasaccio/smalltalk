;  Ramasse-miettes générationnel (plan-gc). Jeune génération (nursery) dans le second bloc
; om-other : eden [eden-base, eden-end) où oop-alloc alloue par incrément ([om-free, om-limit)), et
; deux espaces survivants (surv-a, surv-b) ; collecte mineure par copie (Cheney) : un objet de l'eden
; qui survit va dans l'espace survivant libre, un survivant qui survit encore (ou qui ne tient pas)
; est promu dans l'ancienne génération. Ancienne génération = le bloc om-base [sth-base, sth-end),
; objets non déplacés, marquage et balayage, compactage par glissement à la demande (clonage d'un
; monde, image).
;  Ancien tas toujours parcourable : objets, blocs libres (format 3 : [suivant][0][taille << 8 | 3],
; dans les listes), bouche-trous de 8 octets (mot 1 : jamais une adresse de classe) et sa zone
; d'allocation [ol-free, ol-limit) (promotions, gros objets, débordement de l'eden ; épuisée, elle
; est rendue aux listes et une autre est prise, old-refill!). Listes libres par classes de taille
; (puissances de 2 en mots), têtes au début de om-other (fl-bins).
;  Barrière d'écriture (wb!, dans oop-at-put!) : un ancien objet qui reçoit un pointeur jeune est
; mémorisé (bit dans rs-bits, adresse dans rs-data ; débordement : tout l'ancien tas est parcouru à
; la collecte mineure suivante). Les contextes ne passent pas par la barrière (empilements) : un
; contexte ancien reste toujours mémorisé (promu, ou alloué directement dans l'ancien tas : tout objet
; alloué là est mémorisé, ce qui couvre aussi son initialisation).
;  Collecte complète (gc!) : collecte mineure, puis marquage de l'ancien tas depuis les racines et les
; survivants (qui restent dans la nursery), balayage ; le compactage, lui, vide d'abord toute la
; nursery (tout est promu).
;  Bit 4 de la méta : objet ancien marqué (marquage), objet jeune recopié (collecte mineure : son mot
; de classe désigne la copie) ; bit 5 = remplacé (becomeForward, changement de forme : le mot de
; classe désigne le remplaçant) : toute référence est réécrite vers le remplaçant.
;  Disposition de om-other : [têtes des listes][bits mémorisés][ensemble mémorisé][eden][survivants A
; et B][réserve d'un monde mort].

(define (root-add! o) (vec-push! st-roots o))
(define (root-get i) (vec-get st-roots i))
; retire et rend la dernière racine ajoutée
(define (root-pop!) (vec-pop! st-roots))

; méthode de la dernière primitive appelée par un envoi (send!, stjit-send!) : racine, relue pour
; activer son code de repli quand la primitive échoue (elle a pu collecter avant). Un envoi fait par
; une primitive (perform:) la remplace, mais une telle primitive réussit toujours ensuite
(define prim-method 0)

; nombre de fois où des objets ont pu bouger (collecte mineure, compactage) : un code qui garde une
; adresse à travers un point sûr pour la comparer ensuite (même contexte ?) ne s'y fie que si ce
; compteur n'a pas changé (une adresse libérée peut être reprise par un autre objet)
(define gc-moves 0)

(define (copy-words dst src n)
  (if (> n 0) (mem-copy! dst src (* 8 n))))

(define meta-replaced 32)
(define meta-mark 16)
(define fmt-free 3)

;  --- objets transférés (becomeForward: paresseux, 47-reflect) : un objet remplacé (bit
; meta-replaced, remplaçant dans le mot de classe) peut rester désigné après le remplacement ; tant
; que fwd-live vaut 1, l'exécution suit les transférés là où elle pourrait en rencontrer un
; (recherche de méthode, arguments des primitives, ==, receveur d'un bloc) ; fwd-live revient à 0 à
; la fin d'un marquage commencé après le dernier remplacement (toute référence vivante réécrite).
; fwd-count : remplacements paresseux faits ; fwd-cycle-base : leur nombre au début du cycle
(define fwd-live 0)
(define fwd-count 0)
(define fwd-cycle-base 0)
; collecte mineure qui réécrit aussi les références vers les transférés anciens (racines, objets
; mémorisés — dont tous les contextes anciens —, nursery)
(define mn-fix 0)
(define (fwd-replaced? v) (and (ptr? v) (& (load (+ v 16)) meta-replaced)))
(define (fwd-chase v)
  (while (fwd-replaced? v) (set! v (load v)))
  v)
(define (fwd v) (if fwd-live (fwd-chase v) v))
; a == b, transférés suivis
(define (fwd-same? a b) (= (fwd-chase a) (fwd-chase b)))
; barrière du marquage d'une case : un transféré écrit est remplacé par son remplaçant (sinon une
; référence vers lui resterait dans un objet déjà parcouru), puis la valeur grisée
(define (gc-shade-at! o p v)
  (if (and fwd-live (ptr? v) (>= v sth-base) (< v sth-end) (& (load (+ v 16)) meta-replaced))
      (let ((x (fwd-chase v))) (store p x) (wb-at! o p x))
      (gc-shade! v)))

(define (mark-replaced! old new)
  ; une classe ou une méthode remplacée défait les méthodes optimisées (32-optimized)
  (opt-replaced! old)
  (store (+ old 16) (| (load (+ old 16)) meta-replaced))
  (store old new)
  ; barrière : un ancien objet remplacé par un jeune (la collecte mineure suit le remplaçant)
  (wb! old new))

(define sth-base 0)
(define sth-end 0)
; tas extensible (plan « mémoire », étape 1) : [sth-base, sth-max) est réservé (seules les pages
; touchées coûtent), l'ancien tas n'en occupe que [sth-base, sth-end) ; sth-end recule (heap-grow!,
; rien ne bouge) vers un objectif souple, gc-goal-factor fois le vivant après un cycle, au moins la
; taille de départ (gc-heap-initial, 0 : toute la place réservée, le tas ne grandit pas) ; en dernier
; recours quand une allocation de l'ancien tas échoue, au lieu du tas plein. Un petit tas fixe faisait
; travailler le GC sans fin (travail par octet alloué ≈ vivant ÷ place libre : 400 tableaux de 400 Ko,
; 36 collectes complètes dans 16 Mo, 2 dans 64 Mo), un grand tas fixe multiplie la mémoire prise
(define sth-max 0)
(define gc-heap-initial 0)
(define gc-goal-factor 4)
(define gc-grows 0)
(define fl-nbins 40)
(define fl-bins 0)
(define fl-total 0)
(define ol-free 0)
(define ol-limit 0)
; zone d'allocation de l'ancien tas : on n'en prend pas de plus petite (sauf faute de mieux)
(define region-min 65536)
; place à garder libre dans l'ancien tas, et place visée (moins quand le vivant entame la réserve)
(define gc-reserve 0)
(define gc-want 0)
(define gc-stack 0)
; jeune génération
(define nur-lo 0)
(define nur-hi 0)
(define eden-base 0)
(define eden-end 0)
(define surv-a 0)
(define surv-b 0)
(define surv-size 0)
(define surv-from 0)
(define surv-free 0)
(define gc-young-size 0)
; plus gros objet alloué dans l'eden (les autres vont directement dans l'ancien tas)
(define young-max 0)
(define gc-verify 0)
; ensemble mémorisé
(define rs-bits 0)
(define rs-data 0)
(define rs-cap 0)
(define rs-len 0)
(define rs-overflow 0)
; cartes des gros objets : un octet par 512 octets de l'ancien tas (ct-base), non nul = une case de
; cette carte a peut-être reçu un pointeur jeune ; un gros objet à pointeurs (ct-min champs ou plus,
; pas un contexte) mémorisé n'est relu, à la collecte mineure, que dans ses cartes marquées
(define ct-base 0)
(define ct-len 0)
(define ct-min 256)
; cycle incrémental de l'ancien tas : 0 au repos, 1 marquage, 2 balayage (sw-pos = curseur,
; sw-run = début de la zone libre en cours) ; un cycle part quand la place libre passe sous gc-trigger
(define gc-phase 0)
(define gc-marking 0)
(define sw-pos 0)
(define sw-run 0)
(define gc-trigger 0)
; travail par collecte mineure : objets parcourus (marquage), octets du tas (balayage)
(define gc-mark-budget 20000)
(define gc-sweep-budget 4194304)
(define gc-cycles 0)
; tests (ST_GC_STEP) : un nouveau cycle dès que le précédent est fini
(define gc-eager 0)
(define gc-remark-max 0)
; statistiques des collectes mineures
(define gc-minor-count 0)
(define gc-minor-total 0)
(define gc-minor-max 0)
(define gc-promoted-total 0)
(define gc-compactions 0)
; octets alloués avant le début de l'eden courant (eden vidés, ancien tas direct) : alloc-total
(define gc-alloc-acc 0)
(define (alloc-total) (+ gc-alloc-acc (- om-free eden-base)))
; une entrée du cache de méthodes (global ou en ligne) désigne un jeune : la collecte mineure suivante
; doit vider le cache (sinon il reste valide : rien d'ancien ne bouge)
(define mc-young 0)

; --- listes libres de l'ancien tas
(define (fl-bin w)
  (let ((k 0) (x w))
    (while (> x 1) (set! x (>> x 1)) (set! k (+ k 1)))
    (min k (- fl-nbins 1))))
(define (fl-head k) (load (+ fl-bins (* 8 k))))
(define (fl-set-head! k v) (store (+ fl-bins (* 8 k)) v))
(define (fl-clear!)
  (let ((k 0)) (while (< k fl-nbins) (fl-set-head! k 0) (set! k (+ k 1))))
  (set! fl-total 0))

; [p, p + n) libre : bloc dans les listes (n >= 24) ou bouche-trous (8 ou 16 octets)
(define (fl-free! p n)
  (if (>= n 24)
      (let ((w (/ n 8)))
        (store (+ p 8) 0)
        (store (+ p 16) (| (<< (- w 3) 8) fmt-free))
        (let ((k (fl-bin w)))
          (store p (fl-head k))
          (fl-set-head! k p))
        (set! fl-total (+ fl-total n)))
      (if (> n 0)
          (begin (store p 1) (if (= n 16) (store (+ p 8) 1))))))

; [p, p + n) libre sans entrer dans les listes
(define (fl-format! p n)
  (if (>= n 24)
      (begin
        (store p 0)
        (store (+ p 8) 0)
        (store (+ p 16) (| (<< (- (/ n 8) 3) 8) fmt-free)))
      (if (> n 0)
          (begin (store p 1) (if (= n 16) (store (+ p 8) 1))))))

; bloc libre d'au moins n octets retiré des listes, ou 0
(define (fl-take! n)
  (let ((k (fl-bin (/ n 8))) (r 0))
    (while (and (= r 0) (< k fl-nbins))
      (let ((prev 0) (b (fl-head k)))
        (while (and (!= b 0) (= r 0))
          (if (>= (* 8 (+ 3 (oop-size b))) n)
              (begin
                (if prev (store prev (load b)) (fl-set-head! k (load b)))
                (set! r b))
              (begin (set! prev b) (set! b (load b))))))
      (set! k (+ k 1)))
    (if r (set! fl-total (- fl-total (* 8 (+ 3 (oop-size r))))))
    r))

; plus grand bloc libre d'un seul tenant (listes ou zone d'allocation) : il est dans la plus haute
; classe de taille non vide
(define (fl-largest)
  (let ((k (- fl-nbins 1)) (r (- ol-limit ol-free)))
    (while (and (>= k 0) (= (fl-head k) 0)) (set! k (- k 1)))
    (if (>= k 0)
        (let ((b (fl-head k)))
          (while b
            (set! r (max r (* 8 (+ 3 (oop-size b)))))
            (set! b (load b)))))
    r))

; --- allocation dans l'ancien tas
(define (old-free-bytes) (+ fl-total (- ol-limit ol-free)))
(define (gc-free-bytes) (+ (old-free-bytes) (- om-limit om-free)))
(define (old-retire!)
  (if (and (= gc-phase 2) (>= ol-free sw-pos))
      ; devant le curseur du balayage : bloc libre hors des listes (le balayage le reprendra)
      (fl-format! ol-free (- ol-limit ol-free))
      (fl-free! ol-free (- ol-limit ol-free)))
  (set! ol-free 0)
  (set! ol-limit 0))
; nouvelle zone d'au moins n octets prise dans les listes ; 1 si réussi
(define (old-refill! n)
  (old-retire!)
  (let ((b (fl-take! (max n region-min))))
    (if (= b 0) (set! b (fl-take! n)))
    (if (= b 0)
        0
        (begin
          (set! ol-free b)
          (set! ol-limit (+ b (* 8 (+ 3 (oop-size b)))))
          1))))
; dernier recours : l'ancien tas grandit (un quart de plus, au moins n), puis, s'il est au bout,
; en entamant la réserve de secours (niveau 4 de l'alerte) ; 1 si n octets sont pris
(define (old-grow-for! n)
  (if (and (heap-grow! (max n (/ (- sth-end sth-base) 4))) (old-refill! n))
      1
      (if (and (low-space-spare-take!) (heap-grow! n) (old-refill! n)) 1 0)))
; n octets dans l'ancien tas (pas d'en-tête écrit), ou 0 ; pendant un balayage, les listes ne
; contiennent que ce qui est déjà balayé : faute de place, le balayage est fini d'abord (il ne
; déplace rien : possible hors d'un point sûr)
(define (old-alloc-raw n)
  (if (and (> (+ ol-free n) ol-limit) (= (old-refill! n) 0)
           (or (!= gc-phase 2) (begin (gc-sweep-step! sth-end) (= (old-refill! n) 0)))
           (= (old-grow-for! n) 0))
      0
      (let ((o ol-free))
        (set! ol-free (+ o n))
        (set! gc-old-alloc (+ gc-old-alloc n))
        o)))

; objet o (en-tête écrit) arrivé dans l'ancien tas pendant un cycle : gris pendant le marquage (il
; sera parcouru), noir devant le curseur du balayage (il ne doit pas être libéré)
(define (gc-color-new! o)
  (if gc-phase
      (if (= gc-phase 1)
          (if (not (& (load (+ o 16)) meta-mark))
              (begin (store (+ o 16) (| (load (+ o 16)) meta-mark)) (vec-push! gc-stack o)))
          (if (>= o sw-pos) (store (+ o 16) (| (load (+ o 16)) meta-mark))))))

; barrière du marquage (wb!) : une valeur ancienne écrite pendant le marquage est grisée
(define (gc-shade! v)
  (if (and (ptr? v) (>= v perm-hi) (>= v sth-base) (< v sth-end))
      (let ((m (load (+ v 16))))
        (if (not (& m meta-mark))
            (begin (store (+ v 16) (| m meta-mark)) (vec-push! gc-stack v))))))
; objet dont des champs ont été recopiés en bloc (prim 96) : reparcouru
(define (gc-regray! o)
  (if (and (< o perm-hi) (>= o sth-base))
      ; du segment commun : noté (champs désormais privés), reparcouru sans marque pendant le marquage
      (begin (perm-dirty! o) (if gc-marking (vec-push! gc-stack o)))
      (if (and gc-marking (>= o sth-base) (< o sth-end))
          (begin (store (+ o 16) (| (load (+ o 16)) meta-mark)) (vec-push! gc-stack o)))))
; allocation directe par le programme (gros objet, eden plein) : oop-alloc mémorise l'objet une fois
; son en-tête écrit, toutes ses cartes marquées (son initialisation ne passe pas par la barrière)
(define (old-alloc n) (old-alloc-raw n))

; --- segment commun (multicœur, étape 1 : #226). Le modèle des conteneurs (VmWorld makeTemplate,
; option « shared » de VM_SPAWN : gc-share!) compacte son ancien tas ; [sth-base, perm-hi) devient le
; segment commun, que ses copies partagent en copie à l'écriture (pages communes tant qu'elles ne
; sont pas écrites : Memory::cow_copy). Le GC n'y écrit rien : ses objets sont vivants sans marque
; (jamais marqués ni balayés, jamais libérés), et seuls ceux qui ont reçu un pointeur hors du segment
; (barrière : perm-note!, carte de 512 octets de leur en-tête) sont parcourus par le marquage
; (gc-perm-step!). Une écriture dans un objet du segment (méthode ajoutée, variable de classe) ne
; rend privée que sa page, dans la seule VM qui écrit. Le compactage, qui déplace tout, défait le
; segment (perm-off!). perm-hi = 0 : pas de segment (hôte, conteneur copié de l'hôte)
(define perm-hi 0)
; cartes notées (un octet par carte, mémoire Lisp à zéro) et premier objet qui commence dans chaque
; carte (0 : aucun), faits par gc-share!
(define perm-cards 0)
(define perm-first 0)
(define perm-ncards 0)
; prochaine carte parcourue par le marquage en cours (-1 : parcourues)
(define gc-perm-pos -1)
(define (perm-dirty! o) (store u8 (+ perm-cards (>> (- o sth-base) 9)) 1))
; barrière (wb!, wb-at!, o < perm-hi) : un pointeur hors du segment écrit dans un objet du segment
(define (perm-note! o v)
  (if (>= o sth-base) (if (>= v perm-hi) (if (ptr? v) (perm-dirty! o)))))
(define (perm-off!) (set! perm-hi 0) (set! gc-perm-pos -1))
; objet du segment à carte non notée qui désigne un objet hors du segment (barrière manquante :
; heap-verify, ST_GC_VERIFY)
(define (perm-escapes? o)
  (and (= (load u8 (+ perm-cards (>> (- o sth-base) 9))) 0)
       (let ((i 0) (n (if (= (oop-fmt o) fmt-ptr) (oop-size o) 0)) (c (load o)) (r 0))
         (if (and (ptr? c) (>= c perm-hi)) (set! r 1))
         (while (and (not r) (< i n))
           (let ((v (oop-at o i)))
             (if (and (ptr? v) (>= v perm-hi)) (set! r 1)))
           (set! i (+ i 1)))
         r)))
; objet vivant pour la fin du marquage : marqué, ou du segment
(define (gc-marked? o) (or (< o perm-hi) (& (load (+ o 16)) meta-mark)))
; au plus n cartes : les objets des cartes notées parcourus ; rend le travail fait, en objets
(define (gc-perm-step! n)
  (if (< gc-perm-pos 0)
      0
      (let ((c gc-perm-pos) (e (min perm-ncards (+ gc-perm-pos n))) (k 0))
        (while (< c e)
          (if (!= (load u8 (+ perm-cards c)) 0)
              (let ((o (load (+ perm-first (* 8 c)))) (ce (+ sth-base (<< (+ c 1) 9))))
                (while (and (!= o 0) (< o ce) (< o perm-hi))
                  (set! k (+ k (gc-mark-fields! o)))
                  (set! o (heap-next o)))))
          (set! c (+ c 1)))
        (set! k (+ k 1 (/ (- e gc-perm-pos) 64)))
        (set! gc-perm-pos (if (>= e perm-ncards) -1 e))
        k)))
; objets du segment commun remplacés (become:, 47-reflect) : un objet du segment à carte non notée
; ne désigne que le segment, le marquage ne le parcourt pas, donc ne réécrirait pas ses références
; vers un remplacé ; et fwd-live revient à 0 à la fin du marquage suivant, après quoi plus rien ne
; suit le remplacé. Tout le segment est parcouru une fois : références réécrites (vers le dernier
; remplaçant) par la barrière (carte du segment notée, remplaçant jeune mémorisé). Les remplacés
; eux-mêmes gardent leur mot de transfert (noté par la barrière de mark-replaced!)
(define (perm-fix-replaced!)
  (let ((c 0))
    (while (< c perm-ncards)
      (let ((o (load (+ perm-first (* 8 c)))) (ce (+ sth-base (<< (+ c 1) 9))))
        (while (and (!= o 0) (< o ce) (< o perm-hi))
          (if (not (& (load (+ o 16)) meta-replaced)) (perm-fix-object! o))
          (set! o (heap-next o))))
      (set! c (+ c 1)))))
(define (perm-fix-object! o)
  (let ((k (load o)))
    (let ((k2 (fwd-chase k)))
      (if (!= k2 k) (begin (store o k2) (wb! o k2)))))
  (if (= (oop-fmt o) fmt-ptr)
      (let ((i 0) (n (oop-size o)))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (fwd-replaced? v) (oop-at-put! o i (fwd-chase v))))
          (set! i (+ i 1))))))
; le segment commun posé : ancien tas compacté (nursery vidée), cartes et premiers objets faits
(define (gc-share!)
  (gc-compact!)
  (let ((n (+ 1 (>> (- ol-free sth-base) 9))))
    (set! perm-cards (xmalloc n))
    (set! perm-first (xmalloc (* 8 n)))
    (let ((o sth-base))
      (while (< o ol-free)
        (let ((a (+ perm-first (* 8 (>> (- o sth-base) 9)))))
          (if (= (load a) 0) (store a o)))
        ; contextes (piles des processus du modèle, que ses copies reprennent) : écrits sans barrière
        ; (ctx-at-put!), toujours parcourus
        (if (gc-ctx? o) (store u8 (+ perm-cards (>> (- o sth-base) 9)) 1))
        (set! o (heap-next o))))
    (set! perm-ncards n)
    (set! perm-hi ol-free)))

; --- barrière et ensemble mémorisé
; o mémorisé, et toutes ses cartes marquées si c'est un gros objet (allocation, promotion, copie)
(define (remember! o)
  (rs-add! o)
  (if (ct-big? o) (ct-mark-range! (+ o 24) (* 8 (oop-size o)))))
; barrière d'une case p de o (wb-at!) : sa carte seulement
(define (remember-at! o p)
  (store u8 (+ ct-base (>> (- p sth-base) 9)) 1)
  (rs-add! o))
(define (ct-big? o)
  (and (= (oop-fmt o) fmt-ptr) (>= (oop-size o) ct-min) (not (gc-ctx? o))))
(define (ct-mark-range! p n)
  (if (> n 0)
      (let ((c (>> (- p sth-base) 9)) (ce (>> (- (+ p n -1) sth-base) 9)))
        (while (<= c ce) (store u8 (+ ct-base c) 1) (set! c (+ c 1))))))
; n octets à partir de p copiés dans o (prim 96, copy-elements!)
(define (remember-range! o p n)
  (ct-mark-range! p n)
  (rs-add! o))
(define (rs-add! o)
  (let ((k (>> (- o sth-base) 3)))
    (let ((p (+ rs-bits (>> k 3))) (m (<< 1 (& k 7))))
      (if (= (& (load u8 p) m) 0)
          (begin
            (store u8 p (| (load u8 p) m))
            (if (< rs-len rs-cap)
                (begin (store (+ rs-data (* 8 rs-len)) o) (set! rs-len (+ rs-len 1)))
                (set! rs-overflow 1)))))))
(define (remembered? o)
  (let ((k (>> (- o sth-base) 3)))
    (!= (& (load u8 (+ rs-bits (>> k 3))) (<< 1 (& k 7))) 0)))
(define (forget! o)
  (let ((k (>> (- o sth-base) 3)))
    (let ((p (+ rs-bits (>> k 3))))
      (store u8 p (& (load u8 p) (^ 255 (<< 1 (& k 7))))))))
(define (rs-at i) (load (+ rs-data (* 8 i))))
(define (rs-clear-bits!)
  (mem-fill! rs-bits (>> (+ (>> (- sth-end sth-base) 6) 7) 3) 0)
  (mem-fill! ct-base (>> ct-len 3) 0))
(define (young? v) (and (>= v nur-lo) (< v nur-hi) (ptr? v)))
(define (gc-ctx? o) (= (load o) cls-context))
;  Étape 8.2 : gros objets jeunes. Un gros objet (plus de young-max octets) va directement dans
; l'ancien tas ; mort jeune, seul un cycle entier le rendait (bench/realtime/gcpauses.st, big : 19
; cycles pour 11 mineures). Alloué hors d'un cycle (gc-phase 0), il est « jeune » jusqu'à la
; collecte mineure suivante : bit meta-escaped (128, sinon seulement pour les contextes et les
; méthodes), dans by-vec. La barrière mémorise un ancien qui le désigne (wb!, wb-at!) ; la collecte
; mineure le garde s'il est atteint (mn-fwd : racines, nursery, objets mémorisés, autres gros objets
; gardés ; un objet mémorisé qui le désigne le reste jusque-là), sans le déplacer, et rend la place
; des autres (by-sweep!). Un gros objet qui ne trouve pas de bloc fait d'abord une collecte mineure
; s'il y en a (gc-big-room!), avant un pas du cycle et la croissance du tas (des mineures forcées par
; ce qu'ils allouent faisaient passer le programme pour emballé : 81-lowspace). Un cycle qui commence,
; un become, un compactage les rendent ordinaires d'abord (by-settle!)
(define by-vec 0)
(define by-n 0)
(define by-bytes 0)
(define by-freed 0)
; octets de gros objets jeunes qu'il faut avant qu'un gros objet sans bloc fasse une collecte
; mineure (gc-big-room!) : la taille de l'eden, doublée tant que la mineure d'avant n'en a pas rendu
; la moitié (gros objets vivants : des mineures pour rien ralentissaient un conteneur qui se remplit,
; 99-worldtool), jusqu'au quart de l'ancien tas
(define by-threshold 0)
(define (by? v)
  (and (ptr? v) (>= v sth-base) (< v sth-end) (& (load (+ v 16)) meta-escaped)
       (!= (load v) cls-context) (!= (load v) cls-method)))
(define (by-new! o total)
  (if (and (= gc-phase 0) (!= (load o) cls-context) (!= (load o) cls-method))
      (begin
        (if (= by-vec 0) (set! by-vec (vec-new)))
        (store (+ o 16) (| (load (+ o 16)) meta-escaped))
        (vec-push! by-vec o)
        (set! by-n (+ by-n 1))
        (set! by-bytes (+ by-bytes total)))))
; gardé par la collecte mineure : ancien ordinaire, parcouru comme un promu
(define by-kept 0)
(define (by-keep! v)
  (store (+ v 16) (& (load (+ v 16)) (^ -1 meta-escaped)))
  (if (= by-kept 0) (set! by-kept (vec-new)))
  (vec-push! by-kept v))
; gardés parcourus (collecte mineure) : un gros objet à pointeurs seulement dans ses cartes marquées
; (rempli de nil, il n'a reçu de jeunes que par la barrière, qui marque la carte) ; mémorisé s'il
; désigne encore un jeune
(define (by-scan-kept!)
  (while (> (vec-len by-kept) 0)
    (let ((p (vec-pop! by-kept)))
      (if (ct-big? p) (mn-scan-cards! p) (mn-scan! p))
      (if mn-young (remember! p)))))
; tous rendus ordinaires (sans rien libérer)
(define (by-settle!)
  (if by-n
      (let ((i 0) (n (vec-len by-vec)))
        (while (< i n)
          (let ((v (vec-get by-vec i)))
            (if (by? v) (store (+ v 16) (& (load (+ v 16)) (^ -1 meta-escaped)))))
          (set! i (+ i 1)))
        (by-reset!))))
(define (by-reset!)
  (set-vec-len! by-vec 0)
  (set! by-n 0)
  (set! by-bytes 0))
; fin de la collecte mineure : ceux qui n'ont pas été atteints sont rendus (cellules faibles vidées,
; ensemble mémorisé déjà nettoyé)
(define (by-sweep!)
  (if by-n
      (let ((i 0) (n (vec-len by-vec)) (f0 by-freed) (total by-bytes))
        (while (< i n)
          (let ((v (vec-get by-vec i)))
            (if (by? v)
                (let ((size (* 8 (+ 3 (data-words (oop-fmt v) (oop-size v))))))
                  (forget! v)
                  (set! by-freed (+ by-freed size))
                  (fl-free! v size))))
          (set! i (+ i 1)))
        (set! by-threshold (if (< (* 2 (- by-freed f0)) total)
                               (min (/ (- sth-end sth-base) 4) (* 2 (max by-threshold (- eden-end eden-base))))
                               (- eden-end eden-base)))
        (by-reset!))))
; Étape 8.3 : un contexte ancien n'est plus mémorisé pour toujours (une pile profonde promue était
; reparcourue par chaque collecte mineure : ×13 pour une récursion de 20 000 appels). Il est écrit
; sans barrière seulement quand il est le contexte actif, et par STORE_OUTER (variable d'un bloc
; englobant) : il est mémorisé quand il le devient (ctx-cache!, activation du JIT des méthodes) et à
; chaque STORE_OUTER ; la collecte mineure l'oublie quand il ne désigne plus de jeune et n'est pas
; le contexte actif, sauf pendant le marquage : la remarque relit les contextes mémorisés (écrits
; sans barrière pendant le marquage : un contexte actif puis devenu appelant garde ce qu'on y a
; empilé)
(define ctx-touched 0)
(define (ctx-touch! c)
  (if (< c sth-end) (if (>= c sth-base) (rs-add! c))))
(define (gc-ctx-keep? o) (and (gc-ctx? o) (or gc-marking (= o ip-ctx))))
; contextes de l'ancien tas, à part de l'ensemble mémorisé (vecteur Lisp d'adresses, pas une racine :
; ajoutés à leur promotion, gardés s'ils sont marqués à la fin du marquage, refaits au compactage) :
; le transfert paresseux (become, fwd-forward-lazily!) les mémorise tous pour que sa collecte
; mineure réécrive leurs références (l'interpréteur lit le receveur d'un contexte sans suivre les
; transférés)
(define ctx-old 0)
(define (ctx-old-add! c)
  (if (= ctx-old 0) (set! ctx-old (vec-new)))
  (vec-push! ctx-old c))
(define (ctx-old-rebuild!)
  (if ctx-old (set-vec-len! ctx-old 0))
  (let ((o (old-skip sth-base)))
    (while o
      (if (gc-ctx? o) (ctx-old-add! o))
      (set! o (old-skip (heap-next o))))))
(define (ctx-old-keep-marked!)
  (if ctx-old
      (let ((i 0) (j 0) (n (vec-len ctx-old)))
        (while (< i n)
          (let ((c (vec-get ctx-old i)))
            (if (gc-marked? c) (begin (vec-set! ctx-old j c) (set! j (+ j 1)))))
          (set! i (+ i 1)))
        (set-vec-len! ctx-old j))))
(define (ctx-old-remember!)
  (if ctx-old
      (let ((i 0) (n (vec-len ctx-old)))
        (while (< i n) (rs-add! (vec-get ctx-old i)) (set! i (+ i 1))))))

; --- tas [base, base + size) dont les objets occupent [base, top) sans trou ; nursery vide
(define (heap-setup! base size top)
  (perm-off!)
  (set! sth-base base)
  (set! sth-max (+ base size))
  (set! sth-end (if (and (> gc-heap-initial 0) (< gc-heap-initial size))
                    (max (+ base (* 8 (/ gc-heap-initial 8))) top)
                    sth-max))
  (set! fl-bins om-other)
  (fl-clear!)
  (set! ol-free top)
  (set! ol-limit sth-end)
  (gc-reserve-setup!)
  ; premier cycle incrémental quand la moitié du tas est prise
  (set! gc-trigger (/ (- sth-end sth-base) 2))
  (set! gc-phase 0)
  (set! gc-marking 0)
  (let ((p (+ om-other (* 8 fl-nbins))) (bits (* 8 (>> (+ (>> size 6) 7) 3))))
    (set! rs-bits p)
    (set! p (+ p bits))
    (set! rs-data p)
    (set! rs-cap (max 1024 (>> size 9)))
    (set! p (+ p (* 8 rs-cap)))
    (set! ct-base p)
    (set! ct-len (* 8 (>> (+ (>> size 9) 8) 3)))
    (set! p (+ p ct-len))
    (set! rs-len 0)
    (set! rs-overflow 0)
    (rs-clear-bits!)
    (nursery-setup! p)))

; réserve d'après la taille actuelle de l'ancien tas
(define (gc-reserve-setup!)
  (set! gc-reserve (max 8192 (/ (- sth-end sth-base) 8)))
  (set! gc-want gc-reserve))

; eden et survivants à partir de p (dans om-other) ; nursery vide
(define (nursery-setup! p)
  ; défaut : un seizième du tas (de sa taille de départ), 2 Mo au plus ; un petit tas (moins de
  ; 512 Ko) garde jusqu'à la moitié de sa taille (256 Ko au plus : il ne collecte pas plus tôt
  ; qu'avant)
  (let ((e (if (> gc-young-size 0) gc-young-size
               (let ((h (if (> gc-heap-initial 0) (min gc-heap-initial om-size) om-size)))
                 (max 4096 (min 2097152 (max (/ h 16) (min (/ h 2) 262144))))))))
    (set! e (* 8 (/ (min e (/ om-size 2)) 8)))
    (set! surv-size (* 8 (/ (max 1024 (/ e 8)) 8)))
    (set! eden-base p)
    (set! eden-end (+ p e))
    (set! young-max (/ e 8))
    (set! surv-a eden-end)
    (set! surv-b (+ surv-a surv-size))
    (set! nur-lo eden-base)
    (set! nur-hi (+ surv-b surv-size))
    (set! surv-from surv-a)
    (set! surv-free surv-a)
    (set! om-free eden-base)
    (set! om-limit eden-end)
    (gc-set-mark!)))

; la collecte mineure part quand l'eden est presque plein
(define (gc-set-mark!) (set! om-mark (- eden-end (/ (- eden-end eden-base) 16))))

; réglages (pilotes, tests) : vérification de l'ensemble mémorisé à chaque collecte mineure, taille de
; l'eden (0 = défaut ; la nursery est refaite, vidée d'abord par une collecte complète), tranches du
; cycle incrémental (step objets marqués, 64 × step octets balayés ; 0 = défaut) : avec step, les cycles
; s'enchaînent sans attendre
(define (gc-configure! verify young step)
  (set! gc-verify verify)
  (if (> step 0)
      (begin
        (set! gc-mark-budget step)
        (set! gc-sweep-budget (* 64 step))
        (set! gc-eager 1)
        (set! gc-trigger sth-end)))
  (if (and (> young 0) (!= young gc-young-size))
      (begin
        (gc!)
        (set! gc-young-size young)
        (nursery-setup! eden-base))))

; --- parcours du tas : ancien tas, puis eden, puis survivants
(define (heap-next o) (+ o (* 8 (+ 3 (data-words (oop-fmt o) (oop-size o))))))
(define (old-skip o)
  (let ((r 0))
    (while (and (= r 0) (< o sth-end))
      (cond ((and (= o ol-free) (< ol-free ol-limit)) (set! o ol-limit))
            ((= (load o) 1) (set! o (+ o 8)))
            ((= (oop-fmt o) fmt-free) (set! o (heap-next o)))
            (else (set! r o))))
    r))
(define (surv-first) (if (< surv-from surv-free) surv-from 0))
(define (eden-first) (if (< eden-base om-free) eden-base (surv-first)))
(define (heap-first) (let ((r (old-skip sth-base))) (if r r (eden-first))))
(define (heap-after o)
  (let ((n (heap-next o)))
    (cond ((< o sth-end) (let ((r (old-skip n))) (if r r (eden-first))))
          ((< o eden-end) (if (< n om-free) n (surv-first)))
          (else (if (< n surv-free) n 0)))))
(define (heap-contains? p)
  (or (and (>= p sth-base) (< p sth-end)) (and (>= p eden-base) (< p om-free)) (and (>= p surv-from) (< p surv-free))))
; collecte complète (nursery vidée, objets anciens non déplacés)
(define (gc-full!) (gc!))
; après (gc-compact!) : tous les objets dans [heap-lo, heap-hi), sans trou
(define (heap-lo) sth-base)
(define (heap-hi) ol-free)
; zones que l'image n'écrit pas : la nursery et la fin du second bloc (vides après le compactage),
; la place libre de l'ancien tas ; listes et ensemble mémorisé (contextes anciens) sont gardés
(define (gc-image-skips! b)
  (sb-putc! b 32) (sb-int! b nur-lo) (sb-putc! b 32) (sb-int! b (+ om-other om-size))
  (sb-putc! b 32) (sb-int! b ol-free) (sb-putc! b 32) (sb-int! b ol-limit)
  (heap-reserved-skip! b))
; place réservée au-delà de l'ancien tas (rien à copier : image, clonage d'un monde)
(define (heap-reserved-skip! b)
  (if (< sth-end sth-max) (begin (sb-putc! b 32) (sb-int! b sth-end) (sb-putc! b 32) (sb-int! b sth-max))))

; l'ancien tas grandit d'au moins n octets (par 64 Ko, jusqu'à sth-max moins la réserve de secours) ;
; rien ne bouge : possible hors d'un point sûr ; 1 si la place a grandi
(define (heap-grow! n)
  (let ((o sth-end) (ne (min (- sth-max (low-space-spare)) (+ sth-end (* 65536 (/ (+ n 65535) 65536))))))
    (if (<= ne o)
        0
        (begin
          (set! sth-end ne)
          (cond ((= ol-limit o) (set! ol-limit ne))
                ; balayage en cours (il va jusqu'à sth-end, relu) : bloc libre hors des listes, qu'il
                ; reprendra ; sinon dans les listes
                ((= gc-phase 2) (fl-format! o (- ne o)))
                (else (fl-free! o (- ne o))))
          (set! gc-grows (+ gc-grows 1))
          (let ((w gc-want) (r gc-reserve))
            (gc-reserve-setup!)
            ; place visée réduite (vivant qui entamait la réserve) : gardée telle quelle
            (if (< w r) (set! gc-want w)))
          1))))
; après un cycle : objectif souple, gc-goal-factor fois l'occupé (vivants et objets alloués pendant
; le cycle), au moins la taille de départ
(define (heap-grow-to-goal!)
  (if (< sth-end sth-max)
      (let ((goal (* gc-goal-factor (- (- sth-end sth-base) (old-free-bytes)))))
        (if (> goal (- sth-end sth-base)) (heap-grow! (- goal (- sth-end sth-base)))))))
; tous les contextes de l'ancien tas mémorisés (tas recopié : clonage d'un monde)
(define (rs-remember-contexts!)
  (ctx-old-rebuild!)
  (ctx-old-remember!))

; --- collecte mineure (copie de la nursery)
(define mn-tenure 0)
(define mn-to 0)
(define mn-to-free 0)
(define mn-to-end 0)
(define mn-promoted 0)
(define mn-moved 0)
(define mn-young 0)
(define mn-from-end 0)

; valeur après la collecte : un objet de l'eden ou de l'espace survivant d'origine est recopié
(define (mn-fwd v)
  (if (and (ptr? v) (or (and (>= v eden-base) (< v eden-end)) (and (>= v surv-from) (< v mn-from-end))))
      (mn-copy v)
      (if (and mn-fix (ptr? v) (>= v sth-base) (< v sth-end) (& (load (+ v 16)) meta-replaced))
          (mn-fwd (load v))
          (begin (if by-n (if (by? v) (by-keep! v))) v))))

(define (mn-copy o)
  (let ((meta (load (+ o 16))))
    (cond
      ((& meta meta-mark) (load o))
      ((& meta meta-replaced) (mn-fwd (load o)))
      (else
       (let ((size (* 8 (+ 3 (data-words (& meta 3) (>> meta 8))))) (new 0))
         (if (and (not mn-tenure) (< o eden-end) (<= (+ mn-to-free size) mn-to-end))
             (begin (set! new mn-to-free) (set! mn-to-free (+ mn-to-free size)))
             (begin
               (set! new (old-alloc-raw size))
               (if (and (= new 0) (!= mn-tenure 1) (<= (+ mn-to-free size) mn-to-end))
                   ; ancien tas sans bloc assez grand : un survivant reste jeune s'il tient encore
                   ; (sauf tenure = 1 : nursery vidée exigée, compactage)
                   (begin (set! new mn-to-free) (set! mn-to-free (+ mn-to-free size)))
                   (begin
                     (if (= new 0) (gc-heap-full!))
                     (if new
                         (begin
                           (vec-push! mn-promoted new)
                           (set! gc-promoted-total (+ gc-promoted-total size))))))))
         ; plus de place (monde mort) : l'objet reste où il est, la collecte n'ira pas plus loin
         (if (= new 0) (return o))
         (mem-copy! new o size)
         (probe-gc-move! new o)
         (store (+ o 16) (| meta meta-mark))
         (store o new)
         (if (< new nur-lo) (gc-color-new! new))
         (set! mn-moved (+ mn-moved size))
         new)))))

; plus de place pour promouvoir : tas plein (un monde meurt ; l'hôte s'arrête, comme une allocation
; impossible)
; diagnostic avant le trap : état de l'ancien tas (sur la sortie d'erreur du runtime)
(define (gc-heap-full!)
  (st-puts "GC : tas plein (phase ")
  (put-int gc-phase)
  (st-puts ", listes ")
  (put-int fl-total)
  (st-puts ", plus grand bloc ")
  (put-int (fl-largest))
  (st-puts ", zone ")
  (put-int (- ol-limit ol-free))
  (st-puts ", tas ")
  (put-int (- sth-end sth-base))
  (st-puts ")")
  (putchar 10)
  (trap 2))

; classe et champs de o après la collecte ; mn-young = o désigne encore un jeune. Une référence
; réécrite (jeune promu, transféré suivi : mn-fix) dans un objet du segment commun le note
(define (mn-scan! o)
  (set! mn-young 0)
  (let ((c (load o)))
    (let ((c2 (mn-fwd c)))
      (if (!= c2 c) (begin (store o c2) (if (< o perm-hi) (perm-dirty! o))))
      (if (young? c2) (set! mn-young 1))))
  (if (= (oop-fmt o) fmt-ptr)
      (let ((i 0) (n (oop-size o)))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (ptr? v)
                (let ((v2 (mn-fwd v)))
                  (if (!= v2 v) (begin (aset! o (+ i 3) v2) (if (< o perm-hi) (perm-dirty! o))))
                  (if (and (>= v2 nur-lo) (< v2 nur-hi)) (set! mn-young 1)))))
          (set! i (+ i 1))))))

; gros objet mémorisé : classe et cases des cartes marquées ; une carte entière de l'objet sans
; jeune après la collecte est effacée (celles des bords, partagées avec un voisin, restent)
(define (mn-scan-cards! o)
  (set! mn-young 0)
  (let ((c (load o)))
    (let ((c2 (mn-fwd c)))
      (if (!= c2 c) (begin (store o c2) (if (< o perm-hi) (perm-dirty! o))))
      (if (young? c2) (set! mn-young 1))))
  (let ((lo (+ o 24)) (hi (+ o 24 (* 8 (oop-size o)))))
    (let ((c (>> (- lo sth-base) 9)) (ce (>> (- (- hi 1) sth-base) 9)))
      (while (<= c ce)
        (if (and (= (& c 7) 0) (<= (+ c 8) ce) (= (load (+ ct-base c)) 0))
            (set! c (+ c 8))
            (begin
              (if (load u8 (+ ct-base c))
                  (let ((cs (+ sth-base (<< c 9))) (y 0))
                    (let ((a (max lo cs)) (b (min hi (+ cs 512))))
                      (while (< a b)
                        (let ((v (load a)))
                          (if (ptr? v)
                              (let ((v2 (mn-fwd v)))
                                (if (!= v2 v) (begin (store a v2) (if (< o perm-hi) (perm-dirty! o))))
                                (if (and (>= v2 nur-lo) (< v2 nur-hi)) (set! y 1)))))
                        (set! a (+ a 8))))
                    (if y
                        (set! mn-young 1)
                        (if (and (>= cs lo) (<= (+ cs 512) hi)) (store u8 (+ ct-base c) 0)))))
              (set! c (+ c 1))))))))

; o (ancien) désigne-t-il un jeune ? (un gros objet : dans ses cartes marquées seulement)
(define (gc-has-young-any? o)
  (if (ct-big? o)
      (let ((r (young? (load o))) (lo (+ o 24)) (hi (+ o 24 (* 8 (oop-size o)))))
        (let ((c (>> (- lo sth-base) 9)) (ce (>> (- (- hi 1) sth-base) 9)))
          (while (and (not r) (<= c ce))
            (if (load u8 (+ ct-base c))
                (let ((cs (+ sth-base (<< c 9))))
                  (let ((a (max lo cs)) (b (min hi (+ cs 512))))
                    (while (and (not r) (< a b))
                      (if (young? (load a)) (set! r 1))
                      (set! a (+ a 8))))))
            (set! c (+ c 1))))
        r)
      (gc-has-young? o)))

; gros objet : une case qui désigne un jeune dont la carte n'est pas marquée (vérifications)
(define (ct-missing? o)
  (let ((r 0))
    (if (ct-big? o)
        (let ((i 0) (n (oop-size o)))
          (while (< i n)
            (if (and (young? (oop-at o i)) (= (load u8 (+ ct-base (>> (- (+ o 24 (* 8 i)) sth-base) 9))) 0))
                (set! r 1))
            (set! i (+ i 1)))))
    r))

; o (ancien) désigne-t-il un jeune ?
(define (gc-has-young? o)
  (let ((r (young? (load o))))
    (if (= (oop-fmt o) fmt-ptr)
        (let ((i 0) (n (oop-size o)))
          (while (and (not r) (< i n))
            (if (or (young? (oop-at o i)) (and by-n (by? (oop-at o i)))) (set! r 1))
            (set! i (+ i 1)))))
    r))

; tenure = 1 : tout ce qui survit est promu (avant une collecte complète)
; tenure : 0 survivants recopiés (promus à leur âge), 1 tout promu (nursery vidée, sinon tas plein),
; 2 tout promu si l'ancien tas a la place (sinon le survivant reste jeune)
; avant une collecte mineure : de quoi promouvoir toute la nursery hors de la réserve de secours,
; sinon elle est entamée (étape 6 ; sinon le tas plein en pleine promotion, sans que l'alerte ait pu
; partir)
(define (gc-minor-room!)
  ; ce que la mineure peut promouvoir au plus : l'eden utilisé et les survivants
  (let ((need (+ (- om-free eden-base) (- surv-free surv-from))))
    ; place libre hors de la réserve, croissance possible comprise (le tas a pu grandir jusqu'au bout
    ; avant que la réserve soit réarmée : elle est alors une part de sa place libre) ; entamée, le tas
    ; grandit de toute la nursery d'un seul tenant (la place libre comptée peut être morcelée)
    (if (and low-space-spare-on
             (< (- (+ (old-free-bytes) (- sth-max sth-end)) (low-space-spare-size)) need)
             (low-space-spare-take!))
        (heap-grow! (- nur-hi nur-lo)))))
;  Plan « mémoire », étape 8.0 : plus longue pause de chaque genre, en instructions virtuelles
; (instr-count : déterministe dans les harnais, sans le temps caché par CLOCK_HIDE), Smalltalk gcStats :
; 0 chemin lent de l'allocation (ce que voit le processus qui alloue : collecte mineure, pas du cycle,
; fin de cycle, collecte complète, compactage), 1 collecte mineure, 2 remarque (fin du marquage, d'un
; bloc), 3 pas du cycle après une mineure, 4 collecte complète (gc!), 5 compactage, 6 tranche de
; Smalltalk gc (prim 349) ; et le plus grand ensemble mémorisé parcouru par une mineure (entrées)
(define gc-pause-kinds 7)
(define gc-pause-max (xmalloc (* 8 gc-pause-kinds)))
(define gc-rs-max 0)
(define (gc-pause! k t0)
  (let ((d (- (instr-count) t0)) (a (+ gc-pause-max (* 8 k))))
    (if (> d (load a)) (store a d))))
(define (gc-pause-max-at k) (load (+ gc-pause-max (* 8 k))))
(define (gc-pause-reset!)
  (let ((k 0)) (while (< k gc-pause-kinds) (store (+ gc-pause-max (* 8 k)) 0) (set! k (+ k 1))))
  (set! gc-rs-max 0))
(define gc-pt-minor 0)
(define gc-pt-remark 0)
(define gc-pt-full 0)
(define gc-pt-compact 0)
(define (gc-minor-inner! tenure)
  (set! gc-pt-minor (instr-count))
  (set! ctx-touched 0)
  (if (> rs-len gc-rs-max) (set! gc-rs-max rs-len))
  (gc-minor-room!)
  (set! gc-moves (+ gc-moves 1))
  (if ctx-free (ctx-free-clear!))
  (if gc-verify (gc-verify-remembered!))
  (set! mn-tenure tenure)
  (set! mn-from-end surv-free)
  (set! mn-to (if (= surv-from surv-a) surv-b surv-a))
  (set! mn-to-free mn-to)
  (set! mn-to-end (+ mn-to surv-size))
  (set! mn-moved 0)
  (if (= mn-promoted 0) (set! mn-promoted (vec-new)))
  (set-vec-len! mn-promoted 0)
  (gc-map-roots! mn-fwd)
  (let ((n0 rs-len) (over rs-overflow))
    (if over
        ; ensemble mémorisé débordé : tout l'ancien tas, ensemble refait
        (let ((o (old-skip sth-base)))
          (rs-clear-bits!)
          (set! rs-len 0)
          (set! rs-overflow 0)
          (set! n0 0)
          (while o
            (mn-scan! o)
            (if (or mn-young (gc-ctx-keep? o)) (remember! o))
            (set! o (old-skip (heap-next o)))))
        ; chaque entrée : gardée si elle désigne encore un jeune ou si c'est un contexte, sinon oubliée
        (let ((i 0))
          (while (< i n0)
            (let ((e (rs-at i)))
              (if (not (and by-n (by? e)))
                  (begin
                    (if (ct-big? e) (mn-scan-cards! e) (mn-scan! e))
                    (if (not (or mn-young (gc-ctx-keep? e)))
                        (begin (forget! e) (store (+ rs-data (* 8 i)) 0))))))
            (set! i (+ i 1)))))
    ; survivants recopiés (Cheney) et promus, jusqu'à ce que tout soit parcouru
    (if (= by-kept 0) (set! by-kept (vec-new)))
    (let ((scan mn-to))
      (while (or (< scan mn-to-free) (> (vec-len mn-promoted) 0) (> (vec-len by-kept) 0))
        (by-scan-kept!)
        (while (< scan mn-to-free)
          (mn-scan! scan)
          (set! scan (heap-next scan)))
        (while (> (vec-len mn-promoted) 0)
          (let ((p (vec-pop! mn-promoted)))
            (mn-scan! p)
            (if (gc-ctx? p) (ctx-old-add! p))
            (if (or mn-young (gc-ctx-keep? p)) (remember! p))))))
    ; entrées oubliées retirées (et les gros objets jeunes qui n'ont pas été gardés : rendus plus loin)
    (let ((i 0) (j 0) (n rs-len))
      (while (< i n)
        (let ((e (rs-at i)))
          (if (and e (not (and by-n (by? e)))) (begin (store (+ rs-data (* 8 j)) e) (set! j (+ j 1)))))
        (set! i (+ i 1)))
      (set! rs-len j)))
  (weak-minor!)
  (by-sweep!)
  (set! surv-from mn-to)
  (set! surv-free mn-to-free)
  ; octets alloués dans l'eden depuis la collecte précédente (profileur : alloc-total)
  (set! gc-alloc-acc (+ gc-alloc-acc (- om-free eden-base)))
  (set! om-free eden-base)
  (set! om-limit eden-end)
  (if mc-young (begin (set! mc-young 0) (mc-flush!)))
  (gc-pause! 1 gc-pt-minor)
  (if ip-ctx (ctx-cache!)))

; horloge des durées notées par le GC (µs) : celle de la VM sans le temps de ses voisins (op
; INSTR_COUNT, l1 = 3) ; deux VM enfants qui font la même chose notent les mêmes durées (89-replica
; sous ST_GC_STEP : sinon leur mémoire diffère) ; hors d'une horloge virtuelle, Clock
(define (gc-clock) (sys 74 0 3 0 0))

(define (gc-minor!)
  (set! gc-t0 (gc-clock))
  (gc-minor-inner! 0)
  (set! gc-count (+ gc-count 1))
  (set! gc-minor-count (+ gc-minor-count 1))
  (let ((d (- (gc-clock) gc-t0)))
    (set! gc-minor-total (+ gc-minor-total d))
    (if (> d gc-minor-max) (set! gc-minor-max d)))
  (gc-note-time! mn-moved)
  gc-count)

; --- marquage (pile explicite) : rend la valeur, le remplaçant si l'objet a été remplacé
(define (gc-mark-val v)
  (if (or (imm? v) (= v 0) (and (>= v nur-lo) (< v nur-hi)))
      v
      (let ((x v))
        (while (& (load (+ x 16)) meta-replaced) (set! x (load x)))
        ; remplaçant jeune : vivant (dans la nursery), pas marqué ; du segment commun : vivant, pas marqué
        (if (or (and (>= x nur-lo) (< x nur-hi)) (< x perm-hi))
            x
            (let ((m (load (+ x 16))))
              (if (not (& m meta-mark))
                  (begin (store (+ x 16) (| m meta-mark)) (vec-push! gc-stack x)))
              x)))))

; une référence réécrite vers un remplaçant jeune : l'ancien objet est mémorisé
(define (gc-mark-fields! o)
  (let ((c (load o)))
    (let ((c2 (gc-mark-val c))) (if (!= c2 c) (begin (store o c2) (wb! o c2)))))
  (if (= (oop-fmt o) fmt-ptr) (gc-mark-range! o 0) 1))
; champs [i, i + gc-mark-chunk) de o ; le reste d'un gros objet repoussé sur la pile (o puis l'indice
; de reprise, entier impair : 2i + 1), parcouru par un pas suivant (étape 8.5 : un tableau de 400 000
; cases marqué d'un bloc faisait un pas de 87 M d'instructions) ; rend le travail fait, en objets
; (un pour 8 champs : le budget des pas reste en objets). Un jeune (survivant parcouru par le début
; du cycle ou la remarque) l'est d'un bloc : il bouge à la collecte mineure suivante, et sa suite
; sur la pile aurait désigné son ancienne place (réutilisée : faux pointeurs, plantage au compactage
; de l'image de la page) ; sa taille est bornée par young-max
(define gc-mark-chunk 4096)
(define (gc-mark-range! o i)
  (let ((n (oop-size o)) (k i))
    (let ((e (if (young? o) n (min n (+ i gc-mark-chunk)))))
      (while (< k e)
        (let ((v (oop-at o k)))
          (if (ptr? v)
              (let ((v2 (gc-mark-val v))) (if (!= v2 v) (begin (aset! o (+ k 3) v2) (wb-at! o (+ o 24 (* 8 k)) v2))))))
        (set! k (+ k 1)))
      (if (< e n) (begin (vec-push! gc-stack o) (vec-push! gc-stack (+ (* 2 e) 1))))
      (+ 1 (/ (- e i) 8)))))
; objet gris suivant de la pile (ou la suite d'un gros objet) parcouru ; rend le travail fait
(define (gc-mark-pop!)
  (let ((e (vec-pop! gc-stack)))
    (if (& e 1) (gc-mark-range! (vec-pop! gc-stack) (/ (- e 1) 2)) (gc-mark-fields! e))))

; racines, puis survivants de la nursery (supposés vivants, non marqués : leurs champs le sont)
(define (gc-mark-all!)
  (if (= gc-stack 0) (set! gc-stack (vec-new)))
  (set-vec-len! gc-stack 0)
  (gc-map-roots! gc-mark-val)
  (let ((o (surv-first)))
    (while o
      (gc-mark-fields! o)
      (set! o (let ((n (heap-next o))) (if (< n surv-free) n 0)))))
  (while (> (vec-len gc-stack) 0)
    (gc-mark-pop!)))

; ensemble mémorisé après le marquage : restent les objets vivants qui sont des contextes ou qui
; désignent encore un jeune
(define (rs-keep-marked!)
  (ctx-old-keep-marked!)
  (let ((i 0) (j 0))
    (while (< i rs-len)
      (let ((e (rs-at i)))
        (if (and (gc-marked? e) (or (gc-ctx-keep? e) (gc-has-young-any? e)))
            (begin (store (+ rs-data (* 8 j)) e) (set! j (+ j 1)))
            (forget! e)))
      (set! i (+ i 1)))
    ; débordé : des objets manquent à l'ensemble, la collecte mineure suivante parcourt tout
    (set! rs-len j)))

; élément de l'ancien tas en o : 0 libre (bouche-trous, bloc libre, zone d'allocation), 1 vivant
; (marqué), 2 mort ; hp-next = élément suivant
(define hp-next 0)
(define (hp-kind o rs re)
  (cond ((and (= o rs) (< rs re)) (set! hp-next re) 0)
        ((= (load o) 1) (set! hp-next (+ o 8)) 0)
        (else
         (let ((m (load (+ o 16))))
           (set! hp-next (heap-next o))
           (cond ((= (& m 3) fmt-free) 0)
                 ((& m meta-mark) 1)
                 (else 2))))))

;  --- cycle incrémental de l'ancien tas
; table des symboles marquée par tranches pendant le marquage, pas au début du cycle : marquée d'un
; bloc, elle faisait du début d'un cycle une pause qui grandit avec le nombre de symboles (1,8 M
; d'instructions avec le noyau de l'IHM native ; tests/stl/15-gcpauses.st, ST_GC_STEP). Sûr : la
; remarque relit toutes les racines, table comprise. gc-sym-pos = prochaine case, -1 = parcourue
(define gc-sym-pos -1)
; au plus n cases de la table ; rend le travail fait, en objets (une case vide pour 8)
(define (gc-sym-step! n)
  (if (< gc-sym-pos 0)
      0
      (let ((i gc-sym-pos) (e (min (htab-cap sym-table) (+ gc-sym-pos n))) (k 0))
        (while (< i e)
          (if (aref (htab-keys sym-table) i)
              (begin (aset! (htab-vals sym-table) i (gc-mark-val (aref (htab-vals sym-table) i))) (set! k (+ k 1))))
          (set! i (+ i 1)))
        (let ((cases (- e gc-sym-pos)))
          (set! gc-sym-pos (if (>= e (htab-cap sym-table)) -1 e))
          (+ 1 k (/ cases 8))))))
(define (gc-start-cycle!)
  (by-settle!)
  (gc-pace-start!)
  (if (= gc-stack 0) (set! gc-stack (vec-new)))
  (set-vec-len! gc-stack 0)
  (set! gc-phase 1)
  (set! gc-marking 1)
  (set! fwd-cycle-base fwd-count)
  (gc-map-roots-but-symbols! gc-mark-val)
  (set! gc-sym-pos (if sym-table 0 -1))
  (set! gc-perm-pos (if (> perm-hi 0) 0 -1))
  (let ((o (surv-first)))
    (while o
      (gc-mark-fields! o)
      (set! o (let ((n (heap-next o))) (if (< n surv-free) n 0))))))

; tranche de marquage : au plus budget objets gris parcourus ; plus rien de gris : remarque
(define (gc-mark-step! budget)
  (let ((k (+ (gc-sym-step! (* 8 budget)) (gc-perm-step! (* 64 budget)))))
    (while (and (< k budget) (> (vec-len gc-stack) 0))
      (set! k (+ k (gc-mark-pop!))))
    (set! gc-marked-cycle (+ gc-marked-cycle k)))
  (if (and (= (vec-len gc-stack) 0) (< gc-sym-pos 0) (< gc-perm-pos 0)) (gc-remark!)))

; fin du marquage, à l'arrêt : nursery vidée dans les survivants, puis ce qui ne passe pas par la
; barrière (racines, contextes et autres objets mémorisés, survivants) reparcouru, jusqu'à ce que
; plus rien ne soit gris ; ensemble mémorisé filtré ; le balayage commence
(define (gc-remark!)
  (set! gc-pt-remark (instr-count))
  (set! gc-sym-pos -1)
  (let ((t (gc-clock)))
    (gc-minor-inner! 0)
    (gc-map-roots! gc-mark-val)
    ; cartes du segment commun pas encore parcourues (fin de cycle forcée : gc-finish-cycle!)
    (if (>= gc-perm-pos 0) (gc-perm-step! perm-ncards))
    ; objets mémorisés déjà marqués (noirs) reparcourus : contextes (empilements sans barrière ; un
    ; contexte mort de l'ensemble ne doit rien retenir) et objets qui désignent encore un jeune. La
    ; collecte mineure ci-dessus a oublié les autres : un objet initialisé sans barrière (ctx-at-put!)
    ; n'est protégé que parce qu'il l'est sans point sûr depuis son allocation (gc-color-new! : gris,
    ; parcouru plus tard avec son contenu) ; un vivant pas encore marqué sera parcouru avec son contenu
    ; actuel ; un gros objet (cartes) ne reçoit que des écritures par la barrière, qui grise la valeur :
    ; il n'est pas relu
    (let ((i 0))
      (while (< i rs-len)
        (let ((e (rs-at i)))
          (if (and (gc-marked? e) (not (ct-big? e))) (gc-mark-fields! e)))
        (set! i (+ i 1))))
    (if rs-overflow
        (let ((o (old-skip sth-base)))
          (while o
            (if (and (gc-ctx? o) (gc-marked? o)) (gc-mark-fields! o))
            (set! o (old-skip (heap-next o))))))
    (let ((o (surv-first)))
      (while o
        (gc-mark-fields! o)
        (set! o (let ((n (heap-next o))) (if (< n surv-free) n 0)))))
    (while (> (vec-len gc-stack) 0)
      (gc-mark-pop!))
    (weak-old!)
    (rs-keep-marked!)
    ; les morts vont être libérés et leur place réutilisée : plus aucune entrée du cache ne doit en
    ; désigner un (une classe, une méthode)
    (mc-flush!)
    ; marquage fini sans remplacement paresseux depuis son début : plus aucun transféré désigné
    (if (= fwd-count fwd-cycle-base) (set! fwd-live 0))
    (set! gc-marking 0)
    (set! gc-phase 2)
    (fl-clear!)
    ; le segment commun n'est pas balayé
    (set! sw-pos (max sth-base perm-hi))
    (set! sw-run 0)
    (let ((d (- (gc-clock) t))) (if (> d gc-remark-max) (set! gc-remark-max d))))
  (gc-pause! 2 gc-pt-remark))

(define (sweep-flush! p)
  (if sw-run (begin (fl-free! sw-run (- p sw-run)) (set! sw-run 0))))

; tranche de balayage : jusqu'à budget octets du tas ; au bout, le cycle est fini
(define (gc-sweep-step! budget)
  (let ((o sw-pos) (end (min sth-end (+ sw-pos budget))))
    (while (< o end)
      (if (and (= o ol-free) (< ol-free ol-limit))
          (begin (sweep-flush! o) (set! o ol-limit))
          (let ((k (hp-kind o 0 0)) (nx hp-next))
            (if (= k 1)
                (begin
                  (store (+ o 16) (^ (load (+ o 16)) meta-mark))
                  (sweep-flush! o))
                (begin
                  (if (= k 2) (set! gc-freed-cycle (+ gc-freed-cycle (- nx o))))
                  (if (= sw-run 0) (set! sw-run o))))
            (set! o nx))))
    (set! sw-pos o)
    (if (>= o sth-end) (gc-sweep-done!))))

; octets des morts rendus par le balayage du cycle en cours, et par le dernier cycle fini (Smalltalk
; gcStats, #lastCycleFreedBytes : un cycle qui rend peu dans un tas presque plein = emballement)
(define gc-freed-cycle 0)
(define gc-freed-last 0)
(define (gc-sweep-done!)
  (sweep-flush! sth-end)
  (set! gc-marked-last gc-marked-cycle)
  (set! gc-marked-cycle 0)
  (set! gc-freed-last gc-freed-cycle)
  (set! gc-freed-cycle 0)
  (set! gc-phase 0)
  (set! sw-pos 0)
  (set! gc-cycles (+ gc-cycles 1))
  (heap-grow-to-goal!)
  (low-space-check!)
  ; cycle suivant quand la moitié de la place libre est prise (assez tôt pour finir avant la réserve)
  (set! gc-trigger (if gc-eager sth-end (max (+ gc-want (* 2 (- nur-hi nur-lo))) (/ (old-free-bytes) 2)))))

; --- alerte de mémoire basse (plan mémoire, étape 4). Après chaque cycle, l'occupé de l'ancien tas
; (vivants et objets alloués pendant le cycle) rapporté à sa taille maximale (pas à l'objectif : le tas
; grandit jusque-là sans danger) ; un seuil franchi en montant (niveau 1 : 75 %, 2 : 90 %) signale
; low-space-sem (racine, posé par la prim 349 : LowSpaceWatcher), sans préemption ; redescendu sous
; 60 %, l'alerte est réarmée (sinon un tas qui oscille autour d'un seuil alerterait à chaque cycle).
; Emballement (étape 5, « GC overhead limit » de la JVM) : le tas à sa taille maximale, occupé à 75 % au moins, et, entre deux
; fins de cycle, au moins la moitié des instructions passées au GC (fait par l'allocation, et par le
; repli d'une primitive d'allocation qui a échoué ; pas une collecte demandée exprès) pour moins de 10 % du maximum rendus, alors que le programme a alloué au
; moins 1 % du maximum (des collectes demandées à la suite sans rien allouer ne sont pas un
; emballement), trois fenêtres de suite : niveau 3, signalé de même, au lieu de collecter sans fin ;
; réarmé dès qu'un cycle n'est plus dans ce cas
(define low-space-sem 0)
(define low-space-due 0)
(define low-space-pct 0)
(define low-space-level 0)
(define low-space-signaled 0)
(define runaway-t0 0)
(define runaway-w0 0)
(define runaway-a0 0)
(define runaway-count 0)
(define runaway-b0 0)
(define (runaway-check! size)
  (let ((now (instr-count)) (w (+ gc-work-total gc-fallback-work)) (a (alloc-total))
        ; rendu : par le cycle, et par les collectes mineures depuis la fenêtre d'avant (gros objets
        ; morts jeunes, étape 8.2)
        (freed (+ gc-freed-last (- by-freed runaway-b0))))
    (set! runaway-b0 by-freed)
    (let ((di (- now runaway-t0)) (dw (- w runaway-w0)) (da (- a runaway-a0)))
      ; au maximum (plus de croissance ordinaire, jusqu'à la réserve de secours, étape 6) et moins de
      ; 10 % rendus, sinon plus d'emballement ; moins de 1 % alloué depuis la fenêtre d'avant : ni
      ; pour ni contre, elle continue jusqu'au cycle suivant (Smalltalk gc finit le cycle en cours
      ; puis en fait un neuf : un sur deux sans allocation)
      ; et occupé à 75 % au moins (seuil du niveau 1) : un conteneur est toujours à son maximum (il
      ; ne grandit pas) ; une copie d'un modèle à segment commun (gems, #317), dont les déchets meurent
      ; jeunes, ne rend presque rien par cycle et passait pour emballée à moitié vide sous de petits
      ; pas du GC (ST_GC_STEP=200 ST_GC_YOUNG=65536), et mourait (gc-runaway-fatal)
      (cond ((or (< sth-end (- sth-max (low-space-spare))) (>= (* 10 freed) size) (< low-space-pct 75))
             (set! runaway-count 0))
            ((>= (* 100 da) size)
             (set! runaway-t0 now)
             (set! runaway-w0 w)
             (set! runaway-a0 a)
             (if (and (> di 0) (>= (* 2 dw) di))
                 (set! runaway-count (+ runaway-count 1))
                 (set! runaway-count 0)))))))
(define (low-space-check!)
  (let ((size (- sth-max sth-base)))
    (set! low-space-pct (if (> size 0) (/ (* 100 (- (- sth-end sth-base) (old-free-bytes))) size) 0))
    (runaway-check! size)
    (set! low-space-level (cond (low-space-spare-taken 4) ((>= runaway-count 3) 3) ((>= low-space-pct 90) 2) ((>= low-space-pct 75) 1) (else 0)))
    (if (< low-space-pct 60) (set! low-space-signaled 0))
    (if (and (= low-space-signaled 3) (< low-space-level 3)) (set! low-space-signaled low-space-level))
    (if (> low-space-level low-space-signaled)
        (begin
          (set! low-space-signaled low-space-level)
          (set! low-space-due 1)))
    ; réserve réarmée (et niveau 4 quitté) : sous 60 %
    (if (and low-space-spare-taken (< low-space-pct 60))
        (begin
          (set! low-space-spare-taken 0)
          (set! low-space-spare-on 1)
          (set! low-space-level (cond ((>= runaway-count 3) 3) ((>= low-space-pct 90) 2) ((>= low-space-pct 75) 1) (else 0)))))))
; le signal attend la fin de la collecte en cours (une fin de cycle peut tomber au milieu d'une
; promotion : rien n'est écrit dans un objet ni dans l'ordonnanceur à ce moment) : après une collecte
; (gc-note-time!), à la fin des chemins lents (gc-work-note!) et des tranches de Smalltalk gc
(define (low-space-notify!)
  (if low-space-due
      (begin
        (set! low-space-due 0)
        ; conteneur (étape 7) : ni veilleur ni croissance ; un emballement y est la fin, comme le tas
        ; plein (l'hôte le voit à la mort du conteneur), au lieu de collecter sans fin jusqu'au délai
        (if (and gc-runaway-fatal (= low-space-level 3))
            (begin (st-puts "GC : emballement (tas au maximum, le GC prend presque tout pour presque rien)") (putchar 10)
                   (gc-heap-full!)))
        (if low-space-sem (sem-signal! low-space-sem)))))
(define gc-runaway-fatal 0)
; réserve de secours (étape 6) : la fin de la réservation de l'ancien tas, gardée pour le code qui
; réagit à l'alerte ; la croissance ordinaire s'arrête avant (heap-grow!) ; seul le dernier recours
; (old-grow-for! : promotion ou allocation sans plus aucune place, juste avant le tas plein) l'entame,
; et signale le niveau 4 : l'alerte part avant le point de non-retour ; une collecte mineure qui
; n'aurait pas de quoi promouvoir toute la nursery l'entame avant de commencer (gc-minor-room!) : en
; pleine promotion, il serait trop tard (une collecte complète commence par une mineure). Réarmée sous 60 %. Seulement
; pour un tas qui grandit (pas de taille de départ : tas fixe, conteneur, rien à garder)
(define low-space-spare-on 1)
(define low-space-spare-taken 0)
(define (low-space-spare-size)
  (if gc-heap-initial (max (max 1048576 (/ (- sth-max sth-base) 32)) (* 2 (- nur-hi nur-lo))) 0))
(define (low-space-spare) (if low-space-spare-on (low-space-spare-size) 0))
(define (low-space-spare-take!)
  (if (and low-space-spare-on (> (low-space-spare-size) 0))
      (begin
        (set! low-space-spare-on 0)
        (set! low-space-spare-taken 1)
        (set! low-space-level 4)
        (set! low-space-signaled 4)
        (set! low-space-due 1)
        1)
      0))

; cycle en cours terminé d'un coup (collecte complète, compactage, vérification)
(define (gc-finish-cycle!)
  (if (= gc-phase 1)
      (begin
        (while (> (vec-len gc-stack) 0) (gc-mark-pop!))
        (gc-remark!)))
  (if (= gc-phase 2) (gc-sweep-step! sth-end)))

; tranche d'une collecte complète par étapes (prim 349, Smalltalk gc) : ≈ 1 million d'instructions
; de marquage ou de balayage ; la remarque (fin du marquage) reste d'un bloc
(define gc-full-mark-budget 2500)
(define gc-full-sweep-budget 524288)
; durée des tranches de la collecte par étapes en cours (statistiques : gc-note-time!)
(define gc-full-steps-time 0)
(define (gc-full-step-time! c0) (set! gc-full-steps-time (+ gc-full-steps-time (- (gc-clock) c0))))
; instructions de ces tranches quand elles servent le repli d'une primitive d'allocation qui a échoué
; (gc-alloc-retries), à part de gc-work-total (le GC fait par l'allocation) : pour l'emballement
; (low-space-check!) ; une collecte demandée exprès (Smalltalk gc) n'en est pas un : le GC y domine
; par construction (il marque tout le noyau pour un programme qui a peu fait)
(define gc-fallback-work 0)
(define (gc-full-step!)
  (let ((t0 (instr-count)))
    (cond ((= gc-phase 1) (gc-mark-step! gc-full-mark-budget))
          ((= gc-phase 2) (gc-sweep-step! gc-full-sweep-budget)))
    (gc-pause! 6 t0)
    (if gc-alloc-retries (set! gc-fallback-work (+ gc-fallback-work (- (instr-count) t0))))
    (low-space-notify!)))

; travail incrémental après une collecte mineure (et dans le processus idle)
;  Cadence (étape 8.5, l'« assist » de Go) : un pas fait au moins le travail de base, et plus si
; l'ancien tas se remplit vite. Au départ du cycle, la place qu'il peut prendre avant de devoir finir
; (gc-pace-room : la moitié de la place libre et de la croissance possible) ; à chaque pas, la part de
; cette place prise depuis le pas précédent (octets alloués dans l'ancien tas : promotions, gros
; objets ; gc-old-alloc) fait la même part, deux fois, du travail du cycle : objets marqués par le
; cycle précédent (gc-marked-last ; au premier, un objet par 64 octets occupés), octets du tas à
; balayer. Le cycle finit ainsi avant que la
; place manque, sans fin de cycle d'un bloc (mutate dans bench/realtime/gcpauses.st : 2,2 G
; d'instructions de pause sans cadence)
(define gc-old-alloc 0)
(define gc-pace-mark 0)
(define gc-pace-room 1)
(define gc-marked-cycle 0)
(define gc-marked-last 0)
(define (gc-pace-start!)
  (set! gc-pace-mark gc-old-alloc)
  (set! gc-pace-room (max (* 4 (- nur-hi nur-lo))
                          (/ (+ (old-free-bytes) (max 0 (- (- sth-max (low-space-spare)) sth-end))) 2))))
(define (gc-pace-budget base work)
  (let ((d (- gc-old-alloc gc-pace-mark)))
    (set! gc-pace-mark gc-old-alloc)
    (max base (/ (* 2 work) (max 1 (/ gc-pace-room (max 1 d)))))))
(define (gc-incremental-work!)
  (let ((t0 (instr-count)))
    (cond ((= gc-phase 0) (if (< (old-free-bytes) gc-trigger) (gc-start-cycle!)))
          ((= gc-phase 1)
           (gc-mark-step! (gc-pace-budget gc-mark-budget (max gc-marked-last (/ (- (- sth-end sth-base) (old-free-bytes)) 64)))))
          (else (gc-sweep-step! (gc-pace-budget gc-sweep-budget (- sth-end sth-base)))))
    (gc-pause! 3 t0)))

; tranche faite par le processus idle : le marquage (rien ne bouge) ou le balayage ; la remarque
; (collecte mineure : les objets jeunes bougent) attend un point sûr
(define (gc-idle-work!)
  (cond ((= gc-phase 1)
         (let ((k (gc-sym-step! (* 8 gc-mark-budget))))
           (while (and (< k gc-mark-budget) (> (vec-len gc-stack) 0))
             (set! k (+ k (gc-mark-pop!))))))
        ((= gc-phase 2) (gc-sweep-step! gc-sweep-budget))))


; --- cellules faibles (vats, étape 6 ; WeakRef de 81-weak.st) : une table de mots dans la mémoire
; Lisp, hors du tas et hors des racines : le GC ne retient pas ce qu'elles désignent ; il les met à
; jour (jeune recopié ou promu, objet remplacé, compactage) ou les vide (st-nil) quand l'objet meurt.
; Cellule libre : 0 (dans weak-free). weak-cleared = cellules vidées depuis le démarrage ; weak-sem
; (Semaphore, racine) signalé après une collecte qui en a vidé.
(define weak-cells 0)
(define weak-free 0)
(define weak-cleared 0)
(define weak-signal 0)
(define weak-sem 0)
(define (weak-new! v)
  (if (= weak-cells 0) (begin (set! weak-cells (vec-new)) (set! weak-free (vec-new))))
  (if (> (vec-len weak-free) 0)
      (let ((i (vec-pop! weak-free))) (vec-set! weak-cells i v) i)
      (begin (vec-push! weak-cells v) (- (vec-len weak-cells) 1))))
(define (weak-valid? i) (and weak-cells (>= i 0) (< i (vec-len weak-cells)) (!= (vec-get weak-cells i) 0)))
(define (weak-get i)
  (let ((v (vec-get weak-cells i)))
    ; lue pendant le marquage : grisée (sinon elle pourrait finir dans un contexte, sans barrière,
    ; et l'objet être libéré)
    (if gc-marking (gc-shade! v))
    v))
(define (weak-free! i) (vec-set! weak-cells i 0) (vec-push! weak-free i))
(define (weak-dead! i)
  (vec-set! weak-cells i st-nil)
  (set! weak-cleared (+ weak-cleared 1))
  (set! weak-signal 1))
; fin de collecte mineure : un jeune recopié (ou promu) est suivi, un jeune mort vide la cellule
(define (weak-minor!)
  (if weak-cells
      (let ((i 0) (n (vec-len weak-cells)))
        (while (< i n)
          (let ((v (vec-get weak-cells i)))
            (if (and (!= v 0) (ptr? v)
                     (or (and (>= v eden-base) (< v eden-end)) (and (>= v surv-from) (< v mn-from-end))))
                (let ((x v) (done 0))
                  (while (not done)
                    (let ((m (load (+ x 16))))
                      (cond
                        ((& m meta-mark) (set! x (load x)) (set! done 1))
                        ((& m meta-replaced) (set! x (load x))
                         (if (not (or (and (>= x eden-base) (< x eden-end)) (and (>= x surv-from) (< x mn-from-end))))
                             (set! done 1)))
                        (else (set! x 0) (set! done 1)))))
                  (if (= x 0) (weak-dead! i) (vec-set! weak-cells i x)))
                (if (and by-n (by? v)) (weak-dead! i))))
          (set! i (+ i 1))))))
; marquage de l'ancien tas fini : un ancien non marqué est mort (un remplacé : son remplaçant) ; les
; jeunes (survivants) sont vivants
(define (weak-old!)
  (if weak-cells
      (let ((i 0) (n (vec-len weak-cells)))
        (while (< i n)
          (let ((v (vec-get weak-cells i)))
            (if (and (!= v 0) (ptr? v) (>= v sth-base) (< v sth-end))
                (let ((x v))
                  (while (and (>= x sth-base) (< x sth-end) (& (load (+ x 16)) meta-replaced)) (set! x (load x)))
                  (cond
                    ((and (>= x nur-lo) (< x nur-hi)) (vec-set! weak-cells i x))
                    ((gc-marked? x) (vec-set! weak-cells i x))
                    (else (weak-dead! i))))))
          (set! i (+ i 1))))))
(define (weak-reloc!)
  (if weak-cells
      (let ((i 0) (n (vec-len weak-cells)))
        (while (< i n)
          (let ((v (vec-get weak-cells i)))
            (if (and (!= v 0) (ptr? v)) (vec-set! weak-cells i (cg-new v))))
          (set! i (+ i 1))))))
; après une collecte : le processus de finalisation est réveillé (sans préemption)
(define (weak-notify!)
  (if (and weak-signal weak-sem)
      (begin (set! weak-signal 0) (sem-signal! weak-sem))))

; --- compactage par glissement : chaque objet vivant recule de la place libre qui le précède ;
; cg-gaps = paires (fin d'une zone libre, place libre cumulée jusque-là), croissantes
(define cg-gaps 0)
(define (cg-new p)
  (if (or (imm? p) (= p 0) (< p sth-base) (>= p sth-end))
      p
      (let ((lo 0) (hi (/ (vec-len cg-gaps) 2)))
        ; dernière zone libre qui finit au plus tard en p
        (while (< lo hi)
          (let ((mid (/ (+ lo hi) 2)))
            (if (<= (vec-get cg-gaps (* 2 mid)) p) (set! lo (+ mid 1)) (set! hi mid))))
        (if (= lo 0) p (- p (vec-get cg-gaps (- (* 2 lo) 1)))))))

; compactage : nursery vidée d'abord (tout est promu : clonage d'un monde, image) ; gc-compact-old! :
; la nursery garde ses survivants (dont les références sont relogées aussi), seul l'ancien tas est
; compacté (place morcelée, gros objet)
(define (gc-compact!) (gc-compact-inner! 1))
(define (gc-compact-old!) (gc-compact-inner! 0))
(define (cg-reloc-fields! o)
  (store o (cg-new (load o)))
  (if (= (oop-fmt o) fmt-ptr)
      (let ((i 0) (n (oop-size o)))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (ptr? v) (aset! o (+ i 3) (cg-new v))))
          (set! i (+ i 1))))))
(define (gc-compact-inner! tenure)
  (by-settle!)
  (set! ctx-touched 0)
  (set! gc-pt-compact (instr-count))
  (set! gc-t0 (gc-clock))
  (gc-finish-cycle!)
  ; tout va bouger : plus de segment commun (ses objets marqués et déplacés comme les autres)
  (perm-off!)
  (gc-minor-inner! tenure)
  (gc-mark-all!)
  (weak-old!)
  (rs-keep-marked!)
  (if (= cg-gaps 0) (set! cg-gaps (vec-new)))
  (set-vec-len! cg-gaps 0)
  (let ((o sth-base) (run 0) (cum 0) (live 0) (rs ol-free) (re ol-limit))
    ; zones libres (et objets morts) avant chaque objet vivant
    (while (< o sth-end)
      (let ((k (hp-kind o rs re)) (nx hp-next))
        (if (= k 1)
            (begin
              (if run
                  (begin
                    (set! cum (+ cum (- o run)))
                    (vec-push! cg-gaps o)
                    (vec-push! cg-gaps cum)
                    (set! run 0)))
              (set! live (+ live (- nx o))))
            (if (= run 0) (set! run o)))
        (set! o nx)))
    ; références relogées : racines, ensemble mémorisé, survivants, puis classe et champs des objets
    ; vivants
    (gc-map-roots! cg-new)
    (weak-reloc!)
    (let ((y (surv-first)))
      (while y
        (cg-reloc-fields! y)
        (set! y (let ((n (heap-next y))) (if (< n surv-free) n 0)))))
    (let ((i 0)) (while (< i rs-len) (store (+ rs-data (* 8 i)) (cg-new (rs-at i))) (set! i (+ i 1))))
    (set! o sth-base)
    (while (< o sth-end)
      (let ((k (hp-kind o rs re)) (nx hp-next))
        (if (= k 1) (cg-reloc-fields! o))
        (set! o nx)))
    ; glissement (vers les adresses basses : la suite du parcours n'est jamais écrasée)
    (set! o sth-base)
    (while (< o sth-end)
      (let ((k (hp-kind o rs re)) (nx hp-next))
        (if (= k 1)
            (let ((d (cg-new o)))
              (store (+ o 16) (^ (load (+ o 16)) meta-mark))
              (if (!= d o) (mem-copy! d o (- nx o)))))
        (set! o nx)))
    (fl-clear!)
    (set! ol-free (+ sth-base live))
    (set! ol-limit sth-end)
    ; bits de l'ensemble mémorisé refaits aux nouvelles adresses ; contextes anciens retrouvés
    (rs-clear-bits!)
    (ctx-old-rebuild!)
    (if rs-overflow
        ; débordé : nursery vide, les contextes (seuls objets à mémoriser) retrouvés ; sinon le
        ; débordement reste (la collecte mineure suivante parcourt tout l'ancien tas)
        (if tenure (begin (set! rs-len 0) (set! rs-overflow 0) (rs-remember-contexts!)))
        (let ((i 0) (n rs-len))
          (set! rs-len 0)
          (while (< i n) (remember! (rs-at i)) (set! i (+ i 1)))))
    (set! gc-count (+ gc-count 1))
    (set! gc-compactions (+ gc-compactions 1))
    (gc-note-time! live)
    (gc-after!)
    (gc-pause! 5 gc-pt-compact)
    gc-count))

; globales Lisp qui désignent des objets Smalltalk (racines du GC) : f appliquée à chacune ; sert au
; GC (gc-forward) et au clonage d'un monde (relocalisation : seules ces globales sont des pointeurs,
; un entier brut qui ressemblerait à une adresse ne doit pas être décalé)
(define (roots-map! f)
  (set! st-nil (call f st-nil))
  (set! st-true (call f st-true))
  (set! st-false (call f st-false))
  (set! cls-object (call f cls-object))
  (set! cls-class (call f cls-class))
  (set! cls-metaclass (call f cls-metaclass))
  (set! cls-undefined (call f cls-undefined))
  (set! cls-boolean (call f cls-boolean))
  (set! cls-true (call f cls-true))
  (set! cls-false (call f cls-false))
  (set! cls-smallint (call f cls-smallint))
  (set! cls-float (call f cls-float))
  (set! cls-smallfloat (call f cls-smallfloat))
  (set! cls-boxedfloat (call f cls-boxedfloat))
  (set! cls-lpi (call f cls-lpi))
  (set! cls-lni (call f cls-lni))
  (set! cls-array (call f cls-array))
  (set! cls-string (call f cls-string))
  (set! cls-symbol (call f cls-symbol))
  (set! cls-bytearray (call f cls-bytearray))
  (set! cls-method (call f cls-method))
  (set! cls-context (call f cls-context))
  (set! cls-block (call f cls-block))
  (set! cls-assoc (call f cls-assoc))
  (set! cls-character (call f cls-character))
  (if cls-process (set! cls-process (call f cls-process)))
  (if cls-smirror (set! cls-smirror (call f cls-smirror)))
  (if cls-vatsyms (set! cls-vatsyms (call f cls-vatsyms)))
  (if cls-vat (set! cls-vat (call f cls-vat)))
  (if st-smirror (set! st-smirror (call f st-smirror)))
  (if cls-capa (set! cls-capa (call f cls-capa)))
  (if cls-pcell (set! cls-pcell (call f cls-pcell)))
  (if st-capa (set! st-capa (call f st-capa)))
  (set! st-chartab (call f st-chartab))
  (set! st-globals (call f st-globals))
  (if ip-ctx (set! ip-ctx (call f ip-ctx)))
  (if prim-method (set! prim-method (call f prim-method)))
  (if st-result (set! st-result (call f st-result)))
  (if st-procs (set! st-procs (call f st-procs)))
  (if st-ready (set! st-ready (call f st-ready)))
  (if weak-sem (set! weak-sem (call f weak-sem)))
  (if low-space-sem (set! low-space-sem (call f low-space-sem)))
  ; pas à pas du débogueur (59-step)
  (if step-proc (set! step-proc (call f step-proc)))
  (if step-ctx (set! step-ctx (call f step-ctx)))
  (if step-home (set! step-home (call f step-home)))
  (if step-target (set! step-target (call f step-target)))
  (if step-last (set! step-last (call f step-last)))
  (if step-block (set! step-block (call f step-block)))
  (if step-stop-ctx (set! step-stop-ctx (call f step-stop-ctx)))
  (if ip-proc (set! ip-proc (call f ip-proc)))
  (if st-irq-rcv (set! st-irq-rcv (call f st-irq-rcv)))
  (if st-irq-method (set! st-irq-method (call f st-irq-method)))
  (if st-idle-proc (set! st-idle-proc (call f st-idle-proc)))
  (if st-inject-method (set! st-inject-method (call f st-inject-method)))
  (if st-input-sem (set! st-input-sem (call f st-input-sem)))
  (if st-sys-early (set! st-sys-early (call f st-sys-early)))
  (if st-dirty (set! st-dirty (call f st-dirty)))
  (if prof-objs (set! prof-objs (call f prof-objs)))
  ; profils des envois du JIT des méthodes (31-stjit)
  (if stjit-profiles (set! stjit-profiles (call f stjit-profiles)))
  ; méthodes optimisées (32-optimized)
  (if opt-entries (set! opt-entries (call f opt-entries)))
  (if opt-queue (set! opt-queue (call f opt-queue)))
  (if opt-sem (set! opt-sem (call f opt-sem)))
  (if opt-map-class (set! opt-map-class (call f opt-map-class)))
  ; mandataires (33-proxy)
  (if cls-proxy (set! cls-proxy (call f cls-proxy)))
  (if proxy-sels (set! proxy-sels (call f proxy-sels))))

; f appliquée à toutes les racines : globales Lisp (roots-map!), st-roots, symboles
(define (gc-map-roots! f)
  (gc-map-roots-but-symbols! f)
  (if sym-table
      (let ((i 0))
        (while (< i (htab-cap sym-table))
          (if (aref (htab-keys sym-table) i)
              (aset! (htab-vals sym-table) i (call f (aref (htab-vals sym-table) i))))
          (set! i (+ i 1))))))

; racines sauf la table des symboles (début d'un cycle : elle est marquée par tranches, gc-sym-step!)
(define (gc-map-roots-but-symbols! f)
  (roots-map! f)
  (let ((i 0))
    (while (< i (vec-len st-roots))
      (vec-set! st-roots i (call f (vec-get st-roots i)))
      (set! i (+ i 1)))))

(define gc-t0 0)
(define (gc-note-time! live)
  (let ((d (- (gc-clock) gc-t0)))
    (set! gc-time-last d)
    (set! gc-time-total (+ gc-time-total d))
    (if (> d gc-time-max) (set! gc-time-max d))
    (set! gc-bytes-total (+ gc-bytes-total live))
    (set! gc-live-last live))
  ; cellules faibles vidées par cette collecte (ou par une remarque d'avant) : finalisation
  (weak-notify!)
  (low-space-notify!))

; collecte complète : à n'appeler qu'à un point sûr (toute valeur vivante accessible depuis les
; racines) ; collecte mineure, puis l'ancien tas est marqué (racines et survivants) et balayé (ses
; objets ne bougent pas)
(define (gc!)
  ; un monde invité mort ne collecte plus (son second bloc sert d'objets de secours)
  (set! gc-t0 (gc-clock))
  (set! gc-pt-full (instr-count))
  ; cycle en cours fini, puis un cycle complet d'un coup (marquage, remarque, balayage)
  (gc-finish-cycle!)
  ; nursery vidée dans l'ancien tas (tenure 2) : le marquage part des survivants, supposés vivants ;
  ; un jeune tenu seulement par un ancien mort de l'ensemble mémorisé (contexte échappé promu, par
  ; exemple) survivrait à la collecte complète. Promu, il est marqué ou balayé comme les autres.
  (gc-minor-inner! 2)
  (gc-start-cycle!)
  (gc-finish-cycle!)
  (set! gc-count (+ gc-count 1))
  (gc-note-time! (- (- sth-end sth-base) (old-free-bytes)))
  (gc-after!)
  (set! gc-trigger (if gc-eager sth-end (max (+ gc-want (* 2 (- nur-hi nur-lo))) (/ (old-free-bytes) 2))))
  (gc-pause! 4 gc-pt-full)
  gc-count)

; après une collecte complète : caches, place visée, registres de l'interpréteur
(define (gc-after!)
  (mc-flush!)
  (set! gc-want gc-reserve)
  ; hôte : les données vivantes entament déjà la réserve ; la collecte complète suivante attend que
  ; la moitié de la place restante soit prise (au bout, l'allocation échoue : tas plein)
  (if (< (old-free-bytes) gc-reserve) (set! gc-want (/ (old-free-bytes) 2)))
  ; registres de l'interpréteur (code et littéraux de la méthode active : le compactage les déplace)
  (if ip-ctx (ctx-cache!)))

; vérification statique des points sûrs (`lisp --lint`, src/lang/lint/safepoints.rs) : ce qui déplace
; des objets (copie de la nursery, compactage ; tout ce qui les appelle peut collecter), les parcours
; des racines (la fonction appliquée ne déplace rien d'elle-même), ce qui rend un objet, les racines,
; les tests qui acceptent une valeur peut-être déplacée
(declare (gc-safe-point gc-minor-inner! gc-compact-inner!)
         (gc-no-collect roots-map! gc-map-roots! gc-map-roots-but-symbols!)
         (oop-result oop-at oop-alloc root-get root-pop!)
         (gc-roots roots-map!)
         (gc-stale-ok int? int-val imm? float? ptr?)
         ; le code d'une traduction du JIT des méthodes, appelé une fois, ne fait que définir
         (gc-indirect-safe stjit-compile!)
         ; contexte comparé après un envoi, seulement si gc-moves n'a pas changé ; valeur relue sur le
         ; seul chemin où do-return! ne collecte pas
         (gc-guarded op-h-jit c) (gc-guarded stjit-send! c) (gc-guarded op-h-step c) (gc-guarded finish-return! v)
         ; la barrière d'écriture elle-même, et les écritures qui s'en passent à bon droit (ctx-at-put! :
         ; contextes, objets neufs, entiers)
         (gc-barrier oop-at-put! set-oop-class! ctx-at-put! mark-replaced! gc-shade-at! wb!))

; point sûr : eden presque plein → collecte mineure, ou complète si l'ancien tas ne pourrait pas
; recevoir toute la nursery en gardant sa réserve
(define (gc-check!)
  (if (> om-free om-mark) (gc-check-slow!)))
(define (gc-check-slow!)
  (alloc-attribute!)
  (alloc-check!)
  (let ((t0 (instr-count)))
    (if prof-on (prof-gc-check!) (gc-check-slow-run!))
    (gc-work-note! t0)))
(define (gc-ensure-slow! bytes)
  (alloc-attribute!)
  (alloc-check!)
  (let ((t0 (instr-count)))
    (if prof-on (prof-gc-ensure! bytes) (gc-ensure-slow-run! bytes))
    (gc-work-note! t0)))
; travail du GC fait par l'allocation (chemins lents des points sûrs et des primitives : collectes
; mineures, travail incrémental qui les suit, fins de cycle, collectes complètes de l'allocateur), en
; instructions virtuelles (op INSTR_COUNT, l1 = 2 : déterministe, sans le temps caché par CLOCK_HIDE) ;
; au total (Smalltalk gcStats, #gcInstructions) et au processus qui l'a fait (Process>>gcInstructions,
; champ gcWork) : la mesure du coût du GC par processus et par vat (plan « mémoire »). Pas les
; collectes demandées (Smalltalk gc, gcAtOnce), comptées par leur appelant comme du calcul
(define gc-work-total 0)
(define (gc-work-note! t0)
  (low-space-notify!)
  (gc-pause! 0 t0)
  (let ((d (- (instr-count) t0)))
    (set! gc-work-total (+ gc-work-total d))
    (if (and (!= ip-proc 0) (> (oop-size ip-proc) proc-gcwork))
        (let ((w (oop-at ip-proc proc-gcwork)) (v (oop-at ip-proc proc-vat)))
          (oop-at-put! ip-proc proc-gcwork (st-int (+ (if (int? w) (int-val w) 0) d)))
          ; et au vat du processus (étape 3 : facturation par vat, Vat>>gcInstructions)
          (if (and (ptr? v) (!= v st-nil) (= (oop-fmt v) fmt-ptr) (> (oop-size v) vat-gcwork))
              (let ((x (oop-at v vat-gcwork)))
                (oop-at-put! v vat-gcwork (st-int (+ (if (int? x) (int-val x) 0) d)))))))))
; champ gcWork d'un Vat (le dernier de ses variables, 88-vat.st)
(define vat-gcwork 12)
(define (gc-check-slow-run!)
  (if (and gc-reserve-due (<= om-free (- eden-end (/ (- eden-end eden-base) 16))))
      ; chemin lent demandé par un gros objet (om-mark abaissé), eden pas plein
      (gc-reserve-run!)
      (gc-check-slow-run-eden!)))
(define (gc-check-slow-run-eden!)
  (if gc-reserve-due (begin (set! gc-reserve-due 0) (gc-set-mark!)))
  ; étape 8.5 : l'ancien tas grandit d'abord (rien ne bouge, travail borné), à la Go : un cycle en
  ; cours continue par pas au lieu d'être fini d'un bloc (276 M à 945 M d'instructions de pause dans
  ; bench/realtime/gcpauses.st) ; la fin de cycle d'un bloc et la collecte complète ne restent qu'au
  ; maximum du tas. Le tas dépasse son objectif le temps du cycle ; pendant un cycle, l'allocation qui
  ; a fait grandir le tas en paie un pas de plus (assistance), pour que le cycle finisse
  (if (< (old-free-bytes) (+ gc-want (- nur-hi nur-lo)))
      (if (heap-grow! (+ (- (+ gc-want (- nur-hi nur-lo)) (old-free-bytes)) (/ (- sth-end sth-base) 8) (* 4 (- nur-hi nur-lo))))
          (if (!= gc-phase 0) (gc-incremental-work!))))
  (if (or (< (old-free-bytes) (+ gc-want (- nur-hi nur-lo))) (gc-fragmented?))
      ; plus assez de place : cycle en cours fini, collecte complète si cela ne suffit pas ; ancien tas
      ; trop morcelé pour recevoir un objet promu : compactage
      (begin
        (if (< (old-free-bytes) (+ gc-want (- nur-hi nur-lo)))
            (begin (gc-finish-cycle!) (if (< (old-free-bytes) (+ gc-want (- nur-hi nur-lo))) (gc!) (gc-minor!))))
        (if (gc-fragmented?) (gc-compact-old!)))
      (begin
        (gc-minor!)
        (gc-incremental-work!))))

; la promotion a besoin de blocs d'un seul tenant de la taille d'un objet jeune (young-max au plus) :
; assez de place au total, mais plus aucun bloc aussi grand (seulement pendant le repos : un balayage
; en cours rend sa place derrière son curseur)
(define (gc-fragmented?)
  (and (= gc-phase 0) (< (- ol-limit ol-free) (+ young-max 24))
       (>= (old-free-bytes) (+ gc-want (- nur-hi nur-lo))) (< (fl-largest) (+ young-max 24))))

; garantit `bytes` octets allouables sans collecte (dans l'eden, ou d'un seul tenant dans l'ancien
; tas) ; les valeurs locales sont à relire ensuite. Plus de young-max octets : oop-alloc met l'objet
; directement dans l'ancien tas, même si l'eden a la place ; il y faut un bloc d'un seul tenant (la
; place libre totale ne suffit pas : ancien tas morcelé)
(define (gc-ensure! bytes)
  (if (> bytes young-max) (gc-reserve-check! bytes))
  (if (or (> (+ om-free bytes) om-limit) (and (> bytes young-max) (< (- ol-limit ol-free) bytes)))
      (gc-ensure-slow! bytes)))
; réserve entamée par un gros objet pendant un cycle. Alloués directement dans l'ancien tas, les gros
; objets ne remplissent pas l'eden : ils échappent au contrôle de la réserve des points sûrs
; (gc-check-slow-run!, seulement quand l'eden est plein). Des grands entiers alloués à la suite
; entamaient la réserve avant la fin du marquage (ST_GC_STEP petit) ; la remarque (collecte mineure
; qui promeut) n'avait plus de place, alors que l'ancien tas était plein de morts pas encore balayés.
; Rien n'est fait dans la primitive (préemption jamais dans une primitive : elle doit rester courte) :
; le prochain point sûr prend le chemin lent (om-mark abaissé) et finit le cycle tant que la réserve
; existe. Seulement ce cas, rare : un chemin lent forcé à chaque gros objet perturbait le partage du
; temps entre conteneurs (99-vmworld-priority), et du travail en plus (pas de marquage, départ d'un
; cycle, collecte complète) les tests d'ordre et les petits tas presque pleins. Au plus une fin de
; cycle par réserve allouée en gros objets (gc-reserve-spent) : dans un tas qui reste près de la
; réserve, plein de vivants, avec des cycles qui s'enchaînent (ST_GC_STEP petit), chaque gros objet
; refaisait un marquage entier (82-chat-db : 35 requêtes au-delà des 10 s du contrôle du débit)
(define gc-reserve-due 0)
(define gc-reserve-spent 0)
(define (gc-reserve-check! bytes)
  (set! gc-reserve-spent (+ gc-reserve-spent bytes))
  (if (and (!= gc-phase 0) (>= gc-reserve-spent (+ gc-want (- nur-hi nur-lo)))
           (< (- (old-free-bytes) bytes) (* 2 (+ gc-want (- nur-hi nur-lo)))))
      (begin (set! gc-reserve-due 1) (set! om-mark 0))))
(define (gc-reserve-run!)
  (set! gc-reserve-due 0)
  (set! gc-reserve-spent 0)
  (gc-set-mark!)
  (if (and (!= gc-phase 0) (< (old-free-bytes) (* 2 (+ gc-want (- nur-hi nur-lo))))) (gc-finish-cycle!)))
; Plan « mémoire », étape 2 : dans une primitive, seulement du travail borné du GC (collecte mineure,
; un pas du cycle, départ d'un cycle, croissance de l'ancien tas). Le travail sans borne (fin d'un
; cycle entier, collecte complète, compactage) n'est plus fait que lorsque l'ancien tas a atteint sa
; taille maximale ; les trois primitives d'allocation (basicNew, basicNew:, shallowCopy :
; gc-ensure-bounded!) ne le font jamais : elles échouent (gc-alloc-failed) et leur repli Smalltalk
; collecte par tranches préemptibles (Smalltalk gc) puis refait l'essai (à la Squeak,
; handleFailingBasicNew:). Un gros objet sans bloc fait avancer le cycle d'un pas (ou le fait partir)
; et l'ancien tas grandit de sa taille, à la Go : le tas dépasse son objectif le temps d'un cycle, au
; lieu d'une collecte complète d'un bloc dans la primitive (400 tableaux de 400 Ko : 4 collectes
; complètes, chacune de tout le vivant)
(define gc-bounded 0)
(define gc-ensure-ok 1)
(define gc-alloc-failed 0)
(define gc-alloc-retries 0)
; numéro (seq, entier brut) du processus dont le repli refait l'essai : seule sa réussite remet le compte
; à 0. Une allocation réussie d'un autre processus pendant la collecte du repli (préemptible : les
; autres tournent) le remettait à 0 et le repli ne finissait jamais (89-replica-persist.st)
(define gc-alloc-seq 0)
(define (gc-ensure-bounded! bytes)
  (set! gc-bounded 1)
  ; un gros objet ne prend pas la réserve de secours (étape 6), même quand le tas, grandi jusqu'au
  ; bout, la garde dans sa place libre : échec, le repli collecte puis l'entame (alerte)
  (set! gc-ensure-ok (if (and (> bytes young-max) low-space-spare-on
                              (< (- (+ (old-free-bytes) (- sth-max sth-end)) (low-space-spare-size)) bytes))
                         0 1))
  (if gc-ensure-ok (gc-ensure! bytes))
  (set! gc-bounded 0)
  ; un gros objet demande aussi un bloc d'un seul tenant dans l'ancien tas : sans lui, c'est un échec
  ; comme un autre. Vérifié ici, avant de remettre gc-alloc-retries à 0 : vérifié après, par la
  ; primitive, le compte des essais repartait de 0 à chaque essai, et le repli (collecte, nouvel
  ; essai) ne finissait jamais quand une collecte ne refait pas le bloc (ancien tas morcelé à sa
  ; taille maximale : 89-replica-persist.st sous ST_JIT_THRESHOLD=1, CI de l'étape 4 de l'optimiseur)
  (if (and gc-ensure-ok (> bytes young-max) (< (- ol-limit ol-free) bytes)) (set! gc-ensure-ok 0))
  ; gc-ensure-ok remis à 1 : hors du mode borné, gc-ensure! cherche toujours la place d'un gros objet
  (if gc-ensure-ok
      (begin (if (and gc-alloc-retries (or (= ip-proc 0) (= (int-val (oop-at ip-proc 4)) gc-alloc-seq))) (set! gc-alloc-retries 0)) 1)
      (begin (set! gc-ensure-ok 1) (set! gc-alloc-failed 1) 0)))
; repli d'une allocation refusée (prim 349 avec -3) : 1, le repli collecte et refait l'essai (deux
; fois de suite au plus) ; 2, le repli compacte l'ancien tas et refait l'essai ; -1 : toujours pas
; de place, essais épuisés (erreur) ; 0 : la dernière primitive d'allocation a échoué pour une autre
; raison. Après deux collectes, la réserve de secours est entamée (alerte de niveau 4, étape 6) et un
; essai est fait, le tas pouvant grandir jusqu'au bout. Une seule fois : la collecte du repli réarme
; la réserve (occupé redescendu sous 60 %), et un gros objet sans bloc d'un seul tenant la reprenait
; sans fin. Dernier essai : un compactage (Smalltalk compact), une fois. Un gros objet dans un ancien
; tas morcelé à son maximum (assez de place au total, aucun bloc assez grand : la collecte ne compacte
; pas) échouait sinon (88-imagerecompile, 88-imagecommand, 89-replica-persist : fenêtres de 1 Mio,
; selon le rythme, sous les variantes du GC et du compilateur)
(define (gc-alloc-retry!)
  (let ((f gc-alloc-failed))
    (set! gc-alloc-failed 0)
    (set! gc-alloc-seq (if ip-proc (int-val (oop-at ip-proc 4)) 0))
    (cond ((and f (or (< gc-alloc-retries 2) (and (= gc-alloc-retries 2) (low-space-spare-take!))))
           (if (= gc-alloc-retries 2) (low-space-notify!))
           (set! gc-alloc-retries (+ gc-alloc-retries 1))
           1)
          ((and f (< gc-alloc-retries 4))
           (set! gc-alloc-retries 4)
           2)
          (else (set! gc-alloc-retries 0) (if f -1 0)))))
; place pour promouvoir la nursery : l'ancien tas grandit s'il manque de quoi garder sa réserve, ou
; d'un bloc d'un seul tenant s'il est trop morcelé ; 1 si une collecte mineure est sûre
(define (gc-promote-room!)
  (let ((need (+ gc-want (- nur-hi nur-lo))))
    (if (< (old-free-bytes) need) (heap-grow! (- need (old-free-bytes))))
    (if (gc-fragmented?) (heap-grow! (+ young-max 24)))
    (and (>= (old-free-bytes) (- nur-hi nur-lo)) (not (gc-fragmented?)))))
; gros objet sans bloc : un pas du cycle (ou son départ), puis l'ancien tas grandit de sa taille ;
; 1 si le bloc est trouvé
(define (gc-big-room! bytes)
  ; gros objets morts jeunes rendus d'abord (étape 8.2) : une collecte mineure, bornée
  ; (seulement si tout le contenu de la nursery, promu au pire, a sa place sans faire grandir le tas)
  (if (and by-n (= gc-phase 0) (>= by-bytes (max by-threshold (- eden-end eden-base)))
           (>= (old-free-bytes) (+ (- om-free eden-base) (- surv-free surv-from))))
      (begin (gc-minor!) (if (or (>= (- ol-limit ol-free) bytes) (old-refill! bytes)) (return 1))))
  (if (= gc-phase 0) (gc-start-cycle!) (gc-incremental-work!))
  (if (or (>= (- ol-limit ol-free) bytes) (old-refill! bytes)) 1
      (if (and (heap-grow! bytes) (old-refill! bytes)) 1 0)))
(define (gc-ensure-slow-run! bytes)
  ; eden sans la place : collecte mineure, pour ce qui peut y tenir (l'ancien tas grandit d'abord s'il
  ; le faut pour la promotion ; sinon, hors des primitives d'allocation, le chemin lent des points
  ; sûrs : fin de cycle ou collecte complète)
  (if (and (<= bytes (- eden-end eden-base)) (> (+ om-free bytes) om-limit))
      (if (gc-promote-room!)
          (begin (gc-minor!) (gc-incremental-work!))
          (if gc-bounded (set! gc-ensure-ok 0) (gc-check-slow!))))
  ; gros objet : zone d'allocation de l'ancien tas assez grande, prise dans les listes, sinon un pas du
  ; cycle et la croissance du tas ; au maximum : échec des primitives d'allocation, sinon collecte
  ; complète puis compactage s'il peut suffire (place libre totale assez grande, seulement morcelée ;
  ; sinon l'allocation échoue tout de suite : tas plein, sans compacter à chaque objet un tas qui se
  ; remplit)
  (if (and gc-ensure-ok (> bytes young-max) (< (- ol-limit ol-free) bytes) (= (old-refill! bytes) 0)
           (= (gc-big-room! bytes) 0))
      (if gc-bounded
          (set! gc-ensure-ok 0)
          (begin
            (gc!)
            (if (and (= (old-refill! bytes) 0) (>= (old-free-bytes) bytes))
                (begin (gc-compact-old!) (if (< (- ol-limit ol-free) bytes) (old-refill! bytes))))))))
;  --- vérifications (débogage, tests)
; tout l'ancien tas parcouru jusqu'à sa fin exacte, la nursery aussi ; chaque classe et chaque champ
; pointeur vise un début d'objet ; aucun objet marqué ; listes = fl-total ; tout ancien objet qui
; désigne un jeune est mémorisé (barrière), les contextes anciens aussi
(define (heap-verify)
  (gc-finish-cycle!)
  (let ((starts (hash-new 0)) (o sth-base) (bad 0) (free 0) (k 0))
    (while (< o sth-end)
      (let ((kind (hp-kind o ol-free ol-limit)))
        (if (and (!= kind 0) (!= (load o) 1)) (hash-put! starts o 1))
        (if (and (!= kind 0) (& (load (+ o 16)) meta-mark)) (begin (print -3) (print o) (set! bad (+ bad 1))))
        (set! o hp-next)))
    (if (!= o sth-end) (begin (print -2) (print (- o sth-end)) (set! bad (+ bad 1))))
    ; segment commun : un objet dont la carte n'est pas notée ne désigne que le segment (sinon le
    ; marquage ne verrait pas ce qu'il désigne)
    (set! o sth-base)
    (while (< o perm-hi)
      (if (perm-escapes? o) (begin (print -4) (print o) (set! bad (+ bad 1))))
      (set! o (heap-next o)))
    (set! o (eden-first))
    (while (and o (>= o nur-lo))
      (hash-put! starts o 1)
      (set! o (heap-after o)))
    (set! o (heap-first))
    (while o
      (let ((i 0) (n (if (= (oop-fmt o) fmt-ptr) (oop-size o) 0)))
        (if (and (!= (load o) 0) (not (& (load (+ o 16)) meta-replaced)) (not (hash-has starts (load o))))
            (begin (print -1) (print o) (print (load o)) (set! bad (+ bad 1))))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (and (ptr? v) (not (hash-has starts v)))
                (begin (print o) (print i) (print v) (set! bad (+ bad 1)))
                ; plus de suivi des transférés (fwd-live à 0) : aucun ne doit rester désigné
                (if (and (not fwd-live) (not (& (load (+ o 16)) meta-replaced)) (fwd-replaced? v))
                    (begin (print -8) (print o) (print i) (set! bad (+ bad 1))))))
          (set! i (+ i 1)))
        (if (and (< o nur-lo) (not rs-overflow) (or (gc-has-young? o) (and (= o ip-ctx) (gc-ctx? o))) (not (remembered? o)))
            (begin (print -6) (print o) (set! bad (+ bad 1))))
        (if (and (< o nur-lo) (not rs-overflow) (ct-missing? o))
            (begin (print -7) (print o) (set! bad (+ bad 1)))))
      (set! o (heap-after o)))
    (while (< k fl-nbins)
      (let ((b (fl-head k)))
        (while b
          (if (!= (oop-fmt b) fmt-free) (begin (print -4) (print b) (set! bad (+ bad 1))))
          (set! free (+ free (* 8 (+ 3 (oop-size b)))))
          (set! b (load b))))
      (set! k (+ k 1)))
    (if (!= free fl-total) (begin (print -5) (print (- free fl-total)) (set! bad (+ bad 1))))
    bad))

; ST_GC_VERIFY : avant chaque collecte mineure, tout ancien objet qui désigne un jeune doit être
; mémorisé ; sinon une barrière manque : classe de l'objet, champ, puis arrêt (trap 9). Le parcours
; de tout l'ancien tas ne compte pas dans le temps virtuel (op CLOCK_HIDE, 89) : sinon les délais
; des tests (horloge virtuelle des harnais) seraient dépassés avec une petite nursery
(define (gc-verify-remembered!)
  (sys 89 0 1 0 0)
  (gc-verify-scan!)
  (sys 89 0 0 0 0))
(define (gc-verify-scan!)
  (if (not rs-overflow)
      (let ((o (old-skip sth-base)) (bad 0))
        (while o
          ; un mort pas encore balayé n'est pas contrôlé : devant le curseur et non marqué, ou dans la
          ; suite de morts que la tranche de balayage a passée sans la libérer encore ([sw-run,
          ; sw-pos) : libérée au prochain vivant ; un contexte mort y était pris pour un contexte
          ; ancien non mémorisé)
          (if (not (and (= gc-phase 2)
                        (or (and (>= o sw-pos) (not (& (load (+ o 16)) meta-mark)))
                            (and sw-run (>= o sw-run) (< o sw-pos)))))
              (begin
                (if (and (gc-has-young? o) (not (remembered? o)))
                    (begin
                      (set! bad (+ bad 1))
                      (st-puts "GC : barrière manquante, objet de classe ")
                      (gc-verify-name! (load o))
                      (st-puts " ; champs jeunes :")
                      (let ((i 0) (n (if (= (oop-fmt o) fmt-ptr) (oop-size o) 0)))
                        (if (young? (load o)) (st-puts " classe"))
                        (while (< i n)
                          (if (young? (oop-at o i)) (begin (st-putc 32) (gc-put-int! i)))
                          (set! i (+ i 1))))
                      (st-putc 10)))
                (if (ct-missing? o)
                    (begin (set! bad (+ bad 1)) (st-puts "GC : carte non marquée, objet de classe ")
                           (gc-verify-name! (load o)) (st-putc 10)))
                (if (and (= o ip-ctx) (gc-ctx? o) (not (remembered? o)))
                    (begin (set! bad (+ bad 1)) (st-puts "GC : contexte actif non mémorisé") (st-putc 10)))
                (if (and (< o perm-hi) (perm-escapes? o))
                    (begin (set! bad (+ bad 1)) (st-puts "GC : objet du segment commun non noté, de classe ")
                           (gc-verify-name! (load o)) (st-putc 10)))))
          (set! o (old-skip (heap-next o))))
        (if (> bad 0) (trap 9)))))
(define (gc-verify-name! c)
  (if (and (ptr? c) (heap-contains? c) (bytes-obj? (oop-at c cls-name)))
      (st-puts (oop-cstr (oop-at c cls-name)))
      (st-puts "?")))
(define gc-sb 0)
(define (gc-put-int! n)
  (if (= gc-sb 0) (set! gc-sb (sb-new)))
  (sb-reset! gc-sb)
  (sb-int! gc-sb n)
  (st-puts (sb-str gc-sb)))
