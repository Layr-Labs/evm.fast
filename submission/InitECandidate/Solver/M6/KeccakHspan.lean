import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Bnm.RlpSmall
import InitECandidate.Solver.Spec.Mpt.Leaves.FinCode

/-!
# Length-bounded `keccak256` & `rlp_encode_bytes` (`M6/KeccakHspan.lean`)

1. **`keccak256_cost_M (M : Nat)`**: when `vs = [P, N, O]` with `N.toNat ≤ M` (`M + 136 < 2 ^ 64`):
   - The absorption loop `while (n >=+ i + 136)` executes at most `M / 136 + 1` iterations
     (`163` ticks each, via `KeccakBlock.calleeCost`).
   - Upon loop exit, `rem = n - i < 136 ≤ 4096`, so the tail `memcpy(blk, p + i, rem)` takes
     `Copy.smallCopy = 1,037` ticks instead of `9.66B`!
   - For `M = Hspan = 251,658,240`, `bKeccakHspan ≈ 301.6M` (**169×** below `50.84B`).
2. **`rlp_encode_bytes_cost_M (M : Nat)`**: when `vs = [DST, P, N]` with `N.toNat ≤ M` (`M ≤ 2^32`):
   - Uses `Copy.Bound.memcpy_bound (M := M)` instead of `9.66B`!
   - For `M = Hspan`, `bRebHspan ≈ 39.3M` (**1,120×** below `44.02B`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.KeccakHspan
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.Tight.KeccakFast

variable {σ : Type}

private abbrev State (σ : Type) := PanSemStateFiniteExact 64 σ

/-! ## 1. Length-bounded `keccak256` (`N.toNat ≤ M`) -/

def KeccakPreM (M : Nat) (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ P N O : BitVec 64, vs = [.val (.word P), .val (.word N), .val (.word O)] ∧ N.toNat ≤ M

def bKeccakTailSmall : Nat :=
  (1 + Copy.smallCopy + 0) + ((1 + Copy.smallCopy + 0) + (0 + (0 +
    ((1 + KeccakBlock.price + 0) + (max 0 (1 + Copy.smallCopy + 0) + 0)))))

def bKeccakM (M : Nat) : Nat :=
  (1 + Copy.smallCopy + 0) + ((M / 136 + 1) * (1 + KeccakBlock.price + 0 + 1) + bKeccakTailSmall)

private theorem memzero_const_cost (n : Nat) (hn : n ≤ 4096) (dst : ExpHOL 64) :
    Cost σ guestCtx (callD (nm "memzero") [dst, cw n]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memzero_small (σ := σ) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨_, v2, rfl, -, h2⟩ := Inv.evs_two_inv hvs
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 n, rfl, by simp only [BitVec.toNat_ofNat]; omega⟩

private theorem memcpy32_cost (dst src : ExpHOL 64) :
    Cost σ guestCtx (callD (nm "memcpy") [dst, src, cw 32]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memcpy_small (σ := σ) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨v3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
  rw [evs_nil] at h4; cases h4
  rw [ev_cw] at h3; cases h3
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

private theorem kOutIte_cost : Cost σ guestCtx kOutIte (max 0 (1 + Copy.smallCopy + 0)) := by
  unfold kOutIte
  refine cost_ite ?_ (memcpy32_cost _ _)
  exact (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_store _ _)))).mono (by omega)

private theorem kLoopBody_cost : Cost σ guestCtx kLoopBody (1 + KeccakBlock.price + 0) :=
  cost_seq (cost_call (Bh := 0) KeccakBlock.calleeCost (by intro _ _ _ _ h; cases h))
    (cost_assign _ _ _)

private theorem kLoopBody_steps : Steps σ (nm "i") (· + BitVec.ofNat 64 136) kLoopBody := by
  unfold kLoopBody
  refine steps_seq_right
    (keepsB_sound (σ := σ) (nm "i") _ (by decide_cbv))
    (noContB_sound (σ := σ) _ (by decide_cbv)) ?_
  intro s v hv _
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [lv, cw, evalHOLExact, evalListHOLExact, hv, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
    setVarHOLFinite, FUPDATE]

private theorem kLoopBody_keeps_n : keepsB (nm "n") kLoopBody = true := by decide_cbv

private theorem kCond_inv {s : State σ} {N I : BitVec 64} (hN : N.toNat + 136 < 2 ^ 64)
    (hIN : I.toNat ≤ N.toNat)
    (hn : s.locals.lookup (nm "n") = some (.val (.word N)))
    (hi : s.locals.lookup (nm "i") = some (.val (.word I)))
    (hc : CondTrue s kCond) : I.toNat + 136 ≤ N.toNat := by
  obtain ⟨w, hw, hw0⟩ := hc
  unfold kCond at hw
  obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
  rw [ev_lw hn] at ha; cases ha
  rw [ev_add2 (ev_lw hi) (ev_cw s 136)] at hb; cases hb
  have h136 : (I + BitVec.ofNat 64 136).toNat = I.toNat + 136 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def] at hab
  omega

