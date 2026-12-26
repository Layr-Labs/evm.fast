import InitECandidate.Solver.Bnm.Al3
import InitECandidate.Solver.Bnm.Rwh
import InitECandidate.Solver.Bnm.RlpSmall
import InitECandidate.Solver.Bnm.RlpPutFast
import InitECandidate.Solver.Bnm.TxPutFast
import InitECandidate.Solver.Divm.MulmodReplayFast
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay
import InitECandidate.Solver.TxAl.RecoverFast

/-!
# Linear-Time Output-Pointer Bound for `tx_put_access_list` + Fast Replay (`Tight2/TxAccessLinear.lean`)

1. **`PtrAmort`**: generic amortized cost with credit over a monotonically advancing mapped local
   pointer `pVar` in `[lo, lo + L)` (potential `U * (L' - (P - lo).toNat)` with `L' = L + 4096`).
2. **`relh_hit_spec`**: `rlp_encode_list_header(dst, pl)` hits `dst` and returns `w` with `1 ≤ w ≤ 9`.
3. **`access_list_payload_len_cost`**: stride-24 hit bound (`~1.96 × 10^11`, down `12.8 billion×`).
4. **`tx_put_access_list_cost_linear`**: amortizes BOTH the outer record loop and the inner storage-key
   loop against the single output pointer `p` (`~2.72 × 10^13`, down `1.42 billion×` from `3.87 × 10^22`).
5. **`auth_list_payload_len_cost`** + **`tx_put_authorizations_cost_fast`**: stride-120 hit bound
   (`auth_list_payload_len`: `4.15 × 10^21 → ~6.4 × 10^10`; `tx_put_authorizations`: `4.29 × 10^21 → 1.39 × 10^20`).
6. Replays everything + `MulmodReplayFast` + `KeccakFast` through `tx_encode_bound`, `encode_transaction`,
   and `recover_sender_with_chain_id`:
   - `encode_transaction`: `3.872 × 10^22 → 1.39 × 10^20` (`278×` drop!)
   - `recover_sender_with_chain_id`: `5.588 × 10^22 → 8.34 × 10^20` (`67×` drop!)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Bnm
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. Generic monotonic mapped-pointer potential framework (`PtrAmort`) -/

def IsNormal (r : Option (PanSemResultExact 64)) : Prop := r = none

