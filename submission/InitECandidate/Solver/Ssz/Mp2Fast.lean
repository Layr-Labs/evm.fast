import InitECandidate.Solver.Ssz.Mp2
import InitECandidate.Solver.Ssz.MerkleFast
import InitECandidate.Solver.MemSafe.Wire.Guest

/-!
# Tighter `merkleize_progressive` using `Ssz.MerkleFast` and `Copy.Tiny`

Combines:
1. `Ssz.MerkleFast.merkleize_cost_fast` (`3.447 × 10^{11}`, `8.03 billion×` below `MerkleShiftBound.price`),
2. `Copy.Tiny.memcpy_tiny 32` for the `n = limit = 0` fast path (`bMk0Fast = 25`, `5.5 billion×` below `bMk0`),
3. Stride-32 division on `μ2` (`2^30 + 2` iterations instead of `2^35 + 9`), and
4. Tracking `k ≤ 2^30 + 2` from the first loop into `mpLoop2`, bounding `mpTail` by `2.15 × 10^9`
   (down from `3.69 × 10^{19}`).

Total `mp2PriceFast ≈ 2.244 × 10^{13}` (down from `1.846 × 10^{23}`, an `8.23 billion×` drop).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Ssz.Mp2Fast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.Ssz
open InitECandidate.Solver.Ssz.Mp2
open InitECandidate.Solver.Ssz.MerkleFast
open InitECandidate.Solver.Copy.Tiny

variable {σ : Type}

/-! ## Fast `merkleize` with `n = limit = 0` (`bMk0Fast = 25`) -/

def bRetFast : Nat := (1 + tinyCopy 32 + 0) + 0
def bMk0Fast : Nat := 1 + 1 + (1 + 1 + (1 + 0 + (max bRetFast 0 + 0)))
def bSmallFast : Nat := max 0 0 + ((1 + bMk0Fast + 0) + 0)
def mpItBFast : Nat := 0 + (1 + mkPriceFast + 0 + 0)

private theorem call_memcpy32_mp (a b : ExpHOL 64) :
    Cost σ guestCtx (.call (some (none, none)) (nm "memcpy") [a, b, cw 32]) (1 + tinyCopy 32 + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (memcpy_tiny (X := guestCtx) (M := 32) (by decide) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := Spec.Mpt.Leaves.evs_three_inv' hvs
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

private theorem call_memzero32_mp (a : ExpHOL 64) :
    Cost σ guestCtx (.call (some (none, none)) (nm "memzero") [a, cw 32]) (1 + tinyCopy 32 + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (memzero_tiny (X := guestCtx) (M := 32) (by decide) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, rfl, _, h1⟩ := Spec.Mpt.Leaves.evs_two_inv' hvs
  rw [ev_cw] at h1; cases h1
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

private theorem k3_cost_fast : Inv.CostP σ guestCtx nZ mkK3 (max bRetFast 0 + 0) := by
  unfold mkK3
  refine Inv.costP_seq (R := fun _ => False) ?_ ?_ (costP_false (fun _ h => h))
  · have hret : Cost σ guestCtx mkRet bRetFast := by
      unfold mkRet bRetFast
      exact cost_seq (call_memcpy32_mp _ _) (cost_return _)
    refine Inv.costP_ite (Inv.costP_of_cost hret) (fun s _ hp _ => ?_)
    exfalso
    have h := ev_cmp (o := .equal) (s := s) (a := vv "n") (b := cw 0) (by exact hp.1) (ev_cw s 0)
    rw [hp.2] at h
    simp [wordCmpHOL] at h
  · refine hoare_ite (fun s _ _ _ h => absurd h (InitECandidate.Solver.Fe.nf_sound _ (by decide_cbv) s)) ?_
    intro s _ hp _ _
    have h := ev_cmp (o := .equal) (s := s) (a := vv "n") (b := cw 0) (by exact hp.1) (ev_cw s 0)
    rw [hp.2] at h
    simp [wordCmpHOL] at h

theorem mk0_cost_fast : Inv.CalleeCostP σ guestCtx (nm "merkleize") mk0Pre bMk0Fast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, -, hB, hC, -⟩ :=
    MemSafe.Bn.lookupCode_four code_mk (by decide) hl
  refine Inv.CostP.pre (P := fun s => s.locals.lookup (nm "n") = some (.val (.word 0)) ∧
      s.locals.lookup (nm "limit") = some (.val (.word 0))) ?_ ?_
  rotate_left
  · intro s _ ⟨hloc, h1, h2⟩
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero] at h1 h2
    rw [hloc]
    exact ⟨hB.trans h1, hC.trans h2⟩
  rw [eMk]
  unfold bMk0Fast
  refine Band.costP_decCall cl0 ?_ (funSpec_true _) ?_
  · intro s _ hp vs hvs _
    obtain ⟨v, rfl, hv⟩ := evs_single hvs
    have : ev s (vv "limit") = some (.val (.word 0)) := hp.2
    rw [this] at hv; cases hv; rfl
  intro s _ hp _ _ _ v st _ _ _
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word 0))) ?_ ?_
  rotate_left
  · intro t _ ht; subst ht
    rw [lk_set_ne _ _ (by decide)]; exact hp.1
  refine Band.costP_decCall cl0 ?_ (funSpec_true _) ?_
  · intro s _ hp vs hvs _
    obtain ⟨v, rfl, hv⟩ := evs_single hvs
    have : ev s (vv "n") = some (.val (.word 0)) := hp
    rw [this] at hv; cases hv; rfl
  intro s _ hp _ _ _ v st _ _ _
  refine Inv.CostP.pre (P := nZ) ?_ ?_
  rotate_left
  · intro t _ ht; subst ht
    unfold nZ; rw [lk_set_ne _ _ (by decide)]; exact hp
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
    (MemSafe.Wire.calleeCost_guest (by rfl))) (fun _ _ _ _ _ _ => trivial)
    (funSpec_true _) ?_
  intro s _ hp _ _ _ v st _ _ _
  refine k3_cost_fast.pre ?_
  intro t _ ht; subst ht
  unfold nZ; rw [lk_set_ne _ _ (by decide)]; exact hp

