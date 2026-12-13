import InitECandidate.Solver.Improvements.BlsSmallRun
import InitECandidate.Solver.Pair.GasPp

/-!
# `run_precompile` with the pairing check priced under a gas bound

Every handler except `pre_alt_bn128_pairing_check` keeps its unconditional price from
`BlsCompactRun.small` (now at most `handlerBoundG = 43224000000000000`, the `pre_modexp` price);
the pairing check is priced by `GasPp.pp_costG M` when the running message has
`MSG_DATA_N < 2^32` (`GasPp.PG`, a fact about the memory and the globals, so it holds at each
handler's entry).
-/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000

namespace BlsCompactRun
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS ProgHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Band
open AcceptedCostOverrideRules

/-- The largest price of the handlers other than the pairing check. -/
def handlerBoundG : Nat := 43224000000000000

def belowG (f : MlS) : Bool :=
  f == nm "pre_alt_bn128_pairing_check" ||
    match small.1.lookup f with
    | some b => Nat.ble b handlerBoundG
    | none => false

theorem pricesG : names.all belowG = true := by decide +kernel

theorem pp_le : InitECandidate.Solver.Pair.GasPp.ppPriceK InitECandidate.Solver.Pair.GasPp.qMax ≤
    handlerBoundG := by decide +kernel

/-- The bound of `run_precompile` when the running message has `MSG_DATA_N < 2^32`. -/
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
    · subst hp
      exact InitECandidate.Solver.Pair.GasPp.pp_costG.mono pp_le
    · have h := List.all_eq_true.mp pricesG f hf
      unfold belowG at h
      have hne : (f == nm "pre_alt_bn128_pairing_check") = false := by
        simpa using hp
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