/-- Remaining distance of mapped pointer `pVar` inside `[lo, lo + L')`, weighted by `U`. -/
def ptrPot (pVar : MlS) (lo : BitVec 64) (L' U : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match wordLocal s pVar with
  | some P => U * (L' - (P - lo).toNat)
  | none => 0

theorem ptrPot_le (pVar : MlS) (lo : BitVec 64) (L' U : Nat) (s : PanSemStateFiniteExact 64 σ) :
    ptrPot pVar lo L' U s ≤ U * L' := by
  unfold ptrPot
  cases wordLocal s pVar with
  | none => exact Nat.zero_le _
  | some P => exact Nat.mul_le_mul_left U (Nat.sub_le _ _)

/- `lookup_resVarEq_ne` is already in `InitECandidate.Solver.Spec`. -/

/-- Amortized cost judgment with credit `Cr`:
    - normal completion (`r = none`) satisfies `s.clock + Φ(s') + Cr ≤ s'.clock + Φ(s) + Bn`
    - non-normal exit (`r ≠ none`) satisfies `s.clock ≤ s'.clock + Φ(s) + Ba`. -/
def PtrAmort (pVar : MlS) (lo : BitVec 64) (L' U : Nat) (p : ProgHOL 64) (Bn Cr Ba : Nat) : Prop :=
  ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → Good (evaluateHOLFiniteState s p).1 →
    (IsNormal (evaluateHOLFiniteState s p).1 →
      s.clock + ptrPot pVar lo L' U (evaluateHOLFiniteState s p).2 + Cr ≤
        (evaluateHOLFiniteState s p).2.clock + ptrPot pVar lo L' U s + Bn) ∧
    (¬ IsNormal (evaluateHOLFiniteState s p).1 →
      s.clock ≤ (evaluateHOLFiniteState s p).2.clock + ptrPot pVar lo L' U s + Ba)

theorem ptrAmort_mono {pVar : MlS} {lo : BitVec 64} {L' U Bn Cr Ba Bn' Cr' Ba' : Nat} {p : ProgHOL 64}
    (h : PtrAmort (σ := σ) pVar lo L' U p Bn Cr Ba)
    (hnet : Bn + Cr' ≤ Bn' + Cr) (ha : Ba ≤ Ba') :
    PtrAmort (σ := σ) pVar lo L' U p Bn' Cr' Ba' := fun s hs hg =>
  ⟨fun hN => by have := (h s hs hg).1 hN; omega,
   fun hA => by have := (h s hs hg).2 hA; omega⟩

theorem ptrAmort_to_cost {pVar : MlS} {lo : BitVec 64} {L' U Bn Cr Ba : Nat} {p : ProgHOL 64}
    (h : PtrAmort (σ := σ) pVar lo L' U p Bn Cr Ba) :
    Cost σ guestCtx p (U * L' + max Bn Ba) := by
  intro s hs hg
  have hle := ptrPot_le pVar lo L' U s
  have ⟨h1, h2⟩ := h s hs hg
  by_cases hN : IsNormal (evaluateHOLFiniteState s p).1
  · have := h1 hN
    exact ⟨by omega, inCtx_eval hs p⟩
  · have := h2 hN
    exact ⟨by omega, inCtx_eval hs p⟩

theorem ptrAmort_of_keeps {pVar : MlS} {lo : BitVec 64} {L' U B : Nat} {p : ProgHOL 64}
    (hc : Cost σ guestCtx p B) (hk : Keeps σ pVar p) :
    PtrAmort (σ := σ) pVar lo L' U p B 0 B := by
  intro s hs hg
  have hcost := (hc s hs hg).1
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  have heq : (evaluateHOLFiniteState s p).2.locals.lookup pVar = s.locals.lookup pVar :=
    hk s (by simp [LoopExit, IsNormal] at hN ⊢; exact Or.inl hN)
  have hpot : ptrPot pVar lo L' U (evaluateHOLFiniteState s p).2 = ptrPot pVar lo L' U s := by
    simp only [ptrPot, wordLocal, heq]
  omega

theorem ptrAmort_of_advance {pVar : MlS} {lo : BitVec 64} {L L' U B dMin dMax : Nat} {p : ProgHOL 64}
    (hL' : L + dMax ≤ L') (hwrap : L' < 2 ^ 64)
    (hc : Cost σ guestCtx p B)
    (hadv : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      (evaluateHOLFiniteState s p).1 = none →
      ∃ (P d : BitVec 64),
        s.locals.lookup pVar = some (.val (.word P)) ∧
        (P - lo).toNat < L ∧
        dMin ≤ d.toNat ∧ d.toNat ≤ dMax ∧
        (evaluateHOLFiniteState s p).2.locals.lookup pVar = some (.val (.word (P + d)))) :
    PtrAmort (σ := σ) pVar lo L' U p B (U * dMin) B := by
  intro s hs hg
  have hcost := (hc s hs hg).1
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  obtain ⟨P, d, hP, hPlt, hdMin, hdMax, hP'⟩ := hadv s hs hN
  have hsub : ((P + d) - lo).toNat = (P - lo).toNat + d.toNat := by
    have h1 : (P + d) - lo = (P - lo) + d := by bv_omega
    rw [h1, BitVec.toNat_add_of_lt (by omega)]
  have hpot1 : ptrPot pVar lo L' U s = U * (L' - (P - lo).toNat) := by
    simp [ptrPot, wordLocal, hP]
  have hpot2 : ptrPot pVar lo L' U (evaluateHOLFiniteState s p).2 = U * (L' - ((P + d) - lo).toNat) := by
    simp [ptrPot, wordLocal, hP']
  rw [hpot1, hpot2, hsub]
  have hdiff : L' - ((P - lo).toNat + d.toNat) + dMin ≤ L' - (P - lo).toNat := by omega
  have hmul : U * (L' - ((P - lo).toNat + d.toNat)) + U * dMin ≤ U * (L' - (P - lo).toNat) := by
    rw [← Nat.mul_add]; exact Nat.mul_le_mul_left U hdiff
  omega

theorem ptrAmort_seq {pVar : MlS} {lo : BitVec 64} {L' U B1n C1 B1a B2n C2 B2a : Nat} {a b : ProgHOL 64}
    (ha : PtrAmort (σ := σ) pVar lo L' U a B1n C1 B1a)
    (hb : PtrAmort (σ := σ) pVar lo L' U b B2n C2 B2a) :
    PtrAmort (σ := σ) pVar lo L' U (.seq a b) (B1n + B2n) (C1 + C2) (max B1a (B1n + B2a)) := by
  intro s hs hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  have hctxA := inCtx_eval hs a
  cases h1 : evaluateHOLFiniteState s a with
  | mk r1 t1 =>
    rw [h1] at hctxA; dsimp only at hctxA ⊢
    cases r1 with
    | none =>
      dsimp only
      intro hg
      have ha1 := (ha s hs (by rw [h1]; simp [Good])).1 (by rw [h1]; rfl)
      rw [h1] at ha1; dsimp only at ha1
      have ⟨hb1, hb2⟩ := hb t1 hctxA hg
      refine ⟨fun hN => ?_, fun hA => ?_⟩
      · have := hb1 hN; omega
      · have := hb2 hA; omega
    | some rv =>
      dsimp only
      intro hg
      have ha2 := (ha s hs (by rw [h1]; exact hg)).2 (by rw [h1]; simp [IsNormal])
      rw [h1] at ha2; dsimp only at ha2
      refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by omega⟩

theorem ptrAmort_seq_assoc_left {pVar : MlS} {lo : BitVec 64} {L' U Bn Cr Ba : Nat}
    {a b c : ProgHOL 64}
    (h : PtrAmort (σ := σ) pVar lo L' U (.seq (.seq a b) c) Bn Cr Ba) :
    PtrAmort (σ := σ) pVar lo L' U (.seq a (.seq b c)) Bn Cr Ba := by
  intro s hs hg
  have heq : evaluateHOLFiniteState s (.seq a (.seq b c)) =
      evaluateHOLFiniteState s (.seq (.seq a b) c) := by
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a (.seq b c))]; dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.seq a b) c)]; dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]; dsimp only
    cases evaluateHOLFiniteState s a with
    | mk r1 t1 =>
      cases r1 with
      | none => rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.seq b c)]
      | some rv => rfl
  rw [heq] at hg ⊢
  exact h s hs hg

theorem ptrAmort_dec {pVar : MlS} {lo : BitVec 64} {L' U Bn Cr Ba : Nat}
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64}
    (hne : n ≠ pVar) (hb : PtrAmort (σ := σ) pVar lo L' U b Bn Cr Ba) :
    PtrAmort (σ := σ) pVar lo L' U (.dec n sh e b) Bn Cr Ba := by
  intro s hs hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec n sh e b)]
  dsimp only
  split
  · intro _; refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by dsimp only; omega⟩
  · rename_i v hv
    split
    · intro hg
      have hpot1 : ptrPot pVar lo L' U (setVarHOLFinite n v s) = ptrPot pVar lo L' U s := by
        simp only [ptrPot, wordLocal, setVarHOLFinite, lookup_update_ne _ _ hne]
      have ⟨hb1, hb2⟩ := hb (setVarHOLFinite n v s) hs hg
      rw [hpot1] at hb1 hb2
      have hpot2 : ptrPot pVar lo L' U
          { (evaluateHOLFiniteState (setVarHOLFinite n v s) b).2 with
            locals := (evaluateHOLFiniteState (setVarHOLFinite n v s) b).2.locals.resVarEq (n, s.locals.lookup n) } =
          ptrPot pVar lo L' U (evaluateHOLFiniteState (setVarHOLFinite n v s) b).2 := by
        simp only [ptrPot, wordLocal, lookup_resVarEq_ne _ _ hne]
      dsimp only at hb1 hb2 ⊢
      refine ⟨fun hN => ?_, fun hA => ?_⟩
      · have := hb1 hN; rw [hpot2]; exact this
      · exact hb2 hA
    · intro _; refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by dsimp only; omega⟩

theorem ptrAmort_decCall_keeps {pVar : MlS} {lo : BitVec 64} {L' U Bf Bn Cr Ba : Nat}
    {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    (hne : rn ≠ pVar) (hf : CalleeCost σ guestCtx f Bf)
    (hk : PtrAmort (σ := σ) pVar lo L' U k Bn Cr Ba) :
    PtrAmort (σ := σ) pVar lo L' U (.decCall rn sh f args k) (1 + Bf + Bn) Cr (max (1 + Bf) (1 + Bf + Ba)) := by
  intro s hs hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
  dsimp only
  split
  · intro _; refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by dsimp only; omega⟩
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro _; refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by dsimp only; omega⟩
    · rename_i body callee rs hl
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk
        have hctxBody := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body
        cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk rc st =>
          rw [hcall] at hctxBody; dsimp only at hctxBody ⊢
          cases rc with
          | none =>
            intro _
            have hcf := (hf vs body callee rs hl (callEntryStateHOLFinite s callee) hs (by rw [hcall]; simp [Good])).1
            rw [hcall] at hcf; simp only [callEntryStateHOLFinite] at hcf
            refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by dsimp only; omega⟩
          | some rv =>
            cases rv with
            | returned v =>
              have hcf := (hf vs body callee rs hl (callEntryStateHOLFinite s callee) hs (by rw [hcall]; simp [Good])).1
              rw [hcall] at hcf; simp only [callEntryStateHOLFinite] at hcf
              dsimp only
              split
              · intro hg
                set s1 := setVarHOLFinite rn v { st with locals := s.locals }
                have hpot1 : ptrPot pVar lo L' U s1 = ptrPot pVar lo L' U s := by
                  simp only [ptrPot, wordLocal, s1, setVarHOLFinite, lookup_update_ne _ _ hne]
                have ⟨hk1, hk2⟩ := hk s1 hctxBody hg
                rw [hpot1] at hk1 hk2
                have hclkSt : s1.clock = st.clock := rfl
                rw [hclkSt] at hk1 hk2
                have hpot2 : ptrPot pVar lo L' U
                    { (evaluateHOLFiniteState s1 k).2 with
                      locals := (evaluateHOLFiniteState s1 k).2.locals.resVarEq (rn, s.locals.lookup rn) } =
                    ptrPot pVar lo L' U (evaluateHOLFiniteState s1 k).2 := by
                  simp only [ptrPot, wordLocal, lookup_resVarEq_ne _ _ hne]
                dsimp only at hk1 hk2 ⊢
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have := hk1 hN; rw [hpot2]; omega
                · have := hk2 hA; omega
              · intro _; refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by dsimp only; omega⟩
            | timeOut =>
              intro hg; dsimp only at hg; exact absurd rfl hg.1
            | error =>
              intro hg; dsimp only at hg; exact absurd rfl hg.2
            | «break» =>
              intro hg; dsimp only at hg; exact absurd rfl hg.2
            | «continue» =>
              intro hg; dsimp only at hg; exact absurd rfl hg.2
            | _ =>
              intro hg
              dsimp only at hg ⊢
              have hcf := (hf vs body callee rs hl (callEntryStateHOLFinite s callee) hs (by rw [hcall]; exact hg)).1
              rw [hcall] at hcf; simp only [callEntryStateHOLFinite] at hcf
              refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by simp only [emptyLocalsHOLFinite]; omega⟩

/-- While loop whose completed (`r = none`) body iterations have `Bn = 0` and credit `Cr ≥ 1`
    (absorbing the `while` tick decrement!), with no `continue`/`break`:
    the entire loop costs `0` amortized on normal exit (`r = none`) and `Ba + 1` on non-normal exit! -/
theorem ptrAmort_while_credit {pVar : MlS} {lo : BitVec 64} {L' U Ba : Nat}
    {c : ExpHOL 64} {body : ProgHOL 64}
    (hb : PtrAmort (σ := σ) pVar lo L' U body 0 1 Ba)
    (hnc : NoCont σ body) (hnb : Copy.NoBrk (σ := σ) body) :
    PtrAmort (σ := σ) pVar lo L' U (.while c body) 0 0 (Ba + 1) := by
  intro s hs hg
  have main : ∀ k (t : PanSemStateFiniteExact 64 σ), t.clock = k → InCtx t guestCtx →
      Good (evaluateHOLFiniteState t (.while c body)).1 →
      (IsNormal (evaluateHOLFiniteState t (.while c body)).1 →
        t.clock + ptrPot pVar lo L' U (evaluateHOLFiniteState t (.while c body)).2 ≤
          (evaluateHOLFiniteState t (.while c body)).2.clock + ptrPot pVar lo L' U t) ∧
      (¬ IsNormal (evaluateHOLFiniteState t (.while c body)).1 →
        t.clock ≤ (evaluateHOLFiniteState t (.while c body)).2.clock + ptrPot pVar lo L' U t + (Ba + 1)) := by
    intro k
    induction k using Nat.strongRecOn with
    | ind k ih =>
      intro t hclk ht hgt
      revert hgt
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · split
          · intro hgt; exact absurd rfl hgt.1
          · rename_i hclkPos
            have ht0 : InCtx (decClockHOLFinite t) guestCtx := ht
            have hpot0 : ptrPot pVar lo L' U (decClockHOLFinite t) = ptrPot pVar lo L' U t := rfl
            have hclk0 : (decClockHOLFinite t).clock = t.clock - 1 := rfl
            have hctxB := inCtx_eval ht0 body
            have hclkB := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) body
            cases hres : evaluateHOLFiniteState (decClockHOLFinite t) body with
            | mk r1 t1 =>
              rw [hres] at hctxB hclkB
              dsimp only at hctxB hclkB ⊢
              cases r1 with
              | none =>
                dsimp only
                intro hgt
                have hb1 := (hb (decClockHOLFinite t) ht0 (by rw [hres]; simp [Good])).1 (by rw [hres]; rfl)
                rw [hres, hpot0, hclk0] at hb1
                dsimp only at hb1
                have hlt : t1.clock < k := by omega
                have ⟨ih1, ih2⟩ := ih t1.clock hlt t1 rfl hctxB hgt
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have := ih1 hN; omega
                · have := ih2 hA; omega
              | some rv =>
                intro hgt
                cases rv with
                | «continue» => exact absurd (by rw [hres]) (hnc (decClockHOLFinite t))
                | «break» => exact absurd (by rw [hres]) (hnb (decClockHOLFinite t))
                | timeOut => simp [Good] at hgt
                | _ =>
                  dsimp only at hgt ⊢
                  have hb2 := (hb (decClockHOLFinite t) ht0 (by rw [hres]; exact hgt)).2
                    (by rw [hres]; simp [IsNormal])
                  rw [hres, hpot0, hclk0] at hb2
                  dsimp only at hb2
                  refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by omega⟩
        · intro _; refine ⟨fun _ => by dsimp only; omega, fun hA => absurd rfl hA⟩
      · intro _; refine ⟨fun hN => by simp [IsNormal] at hN, fun _ => by dsimp only; omega⟩
  simpa using main s.clock s rfl hs hg

/-! ## 2. `rlp_write_header` and `rlp_encode_list_header` hit + return-length specs -/

theorem rwh_hit_spec :
    FunSpec σ guestCtx (nm "rlp_write_header") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ D B N : BitVec 64, vs = [.val (.word D), .val (.word B), .val (.word N)] →
        ∃ w : BitVec 64, v = .val (.word w) ∧ 1 ≤ w.toNat ∧ w.toNat ≤ 9 ∧ Hit guestCtx.memaddrs D) := by
  intro vs body callee rs hl s hs hloc r hr v hrv D B N hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B', C, rfl, -, -, -, hA, -, hCc⟩ :=
    lookupCode_three code_rwh (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hd : s.locals.lookup (nm "dst") = some (.val (.word D)) := by rw [hloc]; exact hA
  have hn : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hCc
  have hbody : Hoare σ guestCtx
      (fun t => t.locals.lookup (nm "dst") = some (.val (.word D)) ∧
        t.locals.lookup (nm "n") = some (.val (.word N))) rwhBody
      (fun r _ => ∀ v, r = some (.returned v) →
        ∃ w : BitVec 64, v = .val (.word w) ∧ 1 ≤ w.toNat ∧ w.toNat ≤ 9 ∧ Hit guestCtx.memaddrs D) := by
    unfold rwhBody
    refine hoare_seq (R := fun r t =>
        (r = none ∧ t.locals.lookup (nm "dst") = some (.val (.word D)) ∧
          t.locals.lookup (nm "n") = some (.val (.word N))) ∨
        (r ≠ none ∧ ∀ v, r = some (.returned v) →
          ∃ w : BitVec 64, v = .val (.word w) ∧ 1 ≤ w.toNat ∧ w.toNat ≤ 9 ∧ Hit guestCtx.memaddrs D))
      ?_ (fun r _ _ hr _ h => by rcases h with ⟨h1, -⟩ | ⟨-, h2⟩; exact absurd h1 hr; exact h2) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_seq (R := fun r _ => r = none ∧ Hit guestCtx.memaddrs D) ?_
          (fun r _ _ hr _ h => absurd h.1 hr) ?_
        · refine SortAddr.hoare_storeByte_hit fun t ht ⟨⟨hd', _⟩, _⟩ w hw hm _ => ⟨rfl, ?_⟩
          have hd'' : ev t (.var .local (nm "dst")) = some (.val (.word D)) := hd'
          rw [hd''] at hw; cases hw
          exact Or.inr (ht.2.1 ▸ hm)
        · exact hoare_return fun t _ h v hv => Or.inr ⟨by simp, fun v' hv' => by
            cases hv'; rw [ev_cw] at hv; cases hv
            exact ⟨BitVec.ofNat 64 1, rfl, by decide, by decide, h.2⟩⟩
      · exact hoare_skip fun t _ ⟨h, _⟩ => Or.inl ⟨rfl, h⟩
    · refine hoare_decCallS RlpSmall.rlp_be_len_spec fun t _ hpre vs1 _ _ vll st hR _ _ => ?_
      rcases hpre with ⟨-, hd', _⟩ | ⟨hne, _⟩
      · obtain ⟨LL, rfl, hLLle⟩ := hR vll rfl
        have hd1 : (setVarHOLFinite (nm "ll") (.val (.word LL)) { st with locals := t.locals }).locals.lookup (nm "dst") =
            some (.val (.word D)) := by
          show (setVarHOLFinite (nm "ll") _ _).locals.lookup _ = _
          rw [lk_set_ne _ _ (by decide)]; exact hd'
        have hll1 : (setVarHOLFinite (nm "ll") (.val (.word LL)) { st with locals := t.locals }).locals.lookup (nm "ll") =
            some (.val (.word LL)) := lk_set_self _ _ _
        refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "ll") = some (.val (.word LL)) ∧
            Hit guestCtx.memaddrs D) ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
        · refine SortAddr.hoare_storeByte_hit fun u hu hpre w hw hm _ => ?_
          have hdu' : ev u (.var .local (nm "dst")) = some (.val (.word D)) := by
            rw [hpre]; exact hd1
          rw [hdu'] at hw; cases hw
          refine ⟨rfl, ?_, Or.inr (hu.2.1 ▸ hm)⟩
          rw [hpre]; exact hll1
        · refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "ll") = some (.val (.word LL)) ∧
              Hit guestCtx.memaddrs D) ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
          · refine hoare_callD (funSpec_true (σ := σ) (X := guestCtx) _) ?_
            intro u _ ⟨_, hllu, hit⟩ _ _ _ _ _ _ _
            exact ⟨rfl, hllu, hit⟩
          · refine hoare_return fun u _ ⟨_, hllu, hit⟩ v' hv' v'' hv'' => ?_
            cases hv''
            have hllEv : ev u (.var .local (nm "ll")) = some (.val (.word LL)) := hllu
            rw [ev_add2 (ev_cw u 1) hllEv] at hv'
            cases hv'
            refine ⟨BitVec.ofNat 64 1 + LL, rfl, ?_, ?_, hit⟩
            · rw [BitVec.toNat_add_of_lt (by rw [BitVec.toNat_ofNat]; omega)]; simp
            · rw [BitVec.toNat_add_of_lt (by rw [BitVec.toNat_ofNat]; omega)]; simp; omega
      · exact absurd rfl hne
  exact hbody s hs ⟨hd, hn⟩ (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

def relhBody : ProgHOL 64 :=
  .call none (nm "rlp_write_header") [lv (nm "dst"), cw 192, lv (nm "payload_len")]

theorem code_relh : guestCode (nm "rlp_encode_list_header") =
    some ([(nm "dst", .one), (nm "payload_len", .one)], relhBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_encode_list_header =
      (nm "rlp_encode_list_header", [(nm "dst", .one), (nm "payload_len", .one)], relhBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 124) (by decide)) ⟨_, rfl⟩ h

theorem relh_hit_spec :
    FunSpec σ guestCtx (nm "rlp_encode_list_header") (fun vs _ r _ => ∀ v, r = .returned v →
      ∃ D PL w : BitVec 64, vs = [.val (.word D), .val (.word PL)] ∧
        v = .val (.word w) ∧ 1 ≤ w.toNat ∧ w.toNat ≤ 9 ∧ Hit guestCtx.memaddrs D) := by
  intro vs body callee rs hl s hs hloc r hr v hrv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, hshA, hshB, hA, hB⟩ := lookupCode_two code_relh (by decide) hl
  obtain ⟨D, rfl⟩ := val_of_shapeEq_one hshA
  obtain ⟨PL, rfl⟩ := val_of_shapeEq_one hshB
  have hd : s.locals.lookup (nm "dst") = some (.val (.word D)) := by rw [hloc]; exact hA
  have hp : s.locals.lookup (nm "payload_len") = some (.val (.word PL)) := by rw [hloc]; exact hB
  rw [evaluateHOLFiniteState_eq_evaluate_def s relhBody] at hr
  unfold relhBody at hr
  dsimp only at hr
  have hevs : s.evalListHOLFinite (h := fun a => Classical.propDecidable (s.memaddrs a))
      [lv (nm "dst"), cw 192, lv (nm "payload_len")] =
      some [ValueHOL.val (HolWordLab.word D), ValueHOL.val (HolWordLab.word (BitVec.ofNat 64 192)),
            ValueHOL.val (HolWordLab.word PL)] :=
    evs_cons (ev_lw hd) (evs_cons (ev_cw s 192) (evs_cons (ev_lw hp) evs_nil))
  rw [hevs, hs.1] at hr
  dsimp only at hr
  split at hr
  · simp only [Option.some.injEq] at hr; rw [← hr] at hrv; cases hrv
  · rename_i bd2 cal2 rs2 hl2
    split at hr
    · simp only [Option.some.injEq] at hr; rw [← hr] at hrv; cases hrv
    · cases h2 : evaluateHOLFiniteState (callEntryStateHOLFinite s cal2) bd2 with
      | mk r2 st2 =>
        rw [h2] at hr
        cases r2 with
        | none => simp only [Option.some.injEq] at hr; rw [← hr] at hrv; cases hrv
        | some rv2 =>
          cases rv2 with
          | returned v2 =>
            dsimp only at hr
            split at hr
            · simp only [Option.some.injEq] at hr
              rw [← hr] at hrv; cases hrv
              obtain ⟨w, hw, h1w, h9w, hit⟩ :=
                rwh_hit_spec _ bd2 cal2 rs2 (hs.1 ▸ hl2) (callEntryStateHOLFinite s cal2) hs rfl
                  (.returned v) (by rw [h2]) v rfl D (BitVec.ofNat 64 192) PL rfl
              exact ⟨D, PL, w, rfl, hw, h1w, h9w, hit⟩
            · simp only [Option.some.injEq] at hr; rw [← hr] at hrv; cases hrv
          | _ => simp only [Option.some.injEq] at hr; rw [← hr] at hrv; cases hrv

/-! ## 3. Fast `access_list_payload_len` (stride-24 hit bound) -/

def alplLoopBody : ProgHOL 64 :=
  .dec (nm "inner") .one (.panop .mul [cw 33, .load .one (.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 24], cw 16])])
    (.decCall (nm "ih") .one (nm "rlp_list_header_len") [lv (nm "inner")]
      (.dec (nm "entry") .one (.op .add [cw 21, lv (nm "ih"), lv (nm "inner")])
        (.decCall (nm "eh") .one (nm "rlp_list_header_len") [lv (nm "entry")]
          (.seq (.assign .local (nm "total") (.op .add [lv (nm "total"), lv (nm "eh"), lv (nm "entry")]))
            (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))))

def alplBody : ProgHOL 64 :=
  .dec (nm "total") .one (cw 0)
    (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) alplLoopBody)
        (.return (lv (nm "total")))))

theorem code_alpl : guestCode (nm "access_list_payload_len") =
    some ([(nm "recs", .one), (nm "n", .one)], alplBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_access_list_payload_len =
      (nm "access_list_payload_len", [(nm "recs", .one), (nm "n", .one)], alplBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 321) (by decide)) ⟨_, rfl⟩ h

abbrev alplIterP : Nat := 1 + 67 + (1 + 67 + 0)
abbrev alplPriceFast : Nat := W24 * (alplIterP + 1)

theorem alpl_iter_cost : Cost σ guestCtx alplLoopBody alplIterP := by
  unfold alplLoopBody alplIterP
  exact cost_dec (cost_decCall lhlw (cost_dec (cost_decCall lhlw
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))

private theorem alpl_hit {t : PanSemStateFiniteExact 64 σ} (hc : Completes t alplLoopBody) :
    ∃ R I : BitVec 64, t.locals.lookup (nm "recs") = some (.val (.word R)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧ t.memaddrs (R + I * 24 + 16) := by
  unfold alplLoopBody at hc
  obtain ⟨v, hv, -⟩ := TxAl.dec_completes hc
  obtain ⟨_, y, _, hy, _⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hv
  obtain ⟨w, hw, hm, -⟩ := ev_load_one hy
  unfold ev at hw
  simp only [evalHOLExact, evalListHOLExact, lv, cw, PanSemStateFiniteExact.toExact] at hw
  cases h1 : t.locals.lookup (nm "recs") with
  | none => rw [h1] at hw; simp at hw
  | some v1 =>
    rw [h1] at hw
    cases h2 : t.locals.lookup (nm "i") with
    | none => rw [h2] at hw; simp at hw
    | some v2 =>
      rw [h2] at hw
      cases v1 with
      | rStruct _ =>
        cases v2 <;> simp [valueIsWord, panOpHOL, wordOpHOL, wordOp] at hw
      | nStruct _ =>
        cases v2 <;> simp [valueIsWord, panOpHOL, wordOpHOL, wordOp] at hw
      | val wl1 =>
        cases wl1 with
        | word R =>
          cases v2 with
          | rStruct _ => simp [valueIsWord] at hw
          | nStruct _ => simp [valueIsWord] at hw
          | val wl2 =>
            cases wl2 with
            | word I =>
              simp only [valueIsWord, valueWord, panOpHOL, wordOpHOL, wordOp, List.all_cons, List.all_nil,
                Bool.and_true, ↓reduceIte, List.map_cons, List.map_nil, List.foldr_cons, List.foldr_nil,
                Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
              refine ⟨R, I, rfl, rfl, ?_⟩
              rw [← hw] at hm
              have heq : R + (I * BitVec.ofNat 64 24 + (BitVec.ofNat 64 16 + 0)) = R + I * 24 + 16 := by bv_omega
              rwa [heq] at hm

theorem access_list_payload_len_cost :
    CalleeCost σ guestCtx (nm "access_list_payload_len") alplPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_alpl] at hc
  have body : actual = alplBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold alplBody alplPriceFast
  refine Cost.mono (cost_dec (cost_dec (cost_seq (Bp := W24 * (alplIterP + 1)) ?_ (cost_return _)))) (by omega)
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (AddrDec.cost_while_addrM TxAl.recAddr lo (L + alignSlack 64) 24 24 (by decide)
    (by unfold addrStepMax at hL; omega) alpl_iter_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := alpl_hit hc
    have hw : TxAl.recAddr t = some (R + I * 24 + 16) := by
      unfold TxAl.recAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * 24 + 16, hw, hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm)), 24, by decide, by decide, ?_⟩
    have hI' := stepsB_sound (σ := σ) (nm "i") true alplLoopBody (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "recs") alplLoopBody (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold TxAl.recAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1; rw [BitVec.add_mul]; bv_omega
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (Nat.add_le_add_right (Nat.div_le_div_right (by omega)) 1)

/-! ## 4. Linear-time `tx_put_access_list` via `PtrAmort` on `p` -/

abbrev U_ap : Nat := 787

private theorem reb_step_adv {src : ExpHOL 64} {k : Nat} (hk2 : 2 ≤ k) (hk55 : k ≤ 55)
    {s : PanSemStateFiniteExact 64 σ} (hs : InCtx s guestCtx)
    (hnone : (evaluateHOLFiniteState s
      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes") [lv (nm "p"), src, cw k])
        (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])))).1 = none) :
    ∃ P : BitVec 64, s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      Hit guestCtx.memaddrs P ∧
      (evaluateHOLFiniteState s
        (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes") [lv (nm "p"), src, cw k])
          (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])))).2.locals.lookup (nm "p") =
        some (.val (.word (P + BitVec.ofNat 64 (1 + k)))) := by
  have H : Hoare σ guestCtx (fun t => t = s)
      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes") [lv (nm "p"), src, cw k])
        (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])))
      (fun r t => r = none → ∃ P : BitVec 64, s.locals.lookup (nm "p") = some (.val (.word P)) ∧
        Hit guestCtx.memaddrs P ∧ t.locals.lookup (nm "p") = some (.val (.word (P + BitVec.ofNat 64 (1 + k))))) := by
    refine hoare_seq (R := fun r s1 => r = none ∧ ∃ P : BitVec 64, s.locals.lookup (nm "p") = some (.val (.word P)) ∧
        Hit guestCtx.memaddrs P ∧ s1.locals.lookup (nm "p") = some (.val (.word P)) ∧
        s1.locals.lookup (nm "w") = some (.val (.word (1 + BitVec.ofNat 64 k))))
      ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callA (reb_spec3 guestCtx_code) ?_
      intro t _ hts vs hvs callee v st hR _ _
      subst hts
      obtain ⟨a, r1, rfl, ha, h1⟩ := evs_cons_inv hvs
      obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
      obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
      rw [evs_nil] at h3; cases h3
      rw [ev_cw] at hc; cases hc
      have hklt : (BitVec.ofNat 64 k).toNat = k := by rw [BitVec.toNat_ofNat]; omega
      obtain ⟨D, hD, rfl, hit⟩ := hR v rfl (BitVec.ofNat 64 k) rfl (by omega) (by omega)
      simp only [List.getElem?_cons_zero, Option.some.injEq] at hD
      subst hD
      refine ⟨rfl, D, ha, hit, ?_, lk_set_self _ _ _⟩
      show (setVarHOLFinite (nm "w") _ { st with locals := t.locals }).locals.lookup _ = _
      rw [TxAl.lk_setVar_ne (by decide)]; exact ha
    · refine Spec.hoare_assign fun t _ ⟨_, P, h0, hit, hP, hW⟩ v hv _ _ => ?_
      rw [ev_add2 (ev_lw hP) (ev_lw hW)] at hv; cases hv
      refine ⟨P, h0, hit, ?_⟩
      have h1k : (1 : BitVec 64) + BitVec.ofNat 64 k = BitVec.ofNat 64 (1 + k) := by bv_omega
      rw [h1k]; exact lk_set_self _ _ _
  exact H s hs rfl (by rw [hnone]; trivial) hnone

private theorem relh_step_adv {lenE : ExpHOL 64}
    {s : PanSemStateFiniteExact 64 σ} (hs : InCtx s guestCtx)
    (hnone : (evaluateHOLFiniteState s
      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_list_header") [lv (nm "p"), lenE])
        (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])))).1 = none) :
    ∃ (P d : BitVec 64), s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      Hit guestCtx.memaddrs P ∧ 1 ≤ d.toNat ∧ d.toNat ≤ 9 ∧
      (evaluateHOLFiniteState s
        (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_list_header") [lv (nm "p"), lenE])
          (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])))).2.locals.lookup (nm "p") =
        some (.val (.word (P + d))) := by
  have H : Hoare σ guestCtx (fun t => t = s)
      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_list_header") [lv (nm "p"), lenE])
        (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])))
      (fun r t => r = none → ∃ (P d : BitVec 64), s.locals.lookup (nm "p") = some (.val (.word P)) ∧
        Hit guestCtx.memaddrs P ∧ 1 ≤ d.toNat ∧ d.toNat ≤ 9 ∧
        t.locals.lookup (nm "p") = some (.val (.word (P + d)))) := by
    refine hoare_seq (R := fun r s1 => r = none ∧ ∃ (P d : BitVec 64), s.locals.lookup (nm "p") = some (.val (.word P)) ∧
        Hit guestCtx.memaddrs P ∧ 1 ≤ d.toNat ∧ d.toNat ≤ 9 ∧
        s1.locals.lookup (nm "p") = some (.val (.word P)) ∧
        s1.locals.lookup (nm "w") = some (.val (.word d)))
      ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callA relh_hit_spec ?_
      intro t _ hts vs hvs callee v st hR _ _
      subst hts
      obtain ⟨D, PL, w, rfl, rfl, h1w, h9w, hit⟩ := hR v rfl
      obtain ⟨a, r1, h1, ha, h2⟩ := evs_cons_inv hvs
      cases h1
      refine ⟨rfl, D, w, ha, hit, h1w, h9w, ?_, lk_set_self _ _ _⟩
      show (setVarHOLFinite (nm "w") _ { st with locals := t.locals }).locals.lookup _ = _
      rw [TxAl.lk_setVar_ne (by decide)]; exact ha
    · refine Spec.hoare_assign fun t _ ⟨_, P, d, h0, hit, h1d, h9d, hP, hW⟩ v hv _ _ => ?_
      rw [ev_add2 (ev_lw hP) (ev_lw hW)] at hv; cases hv
      exact ⟨P, d, h0, hit, h1d, h9d, lk_set_self _ _ _⟩
  exact H s hs rfl (by rw [hnone]; trivial) hnone

