import InitECandidate.Solver.TxAl.Defs

/-! The body of `bn254_pairing_check` as named statements (`pcS0` is the body). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.Spec InitECandidate.Solver.SourceCost

def pcS23 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]) (ProgHOL.return ((cw 2)))

def pcS22 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.var .local (nm "e1")) ((cw 0))) pcS23 (ProgHOL.skip)

def pcS27 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]) (ProgHOL.return ((cw 2)))

def pcS26 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.var .local (nm "e2")) ((cw 0))) pcS27 (ProgHOL.skip)

def pcS32 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]) (ProgHOL.return ((cw 2)))

def pcS31 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "i1")) ((cw 0))) pcS32 (ProgHOL.skip)

def pcS37 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]) (ProgHOL.return ((cw 2)))

def pcS36 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "i2")) ((cw 0))) pcS37 (ProgHOL.skip)

def pcS46 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fq12_mul") [ExpHOL.var .local (nm "aden"), ExpHOL.var .local (nm "aden"), ExpHOL.var .local (nm "fden")]) (ProgHOL.assign .local (nm "nontrivial") ((cw 1)))

def pcS45 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fq12_mul") [ExpHOL.var .local (nm "anum"), ExpHOL.var .local (nm "anum"), ExpHOL.var .local (nm "fnum")]) pcS46

def pcS44 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "bn254_miller_raw") [ExpHOL.var .local (nm "fnum"), ExpHOL.var .local (nm "fden"), ExpHOL.var .local (nm "Q"), ExpHOL.var .local (nm "P")]) pcS45

def pcS43 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fq12_cast") [ExpHOL.var .local (nm "P"), ExpHOL.var .local (nm "g1")]) pcS44

def pcS42 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fq12_twist") [ExpHOL.var .local (nm "Q"), ExpHOL.var .local (nm "g2")]) pcS43

def pcS41 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.var .local (nm "pinf"), ExpHOL.var .local (nm "qinf")]) ((cw 0))) pcS42 (ProgHOL.skip)

def pcS40 : ProgHOL 64 :=
  ProgHOL.seq pcS41 (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))

def pcS39 : ProgHOL 64 :=
  ProgHOL.decCall (nm "qinf") .one (nm "ecp_is_inf") [(cw 2), ExpHOL.var .local (nm "g2")] pcS40

def pcS38 : ProgHOL 64 :=
  ProgHOL.decCall (nm "pinf") .one (nm "ecp_is_inf") [(cw 1), ExpHOL.var .local (nm "g1")] pcS39

def pcS35 : ProgHOL 64 :=
  ProgHOL.seq pcS36 pcS38

def pcS34 : ProgHOL 64 :=
  ProgHOL.decCall (nm "i2") .one (nm "ecp_is_inf") [(cw 2), ExpHOL.var .local (nm "t2")] pcS35

def pcS33 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "ecp_mul") [(cw 2), ExpHOL.var .local (nm "t2"), ExpHOL.var .local (nm "g2"), ExpHOL.rstruct [(cw 4891460686036598785), (cw 2896914383306846353), (cw 13281191951274694749), (cw 3486998266802970665)]]) pcS34

def pcS30 : ProgHOL 64 :=
  ProgHOL.seq pcS31 pcS33

def pcS29 : ProgHOL 64 :=
  ProgHOL.decCall (nm "i1") .one (nm "ecp_is_inf") [(cw 1), ExpHOL.var .local (nm "t1")] pcS30

def pcS28 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "ecp_mul") [(cw 1), ExpHOL.var .local (nm "t1"), ExpHOL.var .local (nm "g1"), ExpHOL.rstruct [(cw 4891460686036598785), (cw 2896914383306846353), (cw 13281191951274694749), (cw 3486998266802970665)]]) pcS29

def pcS25 : ProgHOL 64 :=
  ProgHOL.seq pcS26 pcS28

def pcS24 : ProgHOL 64 :=
  ProgHOL.decCall (nm "e2") .one (nm "bn254_parse_g2") [ExpHOL.op .add [ExpHOL.var .local (nm "chunk"), (cw 64)], ExpHOL.var .local (nm "g2")] pcS25

def pcS21 : ProgHOL 64 :=
  ProgHOL.seq pcS22 pcS24

def pcS20 : ProgHOL 64 :=
  ProgHOL.decCall (nm "e1") .one (nm "bn254_parse_g1") [ExpHOL.var .local (nm "chunk"), ExpHOL.var .local (nm "g1")] pcS21

