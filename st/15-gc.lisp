; Ramasse-miettes par marquage et balayage, sans déplacer les objets (plan-gc, étape 2) ; compactage
; par glissement à la demande (clonage d'un monde, image).
;  Tas = [sth-base, sth-end) (le bloc om-base, om-size octets), toujours parcourable : des objets, des
; blocs libres (format 3 : [suivant][0][taille << 8 | 3], dans les listes), des bouche-trous de 8 octets
; (mot 1 : jamais une adresse de classe) et la zone d'allocation courante [om-free, om-limit)
; (allocation par incrément, oop-alloc ; épuisée, elle est rendue aux listes et une autre est prise,
; region-refill!). Listes libres par classes de taille (puissances de 2 en mots), têtes au début du
; second bloc om-other (fl-bins) ; le reste de ce bloc est la réserve d'un monde mort.
;  Bit 4 de la méta = marqué (remis à 0 par le balayage) ; bit 5 = remplacé (becomeForward,
; changement de forme : le mot de classe désigne le remplaçant) : le marquage réécrit toute référence
; vers le remplaçant, l'objet remplacé n'est plus atteint.

(define (root-add! o) (vec-push! st-roots o))
(define (root-get i) (vec-get st-roots i))

; --- parcours du tas, indépendant de son organisation (le code hors du GC ne lit jamais om-base,
; om-free…) : (heap-first) = premier objet ou 0, (heap-after o) = objet suivant ou 0 ; un objet alloué
; pendant un parcours peut être vu ou non (relever d'abord ce qu'on veut modifier) ; (heap-contains? p)
; = p est dans une zone d'objets ; (gc-full!) = collecte complète ; ensuite tous les objets sont dans
; [heap-lo, heap-hi) (contigu : clonage d'un monde) ; (gc-image-skips! b) = zones à ne pas écrire dans
; une image (paires « début fin » ajoutées au tampon)
(define (heap-next o) (+ o (* 8 (+ 3 (data-words (oop-fmt o) (oop-size o))))))
; premier objet à partir de l'élément o, ou 0
(define (heap-skip o)
  (let ((r 0))
    (while (and (= r 0) (< o sth-end))
      (cond ((and (= o om-free) (< om-free om-limit)) (set! o om-limit))
            ((= (load o) 1) (set! o (+ o 8)))
            ((= (oop-fmt o) fmt-free) (set! o (heap-next o)))
            (else (set! r o))))
    r))
(define (heap-first) (heap-skip sth-base))
(define (heap-after o) (heap-skip (heap-next o)))
(define (heap-contains? p) (and (>= p sth-base) (< p sth-end)))
; collecte complète (les objets ne bougent pas)
(define (gc-full!) (gc!))
; après (gc-compact!) : tous les objets dans [heap-lo, heap-hi), sans trou
(define (heap-lo) sth-base)
(define (heap-hi) om-free)
(define (gc-image-skips! b)
  (sb-putc! b 32) (sb-int! b om-other) (sb-putc! b 32) (sb-int! b (+ om-other om-size))
  (sb-putc! b 32) (sb-int! b om-free) (sb-putc! b 32) (sb-int! b om-limit))

(define (copy-words dst src n)
  (if (> n 0) (mem-copy! dst src (* 8 n))))

; objet remplacé (becomeForward, changement de forme) : bit 5 de la méta ; le mot de classe
; contient alors le remplaçant, et la collecte suivante redirige toutes les références vers lui
(define meta-replaced 32)
(define meta-mark 16)
(define fmt-free 3)

(define (mark-replaced! old new)
  (store (+ old 16) (| (load (+ old 16)) meta-replaced))
  (store old new))

(define sth-base 0)
(define sth-end 0)
(define fl-nbins 40)
(define fl-bins 0)
(define fl-total 0)
; zone d'allocation : on n'en prend pas de plus petite (sauf faute de mieux)
(define region-min 65536)
; place à garder libre aux points sûrs, et place libre visée (moins quand le vivant entame la réserve)
(define gc-reserve 0)
(define gc-want 0)
(define gc-stack 0)

; --- listes libres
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

; --- zone d'allocation
(define (gc-free-bytes) (+ fl-total (- om-limit om-free)))
(define (gc-set-mark!) (set! om-mark (- om-limit (max 0 (- gc-want fl-total)))))
(define (region-retire!)
  (fl-free! om-free (- om-limit om-free))
  (set! om-free 0)
  (set! om-limit 0))
; nouvelle zone d'allocation d'au moins n octets prise dans les listes ; 1 si réussi
(define (region-refill! n)
  (region-retire!)
  (let ((b (fl-take! (max n region-min))))
    (if (= b 0) (set! b (fl-take! n)))
    (if (= b 0)
        (begin (gc-set-mark!) 0)
        (begin
          (set! om-free b)
          (set! om-limit (+ b (* 8 (+ 3 (oop-size b)))))
          (gc-set-mark!)
          1))))

; tas [base, base + size) dont les objets occupent [base, top) sans trou ; listes vides
(define (heap-setup! base size top)
  (set! sth-base base)
  (set! sth-end (+ base size))
  (set! fl-bins om-other)
  (fl-clear!)
  (set! om-free top)
  (set! om-limit sth-end)
  (set! gc-reserve (max 8192 (/ size 8)))
  (set! gc-want gc-reserve)
  (gc-set-mark!))

; --- marquage (pile explicite) : rend la valeur, le remplaçant si l'objet a été remplacé
(define (gc-mark-val v)
  (if (or (int? v) (= v 0))
      v
      (let ((x v))
        (while (& (load (+ x 16)) meta-replaced) (set! x (load x)))
        (let ((m (load (+ x 16))))
          (if (not (& m meta-mark))
              (begin (store (+ x 16) (| m meta-mark)) (vec-push! gc-stack x))))
        x)))

(define (gc-mark-fields! o)
  (let ((c (load o)))
    (let ((c2 (gc-mark-val c))) (if (!= c2 c) (store o c2))))
  (if (= (oop-fmt o) fmt-ptr)
      (let ((i 0) (n (oop-size o)))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (not (int? v))
                (let ((v2 (gc-mark-val v))) (if (!= v2 v) (oop-at-put! o i v2)))))
          (set! i (+ i 1))))))

