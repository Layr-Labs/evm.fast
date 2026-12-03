import InitECandidate.Solver.Dst.Code

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def cD (f : String) (args : List (ExpHOL 64)) : ProgHOL 64 := .call (some (none, none)) (nm f) args

def daTail : ProgHOL 64 := .seq (cD "set_account" [lv (nm "addr"), cw 1]) (.return (cw 0))
def daBody : ProgHOL 64 := .seq (cD "destroy_storage" [lv (nm "addr")]) daTail

def mscIte : ProgHOL 64 :=
  .ite (.cmp .notEqual (lv (nm "e")) (cw 0)) (cD "destroy_account" [lv (nm "addr")]) .skip
def mscE : ProgHOL 64 :=
  .decCall (nm "e") .one (nm "acct_is_empty") [lv (nm "a")] (.seq mscIte (.return (cw 0)))
def mscBody : ProgHOL 64 := .seq (cD "set_account" [lv (nm "addr"), lv (nm "a")]) mscE

def clTail : ProgHOL 64 := .seq (cD "modify_state_commit" [lv (nm "addr"), lv (nm "a")]) (.return (cw 0))
def clSt2 : ProgHOL 64 :=
  .seq (.store (.op .add [lv (nm "a"), cw 48]) (.var .global (nm "empty_code_hash"))) clTail
def clSt1 : ProgHOL 64 := .seq (.store (.op .add [lv (nm "a"), cw 0]) (cw 0)) clSt2
def clCopy : ProgHOL 64 :=
  .seq (.call (some (some (.local, nm "a"), none)) (nm "acct_copy") [lv (nm "a")]) clSt1
def clGet : ProgHOL 64 := .decCall (nm "a") .one (nm "get_account") [lv (nm "addr")] clCopy
def clBody : ProgHOL 64 := .seq (cD "destroy_storage" [lv (nm "addr")]) clGet

def p1 : List (MlS × ShapeHOL) := [(nm "addr", .one)]
def p2 : List (MlS × ShapeHOL) := [(nm "addr", .one), (nm "a", .one)]

theorem code_da : guestCode (nm "destroy_account") = some (p1, daBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_destroy_account = (nm "destroy_account", p1, daBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 390) (by decide)) ⟨_, rfl⟩ h

theorem code_msc : guestCode (nm "modify_state_commit") = some (p2, mscBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_modify_state_commit = (nm "modify_state_commit", p2, mscBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 391) (by decide)) ⟨_, rfl⟩ h

theorem code_cl : guestCode (nm "clear_account_preserving_balance") = some (p1, clBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_clear_account_preserving_balance =
      (nm "clear_account_preserving_balance", p1, clBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 392) (by decide)) ⟨_, rfl⟩ h

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.code_da
#print axioms InitECandidate.Solver.Dst.code_msc
#print axioms InitECandidate.Solver.Dst.code_cl