def pcS19 : ProgHOL 64 :=
  ProgHOL.dec (nm "chunk") .one (ExpHOL.op .add [ExpHOL.var .local (nm "pairs"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 192)]]) pcS20

def pcS18 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "n_pairs"))) pcS19

def pcS54 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.var .local (nm "fnum")) (ExpHOL.rstruct [(cw 15230403791020821917), (cw 754611498739239741), (cw 7381016538464732716), (cw 1011752739694698287)])) (ProgHOL.call (some (some (.local, (nm "ok")), none)) (nm "memeq") [ExpHOL.var .local (nm "res"), ExpHOL.var .local (nm "fnum"), (cw 384)])

def pcS53 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memzero") [ExpHOL.var .local (nm "fnum"), (cw 384)]) pcS54

def pcS52 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fq12_pow_words") [ExpHOL.var .local (nm "res"), ExpHOL.var .local (nm "anum"), ExpHOL.var .global (nm "bn_expw"), (cw 44)]) pcS53

def pcS51 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fq12_mul") [ExpHOL.var .local (nm "anum"), ExpHOL.var .local (nm "anum"), ExpHOL.var .local (nm "aden")]) pcS52

def pcS50 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fq12_inv") [ExpHOL.var .local (nm "aden"), ExpHOL.var .local (nm "aden")]) pcS51

def pcS49 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "nontrivial")) ((cw 1))) pcS50 (ProgHOL.skip)

def pcS55 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]) (ProgHOL.return (ExpHOL.var .local (nm "ok")))

def pcS48 : ProgHOL 64 :=
  ProgHOL.seq pcS49 pcS55

def pcS47 : ProgHOL 64 :=
  ProgHOL.dec (nm "ok") .one ((cw 1)) pcS48

def pcS17 : ProgHOL 64 :=
  ProgHOL.seq pcS18 pcS47

def pcS16 : ProgHOL 64 :=
  ProgHOL.dec (nm "i") .one ((cw 0)) pcS17

def pcS15 : ProgHOL 64 :=
  ProgHOL.dec (nm "nontrivial") .one ((cw 0)) pcS16

def pcS14 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fe_set_one") [(cw 12), ExpHOL.var .local (nm "aden")]) pcS15

def pcS13 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fe_set_one") [(cw 12), ExpHOL.var .local (nm "anum")]) pcS14

def pcS12 : ProgHOL 64 :=
  ProgHOL.decCall (nm "res") .one (nm "alloc") [(cw 384)] pcS13

def pcS11 : ProgHOL 64 :=
  ProgHOL.decCall (nm "aden") .one (nm "alloc") [(cw 384)] pcS12

def pcS10 : ProgHOL 64 :=
  ProgHOL.decCall (nm "anum") .one (nm "alloc") [(cw 384)] pcS11

def pcS9 : ProgHOL 64 :=
  ProgHOL.decCall (nm "fden") .one (nm "alloc") [(cw 384)] pcS10

def pcS8 : ProgHOL 64 :=
  ProgHOL.decCall (nm "fnum") .one (nm "alloc") [(cw 384)] pcS9

def pcS7 : ProgHOL 64 :=
  ProgHOL.decCall (nm "P") .one (nm "alloc") [(cw 1152)] pcS8

def pcS6 : ProgHOL 64 :=
  ProgHOL.decCall (nm "Q") .one (nm "alloc") [(cw 1152)] pcS7

def pcS5 : ProgHOL 64 :=
  ProgHOL.decCall (nm "t2") .one (nm "alloc") [(cw 192)] pcS6

def pcS4 : ProgHOL 64 :=
  ProgHOL.decCall (nm "t1") .one (nm "alloc") [(cw 96)] pcS5

def pcS3 : ProgHOL 64 :=
  ProgHOL.decCall (nm "g2") .one (nm "alloc") [(cw 192)] pcS4

def pcS2 : ProgHOL 64 :=
  ProgHOL.decCall (nm "g1") .one (nm "alloc") [(cw 96)] pcS3

def pcS1 : ProgHOL 64 :=
  ProgHOL.decCall (nm "mark") .one (nm "heap_mark") [] pcS2

def pcS0 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "bn254_init") []) pcS1


def pcParams : List (MlS × ShapeHOL) := [((nm "pairs"), ShapeHOL.one), ((nm "n_pairs"), ShapeHOL.one)]

theorem code_pcB : guestCode (nm "bn254_pairing_check") = some (pcParams, pcS0, .one) := by
  have h : fnEntry Guest.Software.guestFn_bn254_pairing_check = (nm "bn254_pairing_check", pcParams, pcS0, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩ h

end InitECandidate.Solver.Pair
