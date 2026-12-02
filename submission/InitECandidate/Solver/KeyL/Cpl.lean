import InitECandidate.Solver.KeyL.Memeq
import InitECandidate.Solver.Spec.Mpt.Callees
import InitECandidate.Solver.Improvements.FourthConditionalCallCost
import InitECandidate.Solver.Walk.HFind

/-!
# `common_prefix_length` with a short second length

`common_prefix_length(a, al, b, bl)`: `n = min(al, bl) ≤ bl` (`Spec.Mpt.funRet_min`), then `while i <+ n` from
`i = 0` with a free body (a comparison that may return, `i = i + 1`). With `bl ≤ 4096` the loop runs at most
`4097` times (`Copy.cnt_loop`). `cpl_small : CalleeCostP … "common_prefix_length" (bl ≤ 4096) cplP`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyL
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.Spec.Mpt
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy

variable {σ : Type}

abbrev cplP : Nat := 1 + 0 + (W + 0)

theorem min_c : Inv.CalleeCostP σ guestCtx (nm "min") (fun _ _ => True) 0 :=
  Inv.calleeCostP_of_calleeCost (calleeCost_of_tbl Walk.HChunk.hd22_sound.1 (by decide_cbv))

theorem cpl_body {BL : BitVec 64} (hBL : BL.toNat ≤ 4096) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "bl") = some (.val (.word BL))) cplBody cplP := by
  unfold cplBody
  refine FourthConditionalCallCost.costP_decCall min_c (fun _ _ _ _ _ _ => trivial)
    (funSpec_of_funRet (funRet_min guestCtx_code)) ?_
  intro s _ hs vs hvs callee v st hR _ _
  obtain ⟨a, b, m, hvs', rfl, -, hmb⟩ := hR v rfl
  obtain ⟨va, vs1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨vb, vs2, rfl, hb, h2⟩ := evs_cons_inv h1
  change s.locals.lookup (nm "bl") = some vb at hb
  rw [hs] at hb
  cases hb
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs'
  obtain ⟨-, rfl, -⟩ := hvs'
  have hM : m.toNat ≤ 4096 := by omega
  refine Inv.costP_dec fun t _ ht vi hvi _ => ?_
  rw [ev_cw] at hvi; cases hvi
  refine Inv.CostP.pre (P := J m) ?_ ?_
  · exact seqJ (loop1P hM (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
      (Inv.costP_of_cost (cost_return _))
  · rintro u _ rfl
    subst ht
    refine ⟨?_, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
    simp only [setVarHOLFinite]
    rw [lookup_update_ne _ _ (by decide)]
    exact lk_set_self _ _ _

def CplPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[3]? = some (.val (.word N)) ∧ N.toNat ≤ 4096

theorem cpl_small : Inv.CalleeCostP σ guestCtx (nm "common_prefix_length") CplPre cplP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, hD⟩ :=
    lookupCode_four code_common_prefix_length (by decide) (by decide) (by decide) (by decide)
      (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact cpl_body hle s hs (show s.locals.lookup (nm "bl") = _ by rw [hloc]; exact hD) hg

end InitECandidate.Solver.KeyL
