"Profileur (src/profile.rs) : le profil commence à l'appel de profile-start! ; f est appelée une
 fois avant, trois fois entre enter! et leave! (fenêtre imbriquée), une fois après ; g hors de la
 fenêtre ; rec est récursive"
SysModule subclass: VmProfile [
  VmProfile class >> f: x [
    <lisp: 'f'>
    <noinline>
    ^x + 1
  ]
  VmProfile class >> g: x [
    <lisp: 'g'>
    <noinline>
    ^x * 2
  ]
  VmProfile class >> leaf: x [
    <noinline>
    ^x * 2
  ]
  VmProfile class >> both: x [
    <noinline>
    ^(self leaf: x) + (self leaf: x + 1)
  ]
  VmProfile class >> rec: n [
    <lisp: 'rec'>
    n > 0 ifTrue: [^1 + (self rec: n - 1)].
    ^0
  ]
  VmProfile class >> enter [
    <lisp: 'enter!'>
    <noinline>
    ^0
  ]
  VmProfile class >> leave [
    <lisp: 'leave!'>
    <noinline>
    ^0
  ]
  VmProfile class >> profileStart [
    <lisp: 'profile-start!'>
    <noinline>
    ^0
  ]
  VmProfile class >> main [
    <lisp: 'main!'>
    self f: 1.
    self profileStart.
    self g: 1.
    self enter.
    self f: 1.
    self enter.
    self f: 2.
    self leave.
    self f: 3.
    self leave.
    self g: 2.
    self f: 4.
    Sys print: (self both: 1).
    Sys print: (self rec: 5).
    ^0
  ]
]
