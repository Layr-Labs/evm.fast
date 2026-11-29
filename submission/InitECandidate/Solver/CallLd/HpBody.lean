import InitECandidate.Solver.TxAl.Defs

/-! The body of `htr_payload` as named statements (`hpS0` is the body). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.Spec InitECandidate.Solver.SourceCost

def hpS23 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_pbytes") [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "txs"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 16)]]), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "txs"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 16)], (cw 8)]), ExpHOL.op .add [ExpHOL.var .local (nm "roots"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 32)]]]) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))

def hpS22 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "ntx"))) hpS23

def hpS32 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_withdrawal") [ExpHOL.op .add [ExpHOL.var .local (nm "wd"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 44)]], ExpHOL.op .add [ExpHOL.var .local (nm "roots"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 32)]]]) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))

def hpS31 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "nwd"))) hpS32

def hpS40 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]) (ProgHOL.return ((cw 0)))

def hpS39 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_pcontainer") [ExpHOL.var .local (nm "ch"), (cw 19), ExpHOL.var .local (nm "out")]) hpS40

def hpS38 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_u64_at") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 532)], ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 576)]]) hpS39

def hpS37 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_pbytes") [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 64)]), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 72)]), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 544)]]) hpS38

def hpS36 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_u64_at") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 520)], ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 512)]]) hpS37

def hpS35 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_u64_at") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 512)], ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 480)]]) hpS36

def hpS34 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "m2")]) hpS35

def hpS33 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_plist_chunks") [ExpHOL.var .local (nm "roots"), ExpHOL.var .local (nm "nwd"), ExpHOL.var .local (nm "nwd"), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 448)]]) hpS34

def hpS30 : ProgHOL 64 :=
  ProgHOL.seq hpS31 hpS33

def hpS29 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "i") ((cw 0))) hpS30

def hpS28 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "roots")), none)) (nm "alloc") [ExpHOL.op .add [ExpHOL.panop .mul [ExpHOL.var .local (nm "nwd"), (cw 32)], (cw 32)]]) hpS29

def hpS27 : ProgHOL 64 :=
  ProgHOL.dec (nm "nwd") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 56)])) hpS28

def hpS26 : ProgHOL 64 :=
  ProgHOL.dec (nm "wd") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 48)])) hpS27

def hpS25 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "m2")]) hpS26

def hpS24 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_plist_chunks") [ExpHOL.var .local (nm "roots"), ExpHOL.var .local (nm "ntx"), ExpHOL.var .local (nm "ntx"), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 416)]]) hpS25

def hpS21 : ProgHOL 64 :=
  ProgHOL.seq hpS22 hpS24

def hpS20 : ProgHOL 64 :=
  ProgHOL.dec (nm "i") .one ((cw 0)) hpS21

def hpS19 : ProgHOL 64 :=
  ProgHOL.decCall (nm "roots") .one (nm "alloc") [ExpHOL.op .add [ExpHOL.panop .mul [ExpHOL.var .local (nm "ntx"), (cw 32)], (cw 32)]] hpS20

def hpS18 : ProgHOL 64 :=
  ProgHOL.decCall (nm "m2") .one (nm "heap_mark") [] hpS19

def hpS17 : ProgHOL 64 :=
  ProgHOL.dec (nm "ntx") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 40)])) hpS18

def hpS16 : ProgHOL 64 :=
  ProgHOL.dec (nm "txs") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 32)])) hpS17

def hpS15 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 384)], ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 472)], (cw 32)]) hpS16

def hpS14 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 352)], ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 440)], (cw 32)]) hpS15

def hpS13 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_bytes_list") [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 16)]), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 24)]), (cw 1), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 320)]]) hpS14

def hpS12 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_u64_at") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 428)], ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 288)]]) hpS13

def hpS11 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_u64_at") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 420)], ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 256)]]) hpS12

def hpS10 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_u64_at") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 412)], ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 224)]]) hpS11

def hpS9 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_u64_at") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 404)], ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 192)]]) hpS10

def hpS8 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 160)], ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 372)], (cw 32)]) hpS9

def hpS7 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_bytes_vector") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 116)], (cw 256), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 128)]]) hpS8

def hpS6 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 96)], ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 84)], (cw 32)]) hpS7

def hpS5 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 64)], ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 52)], (cw 32)]) hpS6

def hpS4 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_bytes_vector") [ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 32)], (cw 20), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 32)]]) hpS5

def hpS3 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.var .local (nm "ch"), ExpHOL.op .add [ExpHOL.var .local (nm "raw"), (cw 0)], (cw 32)]) hpS4

def hpS2 : ProgHOL 64 :=
  ProgHOL.decCall (nm "ch") .one (nm "alloc") [ExpHOL.panop .mul [(cw 19), (cw 32)]] hpS3

def hpS1 : ProgHOL 64 :=
  ProgHOL.decCall (nm "mark") .one (nm "heap_mark") [] hpS2

def hpS0 : ProgHOL 64 :=
  ProgHOL.dec (nm "raw") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "pl"), (cw 0)])) hpS1


def hpParams : List (MlS × ShapeHOL) := [((nm "pl"), ShapeHOL.one), ((nm "out"), ShapeHOL.one)]

theorem code_hpB : guestCode (nm "htr_payload") = some (hpParams, hpS0, .one) := by
  have h : fnEntry Guest.Software.guestFn_htr_payload = (nm "htr_payload", hpParams, hpS0, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 210) (by decide)) ⟨_, rfl⟩ h

end InitECandidate.Solver.CallLd