private theorem noBrk_decL {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    (hk : Copy.NoBrk (σ := σ) k) : Copy.NoBrk (σ := σ) (.dec x sh e k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
  split
  · simp
  · split
    · exact hk _
    · simp

private theorem noBrk_decCallL {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} (hk : Copy.NoBrk (σ := σ) k) : Copy.NoBrk (σ := σ) (.decCall x sh f args k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]; dsimp only
  split
  · simp
  · split
    · simp
    · rename_i body callee rs _
      split
      · simp
      · cases h : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none => simp
          | some rv =>
            cases rv with
            | returned v => dsimp only; split <;> [exact hk _; simp]
            | _ => simp

private theorem noBrk_callNoHdl {info : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64))}
    {f : MlS} {args : List (ExpHOL 64)}
    (hinfo : ∀ r h, info ≠ some (r, some h)) : Copy.NoBrk (σ := σ) (.call info f args) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call info f args)]; dsimp only
  split
  · simp
  · split
    · simp
    · rename_i body callee rs _
      split
      · simp
      · cases h : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none => simp
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · cases info with
                | none => simp
                | some ri =>
                  rcases ri with ⟨r, hdl⟩
                  cases r with
                  | none => simp
                  | some kv => dsimp only; split <;> simp
              · simp
            | exception eid ev =>
              dsimp only
              cases info with
              | none => simp
              | some ri =>
                rcases ri with ⟨r, hdl⟩
                cases hdl with
                | none => simp
                | some hdl' => exact absurd rfl (hinfo r hdl')
            | _ => simp

