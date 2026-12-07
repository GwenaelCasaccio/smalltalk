; Table de symboles d'un vat léger (plan des vats légers, étape 4b).
;
; La recherche de méthode compare des adresses de symboles : un vat qui n'a pas le symbole global
; d'un sélecteur ne peut pas envoyer ce message (ni le nommer). Une table (`VatSymbols`, que seul le
; runtime crée et modifie : champs en lecture seule, ni basicNew ni copie) :
;   [imports privates count]
; - imports : Array des symboles globaux que le vat a reçus (sa vue : allow:), triés par octets ;
; - privates : Array (capacité) des symboles privés du vat, count = nombre utilisé ; un symbole
;   privé est un Symbol gelé hors de la table globale : même texte, autre objet.
; Le vat d'un processus (champ `vat`, 46-sched) a sa table au champ 0 (forme de Vat fixée) :
; `asSymbol` (prim 34) dans un processus d'un vat interne dans sa table ; la compilation contre une
; vue (prim 140 à 4 arguments) fait de même pour les sélecteurs et les littéraux symboles.

(define cls-vatsyms 0)
(define (vatsyms-class)
  (if (= cls-vatsyms 0) (set! cls-vatsyms (find-class "VatSymbols")))
  cls-vatsyms)
(define cls-vat 0)
(define (vat-class)
  (if (= cls-vat 0) (set! cls-vat (find-class "Vat")))
  cls-vat)

(define (vatsyms? o) (and (ptr? o) (!= (vatsyms-class) 0) (= (oop-class o) (vatsyms-class))))
(define (vat? o) (and (ptr? o) (!= (vat-class) 0) (= (oop-class o) (vat-class))))

; table du vat du processus actif, ou 0 (hôte, vat sans table)
(define (active-vat-symbols)
  (let ((v (proc-vat-of-active)))
    (if (and (vat? v) (> (oop-size v) 0) (vatsyms? (oop-at v 0))) (oop-at v 0) 0)))

; comparaison des octets du symbole o avec la chaîne s de n octets (ordre de String>><)
(define (vsym-cmp o s n)
  (let ((m (oop-size o)))
    (let ((c (mem-cmp (+ o 24) s (min m n))))
      (if (!= c 0) c (- m n)))))

; symbole importé de ce nom, ou 0 (dichotomie)
(define (vsym-import tb s n)
  (let ((a (oop-at tb 0)) (lo 0) (hi 0) (found 0))
    (set! hi (- (oop-size a) 1))
    (while (and (not found) (<= lo hi))
      (let ((mid (/ (+ lo hi) 2)))
        (let ((c (vsym-cmp (oop-at a mid) s n)))
          (cond ((= c 0) (set! found (oop-at a mid)))
                ((< c 0) (set! lo (+ mid 1)))
                (else (set! hi (- mid 1)))))))
    found))

; place à réserver (gc-ensure!) avant un vsym-intern de n octets
(define (vsym-room tb n) (+ 128 n (* 8 (oop-size (oop-at tb 1)))))

; le symbole du vat pour le texte s (chaîne C) : importé, sinon privé (créé au premier besoin) ;
; la place doit être réservée (vsym-room)
(define (vsym-intern tb s)
  (let ((n (strlen s)))
    (let ((imp (vsym-import tb s n)))
      (if imp
          imp
          (let ((p (oop-at tb 1)) (k (int-val (oop-at tb 2))) (i 0) (found 0))
            (while (and (not found) (< i k))
              (if (= (vsym-cmp (oop-at p i) s n) 0) (set! found (oop-at p i)))
              (set! i (+ i 1)))
            (if found
                found
                (let ((o (oop-alloc cls-symbol fmt-bytes n)))
                  (memcpy (+ o 24) s n)
                  (freeze! o)
                  (if (>= k (oop-size p))
                      (let ((bigger (array-new (max 8 (* 2 (oop-size p))))) (j 0))
                        (while (< j k)
                          (oop-at-put! bigger j (oop-at p j))
                          (set! j (+ j 1)))
                        (oop-at-put! tb 1 bigger)
                        (set! p bigger)))
                  (oop-at-put! p k o)
                  (oop-at-put! tb 2 (st-int (+ k 1)))
                  o)))))))

