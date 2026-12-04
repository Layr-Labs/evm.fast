import InitECandidate.Solver.Dst.Inc

/-! `move_ether`'s body, split for the cost walk under `G`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

def sh4 : ShapeHOL := .comb [.one, .one, .one, .one]
def ld8 (x : String) : ExpHOL 64 := .load sh4 (.op .add [lv (nm x), cw 8])
def pME : List (MlS × ShapeHOL) := [(nm "sender", .one), (nm "recipient", .one), (nm "amount", sh4)]

def meTl : ProgHOL 64 := .seq (cD "modify_state_commit" [lv (nm "recipient"), lv (nm "r")]) (.return (cw 0))
def meSt2 : ProgHOL 64 := .store (.op .add [lv (nm "r"), cw 8]) (lv (nm "nb"))
def meAdd : ProgHOL 64 :=
  .call (some (some (.local, nm "nb"), none)) (nm "u256_add") [ld8 "r", lv (nm "amount")]
def meCp2 : ProgHOL 64 := .call (some (some (.local, nm "r"), none)) (nm "acct_copy") [lv (nm "r")]
def meR : ProgHOL 64 := .seq meCp2 (.seq meAdd (.seq meSt2 meTl))
def meM1 : ProgHOL 64 := cD "modify_state_commit" [lv (nm "sender"), lv (nm "s")]
def meK2 : ProgHOL 64 := .seq meM1 (.decCall (nm "r") .one (nm "get_account") [lv (nm "recipient")] meR)
def meSt1 : ProgHOL 64 := .store (.op .add [lv (nm "s"), cw 8]) (lv (nm "nb"))
def meK1 : ProgHOL 64 := .seq meSt1 meK2
def meNb : ProgHOL 64 := .decCall (nm "nb") sh4 (nm "u256_sub") [ld8 "s", lv (nm "amount")] meK1
def meCp1 : ProgHOL 64 := .call (some (some (.local, nm "s"), none)) (nm "acct_copy") [lv (nm "s")]
def meIte : ProgHOL 64 :=
  .ite (.cmp .notEqual (lv (nm "lt")) (cw 0)) (.raise (nm "StateErr") (cw 4)) .skip
def meK0 : ProgHOL 64 := .seq meIte (.seq meCp1 meNb)
def meLt : ProgHOL 64 := .decCall (nm "lt") .one (nm "u256_lt") [ld8 "s", lv (nm "amount")] meK0
def meBody : ProgHOL 64 := .decCall (nm "s") .one (nm "get_account") [lv (nm "sender")] meLt

theorem code_me : guestCode (nm "move_ether") = some (pME, meBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_move_ether = (nm "move_ether", pME, meBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 395) (by decide)) ⟨_, rfl⟩ h

end InitECandidate.Solver.Dst