private theorem noBrk_whileL {c : ExpHOL 64} {body : ProgHOL 64} :
    Copy.NoBrk (σ := σ) (.while c body) := by
  intro s
  have main : ∀ k (t : PanSemStateFiniteExact 64 σ), t.clock = k →
      (evaluateHOLFiniteState t (.while c body)).1 ≠ some .break := by
    intro k
    induction k using Nat.strongRecOn with
    | ind k ih =>
      intro t hk
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.while c body)]; dsimp only
      split
      · rename_i w hw
        split
        · split
          · simp
          · rename_i hclk
            have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) body
            cases hres : evaluateHOLFiniteState (decClockHOLFinite t) body with
            | mk r1 t1 =>
              rw [hres] at hle; dsimp only at hle
              cases r1 with
              | none => exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
              | some rv =>
                cases rv with
                | «break» => simp
                | «continue» => exact ih t1.clock (by simp [decClockHOLFinite] at hle; omega) t1 rfl
                | _ => simp
        · simp
      · simp
  exact main s.clock s rfl

abbrev apLinearPrice : Nat :=
  1 + alplPriceFast + (1 + 21 + ((U_ap * (2 ^ 35 + 4104) + 35000) + 0))

theorem tx_put_access_list_cost_linear :
    CalleeCost σ guestCtx (nm "tx_put_access_list") apLinearPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, TxAl.code_ap] at hc
  have body : actual = TxAl.apBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold TxAl.apBody apLinearPrice
  refine cost_decCall access_list_payload_len_cost
    (cost_decCall RlpSmall.rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq ?_ (cost_return _)))))
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hsl : alignSlack 64 = 8 := by decide
  have hLs : L + alignSlack 64 ≤ 2 ^ 35 + 8 := by rw [hsl]; omega
  set L0 := L + alignSlack 64
  set L' := 2 ^ 35 + 4104
  have hL'9 : L0 + 9 ≤ L' := by omega
  have hL'21 : L0 + 21 ≤ L' := by omega
  have hL'33 : L0 + 33 ≤ L' := by omega
  have hwrap : L' < 2 ^ 64 := by decide
  have hLs64 : L0 ≤ 2 ^ 64 := by omega
  -- 1. Inner loop body `otS14` -> credit `1`, `Bn = 0`, `Ba = 16411`
  have hInnerStep : PtrAmort (σ := σ) (nm "p") lo L' U_ap
      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes")
        [lv (nm "p"), .op .add [lv (nm "keys"), .panop .mul [lv (nm "j"), cw 32]], cw 32])
        (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))) 0 1 16411 := by
    refine ptrAmort_mono
      (ptrAmort_of_advance (L := L0) (B := 16411) (dMin := 33) (dMax := 33) hL'33 hwrap
        (Cost.mono (cost_seq (call_reb_small (by decide) _ (by intro _ _ h; cases h))
          (cost_assign _ _ _)) (by decide)) ?_)
      (by decide) (by decide)
    intro s hs hnone
    obtain ⟨P, hP, hit, hP'⟩ := reb_step_adv (by decide) (by decide) hs hnone
    exact ⟨P, BitVec.ofNat 64 33, hP, hit_offset hdom hLs64 hit, by decide, by decide, hP'⟩
  have hInnerBody : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS14 0 1 16411 := by
    unfold otS14 otS15
    refine ptrAmort_mono (ptrAmort_seq_assoc_left (ptrAmort_seq hInnerStep
      (ptrAmort_of_keeps (cost_assign _ _ _) (keepsB_sound (nm "p") _ (by decide_cbv)))))
      (by decide) (by decide)
  have hInnerLoop : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS13 0 0 16412 :=
    ptrAmort_while_credit hInnerBody
      (noContB_sound otS14 (by decide_cbv))
      (CopyS.noBrk_seq (noBrk_callNoHdl (by intro _ _ h; cases h))
        (CopyS.noBrk_seq (CopyS.noBrk_assign _ _) (CopyS.noBrk_assign _ _)))
  -- 2. Outer loop body `TxAl.outerBody` = `otS0`: clean composition with `PtrAmort` credit!
  have hStep45 : PtrAmort (σ := σ) (nm "p") lo L' U_ap
      (.seq (fstS otS4) (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))) 22 U_ap 22 := by
    refine ptrAmort_of_advance (L := L0) (B := 22) (dMin := 1) (dMax := 9) hL'9 hwrap
      (Cost.mono (cost_seq leaf4w (cost_assign _ _ _)) (by decide)) ?_
    intro s hs hnone
    obtain ⟨P, d, hP, hit, h1d, h9d, hP'⟩ := relh_step_adv hs hnone
    exact ⟨P, d, hP, hit_offset hdom hLs64 hit, h1d, h9d, hP'⟩
  have hStep67 : PtrAmort (σ := σ) (nm "p") lo L' U_ap
      (.seq (fstS otS6) (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))) 16411 (U_ap * 21) 16411 := by
    refine ptrAmort_of_advance (L := L0) (B := 16411) (dMin := 21) (dMax := 21) hL'21 hwrap
      (Cost.mono (cost_seq leaf6w (cost_assign _ _ _)) (by decide)) ?_
    intro s hs hnone
    obtain ⟨P, hP, hit, hP'⟩ := reb_step_adv (by decide) (by decide) hs hnone
    exact ⟨P, BitVec.ofNat 64 21, hP, hit_offset hdom hLs64 hit, by decide, by decide, hP'⟩
  have hStep89 : PtrAmort (σ := σ) (nm "p") lo L' U_ap
      (.seq (fstS otS8) (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))) 22 U_ap 22 := by
    refine ptrAmort_of_advance (L := L0) (B := 22) (dMin := 1) (dMax := 9) hL'9 hwrap
      (Cost.mono (cost_seq leaf8w (cost_assign _ _ _)) (by decide)) ?_
    intro s hs hnone
    obtain ⟨P, d, hP, hit, h1d, h9d, hP'⟩ := relh_step_adv hs hnone
    exact ⟨P, d, hP, hit_offset hdom hLs64 hit, h1d, h9d, hP'⟩
  have hOuterBody : PtrAmort (σ := σ) (nm "p") lo L' U_ap TxAl.outerBody 0 1 34999 := by
    rw [otS0_eq]
    have h12 : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS12 0 0 16412 :=
      ptrAmort_mono (ptrAmort_seq hInnerLoop
        (ptrAmort_of_keeps (cost_assign _ _ _) (keepsB_sound (nm "p") _ (by decide_cbv))))
        (by decide) (by decide)
    have h10 : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS10 0 0 16412 :=
      ptrAmort_dec (by decide) (ptrAmort_dec (by decide) h12)
    have h8 : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS8 0 0 16434 := by
      change PtrAmort (nm "p") lo L' U_ap (.seq (fstS otS8) (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])) otS10)) 0 0 16434
      exact ptrAmort_mono (ptrAmort_seq_assoc_left (ptrAmort_seq hStep89 h10)) (by decide) (by decide)
    have h6 : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS6 0 116 32845 := by
      change PtrAmort (nm "p") lo L' U_ap (.seq (fstS otS6) (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])) otS8)) 0 116 32845
      exact ptrAmort_mono (ptrAmort_seq_assoc_left (ptrAmort_seq hStep67 h8)) (by decide) (by decide)
    have h4 : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS4 0 116 32867 := by
      change PtrAmort (nm "p") lo L' U_ap (.seq (fstS otS4) (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")])) otS6)) 0 116 32867
      exact ptrAmort_mono (ptrAmort_seq_assoc_left (ptrAmort_seq hStep45 h6)) (by decide) (by decide)
    have h3 : PtrAmort (σ := σ) (nm "p") lo L' U_ap otS3 0 1 34999 :=
      ptrAmort_mono (ptrAmort_decCall_keeps (by decide) lhlw h4) (by decide) (by decide)
    exact ptrAmort_dec (by decide) (ptrAmort_dec (by decide) (ptrAmort_dec (by decide) h3))
  have hNoBrkOuter : Copy.NoBrk (σ := σ) TxAl.outerBody := by
    rw [otS0_eq]
    unfold otS0 otS1 otS2 otS3 otS4 otS5 otS6 otS7 otS8 otS9 otS10 otS11 otS12 otS13
    exact noBrk_decL (noBrk_decL (noBrk_decL (noBrk_decCallL
      (CopyS.noBrk_seq (noBrk_callNoHdl (by intro _ _ h; cases h))
        (CopyS.noBrk_seq (CopyS.noBrk_assign _ _)
          (CopyS.noBrk_seq (noBrk_callNoHdl (by intro _ _ h; cases h))
            (CopyS.noBrk_seq (CopyS.noBrk_assign _ _)
              (CopyS.noBrk_seq (noBrk_callNoHdl (by intro _ _ h; cases h))
                (CopyS.noBrk_seq (CopyS.noBrk_assign _ _)
                  (noBrk_decL (noBrk_decL (CopyS.noBrk_seq noBrk_whileL (CopyS.noBrk_assign _ _)))))))))))))
  have hOuterLoop := ptrAmort_while_credit (c := .cmp .lower (lv (nm "i")) (lv (nm "n")))
    hOuterBody (noContB_sound TxAl.outerBody (by decide_cbv)) hNoBrkOuter
  exact Cost.mono (ptrAmort_to_cost hOuterLoop) (by omega)