; symbole global (interné dans la table du système) ?
(define (global-symbol? o)
  (and (ptr? o) (= (oop-class o) cls-symbol) (!= sym-table 0)
       (let ((s (oop-cstr o)))
         (and (= (strlen s) (oop-size o)) (hash-has sym-table s) (= (hash-get sym-table s) o)))))

; nouvelle table : imports = copie triée et sans doublon de `a` (Array de symboles globaux), ou 0
(define (vsym-new a)
  (let ((ok (and (ptr? a) (= (oop-class a) cls-array))) (i 0))
    (if ok
        (while (and ok (< i (oop-size a)))
          (if (not (global-symbol? (oop-at a i))) (set! ok 0))
          (set! i (+ i 1))))
    (if (not ok)
        0
        (let ((n (oop-size a)) (imp 0) (k 0) (tb 0))
          (set! imp (array-new n))
          ; tri par insertion (une fois, au link), doublons sautés
          (set! i 0)
          (while (< i n)
            (let ((x (oop-at a i)) (j k) (dup 0))
              (let ((xs (oop-cstr x)) (xn (oop-size x)))
                (while (and (> j 0) (> (vsym-cmp (oop-at imp (- j 1)) xs xn) 0))
                  (set! j (- j 1)))
                (if (and (> j 0) (= (oop-at imp (- j 1)) x)) (set! dup 1))
                (if (not dup)
                    (let ((m k))
                      (while (> m j)
                        (oop-at-put! imp m (oop-at imp (- m 1)))
                        (set! m (- m 1)))
                      (oop-at-put! imp j x)
                      (set! k (+ k 1))))))
            (set! i (+ i 1)))
          (let ((imp2 (array-new k)) (j 0))
            (while (< j k) (oop-at-put! imp2 j (oop-at imp j)) (set! j (+ j 1)))
            (set! tb (oop-alloc (vatsyms-class) fmt-ptr (class-fixed (vatsyms-class))))
            (oop-at-put! tb 0 imp2)
            (oop-at-put! tb 1 (array-new 8))
            (oop-at-put! tb 2 (st-int 0))
            tb)))))

; tout symbole importé par la table a l'est aussi par la table b (même objet) : un vat enfant ne
; reçoit que des sélecteurs de son parent (vues emboîtées, étape 4d)
(define (vsym-subset? a b)
  (and (vatsyms? a) (vatsyms? b)
       (or (= a b)
           (let ((imp (oop-at a 0)) (ok 1) (i 0))
             (while (and ok (< i (oop-size imp)))
               (let ((x (oop-at imp i)))
                 (if (!= (vsym-import b (+ x 24) (oop-size x)) x) (set! ok 0)))
               (set! i (+ i 1)))
             ok))))

; le processus actif peut-il donner la table tb à un vat (ou compiler avec) : l'hôte toujours, un vat
; si tb n'importe que ce que la sienne importe
(define (vsym-may-use? tb)
  (or (= (proc-vat-of-active) st-nil)
      (and st-in-vat (vsym-subset? tb (active-vat-symbols)))))

