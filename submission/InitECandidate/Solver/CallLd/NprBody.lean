import InitECandidate.Solver.TxAl.Defs

/-! The body of `htr_new_payload_request` as named statements (`nrS0` is the body). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.Spec InitECandidate.Solver.SourceCost

def nrS7 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]) (ProgHOL.return ((cw 0)))

def nrS6 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "merkleize") [ExpHOL.var .local (nm "ch"), (cw 4), (cw 4), ExpHOL.var .local (nm "out")]) nrS7

def nrS5 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_requests") [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "si"), (cw 32)]), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 96)]]) nrS6

def nrS4 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 64)], ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "si"), (cw 24)]), (cw 32)]) nrS5

def nrS3 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_plist_chunks") [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "si"), (cw 8)]), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "si"), (cw 16)]), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "si"), (cw 16)]), ExpHOL.op .add [ExpHOL.var .local (nm "ch"), (cw 32)]]) nrS4

def nrS2 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "htr_payload") [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "si"), (cw 0)]), ExpHOL.var .local (nm "ch")]) nrS3

def nrS1 : ProgHOL 64 :=
  ProgHOL.decCall (nm "ch") .one (nm "alloc") [ExpHOL.panop .mul [(cw 4), (cw 32)]] nrS2

def nrS0 : ProgHOL 64 :=
  ProgHOL.decCall (nm "mark") .one (nm "heap_mark") [] nrS1


def nrParams : List (MlS × ShapeHOL) := [((nm "si"), ShapeHOL.one), ((nm "out"), ShapeHOL.one)]

theorem code_nrB : guestCode (nm "htr_new_payload_request") = some (nrParams, nrS0, .one) := by
  have h : fnEntry Guest.Software.guestFn_htr_new_payload_request = (nm "htr_new_payload_request", nrParams, nrS0, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 218) (by decide)) ⟨_, rfl⟩ h

end InitECandidate.Solver.CallLd