/-! ## 5. Fast `auth_list_payload_len` and `tx_put_authorizations` (stride-120 hit bound) -/

def aulplLoopBody : ProgHOL 64 :=
  .decCall (nm "pl") .one (nm "auth_payload_len") [.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]]]
    (.decCall (nm "h") .one (nm "rlp_list_header_len") [lv (nm "pl")]
      (.seq (.assign .local (nm "total") (.op .add [lv (nm "total"), lv (nm "h"), lv (nm "pl")]))
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))

def aulplBody : ProgHOL 64 :=
  .dec (nm "total") .one (cw 0)
    (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) aulplLoopBody)
        (.return (lv (nm "total")))))

theorem code_aulpl : guestCode (nm "auth_list_payload_len") =
    some ([(nm "recs", .one), (nm "n", .one)], aulplBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_auth_list_payload_len =
      (nm "auth_list_payload_len", [(nm "recs", .one), (nm "n", .one)], aulplBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 325) (by decide)) ⟨_, rfl⟩ h

abbrev authPayloadLenP : Nat := 155

theorem auth_payload_len_cost : CalleeCost σ guestCtx (nm "auth_payload_len") authPayloadLenP :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

abbrev aulplIterP : Nat := 1 + authPayloadLenP + (1 + 67 + 0)
abbrev aulplPriceFast : Nat := TxPutFast.W120 * (aulplIterP + 1)

