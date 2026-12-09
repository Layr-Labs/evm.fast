import InitECandidate.Solver.Restore.HitK
import InitECandidate.Solver.Walk.HFind23

/-!
# `state_restore` over the strided-copy walk table (`Walk.HFind23`)

Replaces the `Tight.Find` prices of `htab_set` and `htab_del` with their `Walk.hFind23` prices
(`180,388,626,654` and `44,023,414,832`), reducing `state_restore` from `3.96 × 10^28` to
`193,690,813,375,245,713,856` (`1.94 × 10^20`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Restore
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec

variable {σ : Type}

abbrev setP4 : Nat := 180388626654
abbrev delP4 : Nat := 44023414832
abbrev restoreP4 : Nat := ((2 ^ 35 + 8) / 32 + 2) * (0 + max (1 + setP4 + 0) (1 + delP4 + 0) + 1) + 0

theorem restore_cost4 : CalleeCost σ guestCtx (nm "state_restore") restoreP4 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one code_state_restore hl
  have hset : CalleeCost σ guestCtx (nm "htab_set") setP4 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hdel : CalleeCost σ guestCtx (nm "htab_del") delP4 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hb : Cost σ guestCtx restoreLoopBody (0 + max (1 + setP4 + 0) (1 + delP4 + 0)) :=
    cost_seq (cost_assign _ _ _) (cost_dec (cost_dec (cost_dec (cost_ite
      (cost_call (Bh := 0) hset (by intro _ _ _ _ h; cases h))
      (cost_call (Bh := 0) hdel (by intro _ _ _ _ h; cases h))))))
  exact cost_seq (cost_while_hitA_decK (c := restoreCond) rAddr (k := 32) (by decide) (by decide) hb
    (fun _ => rfl) restore_acc) (cost_return _)

#print axioms restore_cost4

end InitECandidate.Solver.Restore