private theorem mpRestIt_cost : Cost σ guestCtx mpRestIt 0 :=
  Cost.mono (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by omega)

theorem mpIt_cost_fast : Cost σ guestCtx mpIt mpItBFast := by
  have h1 : Cost σ guestCtx (.ite (.cmp .lower (vv "size") (vv "cnt")) (.assign .local (nm "cnt") (vv "size")) .skip) 0 :=
    Cost.mono (cost_ite (cost_assign _ _ _) cost_skip) (by omega)
  have h3 : Cost σ guestCtx mpCall (1 + mkPriceFast + 0) :=
    cost_call (Bh := 0) merkleize_cost_fast (by intro _ _ _ _ h; cases h)
  exact Cost.mono (cost_dec (cost_seq h1 (cost_seq h3 mpRestIt_cost))) (by unfold mpItBFast; omega)

theorem small_cost_fast :
    Inv.CostP σ guestCtx (fun s => SzI s ∧ CondTrue s mpC ∧ ¬ Big s) mpIt bSmallFast := by
  unfold bSmallFast
  rw [eMpIt]
  refine Inv.costP_dec fun s _ ⟨_, hc, hb⟩ v hv _ => ?_
  have hsz : s.locals.lookup (nm "size") = some (.val (.word 0)) := Classical.not_not.mp hb
  obtain ⟨x, y, hx, hy, hxy⟩ := cond_lt hc
  rw [ev_op2 (o := .sub) (a := vv "n") (b := vv "off") (by exact hy) (by exact hx)] at hv
  simp only [wordOpHOL, wordOp, Option.map_some, Option.some.injEq] at hv
  subst hv
  have hne : y - x ≠ 0 := by
    intro h
    have := congrArg BitVec.toNat h
    rw [BitVec.toNat_sub] at this
    simp at this
    omega
  have hcond : ∀ t : PanSemStateFiniteExact 64 σ, t = setVarHOLFinite (nm "cnt") (.val (.word (y - x))) s →
      ev t (.cmp .lower (vv "size") (vv "cnt")) = some (.val (.word 1)) := by
    intro t ht; subst ht
    rw [ev_cmp (x := 0) (y := y - x) (by unfold vv; rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hsz)
      (by unfold vv; rw [ev_lv, lk_set_self])]
    have : wordCmpHOL .lower 0 (y - x) = true := by simp [wordCmpHOL]; bv_omega
    rw [if_pos this]
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "cnt") = some (.val (.word 0)) ∧
      t.locals.lookup (nm "size") = some (.val (.word 0))) ?_ ?_ ?_
  · unfold mpIte
    refine Inv.costP_ite (Inv.costP_of_cost (cost_assign _ _ _)) (fun t _ ⟨ht, h0⟩ _ => ?_)
    rw [hcond t ht] at h0; simp at h0
  · unfold mpIte
    refine hoare_ite ?_ (fun t _ ⟨ht, h0⟩ _ => ?_)
    · refine hoare_assign fun t _ ⟨ht, _⟩ w hw _ _ => ?_
      subst ht
      have hs0 : ev (setVarHOLFinite (nm "cnt") (.val (.word (y - x))) s) (vv "size") = some (.val (.word 0)) := by
        unfold vv; rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hsz
      rw [hs0] at hw; cases hw
      refine ⟨lk_set_self _ _ _, ?_⟩
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hsz
    · rw [hcond t ht] at h0; simp at h0
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost mpRestIt_cost)
    rw [eMpCall]
    refine Inv.costP_callD mk0_cost_fast fun t _ ⟨hcnt, hsz'⟩ vs hvs _ => ?_
    obtain ⟨v1, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
    obtain ⟨v2, vs2, rfl, h2, h1⟩ := Spec.evs_cons_inv h1
    obtain ⟨v3, vs3, rfl, h3, -⟩ := Spec.evs_cons_inv h1
    have e2 : ev t (vv "cnt") = some (.val (.word 0)) := hcnt
    have e3 : ev t (vv "size") = some (.val (.word 0)) := hsz'
    rw [e2] at h2; rw [e3] at h3
    cases h2; cases h3
    exact ⟨rfl, rfl⟩

