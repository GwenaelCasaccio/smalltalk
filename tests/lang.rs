use vm::VmError;
use vm::lang::{CompileOptions, compile_with};

fn run(src: &str, prelude: bool) -> Result<Vec<i64>, VmError> {
    let opts = CompileOptions {
        heap_cells: 256,
        prelude,
        spare_globals: 0,
    };
    let compiled = compile_with(src, &opts).unwrap_or_else(|e| panic!("compile error: {e}"));
    let mut vm = compiled.vm(4096).unwrap();
    vm.run()?;
    assert_eq!(vm.sp(), compiled.memory_cells, "la pile doit être revenue à l'état initial");
    Ok(vm.output().to_vec())
}

/// Sans bibliothèque standard.
fn out(src: &str) -> Vec<i64> {
    run(src, false).unwrap()
}

fn out_std(src: &str) -> Vec<i64> {
    run(src, true).unwrap()
}

fn text(src: &str) -> String {
    let compiled = compile_with(
        src,
        &CompileOptions {
            heap_cells: 256,
            prelude: true,
            spare_globals: 0,
        },
    )
    .unwrap();
    let mut vm = compiled.vm(4096).unwrap();
    vm.run().unwrap();
    assert_eq!(vm.sp(), compiled.memory_cells);
    String::from_utf8(vm.text()).unwrap()
}

fn vm_err(src: &str) -> VmError {
    run(src, false).unwrap_err()
}

fn compile_err(src: &str) -> String {
    compile_with(
        src,
        &CompileOptions {
            heap_cells: 16,
            prelude: false,
            spare_globals: 0,
        },
    )
    .unwrap_err()
    .to_string()
}

// ---- étape 3 : noyau ----

#[test]
fn empty_program_halts() {
    assert_eq!(out(""), vec![]);
}

#[test]
fn print_and_arithmetic() {
    assert_eq!(out("(print 42) (print -7) (print 0x10)"), [42, -7, 16]);
    assert_eq!(
        out("(print (+ 1 2 3)) (print (- 10 3 2)) (print (- 5)) (print (* 2 3 4))"),
        [6, 5, -5, 24]
    );
    assert_eq!(
        out("(print (/ 7 2)) (print (/ -7 2)) (print (mod 7 3)) (print (mod -7 3))"),
        [3, -3, 1, -1]
    );
    assert_eq!(out("(print (+)) (print (*)) (print (&)) (print (+ 9))"), [0, 1, -1, 9]);
}

#[test]
fn bitwise_and_shifts() {
    assert_eq!(
        out("(print (& 12 10)) (print (| 12 10)) (print (^ 12 10)) (print (^ 5 -1))"),
        [8, 14, 6, -6]
    );
    assert_eq!(out("(print (<< 1 10)) (print (>> -16 2)) (print (>>> -1 60))"), [1024, -4, 15]);
}

#[test]
fn comparisons_yield_zero_or_one() {
    assert_eq!(
        out("(print (= 1 1)) (print (= 1 2)) (print (!= 1 2)) (print (< -1 0)) (print (<= 2 2)) (print (> 2 3)) (print (>= 3 3))"),
        [1, 0, 1, 1, 1, 0, 1]
    );
}

#[test]
fn not_and_truthiness() {
    assert_eq!(out("(print (not 0)) (print (not 5)) (print (not (not -3)))"), [1, 0, 1]);
    assert_eq!(
        out("(if 0 (print 1) (print 2)) (if -1 (print 3)) (if 7 (print 4) (print 5))"),
        [2, 3, 4]
    );
}

#[test]
fn statements_evaluate_to_zero() {
    assert_eq!(
        out("(define x 1) (print (set! x 5)) (print (while 0 1)) (print (print 9)) (print (if 0 1))"),
        [0, 0, 9, 0, 0]
    );
}

#[test]
fn begin_yields_its_last_value() {
    assert_eq!(out("(print (begin 1 2 3)) (print (begin))"), [3, 0]);
}

