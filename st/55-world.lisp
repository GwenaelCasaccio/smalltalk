; Conteneurs (étape 7 du plan miroirs / modèle) : des mondes Smalltalk isolés dans la même VM.
;
; Un monde = sa propre copie de la zone des globales Lisp ([0, globals-end) : tas Smalltalk, classes,
; symboles, globales, ordonnanceur, registres de l'interpréteur…) et son propre tas. Changer de monde
; = sauver la zone puis recharger celle de l'autre, sauf les globales partagées (`globals-load!` :
; pointeur de malloc, table d'internement, état des mondes). La VM n'a qu'une pile : un monde invité
; s'exécute imbriqué dans une primitive de l'hôte, pour un budget de bytecodes, puis rend la main
; (son état Smalltalk reste dans son tas et ses registres dans ses globales) ; il reprend plus tard.
;
; Création par clonage de l'hôte (`world-new!`) : collecte, copie du tas compacté, relocalisation des
; pointeurs (objets, globales qui désignent un objet), copie des structures Lisp qui contiennent des
; objets (racines, table des symboles, index des globales), cache de méthodes et ordonnanceur neufs.
; Isolation : quota mémoire = taille du tas ; quota CPU = budget de bytecodes ; une erreur fatale
; (st-fatal!, tas plein) tue le monde, pas l'hôte ; sorties capturées (st-putc) ; terminal,
; interruptions, quantum de la VM et système de fichiers refusés (world-denied?). Les échanges se font
; par copie de valeurs (world-copy) : entiers, nil/true/false, caractères, chaînes, symboles,
; ByteArray, tableaux (imbriqués).

(struct world globals size heapa heapb state code out result msg
  mquota mused entry outmax outcut copymax timemax srcmax sealed reason mcdata)

; état : 0 prêt, 1 évaluation suspendue (budget épuisé), 2 évaluation terminée, 3 mort
(define world-ready 0)
(define world-suspended 1)
(define world-done 2)
(define world-dead-state 3)

; --- globales partagées entre les mondes (gardées par globals-load!)
(define world-cur 0)
(define world-host-blk 0)
(define wout 0)
(define world-dead 0)
(define world-dead-code 0)
(define world-dead-msg 0)
(define world-table 0)

; --- limites du monde actif (posées par world-enter! d'après le monde ; 0 dans l'hôte)
; heap-ptr au-delà duquel l'invité meurt (mémoire Lisp : malloc partagé, jamais rendu)
(define world-lisp-limit 0)
; échéance (µs de (clock)) de l'évaluation en cours, 0 = aucune
(define world-deadline 0)
(define world-out-max 0)
(define world-src-max 0)
(define world-is-sealed 0)
; réserve gardée pour l'hôte en fin de tas Lisp
(define world-lisp-reserve 1048576)

(define (globals-save! blk) (mem-copy! blk 0 (globals-end)))

(define (globals-load! blk)
  (let ((hp heap-ptr) (st symtab) (wc world-cur) (hb world-host-blk) (wo wout)
        (wd world-dead) (wdc world-dead-code) (wdm world-dead-msg) (wt world-table))
    (mem-copy! 0 blk (globals-end))
    (set! heap-ptr hp)
    (set! symtab st)
    (set! world-cur wc)
    (set! world-host-blk hb)
    (set! wout wo)
    (set! world-dead wd)
    (set! world-dead-code wdc)
    (set! world-dead-msg wdm)
    (set! world-table wt)))

; entre dans le monde w depuis l'hôte (pas de monde dans un monde)
(define (world-enter! w)
  (if world-cur (st-fatal! 9))
  (if (= world-host-blk 0) (set! world-host-blk (malloc (globals-end))))
  (globals-save! world-host-blk)
  (globals-load! (world-globals w))
  (set! world-cur w)
  (set! wout (world-out w))
  (set! world-dead 0)
  ; limites : mémoire Lisp restante du quota (et réserve de l'hôte), sortie, source, scellé
  (set-world-entry! w heap-ptr)
  (let ((hard (- (heap-end) world-lisp-reserve)))
    (set! world-lisp-limit
      (if (> (world-mquota w) 0) (min hard (+ heap-ptr (max 0 (- (world-mquota w) (world-mused w))))) hard)))
  (set! world-out-max (world-outmax w))
  (set! world-src-max (world-srcmax w))
  (set! world-is-sealed (world-sealed w)))

; quitte le monde actif (world-cur, partagée : l'argument n'est pas utilisé, car une variable lue
; dans l'invité peut y avoir une autre valeur que dans l'hôte)
(define (world-leave! w)
  (set-world-mused! world-cur (+ (world-mused world-cur) (max 0 (- heap-ptr (world-entry world-cur)))))
  (globals-save! (world-globals world-cur))
  (globals-load! world-host-blk)
  (set! world-cur 0)
  (set! wout 0))

; --- sorties : capturées dans un monde invité
(define (st-putc c)
  (cond
    (world-cur
     (if (or (= world-out-max 0) (< (sbuf-len wout) world-out-max))
         (sb-putc! wout c)
         (set-world-outcut! world-cur 1)))
    ; VmWorld démarré depuis des fichiers (58-vmworld.lisp) : sortie gardée pour la réponse
    (vmw-out (sb-putc! vmw-out c))
    (else (putchar c))))
(define (st-puts s)
  (let ((i 0))
    (while (aref u8 s i)
      (st-putc (aref u8 s i))
      (set! i (+ i 1)))))

; --- erreurs fatales : l'invité meurt, l'hôte continue (trap dans l'hôte)
(define (st-fatal! code)
  (if world-cur
      (begin
        (if (not world-dead)
            (begin (set! world-dead 1) (set! world-dead-code code)))
        (st-abort! 1)
        0)
      (cond ((= code 2) (trap 2))
            ((= code 3) (trap 3))
            (else (trap 9)))))

; tas plein dans un invité : il meurt ; l'objet rendu est pris à la fin du second bloc, après la
; nursery (plus aucune collecte n'a lieu dans un monde mort), taille bornée par cette place
(define (alloc-overflow! class fmt n)
  (st-fatal! 2)
  (let ((cap (- (/ (- (+ om-other om-size) nur-hi) 8) 3)))
    (let ((k (if (= fmt fmt-bytes) (min n (* 8 cap)) (min n cap))) (o nur-hi))
      (store o class)
      (store (+ o 8) 0)
      (store (+ o 16) (| (<< k 8) fmt))
      (fill-words! (+ o 24) (+ o 24 (* 8 (data-words fmt k))) (if (= fmt fmt-ptr) st-nil 0))
      o)))

; primitives refusées dans un invité : terminal, interruptions et quantum de la VM, attente,
; système de fichiers, fin de session
(define (world-denied? n argc)
  (or (and (>= n 130) (<= n 132)) (and (>= n 134) (<= n 136))
      (= n 158) (and (>= n 160) (<= n 161)) (= n 163) (= n 164) (= n 165) (= n 169)
      (and (>= n 172) (<= n 175)) (= n 177) (and (>= n 191) (<= n 199)) (and (>= n 201) (<= n 204)) (and (>= n 206) (<= n 208))
      ; miroirs du Lisp : mémoire et pile de l'hôte ; compilation du Lisp (code partagé)
      (= n 245) (= n 246)
      ; débogueur Lisp : VM imbriquée (mémoire et temps hors des quotas du monde)
      (and (>= n 247) (<= n 249))
      ; monde scellé : pas de modification des classes, des méthodes ni des globales
      (and world-is-sealed (world-sealed-denied? n))
      ; primitives qui analysent un source : taille bornée
      (and (> world-src-max 0) (world-parses? n) (> argc 0)
           (let ((src (arg! argc 1))) (and (bytes-obj? src) (> (oop-size src) world-src-max))))))

; 74 subclass:, 77 instanceVariableNames:, 80 Smalltalk at:put:, 140 compilation d'un doit,
; 142 removeSelector:, 143 compile:, 185 variables de classe, 186 changement de forme,
; 187 becomeForward:, 188 retrait d'une globale, 237 globale créée par le compilateur Smalltalk,
; 238 installation d'une méthode, 241 choix du compilateur
(define (world-sealed-denied? n)
  (or (= n 74) (= n 77) (= n 80) (= n 140) (= n 142) (= n 143) (and (>= n 185) (<= n 188)) (= n 205)
      (= n 237) (= n 238) (= n 241)))

; 140 doit, 143 méthode, 181-183 modèles, 200 changesets ; oracles du compilateur Smalltalk :
; 232 jetons, 236 arbre, 239 méthode
(define (world-parses? n) (or (= n 140) (= n 143) (and (>= n 181) (<= n 183)) (= n 200) (= n 205)
                              (= n 232) (= n 236) (= n 239)))

; --- exécution budgétée (pas de fenêtre d'interruption : l'invité ne reçoit pas celles de l'hôte)
; 1 terminé (run-result), 0 budget épuisé, -1 mort
; limites vérifiées à chaque bytecode (mémoire Lisp) et tous les 64 (échéance) : la mémoire
; dépassée tue le monde (code 4) ; l'échéance le suspend (raison 1, comme un budget épuisé)
(define (run-budget! n)
  (set! run-done (!= st-abort 0))
  (set! run-result 0)
  (let ((k n))
    (while (and (not run-done) (> k 0))
      (call (aref op-table (fetch!)))
      (if (> heap-ptr world-lisp-limit) (st-fatal! 4))
      (if (and (= (& k 63) 0) (> world-deadline 0) (> (clock) world-deadline))
          (begin (set-world-reason! world-cur 1) (set! k 0)))
      (set! k (- k 1))))
  (cond (world-dead -1)
        (run-done (if (= st-abort 0) 1 -1))
        (else 0)))

; --- clonage
(define (reloc v from to d) (if (and (not (int? v)) (>= v from) (< v to)) (+ v d) v))
; relocalisation des globales racines (roots-map!) : paramètres dans des globales (du monde cloné)
(define reloc-from 0)
(define reloc-to 0)
(define reloc-d 0)
(define (reloc-root v) (reloc v reloc-from reloc-to reloc-d))

; copie de la table h (pointeurs de [from, to) décalés de d) ; dans dst s'il a la même capacité
; (remise à zéro d'un monde : pas de nouvelle allocation), sinon dans une nouvelle table
(define (htab-copy-into! dst h from to d)
  (let ((n (if (and dst (= (htab-cap dst) (htab-cap h)) (= (htab-mode dst) (htab-mode h)))
               dst
               (let ((x (hash-new (htab-mode h)))) (hash-init! x (htab-cap h)) x)))
        (i 0))
    (while (< i (htab-cap h))
      (aset! (htab-keys n) i (aref (htab-keys h) i))
      (aset! (htab-vals n) i (reloc (aref (htab-vals h) i) from to d))
      (if (htab-hashes h) (aset! (htab-hashes n) i (aref (htab-hashes h) i)))
      (set! i (+ i 1)))
    (set-htab-count! n (htab-count h))
    n))

(define (htab-copy h from to d) (htab-copy-into! 0 h from to d))

(define (vec-copy-reloc-into! dst v from to d)
  (let ((n (if (and dst (>= (vec-cap dst) (vec-len v))) dst (vec-new))) (i 0))
    (set-vec-len! n 0)
    (while (< i (vec-len v))
      (vec-push! n (reloc (vec-get v i) from to d))
      (set! i (+ i 1)))
    n))

(define (vec-copy-reloc v from to d) (vec-copy-reloc-into! 0 v from to d))

; nouveau monde (w = 0), ou remise à zéro de w dans ses blocs (même taille) : clone de l'hôte
; (srcw = 0) ou du monde srcw, dans un tas de `size` octets par demi-espace ; renvoie le monde, ou 0
; si impossible (tas trop petit, mémoire insuffisante, taille différente)
(define (world-clone! w size srcw)
  (let ((src 0) (srcend 0) (roots 0) (syms 0) (gidx 0) (oroots 0) (osyms 0) (ogidx 0) (ogcs 0))
    ; source : tas compacté, structures Lisp qui contiennent des objets
    (if srcw (world-enter! srcw))
    (gc-compact!)
    (set! src (heap-lo))
    (set! srcend (heap-hi))
    (set! roots st-roots)
    (set! syms sym-table)
    (set! gidx glob-index)
    (if srcw (world-leave! srcw))
    ; cible réutilisée : ses anciennes tables Lisp (réutilisées si possible)
    (if w
        (begin
          (world-enter! w)
          (set! oroots st-roots)
          (set! osyms sym-table)
          (set! ogidx glob-index)
          (set! ogcs gc-stack)
          (world-leave! w)))
    (let ((live (- srcend src)))
      (if (or (> (+ live (max 65536 (/ size 8))) size) (and w (!= (world-size w) size))
              ; mémoire Lisp : blocs du nouveau monde, débuts d'objets, réserve de l'hôte
              (> (+ (if w 0 (+ (* 2 size) (globals-end) (* mc-size 32) 65536)) (/ live 3) world-lisp-reserve)
                 (- (heap-end) heap-ptr)))
          0
          (let ((nw (if w w (malloc (sizeof world))))
                (a (if w (world-heapa w) (malloc size)))
                (b (if w (world-heapb w) (malloc size)))
                (blk (if w (world-globals w) (malloc (globals-end)))))
            (if (or (= nw 0) (= a 0) (= b 0) (= blk 0))
                0
                (let ((d (- a src)) (o a) (end (+ a live)))
                  (memcpy a src live)
                  ; objets du nouveau tas : classe et champs pointeurs relocalisés
                  (while (< o end)
                    (store o (reloc (load o) src srcend d))
                    (if (= (oop-fmt o) fmt-ptr)
                        (let ((i 0) (n (oop-size o)))
                          (while (< i n)
                            (oop-at-put! o i (reloc (oop-at o i) src srcend d))
                            (set! i (+ i 1)))))
                    (set! o (heap-next o)))
                  ; globales de la source (relocalisées plus bas, dans le monde : seules les racines
                  ; du GC sont des pointeurs ; un entier brut égal par hasard à l'adresse d'un objet
                  ; ne doit pas être décalé)
                  (if srcw (mem-copy! blk (world-globals srcw) (globals-end)) (globals-save! blk))
                  (if (not w)
                      (begin
                        (set-world-out! nw (sb-new))
                        (set-world-mcdata! nw (malloc (* mc-size 32)))
                        ; limites : aucune (posées par World)
                        (set-world-mquota! nw 0)
                        (set-world-outmax! nw 0)
                        (set-world-copymax! nw 0)
                        (set-world-timemax! nw 0)
                        (set-world-srcmax! nw 0)
                        (set-world-sealed! nw 0)))
                  (set-world-globals! nw blk)
                  (set-world-size! nw size)
                  (set-world-heapa! nw a)
                  (set-world-heapb! nw b)
                  (set-world-state! nw world-ready)
                  (set-world-code! nw 0)
                  (set-world-result! nw 0)
                  (set-world-msg! nw 0)
                  (set-world-mused! nw 0)
                  (set-world-outcut! nw 0)
                  (set-world-reason! nw 0)
                  (set-sbuf-len! (world-out nw) 0)
                  (aset! u8 (sbuf-data (world-out nw)) 0 0)
                  ; dans le nouveau monde : son tas, ses structures Lisp, un ordonnanceur neuf
                  (world-enter! nw)
                  (set! reloc-from src) (set! reloc-to srcend) (set! reloc-d d)
                  (roots-map! reloc-root)
                  (set! om-size size)
                  (set! om-base a)
                  (set! om-other b)
                  (heap-setup! a size end)
                  (rs-remember-contexts!)
                  ; pile de marquage propre au monde (celle de l'hôte peut contenir un marquage
                  ; incrémental en cours) : reprise à la remise à zéro, sinon créée au premier besoin
                  (set! gc-stack (if ogcs ogcs (world-gc-stack)))
                  (set! gc-count 0)
                  (set! mc-data (world-mcdata nw))
                  (fill-words! mc-data (+ mc-data (* mc-size 32)) 0)
                  (mc-flush!)
                  (set! st-roots (vec-copy-reloc-into! oroots roots src srcend d))
                  (set! sym-table (htab-copy-into! osyms syms src srcend d))
                  (set! glob-index (htab-copy-into! ogidx gidx src srcend d))
                  (set! st-procs 0)
                  (set! ip-proc 0)
                  (set! st-idle-proc 0)
                  (set! proc-front 0)
                  ; un monde compile avec le compilateur du runtime (quota de mémoire Lisp, limite des
                  ; sources), quel que soit le choix de l'hôte
                  (set! st-compiler 0)
                  (set! st-sys-early 0)
                  (set! st-quantum 0)
                  (set! st-next-deadline 0)
                  (set! st-tick-period 0)
                  (set! st-slice-used 0)
                  (set! st-slice-due 0)
                  (set! st-irq-mask 0)
                  (set! st-irq-pending 0)
                  (set! st-irq-key 0)
                  (set! st-interrupted 0)
                  (set! st-quit 0)
                  (set! st-result 0)
                  (set! repl-mode 0)
                  (set! st-abort 0)
                  (set! run-done 0)
                  (set! ip-ctx 0)
                  (world-leave! nw)
                  ; le clonage lui-même ne compte pas dans le quota
                  (set-world-mused! nw 0)
                  nw)))))))

(define (world-new! size) (world-clone! 0 size 0))

; pile de marquage d'un nouveau monde, avec de la place d'avance (une remise à zéro ne doit pas
; consommer de mémoire Lisp)
(define (world-gc-stack)
  (let ((v (vec-new)) (i 0))
    (while (< i 8192) (vec-push! v 0) (set! i (+ i 1)))
    (set-vec-len! v 0)
    v))

; --- mondes démarrés à vide (base des modèles construits depuis des fichiers)
; instantané des globales Lisp au premier om-init! : l'état du runtime avant tout objet Smalltalk
; (les structures créées à la demande y valent 0 : un monde démarré à vide crée les siennes)
(define boot-snapshot 0)
; 1 : le noyau crée le modèle cloné des conteneurs à sa fin (st --no-world-template : 0)
(define st-boot-template 1)
(define (world-boot-snapshot!)
  (if (= boot-snapshot 0)
      (begin
        (set! boot-snapshot (xmalloc (globals-end)))
        (globals-save! boot-snapshot))))

; nouveau monde vide : globales de l'instantané, puis om-init! dans le monde (son tas, ses classes
; de base, ses symboles) ; les fichiers sont chargés ensuite (World>>load:) ; 0 si impossible
(define (world-boot! size) (world-boot-into! 0 size))

; démarrage à vide d'un nouveau monde (w = 0), ou de w dans ses blocs (même taille : tas, globales,
; sortie, cache de méthodes réutilisés ; ses limites gardées)
(define (world-boot-into! w0 size)
  (if (or (= boot-snapshot 0)
          (and w0 (!= (world-size w0) size))
          (> (+ (if w0 0 (+ (* 2 size) (globals-end) (* mc-size 32))) 262144 world-lisp-reserve) (- (heap-end) heap-ptr)))
      0
      (let ((w (if w0 w0 (malloc (sizeof world)))) (blk (if w0 (world-globals w0) (malloc (globals-end)))))
        (mem-copy! blk boot-snapshot (globals-end))
        (set-world-globals! w blk)
        (set-world-size! w size)
        (set-world-state! w world-ready)
        (set-world-code! w 0)
        (set-world-result! w 0)
        (set-world-msg! w 0)
        (set-world-mused! w 0)
        (set-world-outcut! w 0)
        (set-world-reason! w 0)
        (if (not w0)
            (begin
              (set-world-out! w (sb-new))
              (set-world-mquota! w 0)
              (set-world-outmax! w 0)
              (set-world-copymax! w 0)
              (set-world-timemax! w 0)
              (set-world-srcmax! w 0)
              (set-world-sealed! w 0)))
        (set-sbuf-len! (world-out w) 0)
        (aset! u8 (sbuf-data (world-out w)) 0 0)
        (world-enter! w)
        (set! om-preset-base (if w0 (world-heapa w0) 0))
        (set! om-preset-other (if w0 (world-heapb w0) 0))
        (set! om-preset-mc (if w0 (world-mcdata w0) 0))
        (om-init! size)
        (set! om-preset-base 0)
        (set! om-preset-other 0)
        (set! om-preset-mc 0)
        (set-world-heapa! w om-base)
        (set-world-heapb! w om-other)
        (set-world-mcdata! w mc-data)
        (world-leave! w)
        (set-world-mused! w 0)
        w)))

; --- sources du noyau chargées au démarrage (nom, texte), gardées pour démarrer des mondes depuis
; elles sans dépendre du système de fichiers
(define kernel-sources 0)
(define (st-load-kernel! name src)
  (if (= kernel-sources 0) (set! kernel-sources (vec-new)))
  (vec-push! kernel-sources name)
  (vec-push! kernel-sources src)
  (st-load! src))
(define (kernel-source name)
  (let ((i 0) (r 0))
    (while (and (= r 0) kernel-sources (< i (vec-len kernel-sources)))
      (if (= (strcmp (vec-get kernel-sources i) name) 0) (set! r (vec-get kernel-sources (+ i 1))))
      (set! i (+ i 2)))
    r))

; --- copie de valeurs entre mondes : constantes du monde source (lues pendant qu'il est actif)
(struct wconsts nil true false string symbol array bytes character)

(define (wconsts-current)
  (let ((k (malloc (sizeof wconsts))))
    (set-wconsts-nil! k st-nil)
    (set-wconsts-true! k st-true)
    (set-wconsts-false! k st-false)
    (set-wconsts-string! k cls-string)
    (set-wconsts-symbol! k cls-symbol)
    (set-wconsts-array! k cls-array)
    (set-wconsts-bytes! k cls-bytearray)
    (set-wconsts-character! k cls-character)
    k))

; octets nécessaires pour copier v dans le monde actif (un objet qui n'est pas une donnée copiable,
; ou trop profond, sera copié comme nil)
(define (world-copy-size k v depth)
  (cond ((int? v) 0)
        ((or (= v (wconsts-nil k)) (= v (wconsts-true k)) (= v (wconsts-false k))) 0)
        ((> depth 64) 0)
        (else
         (let ((c (load v)))
           (cond ((= c (wconsts-character k)) 32)
                 ((or (= c (wconsts-string k)) (= c (wconsts-symbol k)) (= c (wconsts-bytes k)))
                  (+ 32 (oop-size v)))
                 ((= c (wconsts-array k))
                  (let ((total (+ 24 (* 8 (oop-size v)))) (i 0))
                    (while (< i (oop-size v))
                      (set! total (+ total (world-copy-size k (oop-at v i) (+ depth 1))))
                      (set! i (+ i 1)))
                    total))
                 (else 0))))))

; copie de v (du monde de constantes k) dans le monde actif ; place déjà réservée
(define (world-copy k v) (world-copy-d k v 0))

(define (world-copy-d k v depth)
  (cond ((int? v) v)
        ((= v (wconsts-nil k)) st-nil)
        ((= v (wconsts-true k)) st-true)
        ((= v (wconsts-false k)) st-false)
        ((> depth 64) st-nil)
        (else
         (let ((c (load v)))
           (cond ((= c (wconsts-character k)) (st-char (int-val (oop-at v 0))))
                 ((= c (wconsts-symbol k)) (st-symbol (oop-cstr v)))
                 ((or (= c (wconsts-string k)) (= c (wconsts-bytes k)))
                  (let ((r (oop-alloc (if (= c (wconsts-string k)) cls-string cls-bytearray) fmt-bytes (oop-size v))) (i 0))
                    (while (< i (oop-size v))
                      (oop-byte-at-put! r i (oop-byte-at v i))
                      (set! i (+ i 1)))
                    r))
                 ((= c (wconsts-array k))
                  (let ((r (array-new (oop-size v))) (i 0))
                    (while (< i (oop-size v))
                      (oop-at-put! r i (world-copy-d k (oop-at v i) (+ depth 1)))
                      (set! i (+ i 1)))
                    r))
                 (else st-nil))))))

; --- table des mondes (index = poignée donnée au Smalltalk)
(define (world-at h)
  (if (and world-table (int? h) (>= (int-val h) 0) (< (int-val h) (vec-len world-table)))
      (vec-get world-table (int-val h))
      0))

(define (world-register! w)
  (if (= world-table 0) (set! world-table (vec-new)))
  (vec-push! world-table w)
  (st-int (- (vec-len world-table) 1)))

; démarre (doit) puis exécute dans w pour un budget ; met à jour l'état
(define (world-run! w src budget)
  (world-enter! w)
  (set-world-reason! w 0)
  (set! world-deadline (if (> (world-timemax w) 0) (+ (clock) (world-timemax w)) 0))
  (let ((ok 1))
    (if (and src (> (world-srcmax w) 0) (> (str-len src) (world-srcmax w)))
        (begin (set-world-msg! w (strdup "source too large")) (set! ok 0) (set! src 0)))
    (if src
        (begin
          (set! st-abort 0)
          (gc-ensure! (+ 65536 (* 64 (strlen src))))
          (let ((node (parse-doit-source src)))
            (if (= node 0)
                (begin (set-world-msg! w (strdup (if pe-msg pe-msg "syntax error"))) (set! ok 0))
                (let ((m (compile-doit-for! cls-undefined (node-a node) (node-b node))))
                  (if (= m 0)
                      (begin (set-world-msg! w (strdup (if cg-msg cg-msg "compile error"))) (set! ok 0))
                      (ctx-load! (new-context m st-nil st-nil st-nil))))))))
    (if (not ok)
        (begin (world-leave! w) (set-world-state! w world-done) (set-world-result! w 0) -2)
        (let ((r (run-budget! budget)))
          (cond ((= r 1) (set-world-result! w run-result))
                (else (set-world-result! w 0)))
          ; code de la mort : celui de st-fatal!, sinon 100 + st-abort (abandon sans erreur fatale ;
          ; world-dead-code, partagé, garderait celui d'une mort précédente)
          (if (= r -1) (set-world-code! w (if world-dead world-dead-code (+ 100 st-abort))))
          (world-leave! w)
          (set-world-state! w (cond ((= r 1) world-done) ((= r 0) world-suspended) (else world-dead-state)))
          r))))

; charge un texte source (syntaxe du chargeur : classes, extend, Eval) dans w : 1 tout s'est bien
; passé, 0 erreurs (messages « error line N: … » dans la sortie du monde), -1 mort (quota, temps,
; erreur fatale), -2 source trop grande ; refusé (primitive) dans un monde scellé
(define (world-load! w src)
  (if (and (> (world-srcmax w) 0) (> (str-len src) (world-srcmax w)))
      -2
      (begin
        (world-enter! w)
        (set-world-reason! w 0)
        (set! world-deadline (if (> (world-timemax w) 0) (+ (clock) (world-timemax w)) 0))
        (set! st-abort 0)
        (gc-ensure! (+ 65536 (* 64 (str-len src))))
        (let ((ok (st-load! src)))
          (let ((r (cond (world-dead -1) (ok 1) (else 0))))
            (if world-dead (set-world-code! w world-dead-code))
            (set! st-abort 0)
            (world-leave! w)
            (set-world-state! w (if (= r -1) world-dead-state world-done))
            (set-world-result! w 0)
            r)))))

; --- primitives (classe World, 98-world.st) : 191-199
(define (world-copy-out! w v)
  ; copie la valeur v du monde w dans l'hôte (actif) ; 0 si elle dépasse la limite de réponse
  (world-enter! w)
  (let ((k (wconsts-current)))
    (world-leave! w)
    (let ((size (world-copy-size k v 0)))
      (if (or (< size 0) (and (> (world-copymax w) 0) (> size (world-copymax w))))
          0
          (begin
            (gc-ensure! (+ 64 size))
            (world-copy k v))))))

(define (run-prim7! n argc)
  (let ((rcv (arg! argc 0)))
    (cond
      ((= n 191)
       ; World class>>primNew: octets : poignée (SmallInteger) ou nil
       (let ((sz (arg! argc 1)))
         (if (and (int? sz) (> (int-val sz) 0) (= world-cur 0))
             (let ((w (world-new! (& (int-val sz) -8))))
               (prim-return! argc (if (= w 0) st-nil (world-register! w))))
             0)))
      ((= n 192)
       ; World class>>primRun: poignée source: texte-ou-nil budget: n → 1 terminé, 0 suspendu,
       ; -1 mort, -2 erreur de compilation (nil : reprendre l'évaluation suspendue)
       (let ((w (world-at (arg! argc 1))) (s (arg! argc 2)) (b (arg! argc 3)))
         (if (and w (int? b) (> (int-val b) 0) (= world-cur 0) (!= (world-state w) world-dead-state)
                  (or (bytes-obj? s) (and (= s st-nil) (= (world-state w) world-suspended))))
             (let ((src (if (= s st-nil) 0 (oop-cstr s))))
               (prim-return! argc (st-int (world-run! w src (int-val b)))))
             0)))
      ((= n 193)
       (let ((w (world-at (arg! argc 1))))
         (if w (prim-return! argc (st-int (world-state w))) 0)))
      ((= n 194)
       ; sortie capturée depuis le dernier appel (vidée)
       (let ((w (world-at (arg! argc 1))))
         (if w
             (begin
               (gc-ensure! (+ 64 (sb-len (world-out w))))
               (let ((w (world-at (arg! argc 1))))
                 (let ((r (st-string (sb-str (world-out w)))))
                   (set-sbuf-len! (world-out w) 0)
                   (aset! u8 (sbuf-data (world-out w)) 0 0)
                   (prim-return! argc r))))
             0)))
      ((= n 195)
       ; valeur de la dernière évaluation terminée, copiée (échec si elle n'est pas copiable)
       (let ((w (world-at (arg! argc 1))))
         (if (and w (= (world-state w) world-done) (= world-cur 0))
             (let ((r (if (world-result w) (world-copy-out! w (world-result w)) st-nil)))
               (if (= r 0) 0 (prim-return! argc r)))
             0)))
      ((= n 196)
       ; World class>>primAt: poignée name: nom → copie de la globale de l'invité (nil si absente)
       (let ((w (world-at (arg! argc 1))) (nm (arg! argc 2)))
         (if (and w (bytes-obj? nm) (= world-cur 0) (!= (world-state w) world-dead-state))
             (let ((name (oop-cstr nm)) (v 0))
               (world-enter! w)
               (let ((a (global-find name)))
                 (set! v (if a (oop-at a 1) st-nil))
                 (world-leave! w))
               (let ((r (world-copy-out! w v)))
                 (if (= r 0) 0 (prim-return! argc r))))
             0)))
      ((= n 197)
       ; World class>>primAt: poignée name: nom put: valeur → globale de l'invité (copie)
       (let ((w (world-at (arg! argc 1))) (nm (arg! argc 2)) (v (arg! argc 3)))
         (if (and w (bytes-obj? nm) (= world-cur 0) (!= (world-state w) world-dead-state))
             (let ((k (wconsts-current)) (name (oop-cstr nm)))
               (let ((size (world-copy-size k v 0)))
                 (if (< size 0)
                     0
                     (begin
                       (world-enter! w)
                       (gc-ensure! (+ 4096 size))
                       (global-define! name (world-copy k v))
                       (world-leave! w)
                       (prim-return! argc (arg! argc 3))))))
             0)))
      ((= n 198)
       ; message d'erreur de compilation de la dernière évaluation, ou nil
       (let ((w (world-at (arg! argc 1))))
         (if w
             (begin
               (gc-ensure! 1024)
               (let ((w (world-at (arg! argc 1))))
                 (prim-return! argc (if (world-msg w) (st-string (world-msg w)) st-nil))))
             0)))
      ((= n 199)
       ; code de l'erreur fatale d'un monde mort (2 tas plein, 3 doesNotUnderstand, 4 mémoire Lisp,
       ; 9 erreur), 0 sinon
       (let ((w (world-at (arg! argc 1))))
         (if w (prim-return! argc (st-int (world-code w))) 0)))
      ((= n 201)
       ; World class>>primConfigure: poignée key: k value: n : 1 quota de mémoire Lisp (octets),
       ; 2 sortie max, 3 réponse max (octets), 4 temps max d'une évaluation (µs), 5 source max,
       ; 6 scellé (0/1) ; 0 = sans limite
       (let ((w (world-at (arg! argc 1))) (k (arg! argc 2)) (v (arg! argc 3)))
         (if (and w (int? k) (int? v) (>= (int-val v) 0) (= world-cur 0))
             (let ((x (int-val v)) (key (int-val k)))
               (cond ((= key 1) (set-world-mquota! w x))
                     ((= key 2) (set-world-outmax! w x))
                     ((= key 3) (set-world-copymax! w x))
                     ((= key 4) (set-world-timemax! w x))
                     ((= key 5) (set-world-srcmax! w x))
                     ((= key 6) (set-world-sealed! w (!= x 0))))
               (if (and (>= key 1) (<= key 6)) (prim-return! argc v) 0))
             0)))
      ((= n 202)
       ; World class>>primClone: poignée-ou-nil size: octets from: source-ou-nil : nouveau monde
       ; (nil) ou remise à zéro du monde (mêmes blocs, même taille ; limites gardées), clone de
       ; l'hôte (nil) ou du monde source ; poignée ou nil
       (let ((h (arg! argc 1)) (sz (arg! argc 2)) (sh (arg! argc 3)))
         (let ((w (if (= h st-nil) 0 (world-at h))) (srcw (if (= sh st-nil) 0 (world-at sh))))
           (if (and (int? sz) (> (int-val sz) 0) (= world-cur 0)
                    (or (= h st-nil) w) (or (= sh st-nil) (and srcw (!= (world-state srcw) world-dead-state)))
                    (or (= w 0) (!= w srcw)))
               (let ((r (world-clone! w (& (int-val sz) -8) srcw)))
                 (prim-return! argc (cond ((= r 0) st-nil) (w (arg! argc 1)) (else (world-register! r)))))
               0))))
      ((= n 210)
       ; SystemDictionary>>lispMemory → #(octets utilisés octets libres) de la mémoire Lisp (malloc)
       (gc-ensure! 64)
       (let ((a (array-new 2)))
         (oop-at-put! a 0 (st-int (- heap-ptr (heap-base))))
         (oop-at-put! a 1 (st-int (- (heap-end) heap-ptr)))
         (prim-return! argc a)))
      ((= n 211)
       ; World class>>primBootTemplateWanted
       (prim-return! argc (st-bool st-boot-template)))
      ((= n 209)
       ; SystemDictionary>>isInContainer
       ; (aussi dans un VmWorld démarré depuis des fichiers : sa boucle de service n'est pas un
       ; processus Smalltalk, pas de tranches de temps)
       (prim-return! argc (st-bool (or world-cur vmw-booted))))
      ((= n 206)
       ; World class>>primBoot: octets into: poignée-ou-nil : monde démarré à vide (nouveau, ou dans
       ; les blocs du monde donné) ; poignée ou nil
       (let ((sz (arg! argc 1)) (h (arg! argc 2)))
         (let ((w0 (if (= h st-nil) 0 (world-at h))))
           (if (and (int? sz) (> (int-val sz) 0) (= world-cur 0) (or (= h st-nil) w0))
               (let ((w (world-boot-into! w0 (& (int-val sz) -8))))
                 (prim-return! argc (cond ((= w 0) st-nil) (w0 (arg! argc 2)) (else (world-register! w)))))
               0))))
      ((= n 207)
       ; World class>>primKernelSource: nom → texte du fichier du noyau chargé au démarrage, ou nil
       (let ((nm (arg! argc 1)))
         (if (bytes-obj? nm)
             (let ((src (kernel-source (oop-cstr nm))))
               (if (= src 0)
                   (prim-return! argc st-nil)
                   (begin (gc-ensure! (+ 64 (str-len src))) (prim-return! argc (st-string src)))))
             0)))
      ((= n 208)
       ; World class>>primKernelNames → Array des noms des fichiers du noyau, dans l'ordre
       (let ((n (if kernel-sources (/ (vec-len kernel-sources) 2) 0)))
         (gc-ensure! (+ 64 (* 8 n) (* 64 n)))
         (let ((a (array-new n)) (i 0))
           (root-add! a)
           (while (< i n)
             (oop-at-put! (root-get (- (vec-len st-roots) 1)) i (st-string (vec-get kernel-sources (* 2 i))))
             (set! i (+ i 1)))
           (let ((r (root-get (- (vec-len st-roots) 1))))
             (set-vec-len! st-roots (- (vec-len st-roots) 1))
             (prim-return! argc r)))))
      ((and (= n 205) (= st-compiler 1)) 0)
      ((= n 205)
       ; SystemDictionary>>primLoadSource: texte : le chargeur dans le monde actif (hôte ou monde
       ; non scellé) depuis une primitive : contexte courant sauvé (racine du GC) et restauré,
       ; messages d'erreur capturés ; nil si tout s'est bien passé, sinon le texte des erreurs
       (let ((s (arg! argc 1)))
         (if (bytes-obj? s)
             (let ((src (strdup (oop-cstr s))) (idx 0) (ok 0) (saved-capture load-capture) (errs (sb-new))
                   (saved-ok load-ok))
               (ctx-save!)
               (set! idx (vec-len st-roots))
               (root-add! ip-ctx)
               (set! load-capture errs)
               (set! ok (st-load! src))
               (set! load-capture saved-capture)
               ; le chargement en cours (celui qui appelle loadSource:) garde son propre état
               (set! load-ok saved-ok)
               (ctx-load! (root-get idx))
               (set-vec-len! st-roots idx)
               (gc-ensure! (+ 64 (sb-len errs)))
               (prim-return! argc (if ok st-nil (st-string (sb-str errs)))))
             0)))
      ((= n 204)
       ; World class>>primLoad: poignée source: texte → 1 / 0 / -1 / -2 (voir world-load!)
       (let ((w (world-at (arg! argc 1))) (s (arg! argc 2)))
         (if (and w (bytes-obj? s) (= world-cur 0) (!= (world-state w) world-dead-state) (not (world-sealed w)))
             (prim-return! argc (st-int (world-load! w (oop-cstr (arg! argc 2)))))
             0)))
      ((= n 203)
       ; World class>>primInfo: poignée key: k : 1 mémoire Lisp utilisée, 2 sortie tronquée (0/1),
       ; 3 raison de la dernière suspension (0 budget, 1 temps), 4 taille du tas ; 11-16 limites
       (let ((w (world-at (arg! argc 1))) (k (arg! argc 2)))
         (if (and w (int? k))
             (let ((key (int-val k)))
               (prim-return! argc (st-int (cond ((= key 1) (world-mused w)) ((= key 2) (world-outcut w))
                                               ((= key 3) (world-reason w)) ((= key 4) (world-size w))
                                               ((= key 11) (world-mquota w)) ((= key 12) (world-outmax w))
                                               ((= key 13) (world-copymax w)) ((= key 14) (world-timemax w))
                                               ((= key 15) (world-srcmax w)) ((= key 16) (if (world-sealed w) 1 0))
                                               (else -1)))))
             0)))
      (else prim-unknown))))
