import InitECandidate.Solver.MemSafe.Wg.Code
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Pair.Izb
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Improvements.FastPrimitives
import InitECandidate.Solver.KeyF.TabCore

/-!
# `extract_deposit_data` and `gprS16` with small-length `is_zero_bytes`, `memcpy`, and `memeq`

`extract_deposit_data(data, n, out)` calls `is_zero_bytes(..., 24)` eleven times and `memcpy(..., ≤ 96)`
five times. Pricing them with `FastPrimitives.izb_cost_small` (`C = 24 → 25`) and `KeyF.c0_ok`
(`memcpy`/`memeq` ≤ 4096 → `16,388`) drops `extract_deposit_data` from `4.26 × 10^11` to `82,253`
(`5.2 million×`) and `gprS16` from `4.55 × 10^11` to `9.66 × 10^9` (`47.1×`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wg
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private def priceSL (tU : MlS → Option Nat) (tC : MlS → Nat → Nat → Option Nat) : ProgHOL 64 → Option Nat
  | .skip | .assign _ _ _ | .store _ _ | .storeByte _ _ | .return _ | .raise _ _ => some 0
  | .seq a b => do pure ((← priceSL tU tC a) + (← priceSL tU tC b))
  | .ite _ a b => do pure (max (← priceSL tU tC a) (← priceSL tU tC b))
  | .dec _ _ _ b => priceSL tU tC b
  | .decCall _ _ f args k => do pure (1 + (← InitECandidate.Solver.KeyF.priceF tU tC [] f args) + (← priceSL tU tC k))
  | .call (some (_, none)) f args => do pure (1 + (← InitECandidate.Solver.KeyF.priceF tU tC [] f args) + 0)
  | _ => none

private theorem priceSL_sound {σ : Type} {tU : MlS → Option Nat} {tC : MlS → Nat → Nat → Option Nat}
    (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i b p, tC f i b = some p → Inv.CalleeCostP σ guestCtx f (InitECandidate.Solver.KeyF.PreB i b) p) :
    ∀ p B, priceSL tU tC p = some B → Cost σ guestCtx p B
  | .skip, B, h => by simp [priceSL] at h; subst h; exact cost_skip
  | .assign _ _ _, B, h => by simp [priceSL] at h; subst h; exact cost_assign _ _ _
  | .store _ _, B, h => by simp [priceSL] at h; subst h; exact cost_store _ _
  | .storeByte _ _, B, h => by simp [priceSL] at h; subst h; exact cost_storeByte _ _
  | .return _, B, h => by simp [priceSL] at h; subst h; exact cost_return _
  | .raise _ _, B, h => by simp [priceSL] at h; subst h; exact cost_raise _ _
  | .seq a b, B, h => by
      simp only [priceSL, bind, Option.bind, pure] at h
      cases ha : priceSL tU tC a with
      | none => simp [ha] at h
      | some Ba =>
        simp only [ha] at h
        cases hb : priceSL tU tC b with
        | none => simp [hb] at h
        | some Bb =>
          simp only [hb, Option.some.injEq] at h; subst h
          exact cost_seq (priceSL_sound htU htC a Ba ha) (priceSL_sound htU htC b Bb hb)
  | .ite _ a b, B, h => by
      simp only [priceSL, bind, Option.bind, pure] at h
      cases ha : priceSL tU tC a with
      | none => simp [ha] at h
      | some Ba =>
        simp only [ha] at h
        cases hb : priceSL tU tC b with
        | none => simp [hb] at h
        | some Bb =>
          simp only [hb, Option.some.injEq] at h; subst h
          exact cost_ite (priceSL_sound htU htC a Ba ha) (priceSL_sound htU htC b Bb hb)
  | .dec _ _ _ b, B, h => cost_dec (priceSL_sound htU htC b B h)
  | .decCall _ _ f args k, B, h => by
      simp only [priceSL, bind, Option.bind, pure] at h
      cases hf : InitECandidate.Solver.KeyF.priceF tU tC [] f args with
      | none => simp [hf] at h
      | some Bf =>
        simp only [hf] at h
        cases hk : priceSL tU tC k with
        | none => simp [hk] at h
        | some Bk =>
          simp only [hk, Option.some.injEq] at h; subst h
          obtain ⟨Pre, hcc, hpre⟩ := InitECandidate.Solver.KeyF.price_calleeF tU tC htU htC hf
          apply Inv.cost_of_costP_true
          refine Band.costP_decCall hcc (fun s _ _ vs hvs callee => hpre s (by simp [InitECandidate.Solver.KeyF.FL]) vs hvs callee)
            (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (priceSL_sound htU htC k Bk hk))
  | .call (some (dst, none)) f args, B, h => by
      simp only [priceSL, bind, Option.bind, pure] at h
      cases hf : InitECandidate.Solver.KeyF.priceF tU tC [] f args with
      | none => simp [hf] at h
      | some Bf =>
        simp only [hf, Option.some.injEq] at h; subst h
        obtain ⟨Pre, hcc, hpre⟩ := InitECandidate.Solver.KeyF.price_calleeF tU tC htU htC hf
        apply Inv.cost_of_costP_true
        refine Inv.costP_call hcc (fun s _ _ vs hvs callee => hpre s (by simp [InitECandidate.Solver.KeyF.FL]) vs hvs callee)
          (by intro _ _ _ _ h'; cases h')
  | .call (some (_, some _)) _ _, _, h => by simp [priceSL] at h
  | .call none _ _, _, h => by simp [priceSL] at h
  | .while _ _, _, h => by simp [priceSL] at h
  | .break, _, h => by simp [priceSL] at h
  | .continue, _, h => by simp [priceSL] at h
  | .extCall _ _ _ _ _, _, h => by simp [priceSL] at h
  | .shMemLoad _ _ _ _, _, h => by simp [priceSL] at h
  | .shMemStore _ _ _, _, h => by simp [priceSL] at h
  | .tick, _, h => by simp [priceSL] at h
  | .annot _ _, _, h => by simp [priceSL] at h

private def eddTU : TblState :=
  ([(nm "ld_be64", 1), (nm "heap_mark", 0), (nm "heap_release", 0)], [], [])

private theorem eddTU_sound {σ : Type} : StateSound σ guestCtx eddTU :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "ld_be64") (B := 1) (by decide_cbv))

