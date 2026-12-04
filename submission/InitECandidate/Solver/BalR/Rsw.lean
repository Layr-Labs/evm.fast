import InitECandidate.Solver.BalR.RemoveK
import InitECandidate.Solver.MemSafe.Bal.RemoveStorage
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Spec.Bridge
import InitECandidate.Solver.Spec.Mpt.Leaves.Common

/-!
# `remove_storage_write(addr, slot, idx)`

Two `htab_get` lookups, then `bal_list_remove_idx(sl.1, 40, idx)` (element size the constant `40`, so
`blr_callee` applies in every state), then possibly `htab_del`. The callees `htab_get` / `htab_del` are priced from
the walk table.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.BalR
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev hgP : Nat := 1236950581831
abbrev hdP : Nat := 1236950581831

abbrev rswP : Nat := 1 + hgP + (max 0 0 + (1 + hgP + (max 0 0 + ((1 + blrPK 40 + 0) + (max (1 + hdP + 0) 0 + 0)))))

theorem blr_call (a c : ExpHOL 64) :
    Cost σ guestCtx (.call (some (none, none)) (nm "bal_list_remove_idx") [a, cw 40, c]) (1 + blrPK 40 + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (blr_calleeK 40 (by decide)) ?_
  intro s _ _ vs he _
  obtain ⟨va, vb, vc, rfl, _, hb, _⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_three_inv' he
  rw [ev_cw] at hb
  cases hb
  exact ⟨BitVec.ofNat 64 40, rfl, by decide, by decide⟩

theorem rsw_body : Cost σ guestCtx MemSafe.Bal.rsBody rswP := by
  have hg : CalleeCost σ guestCtx (nm "htab_get") hgP :=
    calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)
  have hd : CalleeCost σ guestCtx (nm "htab_del") hdP :=
    calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)
  unfold MemSafe.Bal.rsBody MemSafe.Bal.rsMid MemSafe.Bal.rsTail
  exact cost_decCall hg (cost_seq (cost_ite (cost_return _) cost_skip) (cost_dec
    (cost_decCall hg (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_seq (blr_call _ _) (cost_seq (cost_ite (cost_call (Bh := 0) hd (by intro _ _ _ _ h; cases h)) cost_skip)
        (cost_return _)))))))

theorem rsw_callee : CalleeCost σ guestCtx (nm "remove_storage_write") rswP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_three MemSafe.Bal.code_remove_storage_write (by decide) (by decide) (by decide) hl
  exact rsw_body

#eval rswP
end InitECandidate.Solver.BalR
