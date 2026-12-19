; Modèle objet Smalltalk : valeurs, tas d'objets, classes, symboles, dictionnaires de méthodes.
;
; Une valeur est soit un entier tagué (bit 0 = 1, valeur << 1), soit l'adresse alignée sur 8
; d'un objet. Objet = [classe][méta][champs...] avec méta = (taille << 8) | format :
;   format 0 : champs pointeurs (taille = nombre de champs)
;   format 1 : octets (taille = nombre d'octets, complétée à un mot)
;   format 2 : mots bruts non pointeurs (taille = nombre de mots)

(define fmt-ptr 0)
(define fmt-bytes 1)
(define fmt-words 2)

(define next-oid 1)

(define (int? o) (& o 1))
(define (st-int n) (| (<< n 1) 1))
(define (int-val o) (>> o 1))

; Valeurs immédiates : SmallInteger (bit 0 = 1) et SmallFloat64 (trois bits bas = 010, plan des
; nombres) ; tout le reste est l'adresse d'un objet, alignée sur 8. `ptr?` = « désigne un objet »
; (c'est le test à faire avant de lire un en-tête), `imm?` = valeur sans objet.
(define (imm? o) (& o 3))
(define (ptr? o) (not (& o 3)))
(define (float? o) (= (& o 7) 2))

; SmallFloat64, codage de Spur 64 bits : les bits du double tournés d'un cran à gauche (signe en bit
; 0), l'exposant (bits 53-63) ramené de 896..1151 à 0..255, puis décalés de 3 avec l'étiquette ;
; ±0 à part (exposant 0). Les autres exposants (très grands, très petits, infinis, NaN) ne tiennent
; pas : objet BoxedFloat64 (un mot brut).
(define float-low-mask 9007199254740991)
(define (float-imm-ok? w)
  (let ((e (& (>>> w 52) 2047)))
    (or (= (<< w 1) 0) (and (> e 896) (< e 1152)))))
; bits IEEE -> valeur immédiate (w doit être float-imm-ok?)
(define (float-imm w)
  (let ((rot (| (<< w 1) (>>> w 63))))
    (if (= (<< w 1) 0)
        (| (<< rot 3) 2)
        (| (<< (| (<< (- (>>> rot 53) 896) 53) (& rot float-low-mask)) 3) 2))))
; un NaN a toujours les mêmes bits (0x7FF8000000000000) : sa charge utile dépend de la plateforme
; (WebAssembly ne la fixe pas), et deux répliques doivent avoir la même mémoire (plan Croquet)
(define (float-canon w) (if (f= w w) w 9221120237041090560))
; bits IEEE -> flottant Smalltalk sans collecte (littéraux du compilateur : la place est déjà là,
; comme pour les chaînes) : immédiat si possible, sinon un BoxedFloat64
(define (float-obj w0)
  (let ((w (float-canon w0)))
  (if (float-imm-ok? w)
      (float-imm w)
      (let ((b (new-sized cls-boxedfloat 1)))
        (store (+ b 24) w)
        (freeze! b)
        b))))
; valeur immédiate -> bits IEEE
(define (float-imm-bits v)
  (let ((r (>>> v 3)))
    (if (<= r 1)
        (<< r 63)
        (let ((rot (| (<< (+ (>>> r 53) 896) 53) (& r float-low-mask))))
          (| (>>> rot 1) (<< rot 63))))))

; --- tas
; Ancien tas de `om-size` octets en `om-base`, jeune génération dans le second bloc `om-other`
; (15-gc.lisp) : on alloue par incrément dans l'eden [om-free, om-limit) ; épuisé entre deux points
; sûrs, l'allocation passe dans l'ancien tas. Le GC ne se déclenche qu'aux points sûrs de
; l'interpréteur (`gc-check!`) : collecte mineure quand l'eden dépasse `om-mark`.
(define om-base 0)
(define om-free 0)
(define om-limit 0)
(define om-other 0)
(define om-size 0)
(define om-mark 0)
(define gc-count 0)
; statistiques (Smalltalk gcStats, prim 265) : durées en µs de (clock), octets copiés au total,
; octets vivants après la dernière collecte
(define gc-time-total 0)
(define gc-time-max 0)
(define gc-time-last 0)
(define gc-bytes-total 0)
(define gc-live-last 0)
(define gc-free 0)
(define gc-scan 0)
; racines supplémentaires (tests, outils) : vecteur d'objets mis à jour par le GC
(define st-roots 0)

(define st-nil 0)
(define st-true 0)
(define st-false 0)

(define cls-object 0)
(define cls-class 0)
(define cls-metaclass 0)
(define cls-undefined 0)
(define cls-boolean 0)
(define cls-true 0)
(define cls-false 0)
(define cls-smallint 0)
(define cls-float 0)
(define cls-smallfloat 0)
(define cls-boxedfloat 0)
(define cls-array 0)
(define cls-string 0)
(define cls-symbol 0)
(define cls-bytearray 0)
(define cls-method 0)
(define cls-context 0)
(define cls-block 0)
(define cls-assoc 0)
(define cls-character 0)
; table des 256 premiers Character (identité unique)
(define st-chartab 0)
; variables globales : Array d'Association (nom, valeur) + index nom -> rang+1
(define st-globals 0)
(define glob-index 0)
(define glob-count 0)
; valeur de la dernière instruction exécutée par le chargeur (racine du GC si non nulle)
(define st-result 0)
; compilateur des sources après l'amorçage : 0 celui du runtime (st/60-80), 1 celui écrit en
; Smalltalk (st/kernel/84-st*.st) : les primitives de compilation échouent alors et leur repli
; Smalltalk l'appelle ; st-load! et st-eval! passent par StLoader (Compiler useSmalltalk:)
(define st-compiler 0)
; ordonnanceur : tableau des processus vivants et processus actif (0 = pas encore créé)
(define st-procs 0)
(define ip-proc 0)

(define (oop-class o) (if (imm? o) (if (int? o) cls-smallint cls-smallfloat) (load o)))
(define (set-oop-class! o c) (store o c) (wb! o c))
(define (oop-oid o) (load (+ o 8)))
(define (oop-size o) (>> (load (+ o 16)) 8))
; format (bits 0 et 1 de la méta ; bit 3 = gelé, 22-verify)
(define (oop-fmt o) (& (load (+ o 16)) 3))
(define (oop-at o i) (aref o (+ i 3)))
; barrière d'écriture (15-gc) : un objet ancien qui reçoit un pointeur jeune est mémorisé
; pendant le marquage incrémental, la valeur écrite (ancienne) est grisée
; wb! : mot de classe (ou petit objet) ; wb-at! : case p de o (gros objets : sa carte est marquée)
(define (wb! o v)
  (if (>= v nur-lo) (if (< v nur-hi) (if (< o sth-end) (if (>= o sth-base) (rs-add! o)))))
  (if by-n (if (by? v) (if (< o sth-end) (if (>= o sth-base) (rs-add! o)))))
  (if (< o perm-hi) (perm-note! o v))
  (if gc-marking (gc-shade! v)))
(define (wb-at! o p v)
  (if (>= v nur-lo) (if (< v nur-hi) (if (< o sth-end) (if (>= o sth-base) (remember-at! o p)))))
  (if by-n (if (by? v) (if (< o sth-end) (if (>= o sth-base) (remember-at! o p)))))
  (if (< o perm-hi) (perm-note! o v))
  (if gc-marking (gc-shade-at! o p v)))
(define (oop-at-put! o i v) (let ((p (+ o 24 (* 8 i)))) (store p v) (wb-at! o p v)))
; écriture sans barrière : seulement dans un contexte (un contexte ancien reste mémorisé), dans un
; objet qu'on vient d'allouer (dans l'eden, ou mémorisé s'il est dans l'ancien tas), ou d'un entier
(define (ctx-at-put! o i v) (aset! o (+ i 3) v))
(define (oop-byte-at o i) (aref u8 (+ o 24) i))
(define (oop-byte-at-put! o i v) (aset! u8 (+ o 24) i v))

; --- barrière d'écriture (base objet) : bit 6 de la méta = objet surveillé (4 = copié par le GC,
; 5 = remplacé). La première écriture Smalltalk dans un objet surveillé (STORE_IVAR, setter rapide,
; primitives 24 96 145 150) efface le bit et note l'objet, suivi du processus qui écrit (nil avant
; le premier processus), dans st-dirty (Array du tas, racine du GC : paires objet, processus) ; si
; st-dirty-raise, le vecteur logiciel 9 (db-vector : SIGKILL, jamais intercepté) est levé : la base
; objet décide (refus d'une écriture hors transaction ou d'un autre processus) à la fenêtre
; d'interruption suivante. La base relève la liste (prim 215) et décide de tout le reste. Liste
; pleine (ou pas encore créée) : st-dirty-overflow, la base doit alors tout comparer. Le bit suit
; l'objet à travers les collectes (méta recopiée).
(define meta-watched 64)
(define st-dirty 0)
(define st-dirty-count 0)
(define st-dirty-overflow 0)
(define st-dirty-raise 0)
(define db-vector 9)
; un seul test pour les deux bits : objet surveillé par la base, ou gelé (22-verify : les primitives
; d'écriture refusent un objet gelé avant d'arriver ici ; STORE_IVAR et le setter rapide n'y écrivent
; que par du code que le vérificateur a refusé)
(define (barrier! o)
  (if (& (load (+ o 16)) 72) (barrier-hit! o)))