theorem aulpl_hits : HitsAt (σ := σ) (nm "recs") (nm "i") 120 aulplLoopBody := by
  intro t ht hc
  unfold aulplLoopBody at hc
  unfold Completes at hc
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hc
  dsimp only at hc
  split at hc
  · rcases hc with h | h <;> simp at h
  · rename_i vs hvs
    rw [ht.1] at hc
    split at hc
    · rcases hc with h | h <;> simp at h
    · rename_i bd callee rs hl
      split at hc
      · rcases hc with h | h <;> simp at h
      · cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite t callee) bd with
        | mk r st =>
          rw [ho] at hc; dsimp only at hc
          cases r with
          | none => rcases hc with h | h <;> simp at h
          | some rv =>
            cases rv with
            | returned v =>
              obtain ⟨a, rest, rfl, ha, hrest⟩ := evs_cons_inv hvs
              rw [evs_nil] at hrest; cases hrest
              obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv ha
              obtain ⟨R, I, hR, hI, hW⟩ := stride_inv ha
              refine ⟨R, I, hR, hI, ?_⟩
              rw [← hW]
              exact TxPutFast.auth_payload_len_spec (σ := σ) [.val (.word (x + y))] bd callee rs hl
                (callEntryStateHOLFinite t callee) ht rfl (.returned v) (by rw [ho]) v rfl (x + y) rfl
            | _ => rcases hc with h | h <;> simp at h