#[test]
fn if_without_else_and_cond() {
    assert_eq!(out("(print (if 0 5)) (print (if 1 5))"), [0, 5]);
    let cond = |n: i64| out(&format!("(print (cond ((< {n} 0) -1) ((= {n} 0) 0) (else 1)))"))[0];
    assert_eq!((cond(-5), cond(0), cond(9)), (-1, 0, 1));
    assert_eq!(out("(print (cond (0 1)))"), [0]);
}

#[test]
fn while_loop_with_globals() {
    assert_eq!(
        out("(define i 5) (define sum 0)
             (while i (set! sum (+ sum i)) (set! i (- i 1)))
             (print sum)"),
        [15]
    );
}

#[test]
fn and_or_are_value_preserving_and_short_circuit() {
    assert_eq!(
        out("(print (and 1 2 3)) (print (and 1 0 3)) (print (and)) (print (and 7))"),
        [3, 0, 1, 7]
    );
    assert_eq!(
        out("(print (or 0 0 5 6)) (print (or 0 0)) (print (or)) (print (or 4))"),
        [5, 0, 0, 4]
    );
    assert_eq!(out("(and 0 (print 1)) (or 1 (print 2)) (and 1 (print 3)) (or 0 (print 4))"), [3, 4]);
}

#[test]
fn let_scoping_and_shadowing() {
    assert_eq!(out("(let ((x 1) (y 2)) (print (+ x y)))"), [3]);
    assert_eq!(out("(define x 10) (let ((x 1) (y x)) (print y) (print x)) (print x)"), [10, 1, 10]);
    assert_eq!(out("(print (let ((x 2)) (let ((x (* x 3))) x)))"), [6]);
}

#[test]
fn toplevel_define_inside_let() {
    assert_eq!(out("(let ((a 1)) (define b (+ a 1)) (print (+ a b)))"), [3]);
}

#[test]
fn globals_initialised_from_other_globals() {
    assert_eq!(out("(define a 1) (define b (+ a 1)) (define c (* b 3)) (print c)"), [6]);
}

#[test]
fn runtime_errors_come_from_the_vm() {
    assert_eq!(vm_err("(print (/ 1 0))"), VmError::DivByZero);
    assert_eq!(vm_err("(print (mod 1 0))"), VmError::DivByZero);
    assert_eq!(vm_err("(print (+ 9223372036854775807 1))"), VmError::Overflow);
    assert_eq!(vm_err("(print (<< 1 64))"), VmError::InvalidShift(64));
}

#[test]
fn compile_errors_are_reported_with_positions() {
    assert_eq!(compile_err("(print x)"), "1:8: unknown variable `x`");
    assert_eq!(compile_err("(print 1"), "1:1: unclosed `(`");
    assert_eq!(
        compile_err("\n\n(foo)"),
        "3:1: unknown function `foo` (use `call` for function values)"
    );
}

// ---- étape 4 : fonctions ----

#[test]
fn simple_function_call() {
    assert_eq!(out("(define (add a b) (+ a b)) (print (add 2 3))"), [5]);
}

#[test]
fn parameter_order_is_preserved() {
    assert_eq!(out("(define (sub a b c) (- a b c)) (print (sub 10 3 2))"), [5]);
}

#[test]
fn function_without_value_returns_zero() {
    assert_eq!(out("(define (f) ) (print (f))"), [0]);
    assert_eq!(out("(define (f x) (define y x)) (print (f 3))"), [0]);
}

#[test]
fn early_return() {
    let src = "(define (sign n)
                 (if (< n 0) (return -1))
                 (if (= n 0) (return 0))
                 1)
               (print (sign -4)) (print (sign 0)) (print (sign 9))";
    assert_eq!(out(src), [-1, 0, 1]);
}

#[test]
fn return_from_deep_inside_expression_cleans_the_stack() {
    let src = "(define (f) (+ 1 (* 2 (begin (return 7) 3))))
               (print (f)) (print (+ 100 (f)))";
    assert_eq!(out(src), [7, 107]);
}

#[test]
fn return_from_inside_a_loop() {
    let src = "(define (first-multiple-above n k)
                 (let ((i 1))
                   (while 1
                     (if (= (mod i k) 0) (if (> i n) (return i)))
                     (set! i (+ i 1)))))
               (print (first-multiple-above 10 7))";
    assert_eq!(out(src), [14]);
}