(define (barrier-hit! o)
  (if (& (load (+ o 16)) 8) (st-fail! "write into a read-only object"))
  (if (& (load (+ o 16)) meta-watched) (barrier-watched! o)))
(define (barrier-watched! o)
  (store (+ o 16) (^ (load (+ o 16)) meta-watched))
  (if (and st-dirty (< (+ st-dirty-count 1) (oop-size st-dirty)))
      (begin
        (oop-at-put! st-dirty st-dirty-count o)
        (oop-at-put! st-dirty (+ st-dirty-count 1) (if ip-proc ip-proc st-nil))
        (set! st-dirty-count (+ st-dirty-count 2)))
      (set! st-dirty-overflow 1))
  (if st-dirty-raise (raise db-vector)))

; mots occupés par les données
(define (data-words fmt n) (if (= fmt fmt-bytes) (>> (+ n 7) 3) n))

; alloue un objet de `n` champs (ou octets) ; champs pointeurs = nil, autres = 0
(define (oop-alloc class fmt n)
  (let ((words (data-words fmt n)))
    (let ((total (+ 24 (* 8 words))) (o om-free))
      (if (or (> (+ o total) om-limit) (> total young-max))
          ; eden épuisé, ou gros objet (plus d'un huitième de l'eden : il ne serait que recopié) :
          ; ancien tas, objet mémorisé ; sinon
          ; le tas est plein (pas de collecte ici : seulement aux points sûrs)
          (begin
            (set! o (old-alloc total))
            (if (= o 0) (trap 2))
            (set! gc-alloc-acc (+ gc-alloc-acc total)))
          (set! om-free (+ o total)))
      (store o class)
      (store (+ o 8) next-oid)
      (set! next-oid (+ next-oid 1))
      (store (+ o 16) (| (<< n 8) fmt))
      (fill-words! (+ o 24) (+ o total) (if (= fmt fmt-ptr) st-nil 0))
      ; alloué dans l'ancien tas : mémorisé (son initialisation peut se passer de la barrière), sauf
      ; un gros objet, toujours rempli par la barrière, qui ne désigne encore aucun jeune (ni sa
      ; classe, ni nil : jeune tout au début) ; pendant un cycle incrémental, gris ou noir
      (if (< o nur-lo)
          (begin
            (if (or (not (ct-big? o)) (young? class) (young? st-nil)) (remember! o))
            (gc-color-new! o)
            (if (> total young-max) (by-new! o total))))
      o)))

