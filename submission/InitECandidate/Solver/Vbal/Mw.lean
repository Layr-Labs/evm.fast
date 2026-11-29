import InitECandidate.Solver.Spec.FootprintGuest

/-! `htab_item`, `htab_has`, `htab_find_leaf`, `memeq` write no memory (`ht_mwClosed`). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Vbal
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.Spec InitECandidate.Solver.SourceCost

def htFns : EntryList :=
  [fnEntry Guest.Software.guestFn_htab_item, fnEntry Guest.Software.guestFn_htab_has,
   fnEntry Guest.Software.guestFn_htab_find_leaf, fnEntry Guest.Software.guestFn_memeq]
def htNames : List MlS := htFns.map Prod.fst

theorem htFns_valid : ∀ e ∈ htFns, guestCode e.1 = some e.2 := by
  intro e he
  simp only [htFns, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 143) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 133) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩

set_option cbv.maxSteps 4000000000 in
theorem htFns_mw : htFns.all (fun e => mwFreeB htNames e.2.2.1) = true := by decide_cbv

theorem ht_mwClosed : MwClosed htNames guestCode :=
  closed_of_entries (chk := mwFreeB) htFns_valid htFns_mw

end InitECandidate.Solver.Vbal