theorem auth_list_payload_len_cost :
    CalleeCost σ guestCtx (nm "auth_list_payload_len") aulplPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_aulpl] at hc
  have body : actual = aulplBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold aulplBody aulplPriceFast
  have hIter : Cost σ guestCtx aulplLoopBody aulplIterP :=
    cost_decCall auth_payload_len_cost (cost_decCall lhlw (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))
  exact Cost.mono (cost_dec (cost_dec (cost_seq
    (cost_while_hit_div (base := nm "recs") (i := nm "i") (k := 120) (by decide) (by decide)
      hIter aulpl_hits (by decide_cbv) (by decide_cbv))
    (cost_return _)))) (by unfold TxPutFast.W120 aulplIterP authPayloadLenP; decide)

theorem code_tx_put_u256 : guestCode (nm "tx_put_u256") =
    some ([(nm "dst", .one), (nm "v", InitECandidate.Solver.MemSafe.Rec.sh4)],
      InitECandidate.Solver.MemSafe.Rec.putUBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_put_u256 =
      (nm "tx_put_u256", [(nm "dst", .one), (nm "v", InitECandidate.Solver.MemSafe.Rec.sh4)],
        InitECandidate.Solver.MemSafe.Rec.putUBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 318) (by decide)) ⟨_, rfl⟩ h

theorem tx_put_u256_cost : CalleeCost σ guestCtx (nm "tx_put_u256") RlpPutFast.bRlpPutU256Fast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_tx_put_u256] at hc
  have hact : actual = InitECandidate.Solver.MemSafe.Rec.putUBody :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  subst hact
  have hr : lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_put_u256") vs =
      some (InitECandidate.Solver.MemSafe.Rec.putUBody, callee, rs) := by
    rw [guestCtx_code] at hl ⊢
    unfold PanSemStateFiniteExact.lookupCodeHOLFinite at hl ⊢
    split at hl
    · cases hl
    · rename_i b cl r h1
      have h2 : lookupCodeHOLExact guestCode (nm "rlp_put_u256") vs = some (b, cl, r) := by
        unfold lookupCodeHOLExact at h1 ⊢
        rw [code_tx_put_u256] at h1
        rw [RlpPutFast.code_rlp_put_u256]
        exact h1
      split
      · rename_i hnone; rw [h2] at hnone; cases hnone
      · rename_i b' cl' r' h2'; rw [h2] at h2'; cases h2'; cases hl; rfl
  exact RlpPutFast.rlp_put_u256_cost vs InitECandidate.Solver.MemSafe.Rec.putUBody callee rs hr

abbrev authIterFastP : Nat :=
  1 + authPayloadLenP +
    ((1 + 21 + 0) + (0 + ((1 + RlpPutFast.bRlpPutU256Fast + 0) + (0 +
      ((1 + RlpSmall.rebSmallPrice + 0) + (0 +
        ((1 + 20 + 0) + (0 +
          ((1 + 20 + 0) + (0 +
            ((1 + RlpPutFast.bRlpPutU256Fast + 0) + (0 +
              ((1 + RlpPutFast.bRlpPutU256Fast + 0) + (0 + 0))))))))))))))