#[test]
fn recursion() {
    let src = "(define (fact n) (if (<= n 1) 1 (* n (fact (- n 1)))))
               (print (fact 0)) (print (fact 10)) (print (fact 20))";
    assert_eq!(out(src), [1, 3628800, 2432902008176640000]);
    let fib = "(define (fib n) (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2))))) (print (fib 15))";
    assert_eq!(out(fib), [610]);
}

#[test]
fn factorial_overflow_surfaces_as_vm_error() {
    assert_eq!(
        vm_err("(define (fact n) (if (<= n 1) 1 (* n (fact (- n 1))))) (print (fact 21))"),
        VmError::Overflow
    );
}

#[test]
fn mutual_recursion_with_forward_references() {
    let src = "(define (even? n) (if (= n 0) 1 (odd? (- n 1))))
               (define (odd? n) (if (= n 0) 0 (even? (- n 1))))
               (print (even? 10)) (print (odd? 7)) (print (even? 7))";
    assert_eq!(out(src), [1, 1, 0]);
}

#[test]
fn locals_are_per_call() {
    let src = "(define (f n)
                 (define local (* n 10))
                 (if (> n 0) (f (- n 1)))
                 local)
               (print (f 3))";
    assert_eq!(out(src), [30]);
}

#[test]
fn parameters_are_assignable() {
    assert_eq!(out("(define (f x) (set! x (+ x 1)) x) (print (f 1))"), [2]);
}

#[test]
fn many_arguments_and_nested_calls() {
    let src = "(define (f a b c d e) (+ (* a 10000) (* b 1000) (* c 100) (* d 10) e))
               (define (id x) x)
               (print (f 1 2 3 4 5))
               (print (f (id 5) (id 4) (id 3) (id 2) (id 1)))";
    assert_eq!(out(src), [12345, 54321]);
}

#[test]
fn function_values_and_indirect_calls() {
    let src = "(define (double x) (* 2 x))
               (define (inc x) (+ x 1))
               (define (apply f x) (call f x))
               (define (twice f x) (call f (call f x)))
               (print (apply double 4))
               (print (twice inc 5))
               (define g double)
               (print (call g 21))
               (print (call (if 1 inc double) 1))";
    assert_eq!(out(src), [8, 7, 42, 2]);
}

#[test]
fn function_table_in_memory() {
    let src = "(define (a) 10) (define (b) 20)
               (let ((t (heap-base)))
                 (aset! t 0 a) (aset! t 1 b)
                 (print (call (aref t 1))) (print (call (aref t 0))))";
    assert_eq!(out(src), [20, 10]);
}

#[test]
fn bad_function_value_is_a_vm_error() {
    assert_eq!(vm_err("(call 99999)"), VmError::BadJump(99999));
}

#[test]
fn infinite_recursion_overflows_the_stack() {
    let compiled = compile_with(
        "(define (f) (f)) (f)",
        &CompileOptions {
            heap_cells: 16,
            prelude: false,
            spare_globals: 0,
        },
    )
    .unwrap();
    assert_eq!(compiled.vm(64).unwrap().run(), Err(VmError::StackOverflow));
}

// ---- étape 5 : mémoire ----

#[test]
fn globals_shared_between_functions() {
    let src = "(define counter 0)
               (define (tick) (set! counter (+ counter 1)) counter)
               (tick) (tick) (print (tick)) (print counter)";
    assert_eq!(out(src), [3, 3]);
}

#[test]
fn load_store_and_arrays_in_the_heap() {
    let src = "(let ((a (heap-base)))
                 (aset! a 0 11) (aset! a 1 22) (store (+ a 16) 33)
                 (print (aref a 0)) (print (load (+ a 8))) (print (aref a 2)))";
    assert_eq!(out(src), [11, 22, 33]);
}

#[test]
fn heap_bounds_are_exposed() {
    assert_eq!(out("(print (- (heap-end) (heap-base)))"), [256 * 8]);
}

#[test]
fn heap_is_zero_initialized() {
    assert_eq!(out("(print (load (heap-base))) (print (load (- (heap-end) 8)))"), [0, 0]);
}

