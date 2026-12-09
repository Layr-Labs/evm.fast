import InitECandidate.Solver.Bnm.Mul
import InitECandidate.Solver.Bnm.HitDiv

/-!
# `bn_mul` with stride-divided domain bounds (`k = 8`)

Replaces `Bnm.cost_while_hit` (`2 ^ 35 + 9`) with `Bnm.cost_while_hit_div` (`(2 ^ 35 + 8) / 8 + 2 = 4,294,967,299`)
on all three loops of `bn_mul`, dropping `bn_mul` by `64×` from `1.18 × 10^21` to `1.84 × 10^19`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev W8 : Nat := (2 ^ 35 + 8) / 8 + 2

theorem loop1_fast : Cost σ guestCtx bmS2 (W8 * (0 + 1)) :=
  cost_while_hit_div (base := nm "out") (i := nm "i") (k := 8) (by decide) (by decide) c3
    (stBody_hits (σ := σ) (v := cw 0) (rest := ProgHOL.assign .local (nm "i")
      (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])) (fun t x h => val_cw t 0 x h))
    (by decide_cbv) (by decide_cbv)

theorem loop3_fast : Cost σ guestCtx bmS12 (W8 * (0 + 1)) :=
  cost_while_hit_div (base := nm "o") (i := nm "j") (k := 8) (by decide) (by decide) c13
    (decSt_hits (σ := σ) (x := nm "t") (v := ExpHOL.op .and [ExpHOL.var .local (nm "t"), (cw 4294967295)])
      (rest := bmS15) (by decide) (by decide) (fun t x h => val_and t _ _ x h))
    (by decide_cbv) (by decide_cbv)

theorem body2_fast : Cost σ guestCtx bmS7 (W8 * (0 + 1) + 0) :=
  cost_dec (cost_dec (cost_dec (cost_dec (cost_seq loop3_fast c16))))

theorem bmS7_hits : HitsAt (σ := σ) (nm "a") (nm "i") 8 bmS7 := by
  intro t ht hc
  unfold bmS7 at hc
  obtain ⟨v, hv, -⟩ := TxAl.dec_completes hc
  obtain ⟨w, hw, hm, -⟩ := ev_load_one hv
  obtain ⟨R, I, hR, hI, hW⟩ := stride_inv hw
  refine ⟨R, I, hR, hI, ?_⟩
  rw [← hW]
  exact Or.inl (ht.2.1 ▸ hm)

theorem loop2_fast : Cost σ guestCtx bmS6 (W8 * ((W8 * (0 + 1) + 0) + 1)) :=
  cost_while_hit_div (base := nm "a") (i := nm "i") (k := 8) (by decide) (by decide) body2_fast
    bmS7_hits (by decide_cbv) (by decide_cbv)

abbrev mulPriceFast : Nat := W8 * (0 + 1) + (0 + (W8 * ((W8 * (0 + 1) + 0) + 1) + 0))

theorem mul_cost_fast : CalleeCost σ guestCtx (nm "bn_mul") mulPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_bm] at hc
  have body : actual = bmS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact cost_dec (cost_seq loop1_fast (cost_seq (cost_assign _ _ _) (cost_seq loop2_fast (cost_return _))))

#eval ("mulPriceFast", mulPriceFast)
#print axioms mul_cost_fast

end InitECandidate.Solver.Bnm