private def authBodyExplicit : ProgHOL 64 :=
  .dec (nm "a") .one (.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]])
    (.decCall (nm "pl") .one (nm "auth_payload_len") [lv (nm "a")]
      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_list_header") [lv (nm "p"), lv (nm "pl")])
        (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
          (.seq (.call (some (some (.local, nm "w"), none)) (nm "tx_put_u256")
              [lv (nm "p"), .load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 0])])
            (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
              (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes")
                  [lv (nm "p"), .load .one (.op .add [lv (nm "a"), cw 32]), cw 20])
                (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                  (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_word")
                      [lv (nm "p"), .load .one (.op .add [lv (nm "a"), cw 40])])
                    (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                      (.seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_word")
                          [lv (nm "p"), .load .one (.op .add [lv (nm "a"), cw 48])])
                        (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                          (.seq (.call (some (some (.local, nm "w"), none)) (nm "tx_put_u256")
                              [lv (nm "p"), .load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 56])])
                            (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                              (.seq (.call (some (some (.local, nm "w"), none)) (nm "tx_put_u256")
                                  [lv (nm "p"), .load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 88])])
                                (.seq (.assign .local (nm "p") (.op .add [lv (nm "p"), lv (nm "w")]))
                                  (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))))))))))))))))

private theorem authLoopBody_eq : TxPutFast.authLoopBody = authBodyExplicit := by
  conv => lhs; cbv
  conv => rhs; cbv

private theorem auth_body_cost_fast : Cost σ guestCtx TxPutFast.authLoopBody authIterFastP := by
  rw [authLoopBody_eq]
  unfold authBodyExplicit authIterFastP
  have cNoH : ∀ (r : Option (VarKind × MlS)) (h : MlS × MlS × ProgHOL 64),
      (some (some (.local, nm "w"), none) : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64))) ≠
      some (r, some h) := by intro _ _ h; cases h
  exact cost_dec (cost_decCall auth_payload_len_cost
    (cost_seq (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (fun _ _ _ _ h => absurd h (cNoH _ _)))
      (cost_seq (cost_assign _ _ _)
        (cost_seq (cost_call (Bh := 0) tx_put_u256_cost (fun _ _ _ _ h => absurd h (cNoH _ _)))
          (cost_seq (cost_assign _ _ _)
            (cost_seq (Cost.mono (call_reb_small (by decide) _ (by intro _ _ h; cases h)) (by decide))
              (cost_seq (cost_assign _ _ _)
                (cost_seq (cost_call (Bh := 0) RlpPutFast.rlp_encode_word_cost (fun _ _ _ _ h => absurd h (cNoH _ _)))
                  (cost_seq (cost_assign _ _ _)
                    (cost_seq (cost_call (Bh := 0) RlpPutFast.rlp_encode_word_cost (fun _ _ _ _ h => absurd h (cNoH _ _)))
                      (cost_seq (cost_assign _ _ _)
                        (cost_seq (cost_call (Bh := 0) tx_put_u256_cost (fun _ _ _ _ h => absurd h (cNoH _ _)))
                          (cost_seq (cost_assign _ _ _)
                            (cost_seq (cost_call (Bh := 0) tx_put_u256_cost (fun _ _ _ _ h => absurd h (cNoH _ _)))
                              (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))))))))))))))

abbrev authPriceFast : Nat :=
  1 + aulplPriceFast + (1 + 21 + (TxPutFast.W120 * (authIterFastP + 1) + 0))

theorem tx_put_authorizations_cost_fast :
    CalleeCost σ guestCtx (nm "tx_put_authorizations") authPriceFast := by
  intro vs actual callee rs hl
  obtain ⟨rsh, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_tx_put_authorizations)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 326) (by decide)) ⟨_, rfl⟩
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code] at hc
  have hnm : (declPair Guest.Software.guestFn_tx_put_authorizations).1 = nm "tx_put_authorizations" := by decide_cbv
  rw [hnm] at hcode; rw [hcode] at hc
  have hact : actual = (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  have hbd : (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 =
      .decCall (nm "total") .one (nm "auth_list_payload_len") [lv (nm "recs"), lv (nm "n")]
        (.decCall (nm "w") .one (nm "rlp_encode_list_header") [lv (nm "dst"), lv (nm "total")]
          (.dec (nm "p") .one (.op .add [lv (nm "dst"), lv (nm "w")])
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) TxPutFast.authLoopBody)
                    (.return (.op .sub [lv (nm "p"), lv (nm "dst")])))))) := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hbd]
  exact cost_decCall auth_list_payload_len_cost
    (cost_decCall RlpSmall.rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq
        (cost_while_hit_div (base := nm "recs") (i := nm "i") (k := 120) (by decide) (by decide)
          auth_body_cost_fast TxPutFast.auth_hits (by decide_cbv) (by decide_cbv))
        (cost_return _)))))

/-! ## 6. Replay `tx_encode_bound`, `encode_transaction`, `sender_address_from_public_key`, and `recover_sender_with_chain_id` -/

def replayNames2 : List String :=
  ["tx_encode_bound", "tx_encode_generic", "encode_transaction", "tx_signing_hash_mode",
   "signing_hash_pre155", "signing_hash_155", "signing_hash_2930", "signing_hash_1559",
   "signing_hash_4844", "signing_hash_7702", "signature_recovery_parameters",
   "recover_transaction_public_key", "sender_address_from_public_key", "recover_sender_with_chain_id"]

def replayState : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames2
    (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
      InitECandidate.Solver.Walk.HChunk.hd23I (nm "secp256k1_recover") InitECandidate.Solver.Divm.MulmodReplayFast.recPFast)
      (nm "secp256k1_ecrecover") InitECandidate.Solver.Divm.MulmodReplayFast.ecrPFast)
      (nm "keccak256") InitECandidate.Solver.Tight.KeccakFast.bKeccakFast)
      (nm "rlp_encode_word") 20)
      (nm "rlp_encode_list_header") 21)
      (nm "tx_put_u256") RlpPutFast.bRlpPutU256Fast)
      (nm "access_list_payload_len") alplPriceFast)
      (nm "auth_list_payload_len") aulplPriceFast)
      (nm "tx_put_access_list") apLinearPrice)
      (nm "tx_put_blob_hashes") InitECandidate.Solver.Bnm.TxPutFast.tbhPrice)
      (nm "tx_put_authorizations") authPriceFast)

theorem replayState_sound : StateSound σ guestCtx replayState :=
  ThirdNamedCostReplay.replayNamed_sound replayNames2
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
      (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
        (overrideCost_sound (overrideCost_sound (overrideCost_sound
          InitECandidate.Solver.Walk.HChunk.hd23I_sound
          InitECandidate.Solver.Divm.MulmodReplayFast.secp256k1_recover_cost_fast)
          InitECandidate.Solver.Divm.MulmodReplayFast.secp256k1_ecrecover_cost_fast)
          InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast)
          RlpPutFast.rlp_encode_word_cost)
          RlpSmall.rlp_encode_list_header_cost)
          tx_put_u256_cost)
          access_list_payload_len_cost)
          auth_list_payload_len_cost)
          tx_put_access_list_cost_linear)
          InitECandidate.Solver.Bnm.TxPutFast.tx_put_blob_hashes_cost)
          tx_put_authorizations_cost_fast)

abbrev encodeTxFastPrice : Nat := 64200458871873
abbrev recoverSenderFastPrice : Nat := 385602695682329

private theorem replayState_enc_rec :
    replayState.1.lookup (nm "encode_transaction") = some encodeTxFastPrice ∧
    replayState.1.lookup (nm "recover_sender_with_chain_id") = some recoverSenderFastPrice := by
  decide_cbv

theorem encode_transaction_cost_fast :
    CalleeCost σ guestCtx (nm "encode_transaction") encodeTxFastPrice :=
  calleeCost_of_tbl replayState_sound.1 replayState_enc_rec.1

theorem recover_sender_cost_fast :
    CalleeCost σ guestCtx (nm "recover_sender_with_chain_id") recoverSenderFastPrice :=
  calleeCost_of_tbl replayState_sound.1 replayState_enc_rec.2

#print axioms encode_transaction_cost_fast
#print axioms recover_sender_cost_fast

end InitECandidate.Solver.Tight2