; prims 310-313 (groupe de 47-reflect)
(define (vsym-prim! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((= n 310)
       ; VatSymbols class>>primImports: anArray → nouvelle table (symboles globaux seulement)
       (if (and (= rcv (vatsyms-class)) (>= (class-fixed rcv) 3) (ptr? (arg! argc 1))
                (= (oop-class (arg! argc 1)) cls-array))
           (begin
             (gc-ensure! (+ 1024 (* 24 (oop-size (arg! argc 1)))))
             (let ((tb (vsym-new (arg! argc 1))))
               (if (or (= tb 0) (not (vsym-may-use? tb))) 0 (prim-return! argc tb))))
           0))
      ((= n 311)
       ; VatSymbols>>primIntern: aString → le symbole du vat pour ce texte
       (if (and (vatsyms? rcv) (bytes-obj? (arg! argc 1)))
           (begin
             (gc-ensure! (vsym-room rcv (oop-size (arg! argc 1))))
             (let ((tb (arg! argc 0)))
               (prim-return! argc (vsym-intern tb (oop-cstr (arg! argc 1))))))
           0))
      ((= n 312)
       ; Vat>>primSetSymbols: aVatSymbols : une seule fois, depuis l'hôte (ou depuis un vat, pour
       ; une table incluse dans la sienne : vat enfant)
       (let ((tb (arg! argc 1)))
         (if (and (vat? rcv) (> (oop-size rcv) 0) (= (oop-at rcv 0) st-nil) (vatsyms? tb)
                  (vsym-may-use? tb))
             (begin (oop-at-put! rcv 0 tb) (prim-return! argc rcv))
             0)))
      ((= n 313)
       ; Symbol class>>globalNamed: aString → le symbole global de ce texte, quel que soit le
       ; processus (traduction d'un symbole vers l'hôte à la frontière d'un vat : rien de plus que ce
       ; qu'une chaîne passée à l'hôte donnerait)
       (if (bytes-obj? (arg! argc 1))
           (begin
             (gc-ensure! (+ 64 (oop-size (arg! argc 1))))
             (prim-return! argc (st-symbol (oop-cstr (arg! argc 1)))))
           0))
      ((= n 314)
       ; Behavior>>primPrivateSubclass: nom mirror: m : une sous-classe sans globale (classe d'un
       ; module instancié dans un vat : seule la vue du vat la nomme) ; mêmes refus que la prim 74
       (if (and (smirror-ok? argc 2 rcv) (class-obj? rcv) (!= (oop-class rcv) cls-metaclass)
                (bytes-obj? (arg! argc 1))
                (not (vf-inherits? rcv cls-context)) (not (vf-inherits? rcv (process-class)))
                (not (and (!= (smirror-class) 0) (vf-inherits? rcv (smirror-class))))
                (not (and (!= (vatsyms-class) 0) (vf-inherits? rcv (vatsyms-class))))
                (not (and (!= (capa-class) 0) (vf-inherits? rcv (capa-class)))))
           (begin
             (gc-ensure! 4096)
             (set! class-private 1)
             (let ((c (class-define! (oop-cstr (arg! argc 1)) (arg! argc 0))))
               (set! class-private 0)
               (prim-return! argc c)))
           0))
      ((= n 317)
       ; Vat class>>primRetained: specs (#(vat objets-propres…) chacune) → octets que chacun retient seul (hôte)
       ; cycle du GC fini d'abord : sa remarque est une collecte mineure (les objets jeunes bougent),
       ; l'argument est lu ensuite
       (if (!= gc-phase 0) (gc-finish-cycle!))
       (let ((a (arg! argc 1)))
         (if (and (= (proc-vat-of-active) st-nil) (ptr? a) (= (oop-class a) cls-array) (rt-specs? a))
             (let ((k (oop-size a)))
               (rt-measure! a)
               (gc-ensure! (+ 64 (* 8 k)))
               (let ((r (array-new k)) (i 0))
                 (while (< i k) (oop-at-put! r i (st-int (vec-get rt-out i))) (set! i (+ i 1)))
                 (prim-return! argc r)))
             0)))
      (else prim-unknown))))