private theorem kCond_false_inv {s : State σ} {N I : BitVec 64} (hN : N.toNat + 136 < 2 ^ 64)
    (hIN : I.toNat ≤ N.toNat)
    (hn : s.locals.lookup (nm "n") = some (.val (.word N)))
    (hi : s.locals.lookup (nm "i") = some (.val (.word I)))
    (hc : ev s kCond = some (.val (.word 0))) : N.toNat < I.toNat + 136 := by
  unfold kCond at hc
  obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc
  rw [ev_lw hn] at ha; cases ha
  rw [ev_add2 (ev_lw hi) (ev_cw s 136)] at hb; cases hb
  have h136 : (I + BitVec.ofNat 64 136).toNat = I.toNat + 136 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def] at hab
  omega

private theorem kTail_costP_small :
    Inv.CostP σ guestCtx
      (fun s => ∃ R : BitVec 64, s.locals.lookup (nm "rem") = some (.val (.word R)) ∧ R.toNat ≤ 4096)
      kTail bKeccakTailSmall := by
  unfold kTail bKeccakTailSmall
  refine Inv.costP_seq (R := fun s => ∃ R : BitVec 64, s.locals.lookup (nm "rem") = some (.val (.word R)) ∧ R.toNat ≤ 4096)
    (Inv.costP_of_cost (memzero_const_cost 136 (by decide) _)) ?_ ?_
  · intro s _ ⟨R, hR, hle⟩ htr hr
    exact ⟨R, (keepsB_sound (σ := σ) (nm "rem") _ (by decide_cbv) s (by simp [LoopExit, hr])).trans hR, hle⟩
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_storeByte _ _)
      (cost_seq (cost_storeByte _ _)
        (cost_seq (cost_call (Bh := 0) KeccakBlock.calleeCost (by intro _ _ _ _ h; cases h))
          (cost_seq kOutIte_cost (cost_return _))))))
  refine Inv.costP_callD (Copy.memcpy_small (σ := σ) guestCtx_code) ?_
  intro s _ ⟨R, hR, hle⟩ vs hvs _
  obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨v3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
  rw [evs_nil] at h4; cases h4
  rw [ev_lw hR] at h3; cases h3
  exact ⟨R, rfl, hle⟩