/-! ## Stride-32 divided `μ2` and `k ≤ stride32Cap` invariant into `mpTail` -/

abbrev stride32Cap : Nat := (2 ^ 35 + 8 + 31) / 32

private def μ2Div (L : Nat) (lo : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match InitECandidate.Solver.AddrDec.strideAddr (nm "roots") (nm "k") 32 s with
  | some w => ((L + 8) - (w - lo).toNat + 31) / 32
  | none => 0

private theorem μ2Div_le (L : Nat) (lo : BitVec 64) (s : PanSemStateFiniteExact 64 σ) :
    μ2Div L lo s ≤ (L + 8 + 31) / 32 := by
  unfold μ2Div
  split
  · exact Nat.div_le_div_right (by omega)
  · exact Nat.zero_le _

private theorem div32_drop {L o : Nat} (ho : o < L + 8) :
    ((L + 8) - (o + 32) + 31) / 32 < ((L + 8) - o + 31) / 32 := by
  by_cases hle : o + 32 ≤ L + 8
  · have h1 : ((L + 8) - (o + 32) + 31 + 32) / 32 = ((L + 8) - (o + 32) + 31) / 32 + 1 :=
      Nat.add_div_right _ (by decide)
    have h2 : (L + 8) - (o + 32) + 31 + 32 = (L + 8) - o + 31 := by omega
    rw [← h2, h1]; omega
  · have h1 : ((L + 8) - (o + 32) + 31) / 32 = 0 := by
      have h0 : (L + 8) - (o + 32) = 0 := by omega
      rw [h0]
    have h2 : 1 ≤ ((L + 8) - o + 31) / 32 := by
      rw [Nat.le_div_iff_mul_le (by decide)]; omega
    omega

/-- Invariant tracking both `SzI` and that `k + μ2Div ≤ stride32Cap + 1` (since `k` rises by 1 while `μ2Div` drops by ≥ 1). -/
private def SzK (L : Nat) (lo : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  SzI s ∧ ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧
    K.toNat + μ2Div L lo s ≤ (L + 8 + 31) / 32

private theorem step_post_fast (L : Nat) (lo : BitVec 64) (hLs : L + 8 + 4096 ≤ 2 ^ 64)
    (hL35 : L ≤ 2 ^ 35) (hdom : DomIn guestCtx.memaddrs lo L) (s0 : PanSemStateFiniteExact 64 σ) :
    Hoare σ guestCtx (fun t => t = s0 ∧ SzK L lo s0 ∧ CondTrue s0 mpC) mpIt
      (fun r t => r = none ∨ r = some .continue →
        SzK L lo t ∧ μ2Div L lo t < μ2Div L lo s0 ∧ μ1 t ≤ μ1 s0 ∧ (Big s0 → μ1 t < μ1 s0)) := by
  intro s hs ⟨hs0, ⟨⟨e, he⟩, K, hK, hKbd⟩, _⟩ _ hexit
  subst hs0
  have hsz := size_steps s _ he hexit
  dsimp only at hsz
  rw [show (BitVec.ofNat 64 2).toNat = 2 from rfl, shl_pow] at hsz
  obtain ⟨R, I, hR, hI, hm⟩ := mp_hits (σ := σ) s hs hexit
  rw [hK] at hI
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hI
  subst hI
  have hI' := stepsB_sound (σ := σ) (nm "k") true mpIt (by decide) s K hK hexit
  have hR' := keepsB_sound (σ := σ) (nm "roots") mpIt (by decide) s
    (by rcases hexit with h | h <;> simp [LoopExit, h])
  have hsl : alignSlack 64 = 8 := by decide
  have hoff := hit_offset hdom (by rw [hsl]; omega) hm
  rw [hsl] at hoff
  have e1 : R + (K + 1) * BitVec.ofNat 64 32 = (R + K * BitVec.ofNat 64 32) + BitVec.ofNat 64 32 := by
    rw [BitVec.add_mul, ← BitVec.add_assoc]; simp
  have e2 : (R + (K + 1) * BitVec.ofNat 64 32 - lo).toNat = (R + K * BitVec.ofNat 64 32 - lo).toNat + 32 := by
    rw [e1, add_sub_comm', BitVec.toNat_add, show (BitVec.ofNat 64 32).toNat = 32 from rfl, Nat.mod_eq_of_lt (by omega)]
  have hdrop : μ2Div L lo (evaluateHOLFiniteState s mpIt).2 < μ2Div L lo s := by
    unfold μ2Div InitECandidate.Solver.AddrDec.strideAddr wordLocal
    rw [hR', hR, hI', hK]
    simp only [stepFun, if_true]
    rw [e2]
    exact div32_drop hoff
  have hKinc : (K + 1).toNat = K.toNat + 1 := by
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine ⟨⟨⟨e + 2, hsz⟩, K + 1, by simpa [stepFun] using hI', by omega⟩, hdrop, ?_, ?_⟩
  · unfold μ1; rw [hsz, he]; simp only; rw [μw_pow, μw_pow]; split_ifs <;> omega
  · intro hB
    unfold Big at hB
    rw [he] at hB
    have he64 : e < 64 := by
      by_contra h; exact hB (by rw [pow_zero_of h])
    unfold μ1; rw [hsz, he]; simp only; rw [μw_pow, μw_pow]; split_ifs <;> omega

private theorem mpIt_none :
    Hoare σ guestCtx (fun _ => True) mpIt (fun r _ => r = none) := by
  unfold mpIt mpCall mpRestIt
  refine hoare_dec fun _ _ _ _ _ _ => ?_
  refine hoare_seq (R := fun r _ => r = none)
    (hoare_ite (hoare_assign fun _ _ _ _ _ _ => rfl) (hoare_skip fun _ _ _ => rfl))
    (fun _ _ _ hr _ h => absurd h hr) ?_
  refine hoare_seq (R := fun r _ => r = none)
    (hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => rfl)
    (fun _ _ _ hr _ h => absurd h hr) ?_
  refine hoare_seq (R := fun r _ => r = none) (hoare_assign fun _ _ _ _ _ _ => rfl)
    (fun _ _ _ hr _ h => absurd h hr) ?_
  refine hoare_seq (R := fun r _ => r = none) (hoare_assign fun _ _ _ _ _ _ => rfl)
    (fun _ _ _ hr _ h => absurd h hr) ?_
  exact hoare_assign fun _ _ _ _ _ _ => rfl

private theorem loop_cost_and_k (L : Nat) (lo : BitVec 64) (hLs : L + 8 + 4096 ≤ 2 ^ 64)
    (hL35 : L ≤ 2 ^ 35) (hdom : DomIn guestCtx.memaddrs lo L) :
    Inv.CostP σ guestCtx (SzK L lo) (.while mpC mpIt)
      ((64 + 1) * (mpItBFast + 1) + (stride32Cap + 1) * (bSmallFast + 1)) ∧
    Hoare σ guestCtx (SzK L lo) (.while mpC mpIt)
      (fun r t => r = none → ∃ K : BitVec 64, t.locals.lookup (nm "k") = some (.val (.word K)) ∧
        K.toNat ≤ stride32Cap) := by
  have hle : (L + 8 + 31) / 32 ≤ stride32Cap := Nat.div_le_div_right (by omega)
  refine ⟨?_, ?_⟩
  · refine (Two.costP_while_two (Big := Big) μ1 (μ2Div L lo) 64 ((L + 8 + 31) / 32) mpItBFast bSmallFast
      (by unfold bSmallFast bMk0Fast bRetFast mpItBFast mkPriceFast mkRestP mkRedP mkInnerP mkPadP mkTailP tinyCopy; omega)
      μ1_le (μ2Div_le L lo) (fun _ h => h) (fun _ => rfl) (fun _ => rfl)
      (Inv.costP_of_cost mpIt_cost_fast) (small_cost_fast.pre fun _ _ ⟨h1, h2, h3⟩ => ⟨h1.1, h2, h3⟩)
      (step_post_fast L lo hLs hL35 hdom)).mono ?_
    have := Nat.mul_le_mul_right (bSmallFast + 1) (show (L + 8 + 31) / 32 + 1 ≤ stride32Cap + 1 by omega)
    omega
  · refine hoare_post (hoare_while (I := SzK L lo) (Q := fun r t => r = none → SzK L lo t)
      (fun _ h => h) ?_ (fun _ _ hi _ _ => hi)) ?_
    · intro s hs ⟨hI, hc⟩ htr
      have hpost := step_post_fast L lo hLs hL35 hdom s s hs ⟨rfl, hI, hc⟩ htr
      have hnone := mpIt_none s hs trivial htr
      refine ⟨fun h => (hpost (Or.inl h)).1, fun h => (hpost (Or.inr h)).1, ?_, ?_⟩
      · intro h _; rw [hnone] at h; cases h
      · intro _ h _; rw [hnone] at h; cases h
    · intro r t _ _ h hr
      obtain ⟨_, K, hK, hKbd⟩ := h hr
      exact ⟨K, hK, by omega⟩

/-! ## Fast `mpLoop2` and `mpTail` under `k ≤ stride32Cap` -/

def bLoop2Fast : Nat := (stride32Cap + 1) * ((1 + 0 + 0) + 1)
def bTailFast : Nat := (1 + tinyCopy 32 + 0) + (bLoop2Fast + ((1 + tinyCopy 32 + 0) + ((1 + 0 + 0) + 0)))

private theorem mpLoop2_cost :
    Inv.CostP σ guestCtx
      (fun s => ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ stride32Cap)
      mpLoop2 bLoop2Fast := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup (nm "k") with
    | some (.val (.word K)) => K.toNat
    | _ => 0
  have hsha : CalleeCost σ guestCtx (nm "sha256_pair") 0 :=
    MemSafe.Wire.calleeCost_guest (by rfl)
  have hb : Cost σ guestCtx
      (.seq (.assign .local (nm "k") (.op .sub [vv "k", cw 1]))
        (cl2 "sha256_pair" [.op .add [vv "roots", .panop .mul [vv "k", cw 32]], vv "acc", vv "acc"]))
      (1 + 0 + 0) :=
    Cost.mono (cost_seq (cost_assign _ _ _) (cost_call (Bh := 0) hsha (by intro _ _ _ _ h; cases h))) (by omega)
  have hst : Steps σ (nm "k") (stepFun false)
      (.seq (.assign .local (nm "k") (.op .sub [vv "k", cw 1]))
        (cl2 "sha256_pair" [.op .add [vv "roots", .panop .mul [vv "k", cw 32]], vv "acc", vv "acc"])) :=
    stepsB_sound (nm "k") false _ (by decide)
  have hnz : ∀ s : PanSemStateFiniteExact 64 σ, ∀ K : BitVec 64,
      s.locals.lookup (nm "k") = some (.val (.word K)) →
      CondTrue s (.cmp .notEqual (vv "k") (cw 0)) → 0 < K.toNat := by
    intro s K hK ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    unfold vv at hx; rw [ev_lv, hK] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    simp only [wordCmpHOL, Bool.not_eq_true', beq_eq_false_iff_ne] at hxy
    by_contra h0
    apply hxy
    apply BitVec.eq_of_toNat_eq
    simp only [BitVec.toNat_ofNat]
    omega
  have hdec : ∀ K : BitVec 64, 0 < K.toNat → (K - 1).toNat = K.toNat - 1 := by
    intro K hK
    rw [BitVec.toNat_sub_of_le (by show (1 : BitVec 64).toNat ≤ K.toNat; simp; omega)]
    rfl
  unfold mpLoop2 bLoop2Fast
  refine Inv.costP_while μ stride32Cap (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
  · intro s _ ⟨⟨K, hK, hle⟩, hc⟩ _ hexit
    have hpos := hnz s K hK hc
    have hK' := hst s K hK hexit
    simp only [stepFun, Bool.false_eq_true, ↓reduceIte] at hK'
    exact ⟨K - 1, hK', by rw [hdec K hpos]; omega⟩
  · intro s _ ⟨K, hK, hle⟩ _
    simp only [μ, hK]; exact hle
  · intro k' s _ ⟨⟨K, hK, _⟩, hc, hk⟩ _ hexit
    have hpos := hnz s K hK hc
    have hK' := hst s K hK hexit
    simp only [stepFun, Bool.false_eq_true, ↓reduceIte] at hK'
    subst hk
    change (match (evaluateHOLFiniteState s
        (.seq (.assign .local (nm "k") (.op .sub [vv "k", cw 1]))
          (cl2 "sha256_pair" [.op .add [vv "roots", .panop .mul [vv "k", cw 32]], vv "acc", vv "acc"]))).2.locals.lookup (nm "k") with
      | some (.val (.word K)) => K.toNat | _ => 0) <
      (match s.locals.lookup (nm "k") with | some (.val (.word K)) => K.toNat | _ => 0)
    rw [hK', hK]; dsimp only; rw [hdec K hpos]
    omega

private theorem mpTail_cost :
    Inv.CostP σ guestCtx
      (fun s => ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ stride32Cap)
      mpTail bTailFast := by
  let PK : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ stride32Cap
  unfold mpTail bTailFast
  refine Inv.costP_seq (R := PK) (Inv.costP_of_cost (call_memzero32_mp _)) ?_ ?_
  · intro s _ ⟨K, hK, hle⟩ _ hr
    have hk' := keepsB_sound (σ := σ) (nm "k") _ rfl s (Or.inl hr)
    exact ⟨K, hk'.trans hK, hle⟩
  · have hrest : Cost σ guestCtx
        (.seq (.call (some (none, none)) (nm "memcpy") [vv "out", vv "acc", cw 32])
          (.seq (.call (some (none, none)) (nm "heap_release") [vv "mark"]) (.return (cw 0))))
        ((1 + tinyCopy 32 + 0) + ((1 + 0 + 0) + 0)) :=
      cost_seq (call_memcpy32_mp _ _) (cost_seq
        (cost_call (Bh := 0) (MemSafe.Wire.calleeCost_guest (f := nm "heap_release") (B := 0) (by rfl)) (by intro _ _ _ _ h; cases h))
        (cost_return _))
    exact Inv.costP_seq (R := fun _ => True) mpLoop2_cost (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hrest)

def mp2PriceFast : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + (((64 + 1) * (mpItBFast + 1) + (stride32Cap + 1) * (bSmallFast + 1)) + bTailFast)))

theorem mp2_cost_fast : CalleeCost σ guestCtx (nm "merkleize_progressive") mp2PriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_mp] at hc
  have : actual = mpBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  rw [eMpBody]
  unfold mp2PriceFast
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + 8 + 4096 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hlp := loop_cost_and_k (σ := σ) L lo hLs hL35 hdom
  refine cost_decCall (MemSafe.Wire.calleeCost_guest (by rfl))
    (cost_decCall (MemSafe.Wire.calleeCost_guest (by rfl))
    (cost_decCall (MemSafe.Wire.calleeCost_guest (by rfl)) ?_))
  apply Inv.cost_of_costP_true
  refine Inv.costP_dec fun s _ _ vk hvk _ => ?_
  rw [ev_cw] at hvk; cases hvk
  refine Inv.costP_dec fun s1 _ hs1 _ _ _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 vsz hvsz _ => ?_
  subst hs2
  rw [ev_cw] at hvsz; cases hvsz
  refine Inv.costP_seq (R := fun s => ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ stride32Cap)
    (hlp.1.pre ?_) (hoare_pre hlp.2 ?_) mpTail_cost
  · rintro t _ rfl
    refine ⟨⟨0, lk_set_self _ _ _⟩, BitVec.ofNat 64 0, ?_, ?_⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
    · simp only [BitVec.toNat_ofNat, Nat.zero_mod, Nat.zero_add]
      exact μ2Div_le L lo _
  · rintro t _ rfl
    refine ⟨⟨0, lk_set_self _ _ _⟩, BitVec.ofNat 64 0, ?_, ?_⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
    · simp only [BitVec.toNat_ofNat, Nat.zero_mod, Nat.zero_add]
      exact μ2Div_le L lo _

#eval ("mp2PriceFast", mp2PriceFast)
#print axioms mp2_cost_fast

end InitECandidate.Solver.Ssz.Mp2Fast
