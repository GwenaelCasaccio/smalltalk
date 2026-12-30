"VMs of the pool moving between processors (epic #81, #90): 4 times, 9 copies of the template
 (copy on write, os/kernel/src/vmem.rs) each fill and collect their heap and verify it, on the 3
 workers of the pool, so their slices go from processor to processor. A fault that moves a page
 to a new frame (a write on a shared page) drops its translation on the faulting processor only:
 without vmem::enter, a VM back on a processor where it ran before read its page's old frame,
 and 4 or 5 of the 36 VMs died (bad address) in each of 3 runs. Also the source of the failures
 of 88-parallel on 4 processors (a dead VM, or doesNotUnderstand: * in a child)."
Eval [
  | vms rs bad src |
  VmWorld makeTemplate.
  bad := 0.
  src := '| keep s | keep := (1 to: 3000) collect: [:i | Array new: 3 withAll: i]. 1 to: 3 do: [:k | 1 to: 20000 do: [:i | Array new: 20]. Smalltalk gcAtOnce]. s := 0. keep do: [:a | s := s + a first + a last]. {s. Lisp call: ''heap-verify''}'.
  1 to: 4 do: [:round |
    vms := (1 to: 9) collect: [:i | VmWorld fromTemplate].
    rs := vms collect: [:v | v evaluateLater: src].
    rs do: [:r | [r value = #(9003000 0) ifFalse: [bad := bad + 1. r value printNl]] on: Error do: [:e | bad := bad + 1. e messageText displayNl]].
    vms do: [:v | v kill]].
  ('bad ' , bad printString) displayNl
]
