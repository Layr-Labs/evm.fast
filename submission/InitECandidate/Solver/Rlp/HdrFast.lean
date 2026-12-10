import InitECandidate.Solver.Rlp.Itu
import InitECandidate.Solver.Rlp.Amort
import InitECandidate.Solver.Copy.Zero
import InitECandidate.Solver.MemSafe.Node.Ctors2
import InitECandidate.Solver.Spec.Mpt.Leaves.Compact

/-!
# Fast RLP header / unchecked-total / amortized `rlp_list_count` + `node_new_branch` / `compact_to_nibbles`

1. `hdr_callee_fast`: uses `ite_step_max` (mutually exclusive returning branches) on `rlp_item_header`,
   dropping it from `32` to `15` (`1 + brP`).
2. `itu_callee_fast`: uses `ite_step_max` on `rlp_item_total_unchecked`, dropping it from `22` to `11`.
3. `total_callee_fast` + `costP_while_pot_lin_aux` + `lc_step_lin`:
   - For lists (`h.2 ≠ 0`), `rlp_item_header` has header length `a ≥ 1` and `P` is a hit, so the payload
     hits `cnt (P + a) b ≤ g - 1` (`1 ≤ g`), eliminating the constant `2 * (Bh + Ba + 3)` term in `vbB`.
   - Linear potential loop rule for body cost `A * g + B0` gives `(A + B0 + 1) * M + B0 + 1` with
     `A + B0 + 1 = 63` (down from `375`, a **`5.95×` drop** on `rlp_list_count`).
4. `node_new_branch_fast`: uses `Copy.memzero_small` (`176 ≤ 4096`), dropping `node_new_branch` from
   `9.66 × 10^9` to `16,392`.
5. `compact_callee_hspan`: bounds `key_to_nibbles` / `compact_to_nibbles` under `n ≤ Hspan`, dropping
   `compact_to_nibbles` from `6.87 × 10^10` to `Hspan + Hspan / 4 + 7 ≈ 3.15 × 10^8`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp.HdrFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp

variable {σ : Type}

/-! ## 1. `ite_step_max`: mutually exclusive returning branch -/

theorem ite_step_max {c : ExpHOL 64} {a : ProgHOL 64} {Q : PanSemStateFiniteExact 64 σ → Prop} {Ba : Nat}
    (ha : endsRet a = true)
    (hc : Inv.CostP σ guestCtx (fun s => Q s ∧ ∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0) a Ba)
    {R : PanSemStateFiniteExact 64 σ → Prop} (hR : ∀ t, Q t → ev t c = some (.val (.word 0)) → R t)
    {k : ProgHOL 64} {Bk : Nat} (hk : Inv.CostP σ guestCtx R k Bk) :
    Inv.CostP σ guestCtx Q (.seq (.ite c a .skip) k) (max Ba Bk) := by
  intro s hs hQ hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c a .skip) k)]
  dsimp only
  cases hi : evaluateHOLFiniteState s (.ite c a .skip) with
  | mk r1 t1 =>
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)] at hi
    dsimp only at hi
    split at hi
    · rename_i w hce
      by_cases hw : w = 0
      · subst hw
        rw [if_pos rfl, evaluateHOLFiniteState_skip] at hi
        simp only [Prod.mk.injEq] at hi
        obtain ⟨rfl, rfl⟩ := hi
        dsimp only; intro hg
        have h2 := hk s hs (hR s hQ hce) hg
        omega
      · rw [if_neg hw] at hi
        cases r1 with
        | none =>
          intro _
          have hne := endsRet_sound a Q ha s hs hQ (by rw [hi]; trivial)
          rw [hi] at hne; exact absurd rfl hne
        | some r =>
          intro hg
          have h1 := hc s hs ⟨hQ, w, hce, hw⟩ (by rw [hi]; exact hg)
          rw [hi] at h1; dsimp only at h1 ⊢; omega
    · simp only [Prod.mk.injEq] at hi
      obtain ⟨rfl, rfl⟩ := hi; intro _; dsimp only; omega

/-! ## 2. `rlp_item_header` (`hdrPFast = 15`) and `rlp_item_total_unchecked` (`ituPFast = 11`) -/

private theorem cRlpFail0 : CalleeCost σ guestCtx (nm "rlp_fail") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl

private theorem cost_failIte (c : ExpHOL 64) (m : Nat) :
    Cost σ guestCtx (.ite c (.call (some (none, none)) (nm "rlp_fail") [cw m]) .skip) 1 :=
  (cost_ite (cost_call (Bh := 0) cRlpFail0 (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)

private theorem cost_ITE0 : Cost σ guestCtx ITE0 1 := cost_failIte _ _
private theorem cost_F3 : Cost σ guestCtx F3 1 := cost_failIte _ _
private theorem cost_F5 : Cost σ guestCtx F5 1 := cost_failIte _ _

private theorem cost_K3 : Cost σ guestCtx K3 2 :=
  (cost_seq (cost_failIte _ _) (cost_seq (cost_failIte _ _) (cost_return _))).mono (by omega)

private theorem cost_K5 : Cost σ guestCtx K5 2 :=
  (cost_seq (cost_failIte _ _) (cost_seq (cost_failIte _ _) (cost_return _))).mono (by omega)

private theorem cost_T2 : Cost σ guestCtx T2 2 :=
  (cost_dec (cost_seq (cost_failIte _ _)
    (cost_seq (cost_ite (cost_failIte _ _) cost_skip) (cost_return _)))).mono (by omega)

private theorem cost_T4 : Cost σ guestCtx T4 1 :=
  (cost_dec (cost_seq (cost_failIte _ _) (cost_return _))).mono (by omega)

abbrev hdrPFast : Nat := 1 + max 0 (max 2 (max brP (max 1 brP)))

theorem hdr_body_fast : Inv.CostP σ guestCtx (fun _ => True) hdrBody hdrPFast := by
  rw [eHBody]
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost cost_ITE0) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  obtain ⟨w, -, byte, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_loadByte_inv hv
  have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
    have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
  generalize BitVec.ofNat 64 byte.toNat = B at h256
  refine Inv.CostP.pre (P := HB B) ?_ (fun t _ ht => ht ▸ lk_set_self _ _ _)
  have hbv : ∀ t : PanSemStateFiniteExact 64 σ, HB B t → ev t cb = some (.val (.word B)) := fun _ h => h
  rw [eI1]
  refine ite_step_max (R := fun t => HB B t ∧ 128 ≤ B.toNat) (by decide_cbv)
    (Inv.costP_of_cost (cost_return _)) ?_ ?_
  · intro t hb h0
    have := cmp_val (hbv t hb) (ev_cw t 128) h0
    refine ⟨hb, ?_⟩
    by_contra hc
    have : wordCmpHOL .lower B (BitVec.ofNat 64 128) = true := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def, BitVec.toNat_ofNat]; omega
    simp [this] at *
  rw [eI2]
  refine ite_step_max (R := fun t => HB B t ∧ 183 < B.toNat) (by decide_cbv)
    (Inv.costP_of_cost cost_T2) ?_ ?_
  · intro t ⟨hb, _⟩ h0
    exact ⟨hb, cmp_gt_of (by decide) hb h0⟩
  rw [eI3]
  refine ite_step_max (R := fun t => HB B t ∧ 191 < B.toNat) (by decide_cbv) ?_ ?_ ?_
  · rw [eBR3]
    intro t ht ⟨⟨hb, h183⟩, w, hw, hw0⟩
    have h191 := cmp_le_of (by decide) hb hw hw0
    exact br_cost cost_F3 cost_K3 (by decide_cbv) (B := B)
      (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb
  · intro t ⟨hb, _⟩ h0
    exact ⟨hb, cmp_gt_of (by decide) hb h0⟩
  rw [eI4]
  refine ite_step_max (R := fun t => HB B t ∧ 247 < B.toNat) (by decide_cbv)
    (Inv.costP_of_cost cost_T4) ?_ ?_
  · intro t ⟨hb, _⟩ h0
    exact ⟨hb, cmp_gt_of (by decide) hb h0⟩
  rw [eBR5]
  intro t ht ⟨hb, h247⟩
  exact br_cost cost_F5 cost_K5 (by decide_cbv) (B := B)
    (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb

theorem hdr_callee_fast : CalleeCost σ guestCtx (nm "rlp_item_header") hdrPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two InitECandidate.Solver.Spec.code_rlp_item_header (by decide) hl
  rw [eHdr]
  exact Inv.cost_of_costP_true hdr_body_fast

abbrev ituPFast : Nat := max 0 (max 0 (max brIP (max 0 brIP)))

theorem itu_body_fast : Inv.CostP σ guestCtx (fun _ => True) ituB ituPFast := by
  rw [eIB]
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  obtain ⟨w, -, byte, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_loadByte_inv hv
  have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
    have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
  generalize BitVec.ofNat 64 byte.toNat = B at h256
  refine Inv.CostP.pre (P := HB B) ?_ (fun t _ ht => ht ▸ lk_set_self _ _ _)
  refine ite_step_max (R := HB B) (by decide_cbv) (Inv.costP_of_cost (cost_return _)) (fun _ hb _ => hb) ?_
  refine ite_step_max (R := fun t => HB B t ∧ 183 < B.toNat) (by decide_cbv) (Inv.costP_of_cost (cost_return _))
    (fun t hb h0 => ⟨hb, cmp_gt_of (by decide) hb h0⟩) ?_
  refine ite_step_max (R := fun t => HB B t ∧ 191 < B.toNat) (by decide_cbv) ?_
    (fun t ⟨hb, _⟩ h0 => ⟨hb, cmp_gt_of (by decide) hb h0⟩) ?_
  · intro t ht ⟨⟨hb, h183⟩, w, hw, hw0⟩
    have h191 := cmp_le_of (by decide) hb hw hw0
    exact brI_cost (k := 183) (x := nm "ll") (n := nm "n") (by decide) (by decide) (B := B)
      (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb
  refine ite_step_max (R := fun t => HB B t ∧ 247 < B.toNat) (by decide_cbv) (Inv.costP_of_cost (cost_return _))
    (fun t ⟨hb, _⟩ h0 => ⟨hb, cmp_gt_of (by decide) hb h0⟩) ?_
  intro t ht ⟨hb, h247⟩
  exact brI_cost (k := 247) (x := nm "ll2") (n := nm "n2") (by decide) (by decide) (B := B)
    (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb

theorem itu_callee_fast : CalleeCost σ guestCtx (nm "rlp_item_total_unchecked") ituPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_one InitECandidate.Solver.Spec.Mpt.Leaves.code_rlp_item_total_unchecked hl
  rw [eItu]
  exact Inv.cost_of_costP_true itu_body_fast

/-! ## 3. Tight `rlp_item_total` (`a ≥ 1` on lists) + Linear potential loop rule -/

private def HdrListPos (v : ValueHOL 64) : Prop :=
  ∀ a b c : BitVec 64, v = .rStruct [.val (.word a), .val (.word b), .val (.word c)] →
    c ≠ 0 → 1 ≤ a.toNat

private theorem hoare_failIte_noRet {X : Ctx 64} (hC : X.code.lookup = guestCode)
    {P : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {m : Nat} :
    Hoare σ X P (.ite c (.call (some (none, none)) (nm "rlp_fail") [cw m]) .skip)
      (fun r t => (r = none → P t) ∧ ∀ v, r ≠ some (.returned v)) :=
  hoare_ite
    (hoare_callD (funSpec_of_funRet (funRet_rlp_fail hC))
      fun _ _ _ _ _ _ v _ hR _ => (hR v rfl).elim)
    (hoare_skip fun _ _ h => ⟨fun _ => h.1, fun _ h' => by cases h'⟩)

private theorem hoare_guard_hdr {X : Ctx 64} (hC : X.code.lookup = guestCode)
    {P : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {m : Nat} {k : ProgHOL 64}
    (hk : Hoare σ X P k (fun r _ => ∀ v, r = some (.returned v) → HdrListPos v)) :
    Hoare σ X P (.seq (.ite c (.call (some (none, none)) (nm "rlp_fail") [cw m]) .skip) k)
      (fun r _ => ∀ v, r = some (.returned v) → HdrListPos v) :=
  hoare_seq (hoare_failIte_noRet hC) (fun _ _ _ _ _ ⟨_, hnr⟩ v hv => absurd hv (hnr v))
    (hoare_pre hk fun _ _ h => h.1 rfl)

/-- Every list returned by `rlp_item_header` (`c ≠ 0`) has header length `a ≥ 1`. -/
theorem hdr_list_hdrLen {X : Ctx 64} (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "rlp_item_header") (fun _ _ r _ => ∀ v, r = .returned v → HdrListPos v) := by
  refine funSpec_of_hoare (R := fun _ _ v _ => HdrListPos v) ?_
  intro vs body callee rs hl s0 _ _
  rw [hC] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two InitECandidate.Solver.Spec.code_rlp_item_header (by decide) hl
  rw [eHdr, eHBody]
  unfold ITE0 hdrBody
  refine hoare_guard_hdr hC ?_
  refine hoare_dec fun s _ _ v hv _ => ?_
  obtain ⟨_, -, byte, -, rfl⟩ := Inv.ev_loadByte_inv hv
  have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
    have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
  generalize BitVec.ofNat 64 byte.toNat = B at h256
  refine hoare_pre (P := HB B) ?_ (fun t _ ht => ht ▸ lk_set_self _ _ _)
  -- I1: returns `<0, 1, 0>`
  rw [eI1]
  refine hoare_seq (R := fun r t => (r = none → HB B t) ∧ ∀ v, r = some (.returned v) → HdrListPos v) ?_
    (fun _ _ _ _ _ h => h.2) (hoare_pre ?_ fun _ _ h => h.1 rfl)
  · refine hoare_ite (hoare_return fun _ _ _ v' hv' => ⟨(fun h => by cases h), ?_⟩)
      (hoare_skip fun _ _ h => ⟨fun _ => h.1, fun _ hw => by cases hw⟩)
    intro w hw a b c hst hc0
    rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 1) (evs_cons (ev_cw _ 0) evs_nil)))] at hv'
    cases hv'; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hw; subst hw
    simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hst
    exact absurd hst.2.2.symm hc0
  -- I2: returns `<1, n, 0>`
  rw [eI2]
  refine hoare_seq (R := fun r t => (r = none → HB B t) ∧ ∀ v, r = some (.returned v) → HdrListPos v) ?_
    (fun _ _ _ _ _ h => h.2) (hoare_pre ?_ fun _ _ h => h.1 rfl)
  · refine hoare_ite ?_ (hoare_skip fun _ _ h => ⟨fun _ => h.1, fun _ hw => by cases hw⟩)
    unfold T2 thn I2 hdrBody
    refine hoare_dec fun _ _ _ _ _ _ => hoare_seq (hoare_failIte_noRet hC)
      (fun _ _ _ hr _ h => ⟨(fun hr0 => absurd hr0 hr), fun v hv => absurd hv (h.2 v)⟩) ?_
    refine hoare_seq (R := fun r _ => ∀ v, r ≠ some (.returned v))
      (hoare_ite (hoare_post (hoare_failIte_noRet hC) fun _ _ _ _ h => h.2)
        (hoare_skip fun _ _ _ _ hw => by cases hw))
      (fun _ _ _ hr _ h => ⟨(fun hr0 => absurd hr0 hr), fun v hv => absurd hv (h v)⟩) ?_
    refine hoare_return fun _ _ _ v' hv' => ⟨(fun h => by cases h), fun w hw a b c hst hc0 => ?_⟩
    obtain ⟨vs', rfl, hvs'⟩ := ev_rstruct_inv hv'
    obtain ⟨v0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨v1, r1, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨v2, r2, rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3; rw [ev_cw] at h2'; cases h2'
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hw; subst hw
    simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hst
    exact absurd hst.2.2.symm hc0
  -- I3: returns `<1 + ll, n, 0>`
  rw [eI3]
  refine hoare_seq (R := fun r t => (r = none → HB B t) ∧ ∀ v, r = some (.returned v) → HdrListPos v) ?_
    (fun _ _ _ _ _ h => h.2) (hoare_pre ?_ fun _ _ h => h.1 rfl)
  · refine hoare_ite ?_ (hoare_skip fun _ _ h => ⟨fun _ => h.1, fun _ hw => by cases hw⟩)
    rw [eBR3]; unfold brOf F3 K3 fst kk bdy BR3 thn I3 hdrBody
    refine hoare_dec fun _ _ _ _ _ _ => hoare_seq (hoare_failIte_noRet hC)
      (fun _ _ _ hr _ h => ⟨(fun hr0 => absurd hr0 hr), fun v hv => absurd hv (h.2 v)⟩) ?_
    refine hoare_decCall (funRet_true _) fun _ _ _ _ _ _ _ _ => ?_
    refine hoare_seq (hoare_failIte_noRet hC)
      (fun _ _ _ hr _ h => ⟨(fun hr0 => absurd hr0 hr), fun v hv => absurd hv (h.2 v)⟩) ?_
    refine hoare_seq (hoare_failIte_noRet hC)
      (fun _ _ _ hr _ h => ⟨(fun hr0 => absurd hr0 hr), fun v hv => absurd hv (h.2 v)⟩) ?_
    refine hoare_return fun _ _ _ v' hv' => ⟨(fun h => by cases h), fun w hw a b c hst hc0 => ?_⟩
    obtain ⟨vs', rfl, hvs'⟩ := ev_rstruct_inv hv'
    obtain ⟨v0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨v1, r1, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨v2, r2, rfl, h2', h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3; rw [ev_cw] at h2'; cases h2'
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hw; subst hw
    simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hst
    exact absurd hst.2.2.symm hc0
  -- I4: returns `<1, n, 1>` (here `a = 1 ≥ 1`!), else `B > 247`
  rw [eI4]
  refine hoare_seq (R := fun r t => (r = none → HB B t ∧ 247 < B.toNat) ∧ ∀ v, r = some (.returned v) → HdrListPos v) ?_
    (fun _ _ _ _ _ h => h.2) (hoare_pre ?_ fun _ _ h => h.1 rfl)
  · refine hoare_ite ?_ (hoare_skip fun t _ ⟨hb, h0⟩ => ⟨fun _ => ⟨hb, cmp_gt_of (by decide) hb h0⟩, fun _ hw => by cases hw⟩)
    unfold T4 thn I4 hdrBody
    refine hoare_dec fun _ _ _ _ _ _ => hoare_seq (hoare_failIte_noRet hC)
      (fun _ _ _ hr _ h => ⟨(fun hr0 => absurd hr0 hr), fun v hv => absurd hv (h.2 v)⟩) ?_
    refine hoare_return fun _ _ _ v' hv' => ⟨(fun h => by cases h), fun w hw a b c hst _ => ?_⟩
    obtain ⟨vs', rfl, hvs'⟩ := ev_rstruct_inv hv'
    obtain ⟨v0, r0, rfl, h0', h1⟩ := evs_cons_inv hvs'
    rw [ev_cw] at h0'; cases h0'
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hw; subst hw
    simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hst
    rw [← hst.1]; decide
  -- BR5: `ll = B - 247 ∈ [1, 8]`, returns `<1 + ll, n, 1>`, so `a = 1 + ll ∈ [2, 9]`, `1 ≤ a.toNat`!
  rw [eBR5]; unfold brOf F5 K5 fst kk bdy BR5 hdrBody
  dsimp only
  refine hoare_dec fun s _ ⟨hb, h247⟩ vll hvll _ => ?_
  have hbe : ev s cb = some (.val (.word B)) := hb
  rw [ev_sub2 hbe (ev_cw s 247)] at hvll; cases hvll
  set Ll := B - BitVec.ofNat 64 247
  have hLl : 1 ≤ Ll.toNat ∧ Ll.toNat ≤ 8 := by
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
  refine hoare_pre (P := fun t => t.locals.lookup (nm "ll") = some (.val (.word Ll))) ?_
    (fun _ _ h => h ▸ lk_set_self _ _ _)
  refine hoare_guard_hdr hC ?_
  refine hoare_decCall (funRet_true _) fun t _ hll _ _ _ v _ => ?_
  refine hoare_pre (P := fun u => u.locals.lookup (nm "ll") = some (.val (.word Ll))) ?_
    (fun u _ hu => by rw [hu, lookup_update_ne _ _ (by decide)]; exact hll)
  refine hoare_guard_hdr hC ?_
  refine hoare_guard_hdr hC ?_
  refine hoare_return fun u _ hu v' hv' => ?_
  intro w hw a b c hst _
  obtain ⟨vs', rfl, hvs'⟩ := ev_rstruct_inv hv'
  obtain ⟨v0, r0, rfl, h0', -⟩ := evs_cons_inv hvs'
  rw [ev_add2 (ev_cw _ 1) (show ev u (.var .local (nm "ll")) = some (.val (.word Ll)) from hu)] at h0'; cases h0'
  simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hw; subst hw
  simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hst
  rw [← hst.1, BitVec.toNat_add, BitVec.toNat_ofNat]; omega

abbrev totLinA (Bh Ba : Nat) : Nat := 2 * (Bh + Ba + 3)
abbrev totLinB0 (Bh Bm Br : Nat) : Nat := Bh + Bm + 2 * Br + 6

/-- Tight `rlp_item_total(P, L)` cost: `2*(Bh+Ba+3) * g + (Bh + Bm + 2*Br + 6)` where
`g = cnt P (min T L)`. On lists (`h.2 ≠ 0`), `a ≥ 1` and `Hit P` ensure `cnt (P + a) b ≤ g - 1`
and `g ≥ 1`, cancelling the `+ 2*(Bh+Ba+3)` constant in `vbB`. -/
theorem total_callee_fast {X : Ctx 64} (hC : X.code.lookup = guestCode)
    {Bh Ba Bm Br : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hm : CalleeCost σ X (nm "scratch_mark") Bm)
    (hr : CalleeCost σ X (nm "scratch_release") Br) (P L : BitVec 64) (T : Nat) :
    Inv.CalleeCostP σ X (nm "rlp_item_total")
      (fun vs s => vs = [.val (.word P), .val (.word L)] ∧
        (Mpt.Leaves.itot s.memory s.be P).toNat = T)
      (totLinA Bh Ba * cnt X.memaddrs P (min T L.toNat) + totLinB0 Bh Bm Br) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_item_total (by decide) hl
  unfold totalBody
  refine (FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost hh) (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (Mpt.Leaves.funSpec_rlp_item_header_tot hC)
      (FunSpec.and (hdr_hit hC) (hdr_list_hdrLen hC)))
    (Bk := max (1 + (totLinA Bh Ba * cnt X.memaddrs P (min T L.toNat) + (Bm + 2 * Br + 4)) + 0) 0 + 0) ?_).mono ?_
  · intro s _ ⟨hloc, hvs, hT⟩ vs' hvs' callee v st hR _ _
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    have hp : ev s (lv (nm "p")) = some (.val (.word P)) := by rw [ev_lv, hloc]; exact hA
    have hl' : ev s (lv (nm "len")) = some (.val (.word L)) := by rw [ev_lv, hloc]; exact hB
    have hvs'' : vs' = [.val (.word P), .val (.word L)] := by
      obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs'
      obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
      rw [evs_nil] at h2'; cases h2'
      rw [hp] at e1; rw [hl'] at e2; cases e1; cases e2; rfl
    obtain ⟨a, b, c, rfl, hab, -, hle⟩ := hR.1 v rfl P L hvs''
    have hhit : Hit X.memaddrs P := hR.2.1 _ rfl P L hvs''
    have hpos : c ≠ 0 → 1 ≤ a.toNat := hR.2.2 _ rfl a b c rfl
    have hT' : a.toNat + b.toNat = T := by
      rw [← hT]
      have : (callEntryStateHOLFinite s callee).memory = s.memory := rfl
      have hbe : (callEntryStateHOLFinite s callee).be = s.be := rfl
      rw [this, hbe] at hab
      rw [← hab, BitVec.toNat_add, Nat.mod_eq_of_lt (by have := L.isLt; omega)]
    have hmin : min T L.toNat = T := Nat.min_eq_left (by omega)
    refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    -- Inside `if h.2 != 0`: we know `c ≠ 0`!
    intro u hu ⟨hu1, hc⟩
    subst hu1
    have hh' : ev (setVarHOLFinite (nm "h") (.rStruct [.val (.word a), .val (.word b), .val (.word c)])
        { st with locals := s.locals }) (lv (nm "h")) =
        some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    have hc0 : c ≠ 0 := by
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_rfield hh'] at hx; rw [ev_cw] at hy; cases hx; cases hy
      intro hcz; subst hcz; simp [wordCmpHOL] at hxy
    have ha1 : 1 ≤ a.toNat := hpos hc0
    have hcnt1 : cnt X.memaddrs (P + a) b.toNat + 1 ≤ cnt X.memaddrs P (min T L.toNat) := by
      rw [hmin, ← hT', cnt_add,
        show P + BitVec.ofNat 64 a.toNat = P + a by rw [BitVec.ofNat_toNat, BitVec.setWidth_eq]]
      have ea : a.toNat = 1 + (a.toNat - 1) := by omega
      rw [ea, cnt_add, cnt_one _ _ hhit]; omega
    refine (Inv.costP_callD (rvi_callee hC hh ha hm hr (P + a) b) ?_).mono ?_ _ hu rfl
    · intro u1 _ hu1 vs1 hvs1 _
      subst hu1
      have hp2 : ev (setVarHOLFinite (nm "h") (.rStruct [.val (.word a), .val (.word b), .val (.word c)])
          { st with locals := s.locals }) (lv (nm "p")) = some (.val (.word P)) := by
        rw [ev_lv, lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hA
      obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs1
      obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
      rw [evs_nil] at h2'; cases h2'
      rw [ev_add2 hp2 (by rw [ev_rfield hh']; rfl)] at e1
      rw [ev_rfield hh'] at e2
      cases e1; cases e2; rfl
    · unfold rviB vbB totLinA
      have h2 := Nat.mul_le_mul_right (Bh + Ba + 3)
        (show 2 * cnt X.memaddrs (P + a) b.toNat + 2 ≤ 2 * cnt X.memaddrs P (min T L.toNat) by omega)
      have e : 2 * cnt X.memaddrs P (min T L.toNat) * (Bh + Ba + 3) =
          2 * (Bh + Ba + 3) * cnt X.memaddrs P (min T L.toNat) := by ring
      omega
  · unfold totLinA totLinB0; omega

theorem costP_while_pot_lin_aux {X : Ctx 64} {I : PanSemStateFiniteExact 64 σ → Prop}
    {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ : PanSemStateFiniteExact 64 σ → Nat) (A B0 : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hstep : ∀ s, InCtx s X → I s → CondTrue s c → ∃ g, g ≤ Φ s ∧
      Inv.CostP σ X (fun t => t = s) body (A * g + B0) ∧
      Hoare σ X (fun t => t = s) body (fun r t => r = none ∨ r = some .continue →
        I t ∧ 1 ≤ g ∧ Φ t + g ≤ Φ s)) :
    ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s → Φ s < n →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + ((A + B0 + 1) * Φ s + B0 + 1) := by
  intro n
  induction n with
  | zero => intro s _ _ h; omega
  | succ n ih =>
    intro s hs hi hΦ hto
    revert hto
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        have hcond : CondTrue s c := ⟨w, hw, hne⟩
        split
        · intro hto; exact absurd rfl hto.1
        · rename_i hclock
          have hdecs : InCtx (decClockHOLFinite s) X := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
            simp [decClockHOLFinite]; omega
          obtain ⟨g, hgΦ, hcost, hhoare⟩ := hstep (decClockHOLFinite s) hdecs (hclk s hi)
            (Inv.condTrue_decClock.mpr hcond)
          rw [hΦclk] at hgΦ hhoare
          have hctx := inCtx_eval hdecs body
          have hab : A * g + B0 ≤ (A + B0 + 1) * Φ s + B0 := by
            have h0 := Nat.mul_le_mul_left A hgΦ
            have e : (A + B0 + 1) * Φ s = A * Φ s + (B0 + 1) * Φ s := by ring
            omega
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []
            intro hto
            have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
            have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
            rw [ho] at hp
            obtain ⟨hI', hg1, hle⟩ := hp (Or.inl rfl)
            have r1 := ih _ hctx hI' (by omega) hto
            have : A * g + B0 + (A + B0 + 1) * Φ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 + 1 ≤
                (A + B0 + 1) * Φ s := by
              have h1 := Nat.mul_le_mul_left (A + B0 + 1) hle
              rw [Nat.mul_add] at h1
              have h2 : (A + B0 + 1) * g = A * g + (B0 + 1) * g := by ring
              have h3 := Nat.mul_le_mul_left (B0 + 1) hg1
              omega
            omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []
              intro hto
              have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
              have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
              rw [ho] at hp
              obtain ⟨hI', hg1, hle⟩ := hp (Or.inr rfl)
              have r1 := ih _ hctx hI' (by omega) hto
              have : A * g + B0 + (A + B0 + 1) * Φ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 + 1 ≤
                  (A + B0 + 1) * Φ s := by
                have h1 := Nat.mul_le_mul_left (A + B0 + 1) hle
                rw [Nat.mul_add] at h1
                have h2 : (A + B0 + 1) * g = A * g + (B0 + 1) * g := by ring
                have h3 := Nat.mul_le_mul_left (B0 + 1) hg1
                omega
              omega
            | «break» =>
              simp only []; intro _
              have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
              omega
            | _ =>
              simp only []; intro hto
              have b1 := hcost _ hdecs rfl (by rw [ho]; exact hto)
              omega
      · intro _; (try dsimp only); omega
    · intro _; (try dsimp only); omega

abbrev lcA (Bh Ba : Nat) : Nat := totLinA Bh Ba
abbrev lcB0 (Bh Bm Br : Nat) : Nat := 1 + totLinB0 Bh Bm Br

theorem lc_step_lin {X : Ctx 64} (hC : X.code.lookup = guestCode)
    {Bh Ba Bm Br : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hm : CalleeCost σ X (nm "scratch_mark") Bm)
    (hr : CalleeCost σ X (nm "scratch_release") Br) :
    ∀ s, InCtx s X → LcI s → CondTrue s countCond → ∃ g, g ≤ lcPhi X.memaddrs s ∧
      Inv.CostP σ X (fun t => t = s) countLoopBody (lcA Bh Ba * g + lcB0 Bh Bm Br) ∧
      Hoare σ X (fun t => t = s) countLoopBody (fun r t => r = none ∨ r = some .continue →
        LcI t ∧ 1 ≤ g ∧ lcPhi X.memaddrs t + g ≤ lcPhi X.memaddrs s) := by
  intro s _ ⟨⟨O, ho, hOL⟩, C, hc⟩ hcond
  obtain ⟨w, hw, hw0⟩ := hcond
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  rw [ev_lw ho] at hx; cases hx
  have hly : s.locals.lookup (nm "len") = some (.val (.word y)) := hy
  have hwl : wl s (nm "len") = y := wl_of hly
  have hOy : O.toNat < y.toNat := by
    simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy; exact hxy
  set P := wl s (nm "p") with hP
  set L' := y - O with hL'
  have hL'n : L'.toNat = y.toNat - O.toNat := by
    rw [hL', BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; omega)]
  set T := (Mpt.Leaves.itot s.memory s.be (P + O)).toNat with hT
  have hΦs : lcPhi X.memaddrs s = cnt X.memaddrs (P + O) L'.toNat := by
    unfold lcPhi; rw [wl_of ho, hwl, hL'n]
  refine ⟨cnt X.memaddrs (P + O) (min T L'.toNat), ?_, ?_, ?_⟩
  · rw [hΦs]; exact cnt_mono_n _ _ (Nat.min_le_right _ _)
  · refine Inv.CostP.mono (FourthConditionalCallCost.costP_decCall
      (Bk := 0 + 0) (total_callee_fast hC hh ha hm hr (P + O) L' T) ?_ (funSpec_true _) ?_) ?_
    · intro t _ ht vs hvs _
      cases ht
      obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
      obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
      rw [evs_nil] at h2'; cases h2'
      obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
      rw [ev_lw ho] at hb1; cases hb1
      have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
      have : P = a1 := by rw [hP, wl_of hp]
      subst this
      rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2
      exact ⟨rfl, rfl⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
    · unfold lcA lcB0; omega
  · refine hoare_decCallS (total_ret hC) ?_
    intro t _ ht vs hvs callee v st hR _ _
    cases ht
    obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
    rw [evs_nil] at h2'; cases h2'
    obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
    rw [ev_lw ho] at hb1; cases hb1
    have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
    have hPa : P = a1 := by rw [hP, wl_of hp]
    subst hPa
    rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2
    obtain ⟨T', rfl, hT', hT1, hTL, hhit⟩ := hR _ rfl (P + O) L' rfl
    have hTT : T'.toNat = T := by rw [hT, hT']; rfl
    have hmin : min T L'.toNat = T := Nat.min_eq_left (by omega)
    let s1 := setVarHOLFinite (nm "total") (.val (.word T')) { st with locals := s.locals }
    have k1 : ∀ x, x ≠ nm "total" → s1.locals.lookup x = s.locals.lookup x := fun x hx =>
      (lk_set_ne _ _ (Ne.symm hx)).trans rfl
    refine hoare_seq (R := fun r u => r = none ∧ u = setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun u _ hu v' hv' _ => ⟨rfl, ?_⟩
      subst hu
      have ho1 : s1.locals.lookup (nm "off") = some (.val (.word O)) := (k1 _ (by decide)).trans ho
      have ht1 : s1.locals.lookup (nm "total") = some (.val (.word T')) := lk_set_self _ _ _
      rw [ev_add2 (ev_lw ho1) (ev_lw ht1)] at hv'; cases hv'; rfl
    · refine hoare_assign fun u _ ⟨_, hu⟩ v' hv' _ => ?_
      subst hu
      intro _
      set u := setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1 with hu
      have hcu : u.locals.lookup (nm "count") = some (.val (.word C)) := by
        rw [hu, lk_set_ne _ _ (by decide)]; exact (k1 _ (by decide)).trans hc
      rw [ev_add2 (ev_lw hcu) (ev_cw _ 1)] at hv'; cases hv'
      set w := setVarHOLFinite (nm "count") (.val (.word (C + BitVec.ofNat 64 1))) u with hw'
      have hOT : (O + T').toNat = O.toNat + T := by
        rw [BitVec.toNat_add, hTT, Nat.mod_eq_of_lt (by have := y.isLt; omega)]
      have lw : ∀ x, x ≠ nm "count" → x ≠ nm "off" → x ≠ nm "total" →
          (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup x = s.locals.lookup x := by
        intro x h1 h2 h3
        rw [lookup_resVarEq_ne _ _ (Ne.symm h3), hw', lk_set_ne _ _ (Ne.symm h1), hu, lk_set_ne _ _ (Ne.symm h2)]
        exact k1 x h3
      have woff : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "off") =
          some (.val (.word (O + T'))) := by
        rw [lookup_resVarEq_ne _ _ (by decide), hw', lk_set_ne _ _ (by decide), hu]; exact lk_set_self _ _ _
      have wcnt : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "count") =
          some (.val (.word (C + BitVec.ofNat 64 1))) := by
        rw [lookup_resVarEq_ne _ _ (by decide), hw']; exact lk_set_self _ _ _
      have wlen := lw (nm "len") (by decide) (by decide) (by decide)
      have wp := lw (nm "p") (by decide) (by decide) (by decide)
      refine ⟨⟨⟨O + T', woff, ?_⟩, _, wcnt⟩, ?_, ?_⟩
      · unfold wl; rw [wlen, hly]; simp only; omega
      · rw [hmin]
        have e : T = 1 + (T - 1) := by omega
        rw [e, cnt_add, cnt_one _ _ hhit]; omega
      · have hΦt : lcPhi X.memaddrs { w with locals := w.locals.resVarEq (nm "total", s.locals.lookup (nm "total")) } =
            cnt X.memaddrs (P + (O + T')) (y.toNat - (O + T').toNat) := by
          unfold lcPhi
          rw [wl_of (wp.trans hp), wl_of woff, wl_of (wlen.trans hly)]
        rw [hΦt, hΦs, hmin]
        have e : L'.toNat = T + (L'.toNat - T) := by omega
        conv => rhs; rw [e, cnt_add]
        have e2 : P + (O + T') = P + O + BitVec.ofNat 64 T := by
          rw [← hTT, BitVec.ofNat_toNat, BitVec.setWidth_eq, BitVec.add_assoc]
        rw [e2, hOT, show y.toNat - (O.toNat + T) = L'.toNat - T by omega]
        omega

/-! ## 4. `node_new_branch` via `Copy.memzero_small` (`16,392` instead of `9.66 × 10^9`) -/

abbrev bNodeBrFast : Nat := 1 + 2 + ((1 + InitECandidate.Solver.Copy.smallCopy + 0) + (0 + 0))

theorem node_new_branch_fast : CalleeCost σ guestCtx (nm "node_new_branch") bNodeBrFast := by
  intro vs body callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, InitECandidate.Solver.MemSafe.Node.code_node_new_branch] at hc
  have hbody : body = InitECandidate.Solver.MemSafe.Node.brBody :=
    (congrArg (fun r => r.2.1) (Option.some.inj hc)).symm
  rw [hbody]
  apply Inv.cost_of_costP_true
  unfold InitECandidate.Solver.MemSafe.Node.brBody InitECandidate.Solver.MemSafe.Node.storeSeqR
    InitECandidate.Solver.MemSafe.Node.brStores bNodeBrFast
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost hAlloc) (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro _ _ _ _ _ _ _ _ _ _ _
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_callD (InitECandidate.Solver.Copy.memzero_small guestCtx_code) ?_)
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  intro t _ _ vs' hvs' _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
  rw [ev_cw] at e1; cases e1
  exact ⟨BitVec.ofNat 64 176, rfl, by decide⟩

/-! ## 5. `key_to_nibbles` and `compact_to_nibbles` under `n ≤ Hspan` -/

private def Hspan : Nat := InitECandidate.Solver.MemSafe.heapEnd - InitECandidate.Solver.MemSafe.heapBase

private theorem nb_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64}
    (hb : InitECandidate.Solver.Copy.NoBrk (σ := σ) b) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.dec x sh e b) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · simp
  · split
    · exact hb _
    · simp

private theorem k2nLoop1_cost :
    Cost σ guestCtx
      (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b0") 0
        (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b1") 1
          (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b2") 2
            (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b3") 3
              (InitECandidate.Solver.MemSafe.Helpers.incI InitECandidate.Solver.MemSafe.Helpers.iN 4))))) 0 := by
  unfold InitECandidate.Solver.MemSafe.Helpers.nibPair InitECandidate.Solver.MemSafe.Helpers.incI
  refine Cost.mono (cost_dec (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
    (cost_dec (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
      (cost_dec (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
        (cost_dec (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
          (cost_assign _ _ _))))))))))))) (by omega)

private theorem k2nLoop2_cost :
    Cost σ guestCtx
      (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b") 0
        (InitECandidate.Solver.MemSafe.Helpers.incI InitECandidate.Solver.MemSafe.Helpers.iN 1)) 0 := by
  unfold InitECandidate.Solver.MemSafe.Helpers.nibPair InitECandidate.Solver.MemSafe.Helpers.incI
  refine Cost.mono (cost_dec (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
    (cost_assign _ _ _)))) (by omega)

private theorem k2nLoop1_nb :
    InitECandidate.Solver.Copy.NoBrk (σ := σ)
      (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b0") 0
        (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b1") 1
          (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b2") 2
            (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b3") 3
              (InitECandidate.Solver.MemSafe.Helpers.incI InitECandidate.Solver.MemSafe.Helpers.iN 4))))) := by
  unfold InitECandidate.Solver.MemSafe.Helpers.nibPair InitECandidate.Solver.MemSafe.Helpers.incI
  open InitECandidate.Solver.Copy in
  exact nb_dec (nb_seq (nb_storeByte _ _) (nb_seq (nb_storeByte _ _)
    (nb_dec (nb_seq (nb_storeByte _ _) (nb_seq (nb_storeByte _ _)
      (nb_dec (nb_seq (nb_storeByte _ _) (nb_seq (nb_storeByte _ _)
        (nb_dec (nb_seq (nb_storeByte _ _) (nb_seq (nb_storeByte _ _)
          (nb_assign _ _))))))))))))

private theorem k2nLoop1_steps :
    Steps σ InitECandidate.Solver.MemSafe.Helpers.iN (· + BitVec.ofNat 64 4)
      (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b0") 0
        (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b1") 1
          (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b2") 2
            (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b3") 3
              (InitECandidate.Solver.MemSafe.Helpers.incI InitECandidate.Solver.MemSafe.Helpers.iN 4))))) := by
  unfold InitECandidate.Solver.MemSafe.Helpers.nibPair InitECandidate.Solver.MemSafe.Helpers.incI
  refine steps_dec (by decide) (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
    (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
      (steps_dec (by decide) (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
        (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
          (steps_dec (by decide) (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
            (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
              (steps_dec (by decide) (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
                (steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
                  (InitECandidate.Solver.Copy.steps_add_k _ 4))))))))))))

def K2nPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ Hspan

abbrev bK2nHspan : Nat := (Hspan / 4 + 1) * (0 + 1) + ((Hspan + 1) * (0 + 1) + 0)

theorem k2n_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "key_to_nibbles") K2nPre bK2nHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    lookupCode_three InitECandidate.Solver.MemSafe.Helpers.code_key_to_nibbles (by decide) (by decide) (by decide) hl
  refine Inv.CostP.pre (P := fun s => ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧
      N.toNat ≤ Hspan) ?_ ?_
  swap
  · rintro s _ ⟨hloc, N, hN, hNH⟩
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
    subst hN
    exact ⟨N, by rw [hloc]; exact hB, hNH⟩
  refine Inv.costP_exists fun N => ?_
  unfold InitECandidate.Solver.MemSafe.Helpers.k2nBody bK2nHspan
  refine Inv.costP_dec fun s _ ⟨hn, hNH⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  let Inv1 : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup (nm "n") = some (.val (.word N)) ∧
    ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ N.toNat
  let mu1 : PanSemStateFiniteExact 64 σ → Nat := fun t =>
    match t.locals.lookup (nm "i") with
    | some (.val (.word w)) => (N.toNat - w.toNat) / 4
    | _ => 0
  let B1 := InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b0") 0
    (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b1") 1
      (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b2") 2
        (InitECandidate.Solver.MemSafe.Helpers.nibPair (nm "b3") 3
          (InitECandidate.Solver.MemSafe.Helpers.incI InitECandidate.Solver.MemSafe.Helpers.iN 4))))
  have hStep1 : ∀ t : PanSemStateFiniteExact 64 σ, Inv1 t →
      CondTrue t (InitECandidate.Solver.MemSafe.Helpers.geK
        InitECandidate.Solver.MemSafe.Helpers.nN InitECandidate.Solver.MemSafe.Helpers.iN 4) →
      ((evaluateHOLFiniteState t B1).1 = none ∨ (evaluateHOLFiniteState t B1).1 = some .continue) →
      Inv1 (evaluateHOLFiniteState t B1).2 ∧ mu1 (evaluateHOLFiniteState t B1).2 < mu1 t := by
    intro t ⟨htn, w, hti, hle⟩ hc hr
    obtain ⟨cv, hcv, hne⟩ := hc
    change ev t _ = _ at hcv
    unfold InitECandidate.Solver.MemSafe.Helpers.geK InitECandidate.Solver.MemSafe.Helpers.nN
      InitECandidate.Solver.MemSafe.Helpers.iN at hcv
    have hadd : ev t (.op .add [lv (nm "i"), cw 4]) = some (.val (.word (w + BitVec.ofNat 64 4))) :=
      ev_add2 (by rw [ev_lv]; exact hti) (ev_cw t 4)
    have hcmp := ev_cmp (o := .notLower) (by rw [ev_lv]; exact htn) hadd
    rw [hcmp] at hcv
    have hnl : wordCmpHOL .notLower N (w + BitVec.ofNat 64 4) = true := by
      by_contra hf
      simp only [Bool.not_eq_true] at hf
      rw [hf] at hcv
      simp only [Bool.false_eq_true, ↓reduceIte, Option.some.injEq, ValueHOL.val.injEq,
        HolWordLab.word.injEq] at hcv
      exact hne hcv.symm
    have hw4le : (w + BitVec.ofNat 64 4).toNat ≤ N.toNat := by
      simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def] at hnl; omega
    have hw4eq : (w + BitVec.ofNat 64 4).toNat = w.toNat + 4 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]
      have hHlt : Hspan + 4 < 2 ^ 64 := by unfold Hspan; decide
      omega
    have htn' := (keepsB_sound (σ := σ) (nm "n") B1 (by decide_cbv) t
      (by rcases hr with h | h <;> simp [LoopExit, h])).trans htn
    have hti' : (evaluateHOLFiniteState t B1).2.locals.lookup (nm "i") =
        some (.val (.word (w + BitVec.ofNat 64 4))) := k2nLoop1_steps t w hti hr
    refine ⟨⟨htn', w + BitVec.ofNat 64 4, hti', hw4le⟩, ?_⟩
    simp only [mu1, hti', hti, hw4eq]; omega
  refine Inv.CostP.pre (P := Inv1) ?_ (fun t _ ht => by
    subst ht
    exact ⟨(lk_set_ne _ _ (by decide)).trans hn, 0, lk_set_self _ _ _, Nat.zero_le _⟩)
  refine Inv.costP_seq (R := Inv1) ?_ ?_ ?_
  · refine Inv.costP_while mu1 (Hspan / 4) (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost k2nLoop1_cost) ?_ ?_ ?_
    · intro t _ ⟨hI, hc⟩ _ hr; exact (hStep1 t hI hc hr).1
    · intro t _ ⟨_, w, hti, _⟩ _; simp only [mu1, hti]; omega
    · intro k t _ ⟨hI, hc, hk⟩ _ hr; have := (hStep1 t hI hc hr).2; change mu1 (evaluateHOLFiniteState t B1).2 < k; omega
  · refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ _ => h)
    intro t _ ⟨hI, hc⟩ _
    refine ⟨fun h => (hStep1 t hI hc (Or.inl h)).1, fun h => (hStep1 t hI hc (Or.inr h)).1,
      fun h => absurd h (k2nLoop1_nb t), fun v h hn => by rw [h] at hn; cases hn⟩
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    unfold InitECandidate.Solver.MemSafe.Helpers.ltN InitECandidate.Solver.MemSafe.Helpers.iN
      InitECandidate.Solver.MemSafe.Helpers.nN
    refine Inv.CostP.pre
      (InitECandidate.Solver.Divm.costP_while_inc_lowerV
        (I := fun t => t.locals.lookup (nm "n") = some (.val (.word N))) (C := Hspan)
        (by unfold Hspan; decide) (fun _ h => h) (Inv.costP_of_cost k2nLoop2_cost) ?_
        (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) ?_) ?_
    · intro t _ ⟨htn, _⟩ _ hr
      exact (keepsB_sound _ _ (by decide_cbv) t (Or.inl hr)).trans htn
    · intro t htn z hz; rw [htn] at hz; cases hz; exact hNH
    · intro t _ ⟨htn, w, hti, hle⟩; exact ⟨htn, w, hti, by omega⟩

abbrev bCompactHspan : Nat :=
  1 + (1 + 2 + (max 0 0 + ((1 + bK2nHspan + 0) + 0)))

theorem compact_callee_hspan :
    Inv.CalleeCostP σ guestCtx (nm "compact_to_nibbles") K2nPre bCompactHspan := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ :=
    lookupCode_two InitECandidate.Solver.Spec.Mpt.Leaves.code_compact_to_nibbles (by decide) hl
  refine Inv.CostP.pre (P := fun s => ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧
      N.toNat ≤ Hspan) ?_ ?_
  swap
  · rintro s _ ⟨hloc, N, hN, hNH⟩
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
    subst hN
    exact ⟨N, by rw [hloc]; exact hB, hNH⟩
  refine Inv.costP_exists fun N => ?_
  unfold InitECandidate.Solver.Spec.Mpt.Leaves.ctnBody InitECandidate.Solver.Spec.Mpt.Leaves.ctnMid
    InitECandidate.Solver.Spec.Mpt.Leaves.ctnTail bCompactHspan
  have hMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 :=
    InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl
  refine Inv.costP_seq (R := fun s => s.locals.lookup (nm "n") = some (.val (.word N)) ∧ 1 ≤ N.toNat ∧ N.toNat ≤ Hspan)
    (Inv.costP_of_cost (Cost.mono (B' := 1) (cost_ite (cost_call (Bh := 0) hMptFail (by intro _ _ _ _ h; cases h)) cost_skip) (by omega)))
    ?_ ?_
  · refine hoare_ite (hoare_callD (funSpec_of_funRet (funRet_mpt_fail guestCtx_code))
        fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim)
      (hoare_skip fun s _ ⟨⟨hn, hNH⟩, hc0⟩ _ => ?_)
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
    rw [ev_lw hn] at ha; rw [ev_cw] at hb; cases ha; cases hb
    have hN0 := equal_false hab
    have : N.toNat ≠ 0 := fun h => hN0 (BitVec.eq_of_toNat_eq (by simpa using h))
    exact ⟨hn, by omega, hNH⟩
  refine Inv.costP_dec fun s _ ⟨hn, hN1, hNH⟩ _ _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N))) ?_
    (fun t _ ht => ht ▸ (lk_set_ne _ _ (by decide)).trans hn)
  refine Inv.costP_dec fun s _ hn _ _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N))) ?_
    (fun t _ ht => ht ▸ (lk_set_ne _ _ (by decide)).trans hn)
  refine Inv.costP_dec fun s _ hn _ _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N))) ?_
    (fun t _ ht => ht ▸ (lk_set_ne _ _ (by decide)).trans hn)
  refine Inv.costP_dec fun s _ hn _ _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N))) ?_
    (fun t _ ht => ht ▸ (lk_set_ne _ _ (by decide)).trans hn)
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost hAlloc) (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ hn _ _ _ vout st _ _ _
  refine Inv.costP_dec fun s1 _ hs1 vk _ _ => ?_
  subst hs1
  have hn1 : (setVarHOLFinite (nm "k") vk (setVarHOLFinite (nm "out") vout { st with locals := s.locals })).locals.lookup (nm "n") =
      some (.val (.word N)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N))) ?_
    (fun t _ ht => ht ▸ hn1)
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
    (Inv.costP_of_cost (cost_ite (cost_seq (cost_storeByte _ _) (cost_assign _ _ _)) cost_skip))
    (fun t _ htn _ hr => (keepsB_sound _ _ (by decide_cbv) t (Or.inl hr)).trans htn) ?_
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD k2n_callee_hspan ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  intro t _ htn vs' hvs' _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
  rw [ev_sub2 (ev_lw htn) (ev_cw t 1)] at e1; cases e1
  refine ⟨N - BitVec.ofNat 64 1, rfl, ?_⟩
  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega

#eval ("hdrPFast", hdrPFast)
#eval ("ituPFast", ituPFast)
#eval ("lcFactor", lcA hdrPFast 2 + lcB0 hdrPFast 0 0 + 1)
#eval ("bNodeBrFast", bNodeBrFast)
#eval ("bCompactHspan", bCompactHspan)
#print axioms hdr_callee_fast
#print axioms itu_callee_fast
#print axioms lc_step_lin
#print axioms node_new_branch_fast
#print axioms compact_callee_hspan

end InitECandidate.Solver.Rlp.HdrFast
