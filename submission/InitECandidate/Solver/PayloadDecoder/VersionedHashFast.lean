import InitECandidate.Solver.PayloadDecoder.TransactionCost
import InitECandidate.Solver.MemSafe.Exb.IvvhCode
import InitECandidate.Solver.KeyL.Ins
import InitECandidate.Solver.Spec.Memeq
import InitECandidate.Solver.Copy.Stride

/-!
# Fast `is_valid_versioned_hashes` loop body

1. `ivInner` calls `memeq(..., vh + k * 32, 32)` with literal length `32 ≤ 4096`, priced at `16,389`
   via `KeyL.memeq_small`.
2. Every completed iteration of `ivInner` returns from `memeq(..., vh + k * 32, 32)`, which by
   `Spec.funRet_memeq` implies `Hit guestCtx.memaddrs (vh + k * 32)`, keeps `vh`, and steps `k` by 1.
   Thus `CopyS.cost_while_addrD` bounds `ivBlob` by `((2^35 + 8 + 31) / 32 + 1) * 16,390 = 1.76 × 10^13`
   (down `17 billion×` from `(2^64 + 1) * 16,390 = 3.02 × 10^23`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace PayloadDecoder
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Exb (ivInner ivBlob ivOuter)
open InitECandidate.Solver.KeyL

variable {σ : Type}

def ivInnerPrice : Nat := 16389

theorem ivInner_cost : Cost σ guestCtx ivInner ivInnerPrice :=
  Inv.cost_of_costP_true (Inv.CostP.pre
    (costK_sound tU0 (tCof tcl0) InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (tCof_sound tcl0_ok)
      ivInner [] ivInnerPrice (by decide_cbv))
    (fun _ _ _ f hf => by simp at hf))

private def ivAddr (s : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match s.locals.lookup (nm "vh"), s.locals.lookup (nm "k") with
  | some (.val (.word vh)), some (.val (.word k)) => some (vh + k * BitVec.ofNat 64 32)
  | _, _ => none

private theorem ivInner_hit {t : PanSemStateFiniteExact 64 σ} (ht : InCtx t guestCtx)
    (hc : Completes t ivInner) :
    ∃ vh k : BitVec 64,
      t.locals.lookup (nm "vh") = some (.val (.word vh)) ∧
      t.locals.lookup (nm "k") = some (.val (.word k)) ∧
      Hit guestCtx.memaddrs (vh + k * BitVec.ofNat 64 32) := by
  unfold ivInner at hc
  -- First, unpack the `.seq` whose left branch is `.ite _ (.return _) .skip`
  have hc2 : Completes t
      (.decCall (nm "eq") .one (nm "memeq")
        [.op .add [.load .one (.op .add [lv (nm "tx"), cw 256]), .panop .mul [lv (nm "j"), cw 32]],
          .op .add [lv (nm "vh"), .panop .mul [lv (nm "k"), cw 32]], cw 32]
        (.seq (.ite (.cmp .equal (lv (nm "eq")) (cw 0)) (.return (cw 0)) .skip)
          (.seq (.assign .local (nm "k") (.op .add [lv (nm "k"), cw 1]))
            (.assign .local (nm "j") (.op .add [lv (nm "j"), cw 1]))))) := by
    unfold Completes at hc ⊢
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq _ _)] at hc
    dsimp only at hc
    cases hite : evaluateHOLFiniteState t (.ite (.cmp .notLower (lv (nm "k")) (lv (nm "nvh"))) (.return (cw 0)) .skip) with
    | mk r1 t1 =>
      rw [hite] at hc
      have hite' : r1 = none ∧ t1 = t := by
        rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)] at hite
        dsimp only at hite
        split at hite
        · split at hite
          · rw [evaluateHOLFiniteState_eq_evaluate_def t .skip] at hite
            simp at hite; exact ⟨hite.1.symm, hite.2.symm⟩
          · rw [evaluateHOLFiniteState_eq_evaluate_def t (.return _)] at hite
            dsimp only at hite
            split at hite <;> (try split at hite) <;> (simp at hite; obtain ⟨rfl, rfl⟩ := hite; simp at hc)
        · simp at hite
          obtain ⟨rfl, rfl⟩ := hite
          simp at hc
      obtain ⟨rfl, rfl⟩ := hite'
      simpa using hc
  -- Next, unpack the `.decCall` to `memeq`
  unfold Completes at hc2
  rw [evaluateHOLFiniteState_eq_evaluate_def t (.decCall _ _ _ _ _)] at hc2
  dsimp only at hc2
  split at hc2
  · simp at hc2
  · rename_i vs hvs
    split at hc2
    · simp at hc2
    · rename_i body callee rs hlu
      split at hc2
      · simp at hc2
      · rename_i hclk
        cases hres : (evaluateHOLFiniteState (callEntryStateHOLFinite t callee) body) with
        | mk r' st' =>
          rw [hres] at hc2
          cases r' with
          | none => simp at hc2
          | some r =>
            cases r with
            | returned v =>
              have hres1 : (evaluateHOLFiniteState (callEntryStateHOLFinite t callee) body).1 = some (.returned v) := by
                rw [hres]
              have hret : MemeqRet guestCtx.memaddrs vs v :=
                funRet_memeq (σ := σ) (X := guestCtx) guestCtx_code vs body callee rs
                  (ht.1 ▸ hlu) (callEntryStateHOLFinite t callee)
                  ⟨ht.1, ht.2.1, ht.2.2⟩ rfl (by rw [hres1]; simp [Good]) v hres1
              obtain ⟨A, B, N, hvsEq, -, hhit⟩ := hret
              subst hvsEq
              obtain ⟨_, r1, h1, -, hr1⟩ := evs_cons_inv hvs
              cases h1
              obtain ⟨_, r2, h2, hB, hr2⟩ := evs_cons_inv hr1
              cases h2
              obtain ⟨_, r3, h3, hN, hr3⟩ := evs_cons_inv hr2
              cases h3
              rw [ev_cw] at hN; cases hN
              have hNne : BitVec.ofNat 64 32 ≠ 0 := by decide
              have hhitB := hhit hNne
              obtain ⟨vh, prod, hvh, hprod, hBeq⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hB
              obtain ⟨k, c32, hk, hc32, hpeq⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hprod
              rw [ev_cw] at hc32; cases hc32
              cases hpeq; cases hBeq
              exact ⟨vh, k, hvh, hk, hhitB⟩
            | _ => simp at hc2

