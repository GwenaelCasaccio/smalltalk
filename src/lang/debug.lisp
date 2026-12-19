; --- Introspection du programme par lui-même (prélude, après stdlib.lisp).
; Métadonnées de débogage du compilateur (op Sys DEBUG_INFO, format LDBG1 de src/lang/debug.rs),
; cadres de la pile (frame-pointer), code (op Sys CODE_READ) et désassembleur. Rien n'est lu
; avant le premier usage ; la mémoire prise (xmalloc) n'est jamais rendue. Les textes sont
; écrits dans un `sbuf` (`dbg-…-into!`) ; `dbg-backtrace`, `dbg-disasm`… les affichent.
; Toutes les fonctions et globales commencent par `dbg-`.

(define dbg-op-fetch 21)
(define dbg-op-info 61)
(define dbg-op-code-read 62)
(define dbg-op-code-size 63)

; source : nom (chaîne), texte dans le tampon des métadonnées (sans 0 final) et sa longueur
(struct dbg-file name text len)
; fonction : vecteurs de chaînes pour params et locals, de rangs pour inlined, de cellules pour folded
(struct dbg-fn name entry end params locals file line end-line inlined folded)
; globale : adresse en octets ; flags : 1 = liaison cachée (let du niveau principal), 2 = pliée
(struct dbg-global name addr flags)
; champ : kind 0-6 = i8 u8 i16 u16 i32 u32 mot, 7 = structure incluse (type = son nom)
(struct dbg-field name offset kind type)
(struct dbg-struct name size align file line fields)

(define dbg-ready 0)
(define dbg-buf 0)
(define dbg-pos 0)
(define dbg-files 0)
(define dbg-fns 0)
; table des lignes : trois mots par entrée (adresse, rang de la source, ligne)
(define dbg-lines 0)
(define dbg-globals 0)
(define dbg-structs 0)

(define (dbg-byte)
  (let ((b (load u8 (+ dbg-buf dbg-pos))))
    (set! dbg-pos (+ dbg-pos 1))
    b))

(define (dbg-uint)
  (let ((v 0) (shift 0) (b 128))
    (while (>= b 128)
      (set! b (dbg-byte))
      (set! v (| v (<< (& b 127) shift)))
      (set! shift (+ shift 7)))
    v))

(define (dbg-str)
  (let ((n (dbg-uint)) (p 0))
    (set! p (xmalloc (+ n 1)))
    (mem-copy! p (+ dbg-buf dbg-pos) n)
    (store u8 (+ p n) 0)
    (set! dbg-pos (+ dbg-pos n))
    p))

(define (dbg-strs)
  (let ((n (dbg-uint)) (v (vec-new)))
    (while (> n 0)
      (vec-push! v (dbg-str))
      (set! n (- n 1)))
    v))

(define (dbg-uints)
  (let ((n (dbg-uint)) (v (vec-new)))
    (while (> n 0)
      (vec-push! v (dbg-uint))
      (set! n (- n 1)))
    v))

(define (dbg-read-files!)
  (let ((n (dbg-uint)))
    (while (> n 0)
      (let ((f (xmalloc (sizeof dbg-file))) (len 0))
        (set-dbg-file-name! f (dbg-str))
        (set! len (dbg-uint))
        (set-dbg-file-text! f (+ dbg-buf dbg-pos))
        (set-dbg-file-len! f len)
        (set! dbg-pos (+ dbg-pos len))
        (vec-push! dbg-files f))
      (set! n (- n 1)))))

(define (dbg-read-functions!)
  (let ((n (dbg-uint)))
    (while (> n 0)
      (let ((f (xmalloc (sizeof dbg-fn))))
        (set-dbg-fn-name! f (dbg-str))
        (set-dbg-fn-entry! f (dbg-uint))
        (set-dbg-fn-end! f (dbg-uint))
        (set-dbg-fn-params! f (dbg-strs))
        (set-dbg-fn-locals! f (dbg-strs))
        (set-dbg-fn-file! f (dbg-uint))
        (set-dbg-fn-line! f (dbg-uint))
        (set-dbg-fn-end-line! f (dbg-uint))
        (set-dbg-fn-inlined! f (dbg-uints))
        (set-dbg-fn-folded! f (dbg-uints))
        (vec-push! dbg-fns f))
      (set! n (- n 1)))))

(define (dbg-read-lines!)
  (let ((n (dbg-uint)))
    (while (> n 0)
      (vec-push! dbg-lines (dbg-uint))
      (vec-push! dbg-lines (dbg-uint))
      (vec-push! dbg-lines (dbg-uint))
      (set! n (- n 1)))))