; --- mémoire retenue en propre par des vats légers (quotas, étape C) : un marquage à part, à l'arrêt
; (aucune allocation pendant : pas de collecte). Chaque spécification = #(vat objets-propres…) : le vat,
; ses objets propres (file, vue, liaisons privées, exportations, propriétés : donnés par le
; Smalltalk) et ses processus (champ vat = ce vat) forment sa frontière. 1) depuis les racines, sans
; entrer dans une frontière ni dans une LightRef (une référence de l'hôte vers l'objet d'un vat) : ce
; que l'hôte atteint, références passagères comprises (une pile garde ses vieilles valeurs) ; 2) depuis
; la frontière de chaque vat, sans entrer dans celle d'un autre ni dans une LightRef dont il n'est pas
; le propriétaire : les octets marqués alors sont ce que lui seul garde vivant (un objet atteint par
; deux vats compte pour le premier) ; 3) marques effacées (liste des objets marqués, rt-seen). Bit meta-mark : libre
; au repos du GC (cycle en cours fini d'abord ; pour un jeune, il ne sert que pendant une mineure)
(define rt-stack 0)
(define rt-out 0)
(define rt-bound 0)
(define rt-phase 1)
(define rt-cur 0)
(define rt-lref 0)
(declare (gc-transient rt-lref))
; objets marqués par la mesure (leurs marques effacées à la fin, sans parcourir le tas)
(define rt-seen 0)
; filtre des frontières : un bit par (adresse >> 3) & 63 ; bit absent = pas une frontière (sans
; consulter rt-bound)
(define rt-mask 0)
(define (rt-mask-bit x) (<< 1 (& (>> x 3) 63)))
(define (rt-specs? a)
  (let ((i 0) (ok 1))
    (while (and ok (< i (oop-size a)))
      (let ((sp (oop-at a i)))
        (if (or (int? sp) (!= (oop-class sp) cls-array) (< (oop-size sp) 1)
                (int? (oop-at sp 0)) (!= (oop-class (oop-at sp 0)) (vat-class)))
            (set! ok 0)))
      (set! i (+ i 1)))
    ok))
(define (rt-follow v)
  (let ((x v))
    (while (& (load (+ x 16)) meta-replaced) (set! x (load x)))
    x))
; frontière d'un vat (rang + 1), 0 sinon
(define (rt-owner x) (if (and (& rt-mask (rt-mask-bit x)) (hash-has rt-bound x)) (hash-get rt-bound x) 0))
(define (rt-blocked? x)
  (if (= rt-phase 1)
      (or (!= (rt-owner x) 0) (and (!= rt-lref 0) (= (oop-class x) rt-lref)))
      (let ((o (rt-owner x)))
        (or (and (!= o 0) (!= o rt-cur))
            (and (!= rt-lref 0) (= (oop-class x) rt-lref)
                 (or (imm? (oop-at x 1)) (!= (rt-owner (oop-at x 1)) rt-cur)))))))
(define (rt-push! v)
  (if (and (ptr? v) (!= v 0))
      (let ((x (rt-follow v)))
        (let ((m (load (+ x 16))))
          (if (and (not (& m meta-mark)) (not (rt-blocked? x)))
              (begin (store (+ x 16) (| m meta-mark)) (vec-push! rt-stack x) (vec-push! rt-seen x)))))))
(define (rt-root v) (rt-push! v) v)
(define (rt-fields! o)
  (rt-push! (load o))
  (if (= (oop-fmt o) fmt-ptr)
      (let ((i 0) (n (oop-size o)))
        (while (< i n) (rt-push! (oop-at o i)) (set! i (+ i 1))))))
(define (rt-drain!)
  (let ((total 0))
    (while (> (vec-len rt-stack) 0)
      (let ((o (vec-pop! rt-stack)))
        (set! total (+ total (- (heap-next o) o)))
        (rt-fields! o)))
    total))
(define (rt-vat-proc? p v)
  (and (ptr? p) (= (oop-class p) (process-class)) (> (oop-size p) proc-vat) (= (oop-at p proc-vat) v)))
(define (rt-bound! x k)
  (if (and (ptr? x) (!= x 0) (= (rt-owner (rt-follow x)) 0))
      (begin (set! rt-mask (| rt-mask (rt-mask-bit (rt-follow x)))) (hash-put! rt-bound (rt-follow x) k))))
; `a` : lu après la fin du cycle du GC (prim 317), rien n'alloue ni ne collecte ici
(define (rt-measure! a)
  (if (= rt-stack 0) (set! rt-stack (vec-new)))
  (if (= rt-out 0) (set! rt-out (vec-new)))
  (if (= rt-seen 0) (set! rt-seen (vec-new)))
  (set-vec-len! rt-seen 0)
  (set! rt-mask 0)
  (set-vec-len! rt-stack 0)
  (set-vec-len! rt-out 0)
  (set! rt-bound (hash-new 0))
  (set! rt-lref (find-class "LightRef"))
  ; frontières : chaque vat, ses objets propres, ses processus
  (let ((i 0))
    (while (< i (oop-size a))
      (let ((sp (oop-at a i)) (j 0))
        (while (< j (oop-size sp)) (rt-bound! (oop-at sp j) (+ i 1)) (set! j (+ j 1)))
        (set! j 0)
        (while (< j (oop-size st-procs))
          (if (rt-vat-proc? (oop-at st-procs j) (oop-at sp 0)) (rt-bound! (oop-at st-procs j) (+ i 1)))
          (set! j (+ j 1))))
      (set! i (+ i 1))))
  (set! rt-phase 1)
  (gc-map-roots! rt-root)
  (rt-drain!)
  (set! rt-phase 2)
  (let ((i 0))
    (while (< i (oop-size a))
      (let ((sp (oop-at a i)) (j 0))
        (set! rt-cur (+ i 1))
        (while (< j (oop-size sp)) (rt-push! (oop-at sp j)) (set! j (+ j 1)))
        (set! j 0)
        (while (< j (oop-size st-procs))
          (if (rt-vat-proc? (oop-at st-procs j) (oop-at sp 0)) (rt-push! (oop-at st-procs j)))
          (set! j (+ j 1)))
        (vec-push! rt-out (rt-drain!)))
      (set! i (+ i 1))))
  (set! rt-bound 0)
  (let ((i 0) (n (vec-len rt-seen)))
    (while (< i n)
      (let ((o (vec-get rt-seen i))) (store (+ o 16) (& (load (+ o 16)) (- -1 meta-mark))))
      (set! i (+ i 1))))
  (set-vec-len! rt-seen 0))

; --- primitives refusées dans un processus d'un vat léger (étape 4c) : ce qui atteint n'importe quel
; objet ou donne une autorité que la vue ne donne pas. Le refus vaut pour tout code exécuté par un
; processus du vat, celui de l'hôte compris (la primitive échoue : son code de repli). `st-in-vat`
; (processus actif dans un vat) est tenu à chaque changement de processus (proc-note-vat!) : l'hôte ne
; paie qu'un test par primitive.
(define st-in-vat 0)
(define (proc-note-vat!) (set! st-in-vat (!= (proc-vat-of-active) st-nil)))

(define vat-deny 0)
; genre k (1 à 10) : la capacité qui rend ces primitives (25-capability) ; 10 = jamais rendues
(define (vat-deny-range! lo hi k)
  (while (<= lo hi) (aset! u8 vat-deny lo k) (set! lo (+ lo 1))))
(define (vat-deny-init!)
  (set! vat-deny (xmalloc prim-max))
  (mem-fill! vat-deny (/ prim-max 8) 0)
  ; 1 sortie (Transcript : caractère, entier, chaîne)
  (vat-deny-range! 50 52 1)
  ; 2 globales du système (Smalltalk at: at:put: includesKey: globalNames, allClasses)
  (vat-deny-range! 80 82 2) (vat-deny-range! 133 133 2) (vat-deny-range! 148 149 2)
  ; 3 compilation et structure (le miroir de structure reste exigé par les primitives de structure),
  ; globales du compilateur, Lisp compilé pour une classe, do-it avec receveur
  ; (237 et 241 : seulement en lecture dans un vat, vérifié par la primitive ; 237 crée une globale
  ; sous un grant: du genre 3)
  (vat-deny-range! 74 74 3) (vat-deny-range! 77 77 3) (vat-deny-range! 142 143 3)
  (vat-deny-range! 185 186 3) (vat-deny-range! 188 188 3) (vat-deny-range! 205 205 3)
  (vat-deny-range! 238 239 3) (vat-deny-range! 242 242 3)
  ; 4 processus : redémarrer un cadre, tous les processus, injection dans un autre processus
  (vat-deny-range! 176 176 4) (vat-deny-range! 190 190 4) (vat-deny-range! 171 171 4)
  ; 5 tout le tas : become, toutes les instances, remplissage de la base objet (la réflexion sur un
  ; objet qu'on tient, instVarAt: & co, reste : la table de symboles la contrôle, et StCompiler s'en sert)
  (vat-deny-range! 187 187 5) (vat-deny-range! 298 298 5) (vat-deny-range! 189 189 5) (vat-deny-range! 219 219 5)
  ; 6 appels système (fichiers, programmes, réseau)
  (vat-deny-range! 134 134 6) (vat-deny-range! 169 169 6) (vat-deny-range! 177 177 6)
  ; 7 terminal, interruptions, fin de session, tranches, attente de l'entrée, réveil
  (vat-deny-range! 130 132 7) (vat-deny-range! 158 158 7) (vat-deny-range! 160 165 7)
  (vat-deny-range! 173 173 7) (vat-deny-range! 175 175 7)
  ; 8 Lisp du runtime, profileur
  (vat-deny-range! 245 249 8) (vat-deny-range! 267 270 8)
  ; 9 conteneurs : créer, démarrer, lier, sceller sa VM, compiler une demande, mourir (le lien d'un
  ; conteneur déjà tenu reste utilisable : c'est une capacité) ; opérations de la VM
  (vat-deny-range! 272 272 9) (vat-deny-range! 279 280 9) (vat-deny-range! 282 283 9)
  (vat-deny-range! 291 291 9) (vat-deny-range! 300 300 9)
  ; 10 (jamais rendues) : miroirs de structure, mémoire retenue des vats ; sauf 306 (allows: : une
  ; question sur un miroir, posée par le repli des primitives de compilation quand le compilateur
  ; Smalltalk compile : du genre 3, rendue au code de l'hôte sous un grant: qui permet #compile)
  (vat-deny-range! 303 305 10) (vat-deny-range! 306 306 3) (vat-deny-range! 307 308 10) (vat-deny-range! 317 317 10)
  ; (310 nouvelle table, 312 table d'un vat, 140 compilation contre une vue : permis dans un vat
  ; seulement pour une table incluse dans la sienne, vérifié par la primitive)
  )

; genre de la primitive n si elle est refusée dans un vat (0 sinon)
(define (vat-denied? n)
  (if (= vat-deny 0) (vat-deny-init!))
  (if (and (> n 0) (< n prim-max)) (aref u8 vat-deny n) 0))

; --- journal des refus (inventaire : qu'est-ce qu'un code de l'hôte demande quand il tourne dans un
; vat ?) : un compte par primitive refusée, tenu seulement quand le journal est ouvert (prim 318)
(define vat-deny-counts 0)
(define vat-deny-logging 0)
(define (vat-deny-note! n)
  (if vat-deny-logging (aset! vat-deny-counts n (+ (aref vat-deny-counts n) 1))))
; Vat class>>primDenialLog: flag → #(prim compte prim compte…) des refus notés depuis la dernière
; lecture, puis journal remis à zéro, ouvert (true) ou fermé (false) ; hôte seulement
(define (vat-deny-log-prim! argc)
  (let ((k 0) (i 0))
    (if (= vat-deny-counts 0)
        (begin (set! vat-deny-counts (xmalloc (* 8 prim-max))) (mem-fill! vat-deny-counts prim-max 0)))
    (while (< i prim-max) (if (> (aref vat-deny-counts i) 0) (set! k (+ k 1))) (set! i (+ i 1)))
    (gc-ensure! (+ 64 (* 16 k)))
    (let ((a (array-new (* 2 k))) (j 0))
      (set! i 0)
      (while (< i prim-max)
        (if (> (aref vat-deny-counts i) 0)
            (begin
              (ctx-at-put! a j (st-int i))
              (ctx-at-put! a (+ j 1) (st-int (aref vat-deny-counts i)))
              (set! j (+ j 2))))
        (aset! vat-deny-counts i 0)
        (set! i (+ i 1)))
      (set! vat-deny-logging (= (arg! argc 1) st-true))
      (prim-return! argc a))))
