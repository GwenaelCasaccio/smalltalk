"Child VMs on bare metal (epic #81), in the 1 GiB of os/qemu.sh: each VM reserves 768 MiB (the
 heap's two blocks at their maximum and the runtime's memory), demand-paged by the kernel
 (os/kernel/src/vmem.rs), and a copy shares its parent's pages until one writes. Each VM memory
 was taken whole from the kernel's heap before, so the third VM failed (memory allocation of
 302547384 bytes failed), and a template copy ran out of runtime memory in heap-verify (32 MiB
 then)."

Eval [
  | ws w |
  "twelve containers alive at once, each with a private change"
  ws := (1 to: 12) collect: [:i | VmWorld new].
  ws doWithIndex: [:x :i | x evaluate: 'Smalltalk at: #ZzMine put: ' , i printString].
  (ws collect: [:x | x evaluate: '(Smalltalk at: #ZzMine) * ((1 to: 1000) inject: 0 into: [:a :b | a + b])']) printNl.
  (Smalltalk includesKey: #ZzMine) printNl.
  ws do: [:x | x kill].
  "the same again: the released memory serves again"
  ws := (1 to: 12) collect: [:i | VmWorld new].
  (ws collect: [:x | x evaluate: '(Smalltalk includesKey: #ZzMine) printString , ''-'' , 6 factorial printString']) printNl.
  ws do: [:x | x kill].
  "a copy of the template writes its heap, collects, and verifies it (runtime memory)"
  VmWorld makeTemplate.
  w := VmWorld fromTemplate.
  (w evaluate: 'Smalltalk at: #ZzKeep put: ((1 to: 3000) collect: [:i | Array new: 3 withAll: i]).
    1 to: 3 do: [:k | 1 to: 20000 do: [:i | Array new: 20]. Smalltalk gcAtOnce].
    {(Smalltalk at: #ZzKeep) last first. Lisp call: ''heap-verify''}') printNl.
  w kill.
  "a nested chain: each level copies the one above"
  w := VmWorld new.
  (w evaluate: '| v r | v := VmWorld new. r := v evaluate: ''| u s | u := VmWorld new. s := u evaluate: ''''3 + 4''''. u kill. s * 6''. v kill. r') printNl.
  w kill
]