theorem keccak256_cost_M (M : Nat) (hM : M + 136 < 2 ^ 64) :
    Inv.CalleeCostP σ guestCtx (nm "keccak256") (KeccakPreM M) (bKeccakM M) := by
  intro vs actual callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    Spec.lookupCode_three code_keccak256 (by decide) (by decide) (by decide) hl
  unfold kBody bKeccakM
  refine Inv.costP_dec fun s _ ⟨hloc, P, N, O, hvs, hNM⟩ v_stp _ _ => ?_
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hN0 : (setVarHOLFinite (nm "stp") v_stp s).locals.lookup (nm "n") = some (.val (.word N)) := by
    rw [lk_set_ne _ _ (by decide), hloc]; exact hB
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
    (Inv.costP_of_cost (memzero_const_cost 200 (by decide) _)) ?_ ?_
  · intro t _ ht _ hr
    subst ht
    exact (keepsB_sound (σ := σ) (nm "n") _ (by decide_cbv) _ (by simp [LoopExit, hr])).trans hN0
  refine Inv.costP_dec fun t _ hnt vi hvi _ => ?_
  rw [ev_cw] at hvi; cases hvi
  let LoopI : State σ → Prop := fun u =>
    u.locals.lookup (nm "n") = some (.val (.word N)) ∧
    ∃ I : BitVec 64, u.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ N.toNat
  let mu : State σ → Nat := fun u =>
    match u.locals.lookup (nm "i") with
    | some (.val (.word I)) => (M - I.toNat) / 136
    | _ => 0
  have hLoopC : Inv.CostP σ guestCtx LoopI (.while kCond kLoopBody)
      ((M / 136 + 1) * (1 + KeccakBlock.price + 0 + 1)) := by
    refine Inv.costP_while mu (M / 136) (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost kLoopBody_cost) ?_ ?_ ?_
    · intro u _ ⟨⟨hun, I, hui, hIN⟩, hc⟩ _ hexit
      have hlt := kCond_inv (by omega) hIN hun hui hc
      have hui' := kLoopBody_steps u I hui hexit
      have hun' := keepsB_sound (σ := σ) (nm "n") _ kLoopBody_keeps_n u
        (by rcases hexit with h | h <;> simp [LoopExit, h])
      have h136 : (I + BitVec.ofNat 64 136).toNat = I.toNat + 136 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
      exact ⟨hun'.trans hun, I + BitVec.ofNat 64 136, hui', by omega⟩
    · intro u _ ⟨_, I, hui, _⟩ _; simp [mu, hui]; exact Nat.div_le_div_right (by omega)
    · intro k u _ ⟨⟨hun, I, hui, hIN⟩, hc, hk⟩ _ hexit
      have hlt := kCond_inv (by omega) hIN hun hui hc
      have hui' := kLoopBody_steps u I hui hexit
      have h136 : (I + BitVec.ofNat 64 136).toNat = I.toNat + 136 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
      simp only [mu, hui] at hk
      simp only [mu, hui', h136]; omega
  have hLoopH : Hoare σ guestCtx LoopI (.while kCond kLoopBody)
      (fun r u => r = none → LoopI u ∧ ev u kCond = some (.val (.word 0))) := by
    refine hoare_while (I := LoopI) (fun _ h => h) ?_ (fun _ _ hI hc0 _ => ⟨hI, hc0⟩)
    intro u _ ⟨⟨hun, I, hui, hIN⟩, hc⟩ _
    have hlt := kCond_inv (by omega) hIN hun hui hc
    have hstep : ∀ hexit : (evaluateHOLFiniteState u kLoopBody).1 = none ∨
        (evaluateHOLFiniteState u kLoopBody).1 = some .continue, LoopI (evaluateHOLFiniteState u kLoopBody).2 := by
      intro hexit
      have hui' := kLoopBody_steps u I hui hexit
      have hun' := keepsB_sound (σ := σ) (nm "n") _ kLoopBody_keeps_n u
        (by rcases hexit with h | h <;> simp [LoopExit, h])
      have h136 : (I + BitVec.ofNat 64 136).toNat = I.toNat + 136 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
      exact ⟨hun'.trans hun, I + BitVec.ofNat 64 136, hui', by omega⟩
    have hnb : (evaluateHOLFiniteState u kLoopBody).1 ≠ some .break := by
      have H : Hoare σ guestCtx (fun t => t = u) kLoopBody (fun r _ => r ≠ some .break) := by
        unfold kLoopBody
        refine hoare_seq (R := fun r _ => r = none)
          (hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => rfl)
          (fun r _ _ hr _ h => absurd h hr)
          (hoare_assign fun _ _ _ _ _ _ => by simp)
      intro hb
      exact H u (by assumption) rfl (by rw [hb]; trivial) hb
    exact ⟨fun h => hstep (Or.inl h), fun h => hstep (Or.inr h), fun h => absurd h hnb,
      fun _ h1 h2 => by rw [h1] at h2; cases h2⟩
  refine Inv.costP_seq (R := fun u => LoopI u ∧ ev u kCond = some (.val (.word 0)))
    (hLoopC.pre fun u _ hu => by
      subst hu
      exact ⟨(lk_set_ne _ _ (by decide)).trans hnt, 0, lk_set_self _ _ _, Nat.zero_le _⟩)
    (fun u hu hu' htr hr => hLoopH u hu
      (by subst hu'; exact ⟨(lk_set_ne _ _ (by decide)).trans hnt, 0, lk_set_self _ _ _, Nat.zero_le _⟩)
      htr hr) ?_
  refine Inv.costP_dec fun u _ ⟨⟨hun, I, hui, hIN⟩, hc0⟩ vrem hvrem _ => ?_
  have hlt := kCond_false_inv (by omega) hIN hun hui hc0
  rw [ev_sub2 (ev_lw hun) (ev_lw hui)] at hvrem; cases hvrem
  refine kTail_costP_small.pre fun z _ hz => ?_
  subst hz
  refine ⟨N - I, lk_set_self _ _ _, ?_⟩
  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; exact hIN)]
  omega