private def eddCond : InitECandidate.Solver.KeyF.Cond :=
  (nm "memcpy", 2, 96, InitECandidate.Solver.Copy.Tiny.splitCopy 96) ::
    (nm "is_zero_bytes", 1, 24, 25) :: InitECandidate.Solver.KeyF.c0

private theorem eddCond_ok {σ : Type} : InitECandidate.Solver.KeyF.CondOk σ eddCond :=
  InitECandidate.Solver.KeyF.condOk_cons
    (InitECandidate.Solver.Copy.Tiny.memcpy_split (M := 96) (by decide) guestCtx_code)
    (InitECandidate.Solver.KeyF.condOk_cons
      (InitECandidate.Solver.Improvements.FastPrimitives.izb_cost_small (C := 24) (by decide))
      InitECandidate.Solver.KeyF.c0_ok)

abbrev eddPrice : Nat := 418

theorem edd_cost {σ : Type} : CalleeCost σ guestCtx (nm "extract_deposit_data") eddPrice := by
  intro vs body callee rs hl
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  obtain ⟨ret, hc⟩ := declPair_valid (d := Guest.Software.guestFn_extract_deposit_data)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 841) (by decide)) ⟨_, rfl⟩
  have hn : (declPair Guest.Software.guestFn_extract_deposit_data).1 = nm "extract_deposit_data" := rfl
  rw [hn] at hc
  rw [guestCtx_code, hc] at h
  have : body = (declPair Guest.Software.guestFn_extract_deposit_data).2.2 :=
    (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact priceSL_sound eddTU_sound.1 (InitECandidate.Solver.KeyF.tCL_sound eddCond_ok) _ _ (by decide_cbv)

private def g16TU : TblState :=
  ([(nm "extract_deposit_data", eddPrice), (nm "memcpy", 9663676429), (nm "alloc", 2)], [], [])

private theorem g16TU_sound {σ : Type} : StateSound σ guestCtx g16TU :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    InitECandidate.Solver.CopyS.memcpy_costT)
    edd_cost

/-- One log of the inner loop of `process_general_purpose_requests` at the new price. -/
theorem cost_g16E {σ : Type} : Cost σ guestCtx gprS16 9663709630 :=
  priceSL_sound g16TU_sound.1 (InitECandidate.Solver.KeyF.tCL_sound InitECandidate.Solver.KeyF.c0_ok) _ _ (by decide_cbv)

end InitECandidate.Solver.MemSafe.Wg

#print axioms InitECandidate.Solver.MemSafe.Wg.cost_g16E