def ivBlobPrice : Nat := (((2 ^ 35 + 8) + 32 - 1) / 32 + 1) * (ivInnerPrice + 1)

theorem ivBlob_cost : Cost σ guestCtx ivBlob ivBlobPrice := by
  unfold ivBlob ivBlobPrice
  refine cost_dec (cost_dec ?_)
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hsl : alignSlack 64 = 8 := by decide
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by rw [hsl]; omega
  have hstepK : Steps σ (nm "k") (· + BitVec.ofNat 64 1) ivInner := by
    have h := stepsB_sound (σ := σ) (nm "k") true ivInner (by decide_cbv)
    simpa [stepFun] using h
  have hkeepVh : Keeps σ (nm "vh") ivInner := keepsB_sound (σ := σ) (nm "vh") ivInner (by decide_cbv)
  refine (InitECandidate.Solver.CopyS.cost_while_addrD ivAddr lo (L + alignSlack 64) 32
    (by decide) (by rw [hsl]; omega) ivInner_cost (fun _ => rfl) ?_).mono ?_
  · intro t ht hc
    obtain ⟨vh, k, hvh, hk, hhit⟩ := ivInner_hit ht hc
    have hw : ivAddr t = some (vh + k * BitVec.ofNat 64 32) := by
      unfold ivAddr; rw [hvh, hk]
    have hvh' : (evaluateHOLFiniteState t ivInner).2.locals.lookup (nm "vh") = some (.val (.word vh)) :=
      (hkeepVh t (by rcases hc with h | h <;> simp [LoopExit, h])).trans hvh
    have hk' : (evaluateHOLFiniteState t ivInner).2.locals.lookup (nm "k") = some (.val (.word (k + BitVec.ofNat 64 1))) :=
      hstepK t k hk hc
    refine ⟨vh + k * BitVec.ofNat 64 32, hw, hit_offset hdom hLs hhit, ?_⟩
    unfold ivAddr; rw [hvh', hk']; dsimp only
    congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; simp
  · apply Nat.mul_le_mul_right
    have hdiv : (L + alignSlack 64 + 32 - 1) / 32 ≤ (2 ^ 35 + 8 + 32 - 1) / 32 :=
      Nat.div_le_div_right (by rw [hsl]; omega)
    exact Nat.add_le_add_right hdiv 1

def outerPriceFast : Nat := 1 + transactionPrice + (1 + 0 + (max ivBlobPrice 0 + 0))

theorem outerCostFast : Cost σ guestCtx ivOuter outerPriceFast := by
  unfold ivOuter outerPriceFast
  have hTxBlob : CalleeCost σ guestCtx (nm "tx_is_blob") 0 :=
    CompactCostReplay.accepted (f := nm "tx_is_blob") (B := 0) (by decide_cbv)
  exact cost_decCall transactionCost (cost_decCall hTxBlob
    (cost_seq (cost_ite ivBlob_cost cost_skip) (cost_assign _ _ _)))

#eval ("outerPriceFast", outerPriceFast)
#print axioms outerCostFast

end PayloadDecoder