#[test]
fn string_literals_are_nul_terminated_bytes() {
    let src = "(define s \"hi!\")
               (print (aref u8 s 0)) (print (aref u8 s 1)) (print (aref u8 s 2)) (print (aref u8 s 3))";
    assert_eq!(out(src), [104, 105, 33, 0]);
}

#[test]
fn identical_literals_share_one_address() {
    assert_eq!(out("(print (= \"a\" \"a\")) (print (= \"a\" \"b\"))"), [1, 0]);
}

#[test]
fn empty_string_escapes_and_unicode() {
    assert_eq!(
        out("(print (aref u8 \"\" 0)) (print (aref u8 \"a\\nb\" 1)) (print (aref u8 \"é\" 0)) (print (aref u8 \"é\" 1))"),
        [0, 10, 0xC3, 0xA9]
    );
}

#[test]
fn string_with_embedded_nul() {
    assert_eq!(out("(print (aref u8 \"a\\0b\" 2))"), [98]);
}

#[test]
fn char_literals_are_integers() {
    assert_eq!(
        out("(print #\\a) (print (- #\\z #\\a)) (print #\\newline) (print #\\space)"),
        [97, 25, 10, 32]
    );
}

#[test]
fn strings_do_not_overlap_globals() {
    assert_eq!(
        out("(define x 7) (define s \"ab\") (define y 9) (print x) (print y) (print (aref u8 s 1))"),
        [7, 9, 98]
    );
}

#[test]
fn structs() {
    let src = "(struct point x y)
               (define (make-point x y)
                 (let ((p (heap-base)))
                   (set-point-x! p x) (set-point-y! p y) p))
               (define p (make-point 3 4))
               (print (point-x p)) (print (point-y p))
               (set-point-y! p 10)
               (print (+ (point-x p) (point-y p)))
               (print (sizeof point)) (print (offset point y))";
    assert_eq!(out(src), [3, 4, 13, 16, 8]);
}

// ---- étape 6 : bibliothèque standard ----

#[test]
fn stdlib_numeric() {
    assert_eq!(
        out_std("(print (abs -5)) (print (abs 5)) (print (min 3 -2)) (print (max 3 -2))"),
        [5, 5, -2, 3]
    );
}

#[test]
fn stdlib_malloc_returns_distinct_usable_blocks() {
    let src = "(define a (malloc 32)) (define b (malloc 32))
               (print (- b a))
               (aset! a 3 9) (aset! b 0 1)
               (print (aref a 3)) (print (aref b 0))
               (print (>= a (heap-base)))";
    // un mot d'en-tête (la taille) devant chaque bloc
    assert_eq!(out_std(src), [40, 9, 1, 1]);
}

#[test]
fn stdlib_malloc_exhaustion_returns_zero() {
    // tas de 2048 octets : 384 pour les têtes des listes libres, puis 8 d'en-tête par bloc
    let src = "(print (!= (malloc 700) 0)) (print (!= (malloc 700) 0))
               (print (malloc 700))
               (print (!= (malloc 200) 0))
               (print (malloc 40))";
    assert_eq!(out_std(src), [1, 1, 0, 1, 0]);
}

#[test]
fn stdlib_strings() {
    assert_eq!(out_std("(print (strlen \"\")) (print (strlen \"hello\"))"), [0, 5]);
    let cmp = |a: &str, b: &str| out_std(&format!("(print (strcmp \"{a}\" \"{b}\"))"))[0];
    assert_eq!(cmp("abc", "abc"), 0);
    assert!(cmp("abc", "abd") < 0);
    assert!(cmp("abd", "abc") > 0);
    assert!(cmp("ab", "abc") < 0);
    assert!(cmp("abc", "ab") > 0);
}

#[test]
fn stdlib_print_str_outputs_code_points() {
    assert_eq!(out_std("(print-str \"Hi\") (print-str \"\")"), [72, 105]);
}

#[test]
fn stdlib_memcpy() {
    let src = "(define s \"abc\") (define d (malloc 4))
               (print (= (memcpy d s 4) d))
               (print (strlen d)) (print (strcmp d s))";
    assert_eq!(out_std(src), [1, 3, 0]);
}