; remplit les mots de [p, end) avec v (chemin chaud de toute allocation)
(define (fill-words! p end v)
  (if (< p end) (mem-fill! p (>> (- end p) 3) v)))

; --- classes : [super][méthodes][format][champs fixes][nom][classe désignée (métaclasses)]
;             [noms des variables d'instance (Array de Symbol, héritées comprises)]
;             [variables de classe (Array d'Association)]
(define cls-super 0)
(define cls-methods 1)
(define cls-format 2)
(define cls-fixed 3)
(define cls-name 4)
(define cls-this 5)
(define cls-ivars 6)
(define cls-cvars 7)
(define cls-mcount 8)
(define cls-slots 9)

(define (class-super c) (oop-at c cls-super))
(define (class-fmt c) (int-val (oop-at c cls-format)))
(define (class-fixed c) (int-val (oop-at c cls-fixed)))
(define (class-name c) (oop-at c cls-name))

; crée une classe et sa métaclasse ; `super` vaut st-nil pour une racine
; 1 pendant la création d'une classe privée d'un vat (prim 314 : module instancié) : pas de globale
(define class-private 0)

(define (make-class name super fmt fixed)
  (let ((meta (oop-alloc cls-metaclass fmt-ptr cls-slots))
        (c (oop-alloc 0 fmt-ptr cls-slots)))
    (oop-at-put! meta cls-super (if (= super st-nil) cls-class (oop-class super)))
    (oop-at-put! meta cls-format (st-int fmt-ptr))
    (oop-at-put! meta cls-fixed (st-int cls-slots))
    (oop-at-put! meta cls-this c)
    (set-oop-class! c meta)
    ; une superclasse qui a des sous-classes est « utilisée » (22-verify : changements de forme)
    (if (ptr? super) (if (!= super st-nil) (store (+ super 16) (| (load (+ super 16)) 4))))
    (oop-at-put! c cls-super super)
    (oop-at-put! c cls-format (st-int fmt))
    (oop-at-put! c cls-fixed (st-int fixed))
    (oop-at-put! c cls-name (st-symbol name))
    (class-gen-bump!)
    (if (and (!= st-globals 0) (not class-private)) (global-define! name c))
    c))

; --- chaînes et symboles
(define sym-table 0)

(define (st-string s)
  (let ((n (str-len s)))
    (let ((o (oop-alloc cls-string fmt-bytes n)))
      (memcpy (+ o 24) s n)
      o)))

; symbole interné : même contenu = même objet ; gelé dès sa création (22-verify) : ses octets ne
; changent plus (les primitives d'écriture le refusent), sinon la table d'internement et toute
; recherche de méthode par ce sélecteur seraient faussées
(define (st-symbol s)
  (if (= sym-table 0) (set! sym-table (hash-new 1)))
  (if (hash-has sym-table s)
      (hash-get sym-table s)
      (let ((n (strlen s)))
        (let ((o (oop-alloc cls-symbol fmt-bytes n)))
          (memcpy (+ o 24) s n)
          (freeze! o)
          (hash-put! sym-table (strdup s) o)
          o))))

; écrit le contenu d'une chaîne ou d'un symbole
(define (st-put-str o)
  (let ((i 0))
    (while (< i (oop-size o))
      (st-putc (oop-byte-at o i))
      (set! i (+ i 1)))))

; compare avec une chaîne C
(define (st-str= o s)
  (let ((n (oop-size o)))
    (and (= n (str-len s)) (= (mem-cmp (+ o 24) s n) 0))))

; --- variables globales
(define (globals-init!)
  (set! st-globals (array-new 64))
  (set! glob-index (hash-new 1))
  (set! glob-names (vec-new))
  (set! glob-count 0))

; nom de chaque globale (chaîne C, même rang que dans st-globals) : le runtime ne relit jamais la
; clé d'une Association de globale, que le Smalltalk peut changer (Association>>key:)
(define glob-names 0)

; Association de la globale `name` (chaîne C), ou 0
(define (global-find name)
  (if (hash-has glob-index name)
      (oop-at st-globals (- (hash-get glob-index name) 1))
      0))

; définit ou modifie la globale ; renvoie son Association
(define (global-define! name value)
  (let ((a (global-find name)))
    (if (or (class-like? value) (and a (class-like? (oop-at a 1)))) (class-gen-bump!))
    (if a
        (begin (oop-at-put! a 1 value) a)
        (begin
          (if (>= glob-count (oop-size st-globals))
              (let ((bigger (array-new (* 2 (oop-size st-globals)))) (j 0))
                (while (< j glob-count)
                  (oop-at-put! bigger j (oop-at st-globals j))
                  (set! j (+ j 1)))
                (set! st-globals bigger)))
          (let ((na (st-assoc (st-symbol name) value)))
            (oop-at-put! st-globals glob-count na)
            (set! glob-count (+ glob-count 1))
            (hash-put! glob-index (strdup name) glob-count)
            (vec-push! glob-names (strdup name))
            na)))))

; Association de la globale, créée (valeur nil) si absente
; retire la globale `name` (1 si elle existait) : la dernière entrée prend sa place (les méthodes
; gardent l'Association elle-même, pas son rang) ; l'Association retirée garde sa valeur
(define (global-remove! name)
  (if (hash-has glob-index name)
      (let ((i (- (hash-get glob-index name) 1)) (last (- glob-count 1)))
        (if (class-like? (oop-at (oop-at st-globals i) 1)) (class-gen-bump!))
        (hash-remove! glob-index name)
        (if (!= i last)
            (let ((a (oop-at st-globals last)) (lname (vec-get glob-names last)))
              (oop-at-put! st-globals i a)
              (vec-set! glob-names i lname)
              (hash-put! glob-index lname (+ i 1))))
        (set-vec-len! glob-names last)
        (oop-at-put! st-globals last st-nil)
        (set! glob-count last)
        1)
      0))

(define (global-ref name)
  (let ((a (global-find name)))
    (if a a (global-define! name st-nil))))

; Character unique pour les 256 premiers codes
(define (st-char code)
  (if (and (>= code 0) (< code 256))
      (oop-at st-chartab code)
      (let ((c (new-instance cls-character)))
        (oop-at-put! c 0 (st-int code))
        c)))

; --- associations et tableaux
(define (st-assoc key value)
  (let ((a (oop-alloc cls-assoc fmt-ptr 2)))
    (oop-at-put! a 0 key)
    (oop-at-put! a 1 value)
    a))

(define (array-new n) (oop-alloc cls-array fmt-ptr n))

; --- instances
; la classe est notée « utilisée » (bit meta-used, 22-verify) : elle a des instances
(define (new-instance c) (store (+ c 16) (| (load (+ c 16)) 4)) (oop-alloc c (class-fmt c) (class-fixed c)))

; instance indexable de `n` éléments (octets pour les classes d'octets)
(define (new-sized c n)
  (store (+ c 16) (| (load (+ c 16)) 4))
  (if (= (class-fmt c) fmt-bytes)
      (oop-alloc c fmt-bytes (+ (class-fixed c) n))
      (oop-alloc c (class-fmt c) (+ (class-fixed c) n))))

(define (kind-of? o c)
  (let ((k (oop-class o)) (found 0))
    (while (and (not found) (!= k st-nil))
      (if (= k c) (set! found 1) (set! k (class-super k))))
    found))

; --- dictionnaires de méthodes : table de hachage à adressage ouvert [sel method ...]
; La capacité en paires = oop-size / 2, toujours une puissance de 2.

; hachage multiplicatif (Knuth) sur l'OID du symbole
(define (sel-hash sel cap)
  (& (>> (* (oop-oid sel) 2654435769) 3) (- cap 1)))

; agrandit la table (double la capacité), réinsère toutes les entrées
(define (mdict-grow! c)
  (let ((old (oop-at c cls-methods)))
    (let ((new-size (* 2 (oop-size old))))
      (let ((d (array-new new-size)) (cap (>> new-size 1)) (j 0))
        (while (< j (oop-size old))
          (let ((s (oop-at old j)))
            (if (!= s st-nil)
                (let ((i (sel-hash s cap)) (done 0))
                  (while (not done)
                    (if (= (oop-at d (* i 2)) st-nil)
                        (begin
                          (oop-at-put! d (* i 2) s)
                          (oop-at-put! d (+ (* i 2) 1) (oop-at old (+ j 1)))
                          (set! done 1))
                        (set! i (& (+ i 1) (- cap 1))))))))
          (set! j (+ j 2)))
        (oop-at-put! c cls-methods (frozen-table d))))))

(define (class-add-method! c sel m)
  (let ((d (oop-at c cls-methods)))
    (if (= d st-nil)
        (begin
          (set! d (array-new 16))
          (oop-at-put! c cls-methods (frozen-table d))
          (oop-at-put! c cls-mcount (st-int 0))))
    (let ((cap (>> (oop-size d) 1)))
      (let ((i (sel-hash sel cap)) (done 0))
        (while (not done)
          (let ((s (oop-at d (* i 2))))
            (if (= s st-nil)
                (begin
                  (oop-at-put! d (* i 2) sel)
                  (oop-at-put! d (+ (* i 2) 1) m)
                  (class-gen-bump!)
                  (let ((mc (+ (int-val (oop-at c cls-mcount)) 1)))
                    (oop-at-put! c cls-mcount (st-int mc))
                    (if (> mc (>> cap 1))
                        (mdict-grow! c)))
                  (set! done 1))
                (if (= s sel)
                    (begin
                      (oop-at-put! d (+ (* i 2) 1) m)
                      (set! done 1))
                    (set! i (& (+ i 1) (- cap 1))))))))))
  (mc-flush!)
  m)

; méthode de `c` elle-même, ou 0
(define (class-own-method c sel)
  (let ((d (oop-at c cls-methods)) (found 0))
    (if (!= d st-nil)
        (let ((cap (>> (oop-size d) 1)))
          (let ((i (sel-hash sel cap)) (done 0))
            (while (not done)
              (let ((s (oop-at d (* i 2))))
                (if (= s sel)
                    (begin (set! found (oop-at d (+ (* i 2) 1))) (set! done 1))
                    (if (= s st-nil)
                        (set! done 1)
                        (set! i (& (+ i 1) (- cap 1))))))))))
    found))

; recherche dans la chaîne des superclasses ; 0 si absente
; -1 : c n'est pas une classe mais le remplaçant d'un receveur transféré (47-reflect : l'appelant
; suit les transférés de la pile et recommence)
(define (lookup c sel)
  (let ((found (mc-probe c sel)))
    (if (!= found 0)
        found
        (if (and fwd-live (not (class-obj? c)))
        -1
        (let ((start c))
          (while (and (not found) (!= c st-nil))
            (set! found (class-own-method c sel))
            (set! c (class-super c)))
          ; version optimisée liée (32-optimized), gardée dans les caches
          (if found (begin (set! found (opt-redirect found)) (mc-store! start sel found)))
          (probe-lookup-miss! start sel found)
          found)))))

; --- cache global de méthodes : associatif à deux voies, (classe, sélecteur) → méthode. Entrée de 32
; octets [classe][sélecteur][méthode][génération] ; un couple a deux cases, i et sa voisine i ^ 1 (à
; correspondance directe, deux couples envoyés tour à tour qui tombaient sur la même case se
; chassaient à chaque envoi : un hasard de placement des objets coûtait 3 % au banc strings) ; une
; entrée n'est valide que si sa génération est mc-epoch : vider le cache (ajout ou retrait de
; méthode, GC) = incrémenter mc-epoch
(define mc-size 2048)
(define mc-data 0)
(define mc-epoch 1)

(define (mc-flush!) (set! mc-epoch (+ mc-epoch 1)))

; class-gen : compte les changements de la structure du code vue par la réflexion (sélecteur ajouté ou
; retiré, classe créée, globale de classe posée ou retirée, superclasse changée) ; le remplacement
; d'une méthode n'y compte pas. Lu par SystemDictionary>>classGeneration (prim 149) : l'index des
; sélecteurs du vérificateur de types ne relit que les classes changées quand il a bougé.
(define class-gen 0)
(define (class-gen-bump!) (set! class-gen (+ class-gen 1)))
(define (class-like? v)
  (and (ptr? v) (!= v st-nil) (ptr? (oop-class v)) (!= (oop-class v) 0) (= (oop-class (oop-class v)) cls-metaclass)))

(define (mc-probe class sel)
  (let ((i (& (>> (^ class sel) 4) (- mc-size 1))))
    (let ((base (+ mc-data (<< i 5))))
      (if (and (= (load base) class) (= (load (+ base 8)) sel) (= (load (+ base 24)) mc-epoch))
          (load (+ base 16))
          (let ((b2 (+ mc-data (<< (^ i 1) 5))))
            (if (and (= (load b2) class) (= (load (+ b2 8)) sel) (= (load (+ b2 24)) mc-epoch))
                (load (+ b2 16))
                0))))))

; le couple prend sa case i ; ce qui y était encore valable (autre couple) passe dans la voisine
(define (mc-store! class sel method)
  (if (or (young? class) (young? sel) (young? method)) (set! mc-young 1))
  (let ((i (& (>> (^ class sel) 4) (- mc-size 1))))
    (let ((base (+ mc-data (<< i 5))))
      (if (and (= (load (+ base 24)) mc-epoch) (or (!= (load base) class) (!= (load (+ base 8)) sel)))
          (let ((b2 (+ mc-data (<< (^ i 1) 5))))
            (store b2 (load base))
            (store (+ b2 8) (load (+ base 8)))
            (store (+ b2 16) (load (+ base 16)))
            (store (+ b2 24) mc-epoch)))
      (store base class)
      (store (+ base 8) sel)
      (store (+ base 16) method)
      (store (+ base 24) mc-epoch))))

; les noms de classes créés avant la classe Symbol n'ont pas encore de classe
(define (fix-symbol-classes!)
  (let ((i 0))
    (while (< i (htab-cap sym-table))
      (if (aref (htab-keys sym-table) i)
          (set-oop-class! (aref (htab-vals sym-table) i) cls-symbol))
      (set! i (+ i 1)))))

; --- amorçage
(define om-preset-base 0)
(define om-preset-other 0)
(define om-preset-mc 0)
(define (om-init! bytes)
  (set! om-size bytes)
  ; tas déjà fournis (redémarrage d'un monde dans ses blocs : om-preset-base/other), sinon alloués
  (set! om-base (if om-preset-base om-preset-base (malloc bytes)))
  (set! om-other (if om-preset-base om-preset-other (malloc bytes)))
  (heap-setup! om-base bytes om-base)
  (set! gc-count 0)
  (set! next-oid 1)
  (set! st-roots (vec-new))
  (set! sym-table 0)
  (set! st-globals 0)
  (set! st-chartab 0)
  (set! st-result 0)
  (set! st-procs 0)
  (set! ip-proc 0)
  (set! st-in-vat 0)
  (set! mc-data (if om-preset-mc om-preset-mc (malloc (* mc-size 32))))
  (fill-words! mc-data (+ mc-data (* mc-size 32)) 0)
  (mc-flush!)
  (set! st-nil (oop-alloc 0 fmt-ptr 0))
  (set! st-true (oop-alloc 0 fmt-ptr 0))
  (set! st-false (oop-alloc 0 fmt-ptr 0))
  (set! cls-object (make-class "Object" st-nil fmt-ptr 0))
  ; Behavior : superclasse commune de Class et Metaclass (réflexion partagée)
  (let ((behavior (make-class "Behavior" cls-object fmt-ptr cls-slots)))
    (set! cls-class (make-class "Class" behavior fmt-ptr cls-slots))
    (set! cls-metaclass (make-class "Metaclass" behavior fmt-ptr cls-slots))
    (set-oop-class! (oop-class behavior) cls-metaclass))
  ; les premières métaclasses ont été créées avant `Class` et `Metaclass`
  (oop-at-put! (oop-class cls-object) cls-super cls-class)
  (set-oop-class! (oop-class cls-object) cls-metaclass)
  (set-oop-class! (oop-class cls-class) cls-metaclass)
  (set-oop-class! (oop-class cls-metaclass) cls-metaclass)
  (set! cls-undefined (make-class "UndefinedObject" cls-object fmt-ptr 0))
  (set! cls-boolean (make-class "Boolean" cls-object fmt-ptr 0))
  (set! cls-true (make-class "True" cls-boolean fmt-ptr 0))
  (set! cls-false (make-class "False" cls-boolean fmt-ptr 0))
  (set! cls-smallint
    (make-class "SmallInteger"
      (make-class "Integer" (make-class "Number" (make-class "Magnitude" cls-object fmt-ptr 0) fmt-ptr 0) fmt-ptr 0)
      fmt-ptr 0))
  (set! cls-float (make-class "Float" (class-super (class-super cls-smallint)) fmt-ptr 0))
  (set! cls-smallfloat (make-class "SmallFloat64" cls-float fmt-ptr 0))
  (set! cls-boxedfloat (make-class "BoxedFloat64" cls-float fmt-words 0))
  ; grands entiers (51-largeint) : magnitude en octets ; LargeNegativeInteger hérite de LargePositiveInteger
  (set! cls-lpi (make-class "LargePositiveInteger" (class-super cls-smallint) fmt-bytes 0))
  (set! cls-lni (make-class "LargeNegativeInteger" cls-lpi fmt-bytes 0))
  (let ((ac (make-class "ArrayedCollection"
              (make-class "SequenceableCollection" (make-class "Collection" cls-object fmt-ptr 0) fmt-ptr 0)
              fmt-ptr 0)))
    (set! cls-array (make-class "Array" ac fmt-ptr 0))
    (set! cls-string (make-class "String" ac fmt-bytes 0))
    (set! cls-symbol (make-class "Symbol" cls-string fmt-bytes 0))
    (fix-symbol-classes!)
    (set! cls-bytearray (make-class "ByteArray" ac fmt-bytes 0)))
  (set! cls-method (make-class "CompiledMethod" cls-object fmt-ptr 12))
  (set! cls-context (make-class "Context" cls-object fmt-ptr 6))
  (set! cls-block (make-class "BlockClosure" cls-object fmt-ptr 4))
  (set! cls-assoc (make-class "Association" cls-object fmt-ptr 2))
  (set! cls-character (make-class "Character" (class-super (class-super (class-super cls-smallint))) fmt-ptr 1))
  (install-block-prims!)
  (install-prims!)
  (set-oop-class! st-nil cls-undefined)
  (set-oop-class! st-true cls-true)
  (set-oop-class! st-false cls-false)
  (globals-init!)
  (register-classes!)
  (set! st-chartab (array-new 256))
  (let ((i 0))
    (while (< i 256)
      (let ((c (new-instance cls-character)))
        (oop-at-put! c 0 (st-int i))
        (oop-at-put! st-chartab i c))
      (set! i (+ i 1))))
  st-nil)

(define (register-classes!)
  (global-define! "Object" cls-object)
  (global-define! "Class" cls-class)
  (global-define! "Behavior" (class-super cls-class))
  (global-define! "Metaclass" cls-metaclass)
  (global-define! "UndefinedObject" cls-undefined)
  (global-define! "Boolean" cls-boolean)
  (global-define! "True" cls-true)
  (global-define! "False" cls-false)
  (global-define! "SmallInteger" cls-smallint)
  (global-define! "Float" cls-float)
  (global-define! "SmallFloat64" cls-smallfloat)
  (global-define! "BoxedFloat64" cls-boxedfloat)
  (global-define! "LargePositiveInteger" cls-lpi)
  (global-define! "LargeNegativeInteger" cls-lni)
  (global-define! "Array" cls-array)
  (global-define! "String" cls-string)
  (global-define! "Symbol" cls-symbol)
  (global-define! "ByteArray" cls-bytearray)
  (global-define! "CompiledMethod" cls-method)
  (global-define! "Context" cls-context)
  (global-define! "BlockClosure" cls-block)
  (global-define! "Association" cls-assoc)
  (global-define! "Character" cls-character)
  (let ((integer (class-super cls-smallint)))
    (global-define! "Integer" integer)
    (global-define! "Number" (class-super integer))
    (global-define! "Magnitude" (class-super (class-super integer))))
  (let ((ac (class-super cls-array)))
    (global-define! "ArrayedCollection" ac)
    (global-define! "SequenceableCollection" (class-super ac))
    (global-define! "Collection" (class-super (class-super ac))))
  (name-ivars! cls-assoc "key value")
  (name-ivars! cls-character "value")
  (name-ivars! cls-method "numArgs numTemps stackSize literals bytecodes selector methodClass primitive source lines tempNames jitState")
  (name-ivars! cls-context "sender pc sp method receiver outer")
  (name-ivars! cls-block "outerContext method receiver selector"))

; donne des noms (séparés par des blancs) aux variables d'instance d'une classe d'amorçage
(define (name-ivars! c names)
  (let ((arr (array-new (class-fixed c))) (i 0) (k 0) (start 0))
    (while (aref u8 names i)
      (if (= (aref u8 names i) 32)
          (begin
            (oop-at-put! arr k (st-symbol-n (+ names start) (- i start)))
            (set! k (+ k 1))
            (set! start (+ i 1))))
      (set! i (+ i 1)))
    (oop-at-put! arr k (st-symbol-n (+ names start) (- i start)))
    (oop-at-put! c cls-ivars (frozen-table arr))))

; symbole dont le nom est formé des `n` octets à partir de `s`
(define (st-symbol-n s n)
  (let ((b (sb-new)))
    (sb-putn! b s n)
    (st-symbol (sb-str b))))
