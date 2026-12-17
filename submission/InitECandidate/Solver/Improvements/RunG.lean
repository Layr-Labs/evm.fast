import InitECandidate.Solver.Improvements.BlsSmallRun
import InitECandidate.Solver.Pair.GasPp
import InitECandidate.Solver.KeyF.BlsGas
import InitECandidate.Solver.ModB.ModexpFastV

/-!
# `run_precompile` with gas-bounded pairing/BLS handlers and fast `pre_modexp`

Under `GasPp.PG` (`MSG_DATA_N < 2^32` and `EV_GAS_LEFT ≤ MCap`), the five heaviest precompiles are
replaced by sharp bounds:
- `pre_alt_bn128_pairing_check`: `GasPp.pp_costG` (`~1.18e12`)
- `pre_bls_g1_msm`: `BlsGas.pre_bls_g1_msm_costG` (`~8.86e10`)
- `pre_bls_g2_msm`: `BlsGas.pre_bls_g2_msm_costG` (`~2.68e11`)
- `pre_bls_pairing`: `BlsGas.pre_bls_pairing_costG` (`~8.41e10`)
- `pre_modexp`: `ModexpFastV.pre_modexp_cost_fast` (`2.2e12`, unconditional)

All other handlers keep their unconditional prices from `BlsCompactRun.small`, so `handlerBoundG`
drops `170.7×` from `43,224,000,000,000,000` to `253,197,987,549,285` (`pre_p256verify`).
-/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 400000
set_option cbv.maxSteps 4000000000

namespace BlsCompactRun
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS ProgHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Band
open AcceptedCostOverrideRules

/-- The largest price of the handlers other than the 5 gas-bounded / fast-modexp overrides (`pre_p256verify`). -/
def handlerBoundG : Nat := 253197987549285

def overrideNamesG : List MlS :=
  [nm "pre_alt_bn128_pairing_check", nm "pre_bls_g1_msm", nm "pre_bls_g2_msm",
   nm "pre_bls_pairing", nm "pre_modexp"]

def belowG (f : MlS) : Bool :=
  overrideNamesG.contains f ||
    match small.1.lookup f with
    | some b => Nat.ble b handlerBoundG
    | none => false

theorem pricesG : names.all belowG = true := by decide +kernel

theorem pp_le : InitECandidate.Solver.Pair.GasPp.ppPriceK InitECandidate.Solver.Pair.GasPp.qMax ≤
    handlerBoundG := by decide

theorem g1_le : InitECandidate.Solver.KeyF.BlsGas.preG1MsmBG ≤ handlerBoundG := by decide
theorem g2_le : InitECandidate.Solver.KeyF.BlsGas.preG2MsmBG ≤ handlerBoundG := by decide
theorem px_le : InitECandidate.Solver.KeyF.BlsGas.prePxBG ≤ handlerBoundG := by decide
theorem mx_le : InitECandidate.Solver.ModB.ModexpFastV.preModexpBFast ≤ handlerBoundG := by decide

/-- The bound of `run_precompile` under `GasPp.PG`. -/
abbrev runB : Nat := 1 + handlerBoundG

theorem run_costG {σ : Type} :
    Inv.CalleeCostP σ guestCtx (nm "run_precompile")
      (fun _ s => InitECandidate.Solver.Pair.GasPp.PG s) runB := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ret, hc⟩ := declPair_valid (d := Guest.Software.guestFn_run_precompile)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 830) (by decide)) ⟨_, rfl⟩
  have hn : (declPair Guest.Software.guestFn_run_precompile).1 = nm "run_precompile" := rfl
  rw [hn] at hc
  obtain rfl := lookupCode_body hc hl
  have allHandlers : ∀ f ∈ names, Inv.CalleeCostP σ guestCtx f
      (fun _ s => InitECandidate.Solver.Pair.GasPp.PG s) handlerBoundG := by
    intro f hf
    by_cases hp : f = nm "pre_alt_bn128_pairing_check"
    · subst hp; exact InitECandidate.Solver.Pair.GasPp.pp_costG.mono pp_le
    · by_cases hg1 : f = nm "pre_bls_g1_msm"
      · subst hg1; exact InitECandidate.Solver.KeyF.BlsGas.pre_bls_g1_msm_costG.mono g1_le
      · by_cases hg2 : f = nm "pre_bls_g2_msm"
        · subst hg2; exact InitECandidate.Solver.KeyF.BlsGas.pre_bls_g2_msm_costG.mono g2_le
        · by_cases hpx : f = nm "pre_bls_pairing"
          · subst hpx; exact InitECandidate.Solver.KeyF.BlsGas.pre_bls_pairing_costG.mono px_le
          · by_cases hmx : f = nm "pre_modexp"
            · subst hmx
              exact Inv.calleeCostP_of_calleeCost
                (InitECandidate.Solver.ModB.ModexpFastV.pre_modexp_cost_fast.mono' mx_le)
            · have h := List.all_eq_true.mp pricesG f hf
              have hne : overrideNamesG.contains f = false := by
                cases hc : overrideNamesG.contains f
                · rfl
                · exfalso
                  have hm : f ∈ overrideNamesG := List.contains_iff_mem.mp hc
                  simp only [overrideNamesG, List.mem_cons, List.not_mem_nil, or_false] at hm
                  rcases hm with h1 | h1 | h1 | h1 | h1
                  · exact hp h1
                  · exact hg1 h1
                  · exact hg2 h1
                  · exact hpx h1
                  · exact hmx h1
              unfold belowG at h
              rw [hne, Bool.false_or] at h
              split at h
              · rename_i b hb
                exact (Inv.calleeCostP_of_calleeCost
                  ((calleeCost_of_tbl (small_sound (σ := σ)).1 hb).mono' (Nat.le_of_ble_eq_true h)))
              · cases h
  have hstep := dcost_one (P := fun s => InitECandidate.Solver.Pair.GasPp.PG s) allHandlers
    (fun _ h _ _ => h) installed dispatch_shape
  exact hstep.pre fun _ _ h => h.2

end BlsCompactRun