#[test]
fn stdlib_lists() {
    let src = "(define l (cons 1 (cons 2 (cons 3 0))))
               (print (car l)) (print (car (cdr l))) (print (car (cdr (cdr l))))
               (print (cdr (cdr (cdr l))))
               (print (list-length l)) (print (list-length 0))";
    assert_eq!(out_std(src), [1, 2, 3, 0, 3, 0]);
}

#[test]
fn stdlib_names_are_reserved_for_user_code() {
    let err = compile_with(
        "(define (abs x) x)",
        &CompileOptions {
            heap_cells: 16,
            prelude: true,
            spare_globals: 0,
        },
    )
    .unwrap_err();
    assert!(err.to_string().contains("`abs` is already defined"));
}

#[test]
fn default_options_compile_and_run() {
    let compiled = vm::lang::compile("(print (strlen \"abc\"))").unwrap();
    let mut vm = compiled.vm(1024).unwrap();
    vm.run().unwrap();
    assert_eq!(vm.output(), &[3]);
}

#[test]
fn nested_structs_by_value() {
    let src = "(struct pt x y) (struct seg (a pt) (b pt) w)
        (define s (malloc (sizeof seg)))
        (set-pt-x! (seg-a s) 1) (set-pt-y! (seg-a s) 2)
        (set-pt-x! (seg-b s) 3) (set-pt-y! (seg-b s) 4)
        (set-seg-w! s 5)
        (print (sizeof seg))
        (print (pt-y (seg-a s))) (print (pt-x (seg-b s))) (print (seg-w s))
        (print (- (seg-b s) s))";
    assert_eq!(out_std(src), vec![40, 2, 3, 5, 16]);
}

#[test]
fn typed_loads_extend_zero_or_sign() {
    let src = "(define p (heap-base))
        (store p -2)
        (print (load u8 p)) (print (load i8 p))
        (print (load u16 p)) (print (load i16 p))
        (print (load u32 p)) (print (load i32 p))
        (print (load i64 p))";
    assert_eq!(out(src), [254, -2, 65534, -2, 4294967294, -2, -2]);
}

#[test]
fn typed_stores_touch_only_their_bytes() {
    let src = "(define p (heap-base))
        (store u8 p 0x1FF) (print (load p))
        (store u16 (+ p 2) 0x12345) (print (load p))
        (store i32 (+ p 4) -1) (print (load u32 (+ p 4))) (print (load u8 (+ p 3)))";
    assert_eq!(out(src), [0xFF, 0x2345_00FF, 0xFFFF_FFFF, 0x23]);
}

#[test]
fn typed_arrays_scale_by_element_size() {
    let src = "(define a (heap-base))
        (aset! u16 a 0 1000) (aset! u16 a 1 2000) (aset! u16 a 2 3000)
        (print (aref u16 a 1)) (print (load u16 (+ a 4)))
        (aset! i32 a 1 -5) (print (aref i32 a 1)) (print (aref u32 a 1))
        (aset! u8 a 0 7) (print (load u8 a))";
    assert_eq!(out(src), [2000, 3000, -5, 4294967291, 7]);
}

#[test]
fn typed_struct_fields() {
    let src = "(struct rec (tag u8) (id i32) (len u16) (w i64))
        (define r (heap-base))
        (set-rec-tag! r 300) (set-rec-id! r -7) (set-rec-len! r 65537) (set-rec-w! r -1)
        (print (rec-tag r)) (print (rec-id r)) (print (rec-len r)) (print (rec-w r))
        (print (sizeof rec)) (print (offset rec id)) (print (offset rec w))
        (print (sizeof u8)) (print (sizeof i32))";
    assert_eq!(out(src), [44, -7, 1, -1, 24, 4, 16, 1, 4]);
}