(define (gc-mark-all!)
  (if (= gc-stack 0) (set! gc-stack (vec-new)))
  (set-vec-len! gc-stack 0)
  (gc-map-roots! gc-mark-val)
  (while (> (vec-len gc-stack) 0)
    (gc-mark-fields! (vec-pop! gc-stack))))

; --- balayage : listes refaites, objets non marqués et place libre fusionnés ; la plus grande zone
; libre devient la zone d'allocation ; rend les octets vivants
(define sw-big 0)
(define sw-bigsize 0)
(define (sweep-run! a b)
  (let ((n (- b a)))
    (if (> n sw-bigsize)
        (begin (if sw-big (fl-free! sw-big sw-bigsize)) (set! sw-big a) (set! sw-bigsize n))
        (fl-free! a n))))

; élément du tas en o : 0 libre (bouche-trous, bloc libre, zone d'allocation), 1 vivant (marqué),
; 2 mort ; hp-next = élément suivant
(define hp-next 0)
(define (hp-kind o rs re)
  (cond ((and (= o rs) (< rs re)) (set! hp-next re) 0)
        ((= (load o) 1) (set! hp-next (+ o 8)) 0)
        (else
         (let ((m (load (+ o 16))))
           (set! hp-next (heap-next o))
           (cond ((= (& m 15) fmt-free) 0)
                 ((& m meta-mark) 1)
                 (else 2))))))

(define (gc-sweep!)
  (let ((o sth-base) (run 0) (live 0) (rs om-free) (re om-limit))
    (fl-clear!)
    (set! om-free 0)
    (set! om-limit 0)
    (set! sw-big 0)
    (set! sw-bigsize 0)
    (while (< o sth-end)
      (let ((k (hp-kind o rs re)) (nx hp-next))
        (if (= k 1)
            (begin
              (store (+ o 16) (^ (load (+ o 16)) meta-mark))
              (if run (begin (sweep-run! run o) (set! run 0)))
              (set! live (+ live (- nx o))))
            (if (= run 0) (set! run o)))
        (set! o nx)))
    (if run (sweep-run! run sth-end))
    (if sw-big (begin (set! om-free sw-big) (set! om-limit (+ sw-big sw-bigsize))))
    live))

; --- compactage par glissement : chaque objet vivant recule de la place libre qui le précède ;
; cg-gaps = paires (fin d'une zone libre, place libre cumulée jusque-là), croissantes
(define cg-gaps 0)
(define (cg-new p)
  (if (or (int? p) (= p 0) (< p sth-base) (>= p sth-end))
      p
      (let ((lo 0) (hi (/ (vec-len cg-gaps) 2)))
        ; dernière zone libre qui finit au plus tard en p
        (while (< lo hi)
          (let ((mid (/ (+ lo hi) 2)))
            (if (<= (vec-get cg-gaps (* 2 mid)) p) (set! lo (+ mid 1)) (set! hi mid))))
        (if (= lo 0) p (- p (vec-get cg-gaps (- (* 2 lo) 1)))))))

(define (gc-compact!)
  (if world-dead (return gc-count))
  (if ctx-free (ctx-free-clear!))
  (set! gc-t0 (clock))
  (gc-mark-all!)
  (if (= cg-gaps 0) (set! cg-gaps (vec-new)))
  (set-vec-len! cg-gaps 0)
  (let ((o sth-base) (run 0) (cum 0) (live 0) (rs om-free) (re om-limit))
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
    ; références relogées : racines, puis classe et champs des objets vivants
    (gc-map-roots! cg-new)
    (set! o sth-base)
    (while (< o sth-end)
      (let ((k (hp-kind o rs re)) (nx hp-next))
        (if (= k 1)
            (begin
              (store o (cg-new (load o)))
              (if (= (oop-fmt o) fmt-ptr)
                  (let ((i 0) (n (oop-size o)))
                    (while (< i n)
                      (let ((v (oop-at o i)))
                        (if (not (int? v)) (oop-at-put! o i (cg-new v))))
                      (set! i (+ i 1)))))))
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
    (set! om-free (+ sth-base live))
    (set! om-limit sth-end)
    (set! gc-count (+ gc-count 1))
    (gc-note-time! live)
    (gc-after!)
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
  (set! cls-array (call f cls-array))
  (set! cls-string (call f cls-string))
  (set! cls-symbol (call f cls-symbol))
  (set! cls-bytearray (call f cls-bytearray))
  (set! cls-method (call f cls-method))
  (set! cls-context (call f cls-context))
  (set! cls-block (call f cls-block))
  (set! cls-assoc (call f cls-assoc))
  (set! cls-character (call f cls-character))
  (set! st-chartab (call f st-chartab))
  (set! st-globals (call f st-globals))
  (if ip-ctx (set! ip-ctx (call f ip-ctx)))
  (if st-result (set! st-result (call f st-result)))
  (if st-procs (set! st-procs (call f st-procs)))
  (if ip-proc (set! ip-proc (call f ip-proc)))
  (if st-irq-rcv (set! st-irq-rcv (call f st-irq-rcv)))
  (if st-irq-method (set! st-irq-method (call f st-irq-method)))
  (if st-idle-proc (set! st-idle-proc (call f st-idle-proc)))
  (if st-inject-method (set! st-inject-method (call f st-inject-method)))
  (if st-input-sem (set! st-input-sem (call f st-input-sem)))
  (if st-sys-early (set! st-sys-early (call f st-sys-early)))
  (if st-dirty (set! st-dirty (call f st-dirty))))

; f appliquée à toutes les racines : globales Lisp (roots-map!), st-roots, symboles
(define (gc-map-roots! f)
  (roots-map! f)
  (let ((i 0))
    (while (< i (vec-len st-roots))
      (vec-set! st-roots i (call f (vec-get st-roots i)))
      (set! i (+ i 1))))
  (if sym-table
      (let ((i 0))
        (while (< i (htab-cap sym-table))
          (if (aref (htab-keys sym-table) i)
              (aset! (htab-vals sym-table) i (call f (aref (htab-vals sym-table) i))))
          (set! i (+ i 1))))))

(define gc-t0 0)
(define (gc-note-time! live)
  (let ((d (- (clock) gc-t0)))
    (set! gc-time-last d)
    (set! gc-time-total (+ gc-time-total d))
    (if (> d gc-time-max) (set! gc-time-max d))
    (set! gc-bytes-total (+ gc-bytes-total live))
    (set! gc-live-last live)))

; collecte : à n'appeler qu'à un point sûr (toute valeur vivante accessible depuis les racines) ;
; les objets ne bougent pas
(define (gc!)
  ; un monde invité mort ne collecte plus (son second bloc sert d'objets de secours)
  (if world-dead (return gc-count))
  ; contextes libres (30-interp) : abandonnés (des objets morts)
  (if ctx-free (ctx-free-clear!))
  (set! gc-t0 (clock))
  (gc-mark-all!)
  (let ((live (gc-sweep!)))
    (set! gc-count (+ gc-count 1))
    (gc-note-time! live))
  (gc-after!)
  gc-count)

; après une collecte : caches, place visée, registres de l'interpréteur
(define (gc-after!)
  (mc-flush!)
  (set! gc-want gc-reserve)
  ; conteneur : si la collecte ne libère pas assez de place (données vivantes au-delà de la marge),
  ; le quota mémoire est atteint : le monde meurt au lieu de collecter à chaque envoi
  (if (and world-cur (< (gc-free-bytes) gc-reserve)) (st-fatal! 2))
  ; hôte : les données vivantes entament déjà la réserve ; collecter à chaque point sûr referait tout
  ; le marquage à chaque envoi (programme figé, jamais en erreur) : la collecte suivante attend que
  ; la moitié de la place restante soit prise (au bout, l'allocation échoue : tas plein)
  (if (< (gc-free-bytes) gc-reserve) (set! gc-want (/ (gc-free-bytes) 2)))
  (gc-set-mark!)
  ; registres de l'interpréteur (code et littéraux de la méthode active : le compactage les déplace)
  (if ip-ctx (ctx-cache!)))

; point sûr : déclenche une collecte si la place libre passe sous la place visée
(define (gc-check!)
  (if (> om-free om-mark) (gc-check-slow!)))
(define (gc-check-slow!)
  (if (< (gc-free-bytes) gc-want) (gc!) (gc-set-mark!)))

; garantit `bytes` octets libres d'un seul tenant (collecte, puis compactage si besoin) ; les valeurs
; locales sont à relire ensuite
(define (gc-ensure! bytes)
  (if (> (+ om-free bytes) om-limit) (gc-ensure-slow! bytes)))
(define (gc-ensure-slow! bytes)
  (if (= (region-refill! bytes) 0)
      (begin
        (gc!)
        (if (= (region-refill! bytes) 0)
            (begin (gc-compact!) (if (< (- om-limit om-free) bytes) (region-refill! bytes)))))))

; --- vérification du tas (débogage) : renvoie le nombre de pointeurs invalides
;  Tout le tas est parcouru d'un élément au suivant jusqu'à sa fin exacte ; chaque classe et chaque
; champ pointeur d'un objet vise un début d'objet ; aucun objet ne reste marqué ; les listes libres
; ne contiennent que des blocs libres et totalisent fl-total.
(define (heap-verify)
  (let ((starts (hash-new 0)) (o sth-base) (bad 0) (free 0) (k 0))
    (while (< o sth-end)
      (let ((kind (hp-kind o om-free om-limit)))
        (if (and (!= kind 0) (!= (load o) 1)) (hash-put! starts o 1))
        (if (and (!= kind 0) (& (load (+ o 16)) meta-mark)) (begin (print -3) (print o) (set! bad (+ bad 1))))
        (set! o hp-next)))
    (if (!= o sth-end) (begin (print -2) (print (- o sth-end)) (set! bad (+ bad 1))))
    (set! o (heap-first))
    (while o
      (let ((i 0) (n (if (= (oop-fmt o) fmt-ptr) (oop-size o) 0)))
        (if (and (!= (load o) 0) (not (& (load (+ o 16)) meta-replaced)) (not (hash-has starts (load o))))
            (begin (print -1) (print o) (print (load o)) (set! bad (+ bad 1))))
        (while (< i n)
          (let ((v (oop-at o i)))
            (if (and (not (int? v)) (not (hash-has starts v)))
                (begin (print o) (print i) (print v) (set! bad (+ bad 1)))))
          (set! i (+ i 1))))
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
