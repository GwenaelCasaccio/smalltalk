; Miroirs du Lisp pour Smalltalk (plan du Lisp vivant, étape 3) : prim 245
; `LispEnvironment class>>primQuery: k with: x` sur les métadonnées de débogage du programme
; (debug.lisp, dbg-…) et sur sa mémoire. Huitième groupe de primitives (run-prim8!). Refusée
; dans un monde (world-denied?) : la pile Lisp y contient celle de l'hôte.
;
;  k  x            résultat
;  0  -            nombre de fonctions (0 = main)
;  1  rang         #(nom entrée fin source ligne ligne-de-fin params locals inlinées pliées)
;                  (params, locals, inlinées : noms ; pliées : noms des globales)
;  2  rang         source (String) ou nil
;  3  rang         désassemblage (String)
;  4  -            nombre de globales
;  5  rang         #(nom adresse cachée pliée)
;  6  rang         valeur de la globale (mot)
;  7  -            nombre de structures
;  8  rang         #(nom taille alignement source ligne champs), champ = #(nom décalage type struct?)
;  9  -            pile Lisp depuis l'appelant de la primitive : Array de
;                  #(rang-ou--1 adresse source-ou-nil ligne variables), variable = #(nom valeur-ou-nil)
; 10  adresse      l'objet Smalltalk qui commence à cette adresse du tas, ou nil
; 11  -            noms des sources
; 12  adresse      rang de la fonction qui la contient, ou -1
; 13  nom          rang de la fonction de ce nom, ou -1
; 14  rang         appelants (rangs, sans doublon, dans l'ordre du code) : Call vers son entrée
; 15  rang         appelés (rangs) : Call depuis son code
; 16  rang         références (rangs) : fonctions qui empilent l'adresse de son entrée (adresse
;                  prise : call, handler, table)
; 17  #(adr nom)   description de la structure `nom` à l'adresse (String) ; nil hors de la zone
; 18  adresse      mot à cette adresse (zone [0, heap-end)), ou nil hors de la zone
; 19  nom          appels comptés par la trace de la fonction, ou -1 si elle n'est pas tracée
; 20  #(nom bavard) trace la fonction (redéfinie avec le crochet, étape 6) → true, ou le message
; 21  nom          arrête sa trace (source d'origine recompilée) → true, ou false
; 22  nom          remet son compteur à 0 → true, ou false
; 23  booléen|nil  compilateur des unités : true = le compilateur Lisp écrit en Lisp (lc/,
;                  lc-use!), false = le service de la VM ; nil = sans changer → le réglage d'avant
; Un mot rendu au Smalltalk : SmallInteger s'il tient, sinon son écriture décimale (String).
; Échec (repli Smalltalk) : métadonnées absentes, k inconnu, argument invalide.

(define lm-sb 0)

(define (lm-reset!)
  (if (= lm-sb 0) (set! lm-sb (sb-new)))
  (set-sbuf-len! lm-sb 0)
  (store u8 (sbuf-data lm-sb) 0)
  lm-sb)

; place à réserver pour une chaîne Smalltalk de `n` octets
(define (lm-str-bytes n) (+ 40 n))

(define (lm-word-bytes) 64)

; mot Lisp → SmallInteger s'il tient, sinon son écriture décimale
(define (lm-word w)
  (if (fits-int? w) (st-int w) (st-string (sb-str (dbg-sb-int! (lm-reset!) w)))))

(define (lm-cstr s) (if s (st-string s) st-nil))

; Array de chaînes depuis un vecteur de chaînes C
(define (lm-strs-bytes v)
  (let ((i 0) (n (+ 32 (* 8 (vec-len v)))))
    (while (< i (vec-len v))
      (set! n (+ n (lm-str-bytes (strlen (vec-get v i)))))
      (set! i (+ i 1)))
    n))

(define (lm-strs v)
  (let ((a (array-new (vec-len v))) (i 0))
    (while (< i (vec-len v))
      (oop-at-put! a i (st-string (vec-get v i)))
      (set! i (+ i 1)))
    a))

; noms des fonctions de rangs donnés, des globales de cellules données
(define (lm-fn-name i) (dbg-fn-name (dbg-function i)))
(define (lm-global-name c) (dbg-global-name (vec-get dbg-globals c)))

(define (lm-names-bytes v global)
  (let ((i 0) (n (+ 32 (* 8 (vec-len v)))))
    (while (< i (vec-len v))
      (set! n (+ n (lm-str-bytes (strlen (if global (lm-global-name (vec-get v i)) (lm-fn-name (vec-get v i)))))))
      (set! i (+ i 1)))
    n))

(define (lm-names v global)
  (let ((a (array-new (vec-len v))) (i 0))
    (while (< i (vec-len v))
      (oop-at-put! a i (st-string (if global (lm-global-name (vec-get v i)) (lm-fn-name (vec-get v i)))))
      (set! i (+ i 1)))
    a))

(define (lm-file-name k) (dbg-file-name (vec-get dbg-files k)))

; rang de la fonction qui contient `ip`, ou -1
(define (lm-index-at ip)
  (let ((lo 0) (hi (vec-len dbg-fns)) (r -1))
    (while (< lo hi)
      (let ((mid (>> (+ lo hi) 1)))
        (if (<= (dbg-fn-entry (vec-get dbg-fns mid)) ip) (set! lo (+ mid 1)) (set! hi mid))))
    (if (and (> lo 0) (< ip (dbg-fn-end (vec-get dbg-fns (- lo 1))))) (set! r (- lo 1)))
    r))

; la définition la plus récente
(define (lm-index-named s)
  (let ((i (- (vec-len dbg-fns) 1)) (r -1))
    (while (and (< r 0) (>= i 0))
      (if (= (strcmp (dbg-fn-name (vec-get dbg-fns i)) s) 0) (set! r i))
      (set! i (- i 1)))
    r))

(define (lm-function-info i)
  (let ((f (dbg-function i)) (a 0))
    (gc-ensure! (+ 1024 (lm-str-bytes (strlen (dbg-fn-name f))) (lm-str-bytes (strlen (lm-file-name (dbg-fn-file f))))
                   (lm-strs-bytes (dbg-fn-params f)) (lm-strs-bytes (dbg-fn-locals f))
                   (lm-names-bytes (dbg-fn-inlined f) 0) (lm-names-bytes (dbg-fn-folded f) 1)))
    (set! a (array-new 10))
    (oop-at-put! a 0 (st-string (dbg-fn-name f)))
    (oop-at-put! a 1 (st-int (dbg-fn-entry f)))
    (oop-at-put! a 2 (st-int (dbg-fn-end f)))
    (oop-at-put! a 3 (st-string (lm-file-name (dbg-fn-file f))))
    (oop-at-put! a 4 (st-int (dbg-fn-line f)))
    (oop-at-put! a 5 (st-int (dbg-fn-end-line f)))
    (oop-at-put! a 6 (lm-strs (dbg-fn-params f)))
    (oop-at-put! a 7 (lm-strs (dbg-fn-locals f)))
    (oop-at-put! a 8 (lm-names (dbg-fn-inlined f) 0))
    (oop-at-put! a 9 (lm-names (dbg-fn-folded f) 1))
    a))

; texte du tampon en String (place réservée d'abord)
(define (lm-sb-string b)
  (gc-ensure! (lm-str-bytes (sb-len b)))
  (st-string (sb-str b)))

(define (lm-global-info i)
  (let ((g (vec-get dbg-globals i)) (a 0))
    (gc-ensure! (+ 512 (lm-str-bytes (strlen (dbg-global-name g)))))
    (set! a (array-new 4))
    (oop-at-put! a 0 (st-string (dbg-global-name g)))
    (oop-at-put! a 1 (st-int (dbg-global-addr g)))
    (oop-at-put! a 2 (st-bool (& (dbg-global-flags g) 1)))
    (oop-at-put! a 3 (st-bool (& (dbg-global-flags g) 2)))
    a))

(define lm-type-names "i8 u8 i16 u16 i32 u32 i64")
; nom du type primitif `kind` (0-6) écrit dans le tampon
(define (lm-type-into! b kind)
  (let ((i 0) (k 0) (c 0))
    (while (load u8 (+ lm-type-names i))
      (set! c (load u8 (+ lm-type-names i)))
      (cond ((= c 32) (set! k (+ k 1)))
            ((= k kind) (sb-putc! b c)))
      (set! i (+ i 1)))
    b))

(define (lm-struct-info i)
  (let ((s (vec-get dbg-structs i)) (fields 0) (a 0) (fa 0) (fl 0) (j 0) (bytes 1024))
    (set! fields (dbg-struct-fields s))
    (set! bytes (+ bytes (lm-str-bytes (strlen (dbg-struct-name s))) (* 160 (vec-len fields))))
    (while (< j (vec-len fields))
      (set! fl (vec-get fields j))
      (set! bytes (+ bytes (lm-str-bytes (strlen (dbg-field-name fl)))
                     (if (= (dbg-field-kind fl) 7) (lm-str-bytes (strlen (dbg-field-type fl))) 0)))
      (set! j (+ j 1)))
    (gc-ensure! bytes)
    (set! a (array-new 6))
    (oop-at-put! a 0 (st-string (dbg-struct-name s)))
    (oop-at-put! a 1 (st-int (dbg-struct-size s)))
    (oop-at-put! a 2 (st-int (dbg-struct-align s)))
    (oop-at-put! a 3 (st-string (lm-file-name (dbg-struct-file s))))
    (oop-at-put! a 4 (st-int (dbg-struct-line s)))
    (set! fa (array-new (vec-len fields)))
    (oop-at-put! a 5 fa)
    (set! j 0)
    (while (< j (vec-len fields))
      (set! fl (vec-get fields j))
      (let ((d (array-new 4)))
        (oop-at-put! d 0 (st-string (dbg-field-name fl)))
        (oop-at-put! d 1 (st-int (dbg-field-offset fl)))
        (oop-at-put! d 2 (if (= (dbg-field-kind fl) 7)
                             (st-string (dbg-field-type fl))
                             (st-string (sb-str (lm-type-into! (lm-reset!) (dbg-field-kind fl))))))
        (oop-at-put! d 3 (st-bool (= (dbg-field-kind fl) 7)))
        (oop-at-put! fa j d))
      (set! j (+ j 1)))
    a))

; --- pile Lisp : cadres de l'appelant de lm-backtrace (parcours comme dbg-backtrace-from!)
(define (lm-frame-vars f) (if f (+ (vec-len (dbg-fn-params f)) (vec-len (dbg-fn-locals f))) 0))

(define (lm-var-name f k)
  (let ((np (vec-len (dbg-fn-params f))))
    (if (< k np) (vec-get (dbg-fn-params f) k) (vec-get (dbg-fn-locals f) (- k np)))))

; place pour toute la pile (parcours sans allocation)
(define (lm-backtrace-bytes fp)
  (let ((n 256) (ip (dbg-caller-ip fp)) (cfp (dbg-caller-fp fp)) (more 1) (f 0) (k 0) (src 0))
    (while more
      (set! f (dbg-function-at ip))
      (set! src (dbg-source-at ip))
      (set! n (+ n 128 (if src (lm-str-bytes (strlen src)) 0)))
      (set! k 0)
      (while (< k (lm-frame-vars f))
        (set! n (+ n 96 (lm-word-bytes) (lm-str-bytes (strlen (lm-var-name f k)))))
        (set! k (+ k 1)))
      (if (< cfp 3)
          (set! more 0)
          (begin (set! ip (dbg-caller-ip cfp)) (set! cfp (dbg-caller-fp cfp)))))
    n))

(define (lm-backtrace-count fp)
  (let ((n 1) (cfp (dbg-caller-fp fp)))
    (while (>= cfp 3)
      (set! n (+ n 1))
      (set! cfp (dbg-caller-fp cfp)))
    n))

(define (lm-backtrace)
  (let ((fp (frame-pointer)) (r 0) (i 0) (ip 0) (cfp 0) (limit 0) (f 0) (np 0) (k 0) (vars 0) (fr 0) (v 0) (src 0))
    (gc-ensure! (lm-backtrace-bytes fp))
    (set! r (array-new (lm-backtrace-count fp)))
    (set! limit (dbg-caller-limit fp))
    (set! ip (dbg-caller-ip fp))
    (set! cfp (dbg-caller-fp fp))
    (while (< i (oop-size r))
      (set! f (dbg-function-at ip))
      (set! src (dbg-source-at ip))
      (set! fr (array-new 5))
      (oop-at-put! fr 0 (st-int (lm-index-at ip)))
      (oop-at-put! fr 1 (st-int ip))
      (oop-at-put! fr 2 (lm-cstr src))
      (oop-at-put! fr 3 (st-int (dbg-line-at ip)))
      (set! vars (array-new (if (and f (!= f (dbg-function 0))) (lm-frame-vars f) 0)))
      (set! np (if f (vec-len (dbg-fn-params f)) 0))
      (set! k 0)
      (while (< k (oop-size vars))
        (set! v (array-new 2))
        (oop-at-put! v 0 (st-string (lm-var-name f k)))
        (oop-at-put! v 1 (cond ((< k np) (lm-word (dbg-param-value f cfp k)))
                               ((< (+ cfp (- k np)) limit) (lm-word (dbg-local-value cfp (- k np))))
                               (else st-nil)))
        (oop-at-put! vars k v)
        (set! k (+ k 1)))
      (oop-at-put! fr 4 vars)
      (oop-at-put! r i fr)
      (set! i (+ i 1))
      (if (>= cfp 3)
          (begin
            (set! limit (dbg-caller-limit cfp))
            (set! ip (dbg-caller-ip cfp))
            (set! cfp (dbg-caller-fp cfp)))))
    (return r)))

; --- code : appelants, appelés, références (lecture de tout le code, ou de la fonction)
(define lm-opcode-push 2)
(define lm-opcode-call 74)

; rangs (sans doublon, dans l'ordre) des fonctions dont une instruction d'opcode `op` a pour
; opérande `a` = `target`, dans les instructions [start, end)
(define (lm-scan start end op target)
  (let ((n (dbg-read-code! start (- end start))) (i 0) (seen (hash-new 0)) (out (vec-new)) (k 0))
    (while (< i n)
      (if (and (= (dbg-code-op i) op) (= (dbg-code-a i) target))
          (begin
            (set! k (lm-index-at (+ start i)))
            (if (and (>= k 0) (not (hash-has seen (+ k 1))))
                (begin (hash-put! seen (+ k 1) 1) (vec-push! out k)))))
      (set! i (+ i 1)))
    out))

; appelés : cibles des Call du code de la fonction
(define (lm-callees f)
  (let ((n (dbg-read-code! (dbg-fn-entry f) (- (dbg-fn-end f) (dbg-fn-entry f)))) (i 0) (seen (hash-new 0)) (out (vec-new)) (k 0))
    (while (< i n)
      (if (= (dbg-code-op i) lm-opcode-call)
          (begin
            (set! k (lm-index-at (dbg-code-a i)))
            (if (and (>= k 0) (not (hash-has seen (+ k 1))))
                (begin (hash-put! seen (+ k 1) 1) (vec-push! out k)))))
      (set! i (+ i 1)))
    out))

(define (lm-ints v)
  (gc-ensure! (+ 64 (* 8 (vec-len v))))
  (let ((a (array-new (vec-len v))) (i 0))
    (while (< i (vec-len v))
      (oop-at-put! a i (st-int (vec-get v i)))
      (set! i (+ i 1)))
    a))

; --- mémoire : objet Smalltalk qui commence à l'adresse `p` (parcours du tas), ou nil
(define (lm-object-at p)
  (let ((o om-base) (r st-nil))
    (if (and (= (& p 7) 0) (>= p om-base) (< p om-free))
        (while (<= o p)
          (if (= o p) (set! r o))
          (set! o (+ o (* 8 (+ 3 (data-words (oop-fmt o) (oop-size o))))))))
    r))

; zone lisible depuis le Smalltalk : globales, chaînes et tas Lisp [0, heap-end)
(define (lm-readable? p n) (and (>= p 0) (<= n (heap-end)) (<= p (- (heap-end) n))))

(define (lm-query k x)
  (let ((nf (vec-len dbg-fns)))
    (cond ((= k 0) (st-int nf))
          ((= k 1) (if (and (int? x) (>= (int-val x) 0) (< (int-val x) nf)) (lm-function-info (int-val x)) 0))
          ((= k 2)
           (if (and (int? x) (>= (int-val x) 0) (< (int-val x) nf))
               (let ((f (dbg-function (int-val x))))
                 (if (> (dbg-fn-line f) 0) (lm-sb-string (dbg-source-into! (lm-reset!) f)) st-nil))
               0))
          ((= k 3)
           (if (and (int? x) (>= (int-val x) 0) (< (int-val x) nf))
               (lm-sb-string (dbg-disasm-into! (lm-reset!) (dbg-function (int-val x))))
               0))
          ((= k 4) (st-int (vec-len dbg-globals)))
          ((= k 5) (if (and (int? x) (>= (int-val x) 0) (< (int-val x) (vec-len dbg-globals))) (lm-global-info (int-val x)) 0))
          ((= k 6)
           (if (and (int? x) (>= (int-val x) 0) (< (int-val x) (vec-len dbg-globals)))
               (begin (gc-ensure! 256) (lm-word (dbg-global-value (vec-get dbg-globals (int-val x)))))
               0))
          ((= k 7) (st-int (vec-len dbg-structs)))
          ((= k 8) (if (and (int? x) (>= (int-val x) 0) (< (int-val x) (vec-len dbg-structs))) (lm-struct-info (int-val x)) 0))
          ((= k 9) (lm-backtrace))
          ((= k 10) (if (int? x) (lm-object-at (int-val x)) 0))
          ((= k 11)
           (let ((i 0) (n 64) (a 0))
             (while (< i (vec-len dbg-files)) (set! n (+ n 8 (lm-str-bytes (strlen (lm-file-name i))))) (set! i (+ i 1)))
             (gc-ensure! n)
             (set! a (array-new (vec-len dbg-files)))
             (set! i 0)
             (while (< i (vec-len dbg-files)) (oop-at-put! a i (st-string (lm-file-name i))) (set! i (+ i 1)))
             a))
          ((= k 12) (if (int? x) (st-int (lm-index-at (int-val x))) 0))
          ((= k 13) (if (bytes-obj? x) (st-int (lm-index-named (oop-cstr x))) 0))
          ((and (>= k 14) (<= k 16))
           (if (and (int? x) (>= (int-val x) 0) (< (int-val x) nf))
               (let ((f (dbg-function (int-val x))))
                 (lm-ints (cond ((= k 14) (lm-scan 0 (dbg-code-size) lm-opcode-call (dbg-fn-entry f)))
                                ((= k 15) (lm-callees f))
                                (else (lm-scan 0 (dbg-code-size) lm-opcode-push (dbg-fn-entry f))))))
               0))
          ((= k 17)
           (if (and (not (int? x)) (= (oop-class x) cls-array) (= (oop-size x) 2) (int? (oop-at x 0)) (bytes-obj? (oop-at x 1)))
               (let ((p (int-val (oop-at x 0))) (s (dbg-struct-named (oop-cstr (oop-at x 1)))))
                 (if (and s (lm-readable? p (dbg-struct-size s)))
                     (lm-sb-string (dbg-describe-into! (lm-reset!) p (dbg-struct-name s)))
                     st-nil))
               0))
          ((= k 18)
           (if (int? x)
               (if (lm-readable? (int-val x) 8)
                   (begin (gc-ensure! 256) (lm-word (load (int-val x))))
                   st-nil)
               0))
          ((= k 19) (if (bytes-obj? x) (st-int (dbg-trace-count-of (oop-cstr x))) 0))
          ((= k 20)
           (if (and (not (int? x)) (= (oop-class x) cls-array) (= (oop-size x) 2) (bytes-obj? (oop-at x 0)))
               (let ((verbose (= (oop-at x 1) st-true)) (ok 0))
                 (set! ok (dbg-trace! (strdup (oop-cstr (oop-at x 0))) verbose))
                 (gc-ensure! (+ 512 (lm-str-bytes (if (and (= ok 0) dbg-compile-message) (strlen dbg-compile-message) 0))))
                 (cond (ok st-true)
                       (dbg-compile-message (st-string dbg-compile-message))
                       (else (st-string "no such function or no source"))))
               0))
          ((= k 21) (if (bytes-obj? x) (st-bool (dbg-untrace! (strdup (oop-cstr x)))) 0))
          ((= k 22) (if (bytes-obj? x) (st-bool (dbg-trace-reset! (oop-cstr x))) 0))
          ((= k 23)
           (let ((old (st-bool dbg-compiler)))
             (cond ((= x st-true) (lc-use!))
                   ((= x st-false) (lc-unuse!)))
             old))
          (else 0))))

; prim 246 `LispEnvironment class>>primCompile: source name: nom line: ligne` : compile l'unité
; par le service de la VM (dbg-compile-at!, plan du Lisp vivant étapes 5-6 ; texte commençant à
; cette ligne de la source `nom`) puis exécute son initialisation → #(true valeur) ou
; #(false message). L'initialisation peut tout faire (allouer, collecter) : rien n'est gardé à
; travers elle.
(define (lm-compile argc)
  (let ((s (arg! argc 1)) (nm (arg! argc 2)) (line (int-val (arg! argc 3))) (name 0) (entry 0) (v 0) (r 0))
    (set! name (strdup (oop-cstr nm)))
    (set! entry (dbg-compile-at! name line (oop-cstr s)))
    (if (>= entry 0) (set! v (call entry)))
    (gc-ensure! (+ 512 (if (< entry 0) (lm-str-bytes (strlen dbg-compile-message)) 0)))
    (set! r (array-new 2))
    (oop-at-put! r 0 (st-bool (>= entry 0)))
    (oop-at-put! r 1 (if (>= entry 0) (lm-word v) (st-string dbg-compile-message)))
    (prim-return! argc r)))

; prims 247-249 du débogueur Lisp (étape 7 : programme dans une VM imbriquée, voir debug.lisp) :
; 247 `LispLocalDebuggee class>>primOpen: source name: nom heap: cellules stack: cellules` →
; numéro de session ou String (message) ; 248 `primCommand: n text: commande` → String (lignes
; de la réponse) ou nil ; 249 `primClose: n` → booléen
(define (lm-debug argc n)
  (cond ((= n 247)
         (if (and (= argc 4) (bytes-obj? (arg! argc 1)) (bytes-obj? (arg! argc 2)) (int? (arg! argc 3)) (int? (arg! argc 4))
                  (> (int-val (arg! argc 3)) 0) (> (int-val (arg! argc 4)) 0))
             (let ((name (strdup (oop-cstr (arg! argc 2)))) (id 0) (heap (int-val (arg! argc 3))) (stack (int-val (arg! argc 4))))
               (set! id (dbg-session-open! name (oop-cstr (arg! argc 1)) heap stack))
               (if (< id 0)
                   (begin (gc-ensure! (lm-str-bytes (strlen dbg-compile-message))) (prim-return! argc (st-string dbg-compile-message)))
                   (prim-return! argc (st-int id))))
             0))
        ((= n 248)
         (if (and (= argc 2) (int? (arg! argc 1)) (bytes-obj? (arg! argc 2)))
             (let ((r (dbg-session-command (int-val (arg! argc 1)) (oop-cstr (arg! argc 2)))))
               (if r
                   (begin (gc-ensure! (lm-str-bytes (strlen r))) (prim-return! argc (st-string r)))
                   (prim-return! argc st-nil)))
             0))
        ((= n 249)
         (if (and (= argc 1) (int? (arg! argc 1)))
             (prim-return! argc (st-bool (= (dbg-session-close! (int-val (arg! argc 1))) 0)))
             0))
        (else 0)))

(define (run-prim8! n argc)
  (cond ((and (>= n 247) (<= n 249)) (lm-debug argc n))
        ((= n 246)
         (if (and (= argc 3) (bytes-obj? (arg! argc 1)) (bytes-obj? (arg! argc 2)) (int? (arg! argc 3))
                  (>= (int-val (arg! argc 3)) 1) (dbg-load!))
             (lm-compile argc)
             0))
        ((= n 245)
         (let ((k (arg! argc 1)))
           (if (and (= argc 2) (int? k) (dbg-load!))
               (let ((r (lm-query (int-val k) (arg! argc 2))))
                 (if r (prim-return! argc r) 0))
               0)))
        (else prim-unknown)))