#[test]
fn nested_struct_with_small_fields() {
    let src = "(struct pt (x i16) (y i16))
        (struct sprite (id u8) (pos pt) (alpha u8))
        (define s (heap-base))
        (set-pt-x! (sprite-pos s) -3) (set-pt-y! (sprite-pos s) 4)
        (set-sprite-id! s 9) (set-sprite-alpha! s 255)
        (print (sizeof sprite)) (print (offset sprite pos)) (print (offset sprite alpha))
        (print (pt-x (sprite-pos s))) (print (pt-y (sprite-pos s)))
        (print (sprite-id s)) (print (sprite-alpha s))";
    assert_eq!(out(src), [8, 2, 6, -3, 4, 9, 255]);
}

#[test]
fn malloc_rounds_up_to_eight_bytes() {
    let src = "(define a (malloc 1)) (define b (malloc 9)) (define c (malloc 0))
        (print (- b a)) (print (- c b))";
    // 8 octets d'en-tête par bloc
    assert_eq!(out_std(src), [16, 24]);
}

#[test]
fn stdlib_free_reuses_blocks() {
    // petite taille : le même bloc revient ; grande : premier bloc assez grand, découpé (le reste
    // reste libre et sert à son tour) ; un bloc réutilisé est remis à zéro ; free 0 ne fait rien
    let src = "(define a (malloc 24)) (aset! a 0 7) (aset! a 2 9) (free a) (define b (malloc 24)) (print (= a b))
               (print (+ (aref b 0) (aref b 2)))
               (define c (malloc 1000)) (free c)
               (define d (malloc 300)) (print (= c d))
               (define e (malloc 600)) (print (= e (+ c 312)))
               (free 0) (free d) (free e) (print (mfree-total))
               (define f (malloc 300)) (print (= f c))";
    // libres : d (304 + 8), e (600 + 8) et le reste de e découpé (80 + 8)
    assert_eq!(out_std(src), [1, 0, 1, 1, 304 + 8 + 600 + 8 + 80 + 8, 1]);
}

#[test]
fn stdlib_growing_structures_free_their_old_buffers() {
    // un vec, un sbuf, une table qui grandissent rendent leurs anciens tampons : la mémoire au bout
    // ne grandit plus quand on refait la même chose (tas de 2048 octets)
    let src = "(define (fill!) (let ((v (vec-new)) (b (sb-new)) (h (hash-new 0)) (i 0))
                 (while (< i 12) (vec-push! v i) (sb-putc! b 65) (hash-put! h (+ i 1) i) (set! i (+ i 1)))
                 (free (vec-data v)) (free v) (free (sbuf-data b)) (free b)
                 (free (htab-keys h)) (free (htab-vals h)) (free h)))
               (fill!) (define p1 heap-ptr) (fill!) (fill!) (print (= heap-ptr p1)) (print (> (mfree-total) 0))";
    assert_eq!(out_std(src), [1, 1]);
}

#[test]
fn strings_are_utf8_bytes() {
    assert_eq!(out_std("(print (strlen \"é!\")) (print (strlen \"\"))"), [3, 0]);
}

#[test]
fn out_of_range_typed_access_is_a_vm_error() {
    assert_eq!(vm_err("(load u8 (heap-end))"), VmError::BadAddress(256 * 8));
}

#[test]
fn putchar_and_put_str_write_text() {
    assert_eq!(text("(putchar #\\H) (putchar 105) (putchar 0x121)"), "Hi!");
    assert_eq!(text("(put-str \"héllo\\n\")"), "héllo\n");
    assert_eq!(out_std("(print (putchar 65)) (put-str \"x\") (print 2)"), [0, 2]);
}

#[test]
fn assert_passes_or_traps_with_its_line() {
    assert_eq!(out("(assert 1) (assert (= (+ 1 1) 2)) (print 1)"), [1]);
    assert_eq!(vm_err("(print 1)\n(assert (= 1 2))"), VmError::Trap(2));
    assert_eq!(vm_err("(trap 77)"), VmError::Trap(77));
}

