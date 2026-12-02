import InitECandidate.Solver.Rlp.Slices
import InitECandidate.Solver.Rlp.ListCount
import InitECandidate.Solver.Rlp.Itu

/-!
# `rlp_list_to_slices` with the amortized `rlp_list_count` and the short `rlp_item_total_unchecked`

The stage-36 proof (`Rlp/Slices`: the loop is bounded by its strided stores) with the callee prices
`rlp_list_count ≤ lcP` (`Rlp/ListCount`) and `rlp_item_total_unchecked ≤ ituP` (`Rlp/Itu`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev lsLBP2 : Nat := 1 + ituP + ((0 + 0) + ((0 + 0) + (0 + 0)))
abbrev lsP2 : Nat := 1 + lcP + (1 + 2 + ((2 ^ 35 + 9) * (lsLBP2 + 1) + 0))

theorem lb_cost2 : Cost σ guestCtx lsLB lsLBP2 := by
  rw [e_lb, e_k]
  unfold Bnm.stBody
  exact cost_decCall itu_callee (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))

theorem ls_cost2 : Cost σ guestCtx lsBody lsP2 := by
  rw [e_ls]
  refine cost_decCall lc_guest
    (cost_decCall (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "alloc") (B := 2) (by rfl))
      (cost_dec (cost_dec (cost_seq ?_ (cost_return _)))))
  exact Bnm.cost_while_hit (by decide) (by decide) lb_cost2 lb_hits (by decide_cbv) (by decide_cbv)

theorem ls_callee2 : CalleeCost σ guestCtx (nm "rlp_list_to_slices") lsP2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_ls] at h
  have : actual = lsBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact ls_cost2

theorem lsP2_eq : lsP2 = 13709535612240 := by decide

end InitECandidate.Solver.Rlp