(define (dbg-read-globals!)
  (let ((n (dbg-uint)))
    (while (> n 0)
      (let ((g (xmalloc (sizeof dbg-global))))
        (set-dbg-global-name! g (dbg-str))
        (set-dbg-global-addr! g (dbg-uint))
        (set-dbg-global-flags! g (dbg-uint))
        (vec-push! dbg-globals g))
      (set! n (- n 1)))))

(define (dbg-read-structs!)
  (let ((n (dbg-uint)))
    (while (> n 0)
      (let ((s (xmalloc (sizeof dbg-struct))) (nf 0) (fields (vec-new)))
        (set-dbg-struct-name! s (dbg-str))
        (set-dbg-struct-size! s (dbg-uint))
        (set-dbg-struct-align! s (dbg-uint))
        (set-dbg-struct-file! s (dbg-uint))
        (set-dbg-struct-line! s (dbg-uint))
        (set! nf (dbg-uint))
        (while (> nf 0)
          (let ((fl (xmalloc (sizeof dbg-field))))
            (set-dbg-field-name! fl (dbg-str))
            (set-dbg-field-offset! fl (dbg-uint))
            (set-dbg-field-kind! fl (dbg-uint))
            (set-dbg-field-type! fl (if (= (dbg-field-kind fl) 7) (dbg-str) 0))
            (vec-push! fields fl))
          (set! nf (- nf 1)))
        (set-dbg-struct-fields! s fields)
        (vec-push! dbg-structs s))
      (set! n (- n 1)))))

; lit les métadonnées au premier appel ; 1 si elles sont disponibles
(define (dbg-load!)
  (if (= dbg-ready 0)
      (let ((n (sys dbg-op-info 0 0 0 0)))
        (if (< n 0)
            (set! dbg-ready -1)
            (begin
              (set! dbg-buf (xmalloc n))
              (sys dbg-op-fetch dbg-buf n 0 0)
              (set! dbg-pos 6)
              (set! dbg-files (vec-new))
              (set! dbg-fns (vec-new))
              (set! dbg-lines (vec-new))
              (set! dbg-globals (vec-new))
              (set! dbg-structs (vec-new))
              (dbg-read-files!)
              (dbg-read-functions!)
              (dbg-read-lines!)
              (dbg-read-globals!)
              (dbg-read-structs!)
              (set! dbg-ready 1)))))
  (= dbg-ready 1))

; --- recherches (0 si absent ; les métadonnées sont lues au besoin)

(define (dbg-function-count) (if (dbg-load!) (vec-len dbg-fns) 0))
(define (dbg-function i) (vec-get dbg-fns i))

; fonction qui contient l'adresse `ip` (recherche dichotomique sur les entrées)
(define (dbg-function-at ip)
  (if (dbg-load!)
      (let ((lo 0) (hi (vec-len dbg-fns)) (f 0))
        (while (< lo hi)
          (let ((mid (>> (+ lo hi) 1)))
            (if (<= (dbg-fn-entry (vec-get dbg-fns mid)) ip)
                (set! lo (+ mid 1))
                (set! hi mid))))
        (if (> lo 0)
            (begin
              (set! f (vec-get dbg-fns (- lo 1)))
              (if (< ip (dbg-fn-end f)) f 0))
            0))
      0))