#[test]
fn symbols_disassembly_and_backtrace() {
    let opts = CompileOptions {
        heap_cells: 16,
        prelude: false,
        spare_globals: 0,
    };
    // `return` : f n'est pas inlinée (voir plus bas le cas inliné)
    let c = compile_with("(define (f) (trap 3) (return 0)) (define (g) (f)) (g)", &opts).unwrap();
    assert_eq!(c.symbols[0], ("main".to_string(), 0));
    let names: Vec<_> = c.symbols.iter().map(|(n, _)| n.as_str()).collect();
    assert_eq!(names, ["main", "f", "g"]);

    let mut vm = c.vm(64).unwrap();
    assert_eq!(vm.run(), Err(VmError::Trap(3)));
    let bt = c.backtrace(&vm);
    assert_eq!(bt.len(), 3);
    assert_eq!(&bt[..2], ["f", "g"]);
    assert!(bt[2].starts_with("main+"), "{bt:?}");

    let d = c.disasm();
    assert!(d.contains("\nf:\n") && d.contains("\ng:\n") && d.starts_with("main:\n"), "{d}");
    assert!(d.contains("call f 0") && d.contains("trap 3"), "{d}");

    // une petite fonction inlinée compte pour son appelant
    let c = compile_with("(define (f) (trap 3)) (define (g) (f)) (g)", &opts).unwrap();
    let mut vm = c.vm(64).unwrap();
    assert_eq!(vm.run(), Err(VmError::Trap(3)));
    let bt = c.backtrace(&vm);
    assert_eq!(bt[0], "g", "{bt:?}");
}

#[test]
fn trap_argument_must_be_a_literal() {
    assert!(compile_err("(trap (+ 1 2))").contains("integer literal"));
}

#[test]
fn check_eq_traps_when_values_differ() {
    assert_eq!(run("(check-eq 1 1) (print 5)", true).unwrap(), [5]);
    let mut vm = vm::lang::compile("(check-eq 3 4)").unwrap().vm(4096).unwrap();
    assert_eq!(vm.run(), Err(VmError::Trap(1)));
    assert_eq!(vm.output(), [3, 4]);
}

#[test]
fn conditions_with_and_or_not_jump_without_computing_their_value() {
    // valeur et court-circuit dans if / while / cond, imbrications et littéraux
    let src = "(define n 0) (define (t x) (set! n (+ n 1)) x)
        (print (if (and (t 1) (t 0) (t 1)) 1 2)) (print n)
        (print (if (or (t 0) (t 3) (t 1)) 1 2)) (print n)
        (print (if (not (and (t 1) (or (t 0) (t 0)))) 1 2)) (print n)
        (print (if (and) 1 2)) (print (if (or) 1 2)) (print (if (not 0) 1 2))
        (print (if (or (and (t 1) (t 0)) (not (t 5))) 1 2)) (print n)
        (print (if (and (or (t 0) (t 1)) (not (t 0))) 1 2))
        (define i 0) (while (and (< i 5) (not (= i 3))) (set! i (+ i 1))) (print i)
        (set! i 0) (while (or (< i 2) (= i 2)) (set! i (+ i 1))) (print i)
        (print (and (t 2) (t 7))) (print (or (t 0) (t 9)))";
    assert_eq!(out(src), [2, 2, 1, 4, 1, 7, 1, 2, 1, 2, 10, 1, 3, 3, 7, 9]);
}

#[test]
fn globals_end_bounds_the_globals_area() {
    // une globale de plus : 8 octets de plus ; les chaînes viennent après
    let two = out_std("(define a 1) (define b 2) (set! a 5) (print (globals-end))")[0];
    let three = out_std("(define a 1) (define b 2) (define c 3) (set! a 5) (print (globals-end))")[0];
    assert_eq!(three - two, 8);
    assert_eq!(out_std("(define s \"x\") (print (<= (globals-end) s))"), [1]);
}