/-- Heap-span bound (`Hspan = heapEnd - heapBase = 251,658,240`): `bKeccakHspan ≈ 301.6M`! -/
def Hspan : Nat := MemSafe.heapEnd - MemSafe.heapBase
def bKeccakHspan : Nat := bKeccakM Hspan

theorem keccak256_cost_hspan :
    Inv.CalleeCostP σ guestCtx (nm "keccak256") (KeccakPreM Hspan) bKeccakHspan :=
  keccak256_cost_M Hspan (by unfold Hspan MemSafe.heapEnd MemSafe.heapBase; decide)

/-! ## 2. Length-bounded `rlp_encode_bytes` (`N.toNat ≤ M`) -/

def RebPreM (M : Nat) (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ DST P N : BitVec 64, vs = [.val (.word DST), .val (.word P), .val (.word N)] ∧ N.toNat ≤ M

def bRebM (M : Nat) : Nat :=
  0 + (1 + 20 + ((1 + Copy.Tiny.tinyCopy M + 0) + 0))

theorem rlp_encode_bytes_cost_M (M : Nat) (hM : M ≤ 2 ^ 32) :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") (RebPreM M) (bRebM M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    Spec.lookupCode_three Bnm.code_reb (by decide) (by decide) (by decide) hl
  unfold Bnm.rebBody bRebM
  have h1 : Cost σ guestCtx
      (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
        (.dec (nm "b") .one (.loadByte (.var .local (nm "src")))
          (.ite (.cmp .lower (.var .local (nm "b")) (cw 128))
            (.seq (.storeByte (.var .local (nm "dst")) (.var .local (nm "b"))) (.return (cw 1)))
            .skip))
        .skip) 0 :=
    (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip).mono (by omega)
  refine Inv.costP_seq (R := fun s => ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ M)
    (Inv.costP_of_cost h1) ?_ ?_
  · intro s _ ⟨hloc, DST, P, N, hvs, hNM⟩ htr hr
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨rfl, rfl, rfl⟩ := hvs
    exact ⟨N, (keepsB_sound (σ := σ) (nm "n") _ (by decide_cbv) s (Or.inl hr)).trans
      (by rw [hloc]; exact hC), hNM⟩
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost Bnm.RlpSmall.rlp_write_header_cost)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ ⟨N, hN, hNM⟩ _ _ _ v st _ _ _
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD (Copy.Bound.memcpy_bound (M := M) (by omega) guestCtx_code) ?_
  rintro t _ rfl vs' hvs' _
  obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hn' : (setVarHOLFinite (nm "h") v { st with locals := s.locals }).locals.lookup (nm "n") =
      some (.val (.word N)) := by
    rw [lk_set_ne _ _ (by decide)]; exact hN
  change ev (setVarHOLFinite (nm "h") v { st with locals := s.locals }) (lv (nm "n")) = some v3 at h3
  rw [ev_lw hn'] at h3; cases h3
  exact ⟨N, rfl, hNM⟩

def bRebHspan : Nat := bRebM Hspan

theorem rlp_encode_bytes_cost_hspan :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") (RebPreM Hspan) bRebHspan :=
  rlp_encode_bytes_cost_M Hspan (by unfold Hspan MemSafe.heapEnd MemSafe.heapBase; decide)

end InitECandidate.Solver.M6.KeccakHspan