; la définition la plus récente (une fonction redéfinie à l'exécution garde ses anciennes)
(define (dbg-function-named s)
  (let ((i (- (dbg-function-count) 1)) (r 0))
    (while (and (= r 0) (>= i 0))
      (if (= (strcmp (dbg-fn-name (vec-get dbg-fns i)) s) 0) (set! r (vec-get dbg-fns i)))
      (set! i (- i 1)))
    r))

(define (dbg-global-named s)
  (let ((i (- (if (dbg-load!) (vec-len dbg-globals) 0) 1)) (r 0))
    (while (and (= r 0) (>= i 0))
      (if (= (strcmp (dbg-global-name (vec-get dbg-globals i)) s) 0) (set! r (vec-get dbg-globals i)))
      (set! i (- i 1)))
    r))

(define (dbg-global-value g) (load (dbg-global-addr g)))

(define (dbg-struct-named s)
  (let ((i 0) (n (if (dbg-load!) (vec-len dbg-structs) 0)) (r 0))
    (while (and (= r 0) (< i n))
      (if (= (strcmp (dbg-struct-name (vec-get dbg-structs i)) s) 0) (set! r (vec-get dbg-structs i)))
      (set! i (+ i 1)))
    r))

; rang de l'entrée de la table des lignes de l'instruction en cours à `ip`, ou -1
(define (dbg-line-entry ip)
  (let ((f (dbg-function-at ip)) (lo 0) (hi 0) (i -1))
    (if f
        (begin
          (set! hi (/ (vec-len dbg-lines) 3))
          (while (< lo hi)
            (let ((mid (>> (+ lo hi) 1)))
              (if (<= (vec-get dbg-lines (* 3 mid)) ip)
                  (set! lo (+ mid 1))
                  (set! hi mid))))
          (if (and (> lo 0) (>= (vec-get dbg-lines (* 3 (- lo 1))) (dbg-fn-entry f)))
              (set! i (- lo 1)))))
    i))

; ligne (0 si inconnue) et nom de la source (0 si inconnue) de l'instruction en cours à `ip`
(define (dbg-line-at ip)
  (let ((e (dbg-line-entry ip)))
    (if (< e 0) 0 (vec-get dbg-lines (+ (* 3 e) 2)))))

(define (dbg-source-at ip)
  (let ((e (dbg-line-entry ip)))
    (if (< e 0) 0 (dbg-file-name (vec-get dbg-files (vec-get dbg-lines (+ (* 3 e) 1)))))))

; --- texte

; écriture décimale (i64 entier, minimum compris)
(define (dbg-sb-neg! b n)
  (if (<= n -10) (dbg-sb-neg! b (/ n 10)))
  (sb-putc! b (- 48 (mod n 10))))

(define (dbg-sb-int! b n)
  (if (< n 0)
      (begin (sb-putc! b 45) (dbg-sb-neg! b n))
      (dbg-sb-neg! b (- n)))
  b)

; au moins 4 chiffres (zéros devant), comme le désassembleur de la VM
(define (dbg-sb-pad4! b n)
  (if (< n 1000) (sb-putc! b 48))
  (if (< n 100) (sb-putc! b 48))
  (if (< n 10) (sb-putc! b 48))
  (dbg-sb-int! b n))

; nouveau tampon vide (réutilisé : son contenu est valable jusqu'au prochain usage)
(define dbg-out 0)
(define (dbg-out-reset!)
  (if (= dbg-out 0) (set! dbg-out (sb-new)))
  (set-sbuf-len! dbg-out 0)
  (store u8 (sbuf-data dbg-out) 0)
  dbg-out)

; --- cadres de la pile : [args][adresse de retour][ancien fp][nargs] <- fp
(define (dbg-caller-fp fp) (load (* 8 (- fp 2))))
(define (dbg-caller-ip fp) (- (load (* 8 (- fp 3))) 1))
(define (dbg-frame-nargs fp) (load (* 8 (- fp 1))))
; fin (exclue, en cellules) des cases de l'appelant du cadre `fp` : début des arguments de `fp`
(define (dbg-caller-limit fp) (- fp 3 (dbg-frame-nargs fp)))

; valeur du i-ème paramètre (à partir de 0) de la fonction `f` dans le cadre `fp`
(define (dbg-param-value f fp i)
  (load (* 8 (+ (- fp 3 (vec-len (dbg-fn-params f))) i))))
; valeur du k-ième local dans le cadre `fp`
(define (dbg-local-value fp k) (load (* 8 (+ fp k))))

; `nom+décalage (fichier:ligne) a=1 b=?` (au plus 16 variables, puis `…(+n)`) pour l'instruction
; `ip` du cadre `fp` dont les cases s'arrêtent avant `limit` ; même texte que
; `DebugInfo::frame_line` côté Rust
(define (dbg-frame-into! b ip fp limit)
  (let ((f (dbg-function-at ip)) (src (dbg-source-at ip)) (nv 0) (shown 0) (np 0) (i 0))
    (if f
        (begin (sb-puts! b (dbg-fn-name f)) (sb-putc! b 43) (dbg-sb-int! b (- ip (dbg-fn-entry f))))
        (dbg-sb-int! b ip))
    (if src
        (begin
          (sb-puts! b " (")
          (sb-puts! b src)
          (sb-putc! b 58)
          (dbg-sb-int! b (dbg-line-at ip))
          (sb-putc! b 41)))
    (if (and f (!= f (dbg-function 0)))
        (begin
          (set! np (vec-len (dbg-fn-params f)))
          (set! nv (+ np (vec-len (dbg-fn-locals f))))
          (while (< i nv)
            (if (< shown 16)
                (begin
                  (sb-putc! b 32)
                  (if (< i np)
                      (begin
                        (sb-puts! b (vec-get (dbg-fn-params f) i))
                        (sb-putc! b 61)
                        (dbg-sb-int! b (dbg-param-value f fp i)))
                      (begin
                        (sb-puts! b (vec-get (dbg-fn-locals f) (- i np)))
                        (sb-putc! b 61)
                        (if (< (+ fp (- i np)) limit)
                            (dbg-sb-int! b (dbg-local-value fp (- i np)))
                            (sb-putc! b 63))))
                  (set! shown (+ shown 1))))
            (set! i (+ i 1)))
          (if (> nv 16)
              (begin (sb-puts! b " …(+") (dbg-sb-int! b (- nv 16)) (sb-putc! b 41)))))
    b))

; pile d'appels à partir de l'appelant du cadre `fp` (une ligne `#n …` par cadre) ; rend le
; nombre de cadres
(define (dbg-backtrace-from! b fp)
  (let ((depth 0) (limit (dbg-caller-limit fp)) (ip (dbg-caller-ip fp)) (cfp (dbg-caller-fp fp)) (more 1))
    (while more
      (sb-putc! b 35)
      (dbg-sb-int! b depth)
      (sb-putc! b 32)
      (dbg-frame-into! b ip cfp limit)
      (sb-putc! b 10)
      (set! depth (+ depth 1))
      (if (< cfp 3)
          (set! more 0)
          (begin
            (set! limit (dbg-caller-limit cfp))
            (set! ip (dbg-caller-ip cfp))
            (set! cfp (dbg-caller-fp cfp)))))
    depth))

; pile d'appels de l'appelant de `dbg-backtrace-into!`
(define (dbg-backtrace-into! b)
  (dbg-backtrace-from! b (frame-pointer))
  (return b))

; affiche la pile d'appels de l'appelant ; rend le nombre de cadres
(define (dbg-backtrace)
  (let ((b (dbg-out-reset!)) (n 0))
    (set! n (dbg-backtrace-from! b (frame-pointer)))
    (put-str (sb-str b))
    (return n)))

; --- structures : `nom{champ=valeur …}` (structures incluses entre accolades)
(define (dbg-field-value p kind)
  (cond ((= kind 0) (load i8 p))
        ((= kind 1) (load u8 p))
        ((= kind 2) (load i16 p))
        ((= kind 3) (load u16 p))
        ((= kind 4) (load i32 p))
        ((= kind 5) (load u32 p))
        (else (load p))))

(define (dbg-describe-into! b p sname)
  (let ((s (dbg-struct-named sname)) (i 0) (fl 0))
    (sb-puts! b sname)
    (if s
        (begin
          (sb-putc! b 123)
          (while (< i (vec-len (dbg-struct-fields s)))
            (set! fl (vec-get (dbg-struct-fields s) i))
            (if (> i 0) (sb-putc! b 32))
            (sb-puts! b (dbg-field-name fl))
            (sb-putc! b 61)
            (if (= (dbg-field-kind fl) 7)
                (dbg-describe-into! b (+ p (dbg-field-offset fl)) (dbg-field-type fl))
                (dbg-sb-int! b (dbg-field-value (+ p (dbg-field-offset fl)) (dbg-field-kind fl))))
            (set! i (+ i 1)))
          (sb-putc! b 125))
        (sb-puts! b "?"))
    b))

(define (dbg-describe p sname)
  (put-str (sb-str (dbg-describe-into! (dbg-out-reset!) p sname)))
  0)

; --- source d'une fonction : ses lignes, du `define` à la parenthèse fermante
(define (dbg-source-into! b f)
  (let ((file (vec-get dbg-files (dbg-fn-file f))) (p 0) (end 0) (line 1) (stop 0))
    (set! p (dbg-file-text file))
    (set! end (+ p (dbg-file-len file)))
    (while (and (< p end) (< line (dbg-fn-line f)))
      (if (= (load u8 p) 10) (set! line (+ line 1)))
      (set! p (+ p 1)))
    (set! stop p)
    (while (and (< stop end) (<= line (dbg-fn-end-line f)))
      (if (= (load u8 stop) 10) (set! line (+ line 1)))
      (set! stop (+ stop 1)))
    ; sans le saut de ligne final
    (if (and (> stop p) (= (load u8 (- stop 1)) 10)) (set! stop (- stop 1)))
    (if (> (dbg-fn-line f) 0) (sb-putn! b p (- stop p)))
    b))

; --- code : instructions encodées en trois mots (opcode, a, b), voir Instr::encode
(define dbg-code 0)
(define dbg-code-cap 0)
(define dbg-arg 0)

(define (dbg-code-size) (sys dbg-op-code-size 0 0 0 0))

; lit `n` instructions à partir de `start` dans le tampon `dbg-code` ; rend le nombre lu
(define (dbg-read-code! start n)
  (let ((got 0))
    (if (= dbg-arg 0) (set! dbg-arg (sb-new)))
    (set-sbuf-len! dbg-arg 0)
    (dbg-sb-int! dbg-arg start)
    (sb-putc! dbg-arg 32)
    (dbg-sb-int! dbg-arg n)
    (set! got (sys dbg-op-code-read (sb-str dbg-arg) (sb-len dbg-arg) 0 0))
    (if (> (* 24 got) dbg-code-cap)
        (begin
          (set! dbg-code-cap (* 24 got))
          (set! dbg-code (xmalloc dbg-code-cap))))
    (sys dbg-op-fetch dbg-code (* 24 got) 0 0)
    got))

(define (dbg-code-op i) (aref dbg-code (* 3 i)))
(define (dbg-code-a i) (aref dbg-code (+ (* 3 i) 1)))
(define (dbg-code-b i) (aref dbg-code (+ (* 3 i) 2)))

; mnémoniques par opcode, et genre de l'opérande : 0 aucun, 1 entier signé, 2 entier non signé,
; 3 cible de saut, 4 appel (adresse et nombre d'arguments)
(define dbg-mnemonics-text "nop halt push pop dup print putchar readkey flush termsize sti cli set_handler raise set_irq_key set_quantum clock idle idle_quiet input_ready sys trap add sub mul div mod neg add_ovf sub_ovf mul_ovf and or xor not shl shr shru eq neq gt gte lt lte jump jmp_if_true jmp_if_false alloc free load_local store_local load store load8 load16 load32 load8s load16s load32s store8 store16 store32 mem_copy mem_fill mem_cmp str_len mem_find mem_hash cas xchg fetch_add fetch_and fetch_or fetch_xor call ret call_indirect fp fadd fsub fmul fdiv fneg flt flte feq itof ftoi fmath fbin ftotext texttof jump_table irq_wanted")
(define dbg-operand-kinds "0010000000000000000002000000000000000000000033322110000000000000000000000042200000000000000020")
(define dbg-mnemonics 0)

(define (dbg-mnemonic op)
  (if (= dbg-mnemonics 0)
      (let ((s (strdup dbg-mnemonics-text)) (i 0) (start 0))
        (set! dbg-mnemonics (vec-new))
        (while (load u8 (+ s i))
          (if (= (load u8 (+ s i)) 32)
              (begin
                (store u8 (+ s i) 0)
                (vec-push! dbg-mnemonics (+ s start))
                (set! start (+ i 1))))
          (set! i (+ i 1)))
        (vec-push! dbg-mnemonics (+ s start))))
  (vec-get dbg-mnemonics op))

(define (dbg-operand-kind op) (- (load u8 (+ dbg-operand-kinds op)) 48))

(define (dbg-opcode-count) (str-len dbg-operand-kinds))

; nom d'une adresse de code : la fonction qui y commence, sinon `L0012`
(define (dbg-target-into! b a)
  (let ((f (dbg-function-at a)))
    (if (and f (= (dbg-fn-entry f) a))
        (sb-puts! b (dbg-fn-name f))
        (begin (sb-putc! b 76) (dbg-sb-pad4! b a)))
    b))

; texte d'une instruction (opérandes bruts si `symbolic` est 0, comme `Display` de Instr ;
; sinon cibles par nom, comme le désassembleur de la VM)
(define (dbg-instr-into! b op x y symbolic)
  (let ((k (dbg-operand-kind op)))
    (sb-puts! b (dbg-mnemonic op))
    (cond ((= k 1) (sb-putc! b 32) (dbg-sb-int! b x))
          ((= k 2) (sb-putc! b 32) (dbg-sb-int! b x))
          ((= k 3) (sb-putc! b 32) (if symbolic (dbg-target-into! b x) (dbg-sb-int! b x)))
          ((= k 4)
           (sb-putc! b 32)
           (if symbolic (dbg-target-into! b x) (dbg-sb-int! b x))
           (sb-putc! b 32)
           (dbg-sb-int! b y)))
    b))

; listing des instructions [start, end) : même texte que le désassembleur de la VM (en-tête au
; début d'une fonction, étiquette `L0012:` sur une cible de saut de ce code)
(define (dbg-disasm-range-into! b start end)
  (let ((n (dbg-read-code! start (- end start))) (targets (hash-new 0)) (i 0) (ip 0) (op 0) (f 0))
    (while (< i n)
      (set! op (dbg-code-op i))
      (if (= (dbg-operand-kind op) 3) (hash-put! targets (+ (dbg-code-a i) 1) 1))
      (set! i (+ i 1)))
    (set! i 0)
    (while (< i n)
      (set! ip (+ start i))
      (set! f (dbg-function-at ip))
      (cond ((and f (= (dbg-fn-entry f) ip))
             (sb-puts! b (dbg-fn-name f))
             (sb-puts! b ":\n"))
            ((hash-has targets (+ ip 1))
             (sb-putc! b 76)
             (dbg-sb-pad4! b ip)
             (sb-puts! b ":\n")))
      (sb-puts! b "  ")
      (dbg-sb-pad4! b ip)
      (sb-puts! b "  ")
      (dbg-instr-into! b (dbg-code-op i) (dbg-code-a i) (dbg-code-b i) 1)
      (sb-putc! b 10)
      (set! i (+ i 1)))
    b))

(define (dbg-disasm-into! b f) (dbg-disasm-range-into! b (dbg-fn-entry f) (dbg-fn-end f)))

; affiche le listing de la fonction nommée `name` ; rend 0 si elle est inconnue
(define (dbg-disasm name)
  (let ((f (dbg-function-named name)))
    (if f (put-str (sb-str (dbg-disasm-into! (dbg-out-reset!) f))))
    (if f 1 0)))

; --- code ajouté à l'exécution (ops Sys CODE_APPEND, CODE_PATCH) : tampon d'instructions
; encodées (24 octets chacune : opcode, a, b), puis ajout à la fin du code ou remplacement
(define dbg-op-code-append 64)
(define dbg-op-code-patch 65)

(define (dbg-code-new) (sb-new))

(define (dbg-sb-word! b w)
  (let ((i 0))
    (while (< i 8)
      (sb-putc! b (& (>>> w (* 8 i)) 255))
      (set! i (+ i 1)))
    b))

; ajoute une instruction au tampon ; rend son rang dans le tampon
(define (dbg-code-emit! b op x y)
  (dbg-sb-word! b op)
  (dbg-sb-word! b x)
  (dbg-sb-word! b y)
  (- (/ (sb-len b) 24) 1))

(define (dbg-code-count b) (/ (sb-len b) 24))

; adresse que prendra la prochaine instruction ajoutée
(define (dbg-code-next) (dbg-code-size))

; ajoute le tampon à la fin du code : adresse de sa première instruction, ou -22 (EINVAL :
; instruction inconnue, cible de saut ou d'appel hors du code)
(define (dbg-code-append! b) (sys dbg-op-code-append (sb-str b) (sb-len b) 0 0))

; remplace l'instruction à l'adresse `addr` : 0, ou -22
(define (dbg-code-patch! addr op x y)
  (let ((b (dbg-code-new)))
    (dbg-code-emit! b op x y)
    (if (= dbg-arg 0) (set! dbg-arg (sb-new)))
    (set-sbuf-len! dbg-arg 0)
    (dbg-sb-int! dbg-arg addr)
    (sys dbg-op-code-patch (sb-str dbg-arg) (sb-len dbg-arg) (sb-str b) (sb-len b))))

; opcode d'un mnémonique (`push`, `call`…), ou -1
(define (dbg-opcode name)
  (let ((op 0) (n (dbg-opcode-count)) (r -1))
    (while (and (< r 0) (< op n))
      (if (= (strcmp (dbg-mnemonic op) name) 0) (set! r op))
      (set! op (+ op 1)))
    r))

; --- compilation à l'exécution (op Sys LISP_COMPILE : le compilateur du programme comme service)
; Une unité (fonctions, globales, structures, expressions) est compilée contre ce qui existe ;
; une fonction redéfinie remplace l'ancienne partout (saut à ses anciennes entrées), ses
; dépendants (inlining, globales pliées, arité) sont recompilés. Les métadonnées déjà lues sont
; complétées.
(define dbg-op-lisp-compile 66)
(define dbg-op-len 20)
(define dbg-compile-message 0)

; ajoute aux métadonnées lues celles du tampon `blob` (format LDBG1, mêmes rangs)
(define (dbg-merge! blob)
  (set! dbg-buf blob)
  (set! dbg-pos 6)
  (dbg-read-files!)
  (dbg-read-functions!)
  (dbg-read-lines!)
  (dbg-read-globals!)
  (dbg-read-structs!)
  0)

; compile l'unité `src` nommée `name` : adresse de sa fonction d'initialisation (à appeler sans
; argument), ou -1 (message dans dbg-compile-message)
(define (dbg-compile! name src) (dbg-compile-at! name 1 src))

; place demandée par un message « …: strings need N bytes, buffer has M » (dépendants recompilés
; avec leurs chaînes : le tampon dimensionné d'après l'unité ne suffit pas), ou -1
(define (dbg-strings-needed msg)
  (let ((p (mem-find msg (strlen msg) ": strings need " 15)) (v 0) (q 0))
    (if (< p 0)
        -1
        (begin
          (set! q (+ msg p 15))
          (while (and (>= (load u8 q) 48) (<= (load u8 q) 57))
            (set! v (+ (* v 10) (- (load u8 q) 48)))
            (set! q (+ q 1)))
          v))))

; même chose, le texte commençant à la ligne `line` de la source `name` (fonction recompilée
; depuis son fichier : mêmes noms de source et numéros de ligne) ; tampon des chaînes agrandi et
; compilation refaite une fois s'il ne suffit pas
; compilateur des unités : 0 = le service de la VM (compilateur Rust) ; sinon l'adresse d'une
; fonction (nom ligne source) → entrée ou -1 (dbg-compile-message), par exemple le compilateur Lisp
; écrit en Lisp (lc-use!)
(define dbg-compiler 0)

(define (dbg-compile-at! name line src)
  (if dbg-compiler (return (call dbg-compiler name line src)))
  (return (dbg-compile-by-service! name line src)))

(define (dbg-compile-by-service! name line src)
  (let ((r (dbg-compile-try! name line src (+ 64 (* 2 (strlen src))))) (need 0))
    (if (< r 0)
        (begin
          (set! need (dbg-strings-needed dbg-compile-message))
          (if (> need 0) (set! r (dbg-compile-try! name line src need)))))
    r))

(define (dbg-compile-try! name line src cap)
  (let ((n (strlen src)) (buf 0) (r 0) (len 0) (blob 0) (a (sb-new)))
    (set! buf (xmalloc cap))
    (dbg-sb-int! a buf)
    (sb-putc! a 32)
    (dbg-sb-int! a cap)
    (sb-putc! a 32)
    (dbg-sb-int! a line)
    (sb-putc! a 32)
    (sb-puts! a name)
    (set! r (sys dbg-op-lisp-compile src n (sb-str a) (sb-len a)))
    (sb-free! a)
    (set! len (sys dbg-op-len 0 0 0 0))
    (set! blob (xmalloc (+ len 1)))
    (sys dbg-op-fetch blob len 0 0)
    (store u8 (+ blob len) 0)
    ; rendus : le tampon des chaînes d'une unité refusée (aucun code n'y pointe), les métadonnées
    ; ajoutées si elles ne sont pas fusionnées (les textes des sources fusionnés pointent dedans)
    (if (< r 0)
        (begin (free buf) (set! dbg-compile-message blob) -1)
        (begin
          (if (= dbg-ready 1) (dbg-merge! blob) (free blob))
          r))))

; compile puis exécute l'unité : valeur de sa dernière forme ; dbg-eval-ok vaut 0 en cas
; d'erreur de compilation (message dans dbg-compile-message, valeur 0)
(define dbg-eval-ok 0)
(define (dbg-eval name src) (dbg-eval-at name 1 src))

(define (dbg-eval-at name line src)
  (let ((entry (dbg-compile-at! name line src)))
    (set! dbg-eval-ok (>= entry 0))
    (if (>= entry 0) (call entry) 0)))

; --- traces : une fonction tracée est redéfinie (compilation à l'exécution) avec un appel au
; crochet en tête de son corps ; ses dépendants (inlining) sont recompilés : tous les appels
; passent par lui. `dbg-untrace!` recompile la source d'origine. Le crochet compte les appels
; et, en mode bavard, écrit `→ nom+0 (source:ligne) a=1 …` (paramètres ; locaux pas encore
; calculés). Il ne se rappelle pas lui-même (fonction tracée appelée par le crochet).
(struct dbg-trace name source count verbose entry file line)
(define dbg-traces 0)
(define dbg-in-trace 0)
; toujours 0 : `(if dbg-never (return 0))` rend la version tracée non inlinable, son cadre est
; donc le sien ; écrite une seconde fois pour n'être jamais pliée (ni au démarrage ni par une
; unité, qui plie les globales constantes : le `return` disparaîtrait)
(define dbg-never 0)
(set! dbg-never 0)

(define (dbg-trace-of name)
  (if (= dbg-traces 0) (set! dbg-traces (hash-new 1)))
  (if (hash-has dbg-traces name) (hash-get dbg-traces name) 0))

(define (dbg-trace-hit! t fp)
  (if (= dbg-in-trace 0)
      (begin
        (set! dbg-in-trace 1)
        (set-dbg-trace-count! t (+ (dbg-trace-count t) 1))
        (if (dbg-trace-verbose t)
            (let ((b (sb-new)))
              (sb-puts! b "→ ")
              (dbg-frame-into! b (dbg-trace-entry t) fp fp)
              (sb-putc! b 10)
              (put-str (sb-str b))))
        (set! dbg-in-trace 0)))
  0)

; trace la fonction `name` (bavard : écrit chaque appel) ; 1, ou 0 (fonction ou source
; inconnue, compilation refusée : dbg-compile-message)
(define (dbg-trace! name verbose)
  (let ((f (dbg-function-named name)) (t (dbg-trace-of name)) (src 0) (cut 0) (b 0))
    (if (and f (> (dbg-fn-line f) 0))
        (begin
          (if (= t 0)
              (begin
                (set! t (xmalloc (sizeof dbg-trace)))
                (set-dbg-trace-name! t (strdup name))
                (set-dbg-trace-source! t (strdup (sb-str (dbg-source-into! (dbg-out-reset!) f))))
                (set-dbg-trace-count! t 0)
                (set-dbg-trace-file! t (dbg-file-name (vec-get dbg-files (dbg-fn-file f))))
                (set-dbg-trace-line! t (dbg-fn-line f))
                (hash-put! dbg-traces (dbg-trace-name t) t)))
          (set-dbg-trace-verbose! t verbose)
          ; nouvelle source : l'appel au crochet juste après la signature
          (set! src (dbg-trace-source t))
          (set! cut (+ (mem-find src (strlen src) ")" 1) 1))
          (set! b (sb-new))
          (sb-putn! b src cut)
          (sb-puts! b " (dbg-trace-hit! ")
          (dbg-sb-int! b t)
          (sb-puts! b " (frame-pointer)) (if dbg-never (return 0))")
          (sb-puts! b (+ src cut))
          (dbg-eval-at (dbg-trace-file t) (dbg-trace-line t) (sb-str b))
          (if dbg-eval-ok
              (begin (set-dbg-trace-entry! t (dbg-fn-entry (dbg-function-named name))) 1)
              0))
        0)))

; arrête la trace (source d'origine recompilée) ; 1, ou 0 si la fonction n'était pas tracée
(define (dbg-untrace! name)
  (let ((t (dbg-trace-of name)))
    (if t
        (begin
          (dbg-eval-at (dbg-trace-file t) (dbg-trace-line t) (dbg-trace-source t))
          (if dbg-eval-ok (begin (hash-remove! dbg-traces name) 1) 0))
        0)))

; nombre d'appels comptés depuis le début de la trace, ou -1 si la fonction n'est pas tracée
(define (dbg-trace-count-of name)
  (let ((t (dbg-trace-of name)))
    (if t (dbg-trace-count t) -1)))

(define (dbg-trace-reset! name)
  (let ((t (dbg-trace-of name)))
    (if t (set-dbg-trace-count! t 0))
    (if t 1 0)))

; --- débogueur : programme Lisp dans une VM imbriquée (op Sys DBG_OPEN/DBG_COMMAND/DBG_CLOSE) :
; compilé seul, sans inlining, mémoire et code à lui ; piloté par commandes texte (voir
; src/lang/debugger.rs : step next finish continue stepi break clear breaks bt locals print
; list state budget restart)
(define dbg-op-dbg-open 67)
(define dbg-op-dbg-command 68)
(define dbg-op-dbg-close 69)
(define dbg-reply 0)
(define dbg-reply-cap 0)

; résultat de la dernière op (longueur n) dans le tampon réutilisé, terminé par 0
(define (dbg-fetch-reply n)
  (if (> (+ n 1) dbg-reply-cap)
      (begin
        (set! dbg-reply-cap (+ n 1 (>> n 1)))
        (set! dbg-reply (xmalloc dbg-reply-cap))))
  (sys dbg-op-fetch dbg-reply n 0 0)
  (store u8 (+ dbg-reply n) 0)
  dbg-reply)

(define (dbg-num-arg! n)
  (if (= dbg-arg 0) (set! dbg-arg (sb-new)))
  (set-sbuf-len! dbg-arg 0)
  (dbg-sb-int! dbg-arg n))

; ouvre une session (tas et pile en cellules) : son numéro, ou -1 (dbg-compile-message)
(define (dbg-session-open! name src heap stack)
  (let ((a (sb-new)) (r 0))
    (dbg-sb-int! a heap)
    (sb-putc! a 32)
    (dbg-sb-int! a stack)
    (sb-putc! a 32)
    (sb-puts! a name)
    (set! r (sys dbg-op-dbg-open src (strlen src) (sb-str a) (sb-len a)))
    (if (< r 0)
        (begin
          (set! dbg-compile-message (strdup (dbg-fetch-reply (sys dbg-op-len 0 0 0 0))))
          -1)
        r)))

; réponse (lignes) à une commande, valable jusqu'à la suivante ; 0 si la session est inconnue
(define (dbg-session-command id cmd)
  (let ((n 0))
    (dbg-num-arg! id)
    (set! n (sys dbg-op-dbg-command (sb-str dbg-arg) (sb-len dbg-arg) cmd (strlen cmd)))
    (if (< n 0) 0 (dbg-fetch-reply n))))

(define (dbg-session-close! id)
  (dbg-num-arg! id)
  (sys dbg-op-dbg-close (sb-str dbg-arg) (sb-len dbg-arg) 0 0))