#[test]
fn block_memory_forms() {
    // copie (avec chevauchement), remplissage, comparaison, longueur, recherche, hachage
    assert_eq!(
        out(r#"(define h (heap-base))
               (print (mem-copy! h "abcdef" 7))
               (mem-copy! (+ h 1) h 3)
               (print (load u8 (+ h 3)))
               (print (str-len h))
               (print (mem-cmp h "aabcef" 6))
               (print (mem-cmp h "aabd" 4))
               (print (mem-cmp "b" "a" 1))
               (print (mem-find h 6 "ce" 2))
               (print (mem-find h 6 "x" 1))
               (print (mem-find h 6 "" 0))
               (print (mem-fill! h 2 -1))
               (print (load (+ h 8)))
               (print (mem-hash "abc" 3))
               (print (mem-hash "" 0))
               (print (str-len ""))"#),
        vec![0, 99, 6, 0, -1, 1, 3, -1, 0, 0, -1, 193485963, 5381, 0]
    );
    // valeur ignorée : compilées pour effet
    assert_eq!(
        out("(define h (heap-base)) (mem-fill! h 1 7) (mem-copy! (+ h 8) h 8) (print (load (+ h 8)))"),
        vec![7]
    );
    // bornes : une erreur de la VM
    assert!(matches!(
        vm_err("(mem-copy! (heap-base) (heap-base) 1000000000)"),
        VmError::BadAddress(_)
    ));
    assert!(matches!(vm_err("(print (mem-hash -1 1))"), VmError::BadAddress(_)));
    assert!(compile_err("(mem-find 1 2 3)").contains("mem-find"));
    assert!(compile_err("(define (str-len x) x)").contains("str-len"));
}

#[test]
fn arithmetic_with_overflow_fallback() {
    assert_eq!(
        out("(define big 4611686018427387904)
             (define (mul a b) (*? a b -1))
             (print (mul 3 4))
             (print (mul big 2))
             (print (mul big -2))
             (print (mul 3037000499 3037000499))
             (print (mul 3037000500 3037000500))
             (print (+? 9223372036854775807 1 -2))
             (print (+? 9223372036854775806 1 -2))
             (print (-? (- 0 9223372036854775807 1) 1 -3))
             (print (-? 0 9223372036854775807 -3))"),
        vec![12, -1, i64::MIN, 9223372030926249001, -1, -2, i64::MAX, -3, -i64::MAX]
    );
    // le repli n'est évalué qu'en cas de dépassement ; littéraux pliés par l'optimiseur
    assert_eq!(
        out("(define n 0) (define (side! v) (set! n (+ n 1)) v) (define big 4611686018427387904)
             (print (*? big 1 (side! 9))) (print n) (print (*? big 4 (side! 9))) (print n)
             (print (*? 4611686018427387904 4 (side! 8))) (print n)"),
        vec![4611686018427387904, 0, 9, 1, 8, 2]
    );
    // valeur ignorée
    assert_eq!(
        out("(define big 4611686018427387904) (*? big big (print 7)) (*? 2 3 (print 8)) (print 1)"),
        vec![7, 1]
    );
    assert!(compile_err("(*? 1 2)").contains("*?"));
    assert!(compile_err("(define (+? a b c) a)").contains("+?"));
}

#[test]
fn atomic_forms() {
    assert_eq!(
        out(r#"(define h (heap-base))
               (store h 5)
               (print (atomic-cas h 5 9))
               (print (atomic-cas! h 9 1))
               (print (atomic-cas! h 9 2))
               (print (atomic-swap! h 4))
               (print (atomic-add! h 3))
               (print (atomic-and! h 6))
               (print (atomic-or! h 9))
               (print (atomic-xor! h 15))
               (print (load h))"#),
        vec![5, 1, 0, 1, 4, 7, 6, 15, 0]
    );
    // atomic-cas! dans une fonction : liaison cachée locale, réutilisable à chaque appel
    assert_eq!(
        out("(define (f p) (atomic-cas! p 0 1)) (define h (heap-base)) (print (f h)) (print (f h)) (print (load h))"),
        vec![1, 0, 1]
    );
    assert!(matches!(
        vm_err("(print (atomic-add! (+ (heap-base) 2) 1))"),
        VmError::Misaligned(_)
    ));
    assert!(matches!(vm_err("(print (atomic-swap! -8 1))"), VmError::BadAddress(_)));
    assert!(compile_err("(atomic-cas! 1 2)").contains("atomic-cas!"));
    assert!(compile_err("(atomic-add! 1)").contains("atomic-add!"));
    assert!(compile_err("(define (atomic-swap! x) x)").contains("atomic-swap!"));
}
