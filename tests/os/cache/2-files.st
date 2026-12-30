"Native code cache on the disk (#585), second boot: the cache comes from the kernel's area. What a
 program holding the file capability can do does not reach it: files named like a cache are only
 files (the kernel never reads a cache from the file system), and filling the file system until a
 commit fails leaves the area intact (the next boot loads the same cache)."
Eval [
  | chunk ok n |
  Fs mkdir: '/boot'.
  Fs write: '/boot/st-os.native' with: (String new: 100000 withAll: $x).
  Fs write: '/st-os.native' with: 'VMNATM1', (String new: 1000 withAll: $y).
  Fs fsync: '/boot/st-os.native'.
  chunk := String new: 4194304 withAll: $z.
  n := 0. ok := true.
  [ok and: [n < 40]] whileTrue: [
    n := n + 1.
    "each chunk its own content: files with the same content share their blocks"
    chunk at: 1 put: (Character value: 64 + n).
    Fs write: '/fill' , n printString with: chunk.
    ok := [(Fs fsync: '/fill' , n printString) isInteger] on: Error do: [:e | false]].
  Transcript showCr: 'file system full: ' , ok not printString.
  1 to: n do: [:i | Fs unlink: '/fill' , i printString].
  Fs fsync: '/boot/st-os.native'.
  Transcript showCr: (Fs exists: '/boot/st-os.native') printString
]
