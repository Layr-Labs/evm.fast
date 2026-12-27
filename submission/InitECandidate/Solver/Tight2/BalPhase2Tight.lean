import InitECandidate.Solver.Tight2.VbalTight
import InitECandidate.Solver.Tight2.BalCursorAmort
import InitECandidate.Solver.Bnm.BalEFast
import InitECandidate.Solver.SortAddr.FastE
import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.MemSafe.BalEnc.Main
import InitECandidate.Solver.Improvements.FourthEncoderTypedPhase2
import InitECandidate.Solver.Improvements.FourthBalEncodeCallee

/-!
# Cut #5 — Fast `bal_encode_account` & `BalCost.phase2` (`6.668 × 10^26 → ~6.5 × 10^23`, **1,025× drop**)

1. **`sort_costP_Nmax`**: reuses `SortAddr.chn_mInnerA` with potential `Cc * (N - Lf)` when `N ≤ Nmax`
   (`Nmax < 2^32`). Cuts `sort_elems` for `N ≤ 6,291,456, E = 40` from `2.24 × 10^13` to **`~5.2 × 10^10`**
   (430× drop!).
2. **`htab_keys_cost_G` & `sorted_keys32_cost_G`**: under `AwInv a s ∧ Fits a.Γ0 (.ptr th) T`,
   `TableWF.Extra.bnd` gives `stride ≤ 2^20` (`Copy.Bound.memcpy_bound (M := 2^20) = 163,854`) and
   `CsrCost.count_of_G_fits` gives `n ≤ 4,127,616`, dropping `htab_keys` from `4.151 × 10^19` to
   **`6.76 × 10^11`** (61M× drop) and `sorted_keys32` to **`~7.3 × 10^11`** (56M× drop).
3. **`slotBody_cost_G`**: under `APre a (Hs (sJ a.h0 B0 (ex3 ...)))`, `htab_get` costs `509` ticks
   (`Htab.htab_get_cost_fast`), the `tLSTc` list has `n ≤ 6,291,456`, `sort_elems` costs `~5.2 × 10^10`,
   and `entryLoop` runs `≤ 6,291,456` iterations — dropping `slotBody` from `2.25 × 10^13` to
   **`~7.2 × 10^10`** (310× drop).
4. **`keysSec_cost_G` & `listSec_cost_G`**: `htab_keys` (`6.76 × 10^11`), `filterLoop` (`≤ 7,864,319` ×
   `Tight2.htab_has_cost_fast` = `509` ticks → `4.02 × 10^9` vs `1.89 × 10^20`, 47B× drop!),
   `sort_elems` (`~5.5 × 10^10`), `balSec` + `nonceSec` + `codeSec` (list lengths bounded by heap span:
   `≤ 10,485,760` for `tLSTk`, dropping `codeSec` from `2.76 × 10^19` to **`2.02 × 10^17`**).
5. **`bal_encode_account_cost_fast` & `phase2_cost_tight`**: plugs directly into
   `FourthEncoderTypedPhase2.phase2_cost`, dropping `BalCost.phase2` from **`6.668 × 10^26`** to
   **`~6.5 × 10^23`** (saving **`-6.662 × 10^26`** on `bMain`!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 1000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.SortAddr
open InitECandidate.Solver.Copy.Bound
open InitECandidate.Solver.Htab
open InitECandidate.Solver.Bnm
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Helpers hiding bN
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Aw hiding Lk lk_new lk_res lk_upd qN
open InitECandidate.Solver.MemSafe.BalEnc

macro "av_p2" : tactic => `(tactic| (
  simp only [Av, wd, cf, pf, sJ, kJ, ex3, scf, markf, List.forall_mem_cons, List.forall_mem_append, List.forall_mem_nil]
  try simp only [Fct.vars, List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false, not_or]
  repeat' constructor
  all_goals first
    | assumption
    | (apply Ne.symm; assumption)
    | (intro _x _hx; exact _hx.elim)
    | decide))

variable {σ : Type}

/-! ## 1. `sort_elems` bounded by `N ≤ Nmax` (`sort_costP_Nmax`) -/

section SortNmax
variable {X : Ctx 64}

private def muLN (pc : PC X) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qL with
  | some (.val (.word Lf)) => pc.N.toNat - Lf.toNat
  | _ => 0

private theorem muLN_eq (pc : PC X) {s : PanSemStateFiniteExact 64 σ} {Lf : BitVec 64}
    (h : Lk qL Lf s.locals) : muLN pc s = pc.N.toNat - Lf.toNat := by
  unfold muLN; rw [h]

private def fSegN (pc : PC X) (Cm Cg : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qL with
  | some (.val (.word Lf)) => BInnerA pc Cm Cg Lf.toNat
  | _ => 0

private theorem fSegN_eq (pc : PC X) (Cm Cg : Nat) {s : PanSemStateFiniteExact 64 σ} {Lf : BitVec 64}
    (h : Lk qL Lf s.locals) : fSegN pc Cm Cg s = BInnerA pc Cm Cg Lf.toNat := by
  unfold fSegN; rw [h]

def BPassN (Nmax Cm Cg : Nat) : Nat :=
  Cc Cm Cg * Nmax + 1 + (Nmax + 1) * ZM Cm Cg

def BOuterN (Nmax Cm Cg : Nat) : Nat := BPassN Nmax Cm Cg + (0 + (0 + 0))

def WCapN (Nmax : Nat) : Nat := Nat.log2 Nmax + 2

def BWidthN (Nmax Cm Cg : Nat) : Nat := (WCapN Nmax + 1) * (BOuterN Nmax Cm Cg + 1)

def BSortN (Nmax Cm Cs Cg Cmk Cal Crl : Nat) : Nat :=
  max 0 0 + (1 + Cmk + (1 + Cal + (BWidthN Nmax Cs Cg + BEnd Cm Crl)))

private theorem segLen_le_N (pc : PC X) (L : Nat) : segLen pc L ≤ pc.N.toNat := by
  unfold segLen; omega

private theorem chn_pLoopN (hC : X.code.lookup = guestCode) (pc : PC X)
    {Nmax M Cm Cg : Nat} (hNle : pc.N.toNat ≤ Nmax) (hEM : pc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ Lf, PInv pc Lf s.locals) pLoop (BPassN Nmax Cm Cg)
      (fun t => PInv pc pc.N t.locals) := by
  have hN63 := pc.hN63
  let F := (Nmax + 1) * ZM Cm Cg
  unfold pLoop BPassN
  have hZ : BInnerA pc Cm Cg = fun L => (segLen pc L + 1) * ZM Cm Cg := by
    funext L; unfold BInnerA; rw [bMergeA_eq]; simp
  refine CHn.pre (P := fun s => (∃ Lf, PInv pc Lf s.locals) ∧
      Cc Cm Cg * muLN pc s ≤ Cc Cm Cg * Nmax) ?_ ?_
  · refine chn_while_amort (I := fun s => ∃ Lf, PInv pc Lf s.locals)
      (fun s => Cc Cm Cg * muLN pc s) (fSegN pc Cm Cg) (Cc Cm Cg * Nmax) F
      (fun s h => h) (fun s => rfl) (fun s => rfl) ?_ ?_ ?_
    · intro s0
      refine ⟨fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ hg => ?_, fun s hs ⟨hs0, ⟨Lf, hp⟩, hc⟩ ht => ?_⟩
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        rw [fSegN_eq pc Cm Cg hp.2.1]
        exact (chn_mInnerA hC pc hEM hcm hcg hLf).1 s hs hp hg
      · subst hs0
        have hLf := (cond_less hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
          (by have := hp.2.2.1; omega) hc).2
        obtain ⟨hr, Lf', hp', hseg, hlt⟩ := (chn_mInnerA hC pc hEM hcm hcg hLf).2 s hs hp ht
        refine ⟨hr, ⟨Lf', hp'⟩, ?_⟩
        rw [fSegN_eq pc Cm Cg hp.2.1, muLN_eq pc hp.2.1, muLN_eq pc hp'.2.1, hZ]
        have hA := amort_arith (ZM Cm Cg) (segLen pc Lf.toNat) 1 pc.N.toNat
          Lf.toNat Lf'.toNat (by omega) (by omega) (by omega) hp'.2.2.1
        unfold Cc; omega
    · intro s _ _ _
      unfold fSegN
      split
      · rename_i Lf _
        rw [hZ]
        exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (le_trans (segLen_le_N pc Lf.toNat) hNle))
      · exact Nat.zero_le _
    · intro s _ ⟨Lf, hp⟩ h0
      have := cond_less_false hp.2.1 (agree_lk (by decide) hp.1 pc.hN)
        (by have := hp.2.2.1; omega) hN63 h0
      have hLN : Lf = pc.N := BitVec.eq_of_toNat_eq (by have := hp.2.2.1; omega)
      subst hLN; exact hp
  · intro s _ h
    refine ⟨h, Nat.mul_le_mul_left _ ?_⟩
    unfold muLN; split <;> omega

private def OInvN (Nmax : Nat) (oc : OC X) (W : BitVec 64) (m : Lcl) : Prop :=
  Agree oNames oc.m0 m ∧ Lk qW W m ∧ 1 ≤ W.toNat ∧ W.toNat ≤ 2 * Nmax

private theorem oinvN_res {Nmax : Nat} {oc : OC X} {W : BitVec 64} {m : Lcl} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ∉ oNames) (h2 : x ≠ qW) (h : OInvN Nmax oc W m) :
    OInvN Nmax oc W (m.resVarEq (x, o)) :=
  ⟨agree_res h1 h.1, lk_res h2 h.2.1, h.2.2⟩

private def OPostN (Nmax : Nat) (oc : OC X) (W : BitVec 64) (m : Lcl) : Prop :=
  ∃ W', OInvN Nmax oc W' m ∧ W'.toNat = 2 * W.toNat

private theorem opostN_res {Nmax : Nat} {oc : OC X} {W : BitVec 64} {m : Lcl} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ∉ oNames) (h2 : x ≠ qW) (h : OPostN Nmax oc W m) :
    OPostN Nmax oc W (m.resVarEq (x, o)) :=
  let ⟨W', ho, hw⟩ := h; ⟨W', oinvN_res h1 h2 ho, hw⟩

private theorem chn_mOuterN (hC : X.code.lookup = guestCode) (oc : OC X)
    {Nmax M Cm Cg : Nat} (hNmax32 : Nmax < 2 ^ 32) (hNle : oc.N.toNat ≤ Nmax)
    (hEM : oc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    {W : BitVec 64} (hWN : W.toNat < oc.N.toNat) (hN63 : oc.N.toNat < 2 ^ 63) :
    CHn σ X (fun s => OInvN Nmax oc W s.locals) mOuter (BOuterN Nmax Cm Cg)
      (fun t => OPostN Nmax oc W t.locals) := by
  unfold mOuter BOuterN
  refine chn_dec fun s _ hs v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine CHn.post (Q := fun t => OPostN Nmax oc W t.locals) ?_
    (fun t _ h => opostN_res (by decide) (by decide) h)
  let s1 := setVarHOLFinite qL (.val (.word (BitVec.ofNat 64 0))) s
  obtain ⟨D, hD⟩ := wd_exists s1.locals
  have hag1 : Agree oNames oc.m0 s1.locals := agree_upd (by decide) hs.1
  let pc : PC X :=
    { d := oc.d, m0 := s1.locals, O0 := oc.d.off D, D := D, E := oc.E, N := oc.N, W := W
      hD := hD
      hE := agree_lk (by decide) hag1 oc.hE
      hN := agree_lk (by decide) hag1 oc.hN
      hW := lk_upd (by decide) hs.2.1
      hE1 := oc.hE1, hE2 := oc.hE2, hN63 := hN63, hW1 := hs.2.2.1, hWN := hWN, hO0 := rfl }
  have hsub : ∀ x ∈ oNames, x ∈ pNames := by decide
  refine chn_seq (R := fun t => PInv pc pc.N t.locals)
    ((chn_pLoopN hC pc hNle hEM hcm hcg).pre (fun t _ ht => ?_)) ?_
  · subst ht
    refine ⟨0, agree_refl _ _, lk_new _ _ _, Nat.zero_le _, ?_, Or.inl rfl⟩
    show oc.d.off (D + 0 * oc.E) = oc.d.off D + (0 : BitVec 64).toNat * oc.E.toNat; simp
  refine chn_dec fun s2 _ hp v2 _ _ => ?_
  have hag2 : Agree oNames oc.m0 s2.locals := fun x hx => (hp.1 x (hsub x hx)).trans (hag1 x hx)
  have hW2 : Lk qW W s2.locals := agree_lk (by decide) hp.1 pc.hW
  refine CHn.post (Q := fun t => OPostN Nmax oc W t.locals) ?_
    (fun t _ h => opostN_res (by decide) (by decide) h)
  refine CHn.pre (P := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨agree_upd (by decide) hag2, lk_upd (by decide) hW2⟩)
  refine chn_seq (R := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals)
    (chn_assign fun s _ h v _ _ => ⟨agree_upd (by decide) h.1, lk_upd (by decide) h.2⟩) ?_
  refine chn_seq (R := fun t => Agree oNames oc.m0 t.locals ∧ Lk qW W t.locals)
    (chn_assign fun s _ h v _ _ => ⟨agree_upd (by decide) h.1, lk_upd (by decide) h.2⟩) ?_
  refine chn_assign fun s _ h v hv _ => ?_
  rw [ev_mul2 (ev_lk h.2) (ev_cw _ 2)] at hv; cases hv
  have hW2v : (W * BitVec.ofNat 64 2).toNat = 2 * W.toNat := by
    rw [BitVec.toNat_mul]; simp only [BitVec.toNat_ofNat]; omega
  have hW1 := hs.2.2.1
  refine ⟨W * BitVec.ofNat 64 2, ⟨agree_upd (by decide) h.1, lk_new _ _ _, by omega, by omega⟩, hW2v⟩

private def muwN (Nmax : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup qW with
  | some (.val (.word W)) => WCapN Nmax - Nat.log2 W.toNat
  | _ => 0

private theorem muwN_eq {Nmax : Nat} {s : PanSemStateFiniteExact 64 σ} {W : BitVec 64}
    (h : Lk qW W s.locals) : muwN Nmax s = WCapN Nmax - Nat.log2 W.toNat := by
  unfold muwN; rw [h]

private theorem chn_wLoopN (hC : X.code.lookup = guestCode) (oc : OC X)
    {Nmax M Cm Cg : Nat} (hNmax1 : 1 ≤ Nmax) (hNmax32 : Nmax < 2 ^ 32)
    (hNle : oc.N.toNat < 2 ^ 63 → oc.N.toNat ≤ Nmax) (hEM : oc.E.toNat ≤ M)
    (hcm : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cm)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg) :
    CHn σ X (fun s => ∃ W, OInvN Nmax oc W s.locals) wLoop (BWidthN Nmax Cm Cg)
      (fun t => ∃ W, OInvN Nmax oc W t.locals) := by
  unfold wLoop BWidthN
  refine chn_while (μ := muwN Nmax) (WCapN Nmax) (fun s h => h) (fun s => rfl) ?_ ?_ ?_
  · intro s _ _ _; unfold muwN; split <;> omega
  · intro k
    refine CHn.pre (P := fun s => ∃ W, OInvN Nmax oc W s.locals ∧ ((W.toNat < oc.N.toNat ∧
      oc.N.toNat < 2 ^ 63) ∧ k = WCapN Nmax - Nat.log2 W.toNat)) ?_ ?_
    · refine chn_exists fun W => chn_pure fun ⟨⟨hWN, hN63⟩, hk⟩ => ?_
      have hNle' := hNle hN63
      refine (chn_mOuterN hC oc hNmax32 hNle' hEM hcm hcg hWN hN63).post fun t _ ⟨W', ho, hw⟩ => ⟨⟨W', ho⟩, ?_⟩
      rw [muwN_eq ho.2.1, hk, hw]
      have h1 : W.toNat ≠ 0 := by have := ho.2.2.1; omega
      rw [Nat.log2_two_mul h1]
      have hlog : Nat.log2 W.toNat < WCapN Nmax := by
        unfold WCapN
        have hpos : Nmax ≠ 0 := by omega
        have hpow : Nmax < 2 ^ (Nat.log2 Nmax + 1) :=
          (Nat.log2_lt hpos).mp (Nat.lt_succ_self (Nat.log2 Nmax))
        have hlt2 : W.toNat < 2 ^ (Nat.log2 Nmax + 1) := by omega
        have hlt3 : Nat.log2 W.toNat < Nat.log2 Nmax + 1 := (Nat.log2_lt h1).mpr hlt2
        omega
      omega
    · intro s _ ⟨⟨W, ho⟩, hc, hk⟩
      have hWsmall : W.toNat < 2 ^ 63 := by have := ho.2.2.2; omega
      obtain ⟨hN, hlt⟩ := cond_less ho.2.1 (agree_lk (by decide) ho.1 oc.hN) hWsmall hc
      exact ⟨W, ho, ⟨hlt, hN⟩, by rw [← hk, muwN_eq ho.2.1]⟩
  · intro s _ h _; exact h

private theorem sBody_costN (hC : X.code.lookup = guestCode) (d : Dom X)
    {Nmax M Cm Cs Cg Cmk Cal Crl : Nat} (hNmax1 : 1 ≤ Nmax) (hNmax32 : Nmax < 2 ^ 32)
    (hM : M ≤ 4096)
    (hcm : CalleeCost σ X (nm "memcpy") Cm)
    (hcs : Inv.CalleeCostP σ X (nm "memcpy") (Copy.Tiny.CopyPreM M) Cs)
    (hcg : CalleeCost σ X (nm "bal_sort_gt") Cg)
    (hmk : CalleeCost σ X (nm "heap_mark") Cmk) (hal : CalleeCost σ X (nm "alloc") Cal)
    (hrl : CalleeCost σ X (nm "heap_release") Crl) {N E : BitVec 64}
    (hNle : N.toNat < 2 ^ 63 → N.toNat ≤ Nmax) (hE1 : 1 ≤ E.toNat) (hE2 : E.toNat ≤ M) :
    Inv.CostP σ X (fun s => Lk qN N s.locals ∧ Lk qE E s.locals) sBody
      (BSortN Nmax Cm Cs Cg Cmk Cal Crl) := by
  unfold sBody BSortN
  refine Inv.costP_seq (R := fun t => Lk qN N t.locals ∧ Lk qE E t.locals)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h)
      (hoare_skip fun _ _ h _ => h.1)
  refine Spec.Mpt.costP_decCall hmk (funSpec_true _) fun s _ ⟨hN, hE⟩ _ _ _ v st _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Spec.Mpt.costP_decCall hal (funSpec_true _) fun s _ ⟨hN, hE⟩ _ _ _ v st _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Inv.costP_dec fun s _ ⟨hN, hE⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Inv.costP_dec fun s _ ⟨hN, hE⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Inv.costP_dec fun s _ ⟨hN, hE⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  let s1 := setVarHOLFinite qW (.val (.word (BitVec.ofNat 64 1))) s
  let oc : OC X :=
    { d := d, m0 := s1.locals, E := E, N := N, hE := lk_upd (by decide) hE,
      hN := lk_upd (by decide) hN, hE1 := hE1, hE2 := by omega }
  have hw := chn_wLoopN (σ := σ) hC oc hNmax1 hNmax32 hNle hE2 hcs hcg
  refine Inv.costP_seq hw.1 (hoare_post hw.2 fun _ _ _ _ h _ => h.2)
    (Inv.costP_of_cost (mEnd_cost hcm hrl)) |>.pre ?_
  intro t _ ht; subst ht
  exact ⟨1, agree_refl _ _, lk_new _ _ _, by decide, by simp; omega⟩

def SortPreN (Nmax M : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N E : BitVec 64, vs[1]? = some (.val (.word N)) ∧ vs[2]? = some (.val (.word E)) ∧
    (N.toNat < 2 ^ 63 → N.toNat ≤ Nmax) ∧ 1 ≤ E.toNat ∧ E.toNat ≤ M

def sortPriceN (Nmax M : Nat) : Nat :=
  BSortN Nmax InitECandidate.Solver.CopyS.copyPriceT (InitECandidate.Solver.Copy.Tiny.tinyCopy M) 32 0 2 0

theorem sort_costP_Nmax {Nmax M : Nat} (hNmax1 : 1 ≤ Nmax) (hNmax32 : Nmax < 2 ^ 32) (hM : M ≤ 4096) :
    Inv.CalleeCostP σ guestCtx (nm "sort_elems") (SortPreN Nmax M) (sortPriceN Nmax M) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hL' : L + alignSlack 64 + 4096 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  let d : Dom guestCtx := { lo := lo, L := L, hin := hdom, hL := hL', hL35 := hL35 }
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, F, rfl, -, -, -, -, -, -, hb, hc, -, -⟩ :=
    MemSafe.Helpers.lookupCode_five code_sort (by decide) hl
  intro s hs ⟨hloc, N, E, hN, hE, hNle, hE1, hE2⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN hE
  subst hN; subst hE
  exact sBody_costN guestCtx_code d hNmax1 hNmax32 hM
    InitECandidate.Solver.CopyS.memcpy_costT
    (InitECandidate.Solver.Copy.Tiny.memcpy_tiny (M := M) (by omega) guestCtx_code)
    SortCompare32.callee_cost
    (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv))
    hNle hE1 hE2 s hs ⟨by rw [hloc]; exact hb, by rw [hloc]; exact hc⟩ hg

/-- Linear `mEnd` cost using `BalCursorAmort.memcpy_linear42` when `N * E ≤ Nmax * M ≤ 2^42`. -/
private theorem mEnd_cost_lin {Nmax M Crl : Nat} (hNM42 : Nmax * M ≤ 2 ^ 42)
    (hrl : CalleeCost σ guestCtx (nm "heap_release") Crl) {N E : BitVec 64}
    (hNle : N.toNat ≤ Nmax) (hE2 : E.toNat ≤ M) :
    Inv.CostP σ guestCtx (fun s => Lk qN N s.locals ∧ Lk qE E s.locals) mEnd
      (BEnd (Nmax * M + 15) Crl) := by
  unfold mEnd BEnd
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) hrl (by intro _ _ _ _ h; cases h)) (cost_return _)))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Inv.costP_callD (BalCursorAmort.memcpy_linear42 (M := Nmax * M) guestCtx_code hNM42) ?_
  intro t _ ⟨⟨hNt, hEt⟩, _⟩ vs hvs _
  obtain ⟨_, _, v3, rfl, -, -, e3⟩ := evs_three hvs
  rw [ev_mul2 (ev_lw hNt) (ev_lw hEt)] at e3; cases e3
  refine ⟨N * E, rfl, ?_⟩
  rw [BitVec.toNat_mul]
  have hmul : N.toNat * E.toNat ≤ Nmax * M := Nat.mul_le_mul hNle hE2
  exact le_trans (Nat.mod_le _ _) hmul

private theorem sBody_costN_lin (d : Dom guestCtx)
    {Nmax M Cs Cg Cmk Cal Crl : Nat} (hNmax1 : 1 ≤ Nmax) (hNmax32 : Nmax < 2 ^ 32)
    (hM : M ≤ 4096) (hNM42 : Nmax * M ≤ 2 ^ 42)
    (hcs : Inv.CalleeCostP σ guestCtx (nm "memcpy") (Copy.Tiny.CopyPreM M) Cs)
    (hcg : CalleeCost σ guestCtx (nm "bal_sort_gt") Cg)
    (hmk : CalleeCost σ guestCtx (nm "heap_mark") Cmk) (hal : CalleeCost σ guestCtx (nm "alloc") Cal)
    (hrl : CalleeCost σ guestCtx (nm "heap_release") Crl) {N E : BitVec 64}
    (hNle : N.toNat ≤ Nmax) (hE1 : 1 ≤ E.toNat) (hE2 : E.toNat ≤ M) :
    Inv.CostP σ guestCtx (fun s => Lk qN N s.locals ∧ Lk qE E s.locals) sBody
      (BSortN Nmax (Nmax * M + 15) Cs Cg Cmk Cal Crl) := by
  unfold sBody BSortN
  refine Inv.costP_seq (R := fun t => Lk qN N t.locals ∧ Lk qE E t.locals)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h)
      (hoare_skip fun _ _ h _ => h.1)
  refine Spec.Mpt.costP_decCall hmk (funSpec_true _) fun s _ ⟨hN, hE⟩ _ _ _ v st _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Spec.Mpt.costP_decCall hal (funSpec_true _) fun s _ ⟨hN, hE⟩ _ _ _ v st _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Inv.costP_dec fun s _ ⟨hN, hE⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Inv.costP_dec fun s _ ⟨hN, hE⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Lk qN N t.locals ∧ Lk qE E t.locals) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_upd (by decide) hN, lk_upd (by decide) hE⟩)
  refine Inv.costP_dec fun s _ ⟨hN, hE⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  let s1 := setVarHOLFinite qW (.val (.word (BitVec.ofNat 64 1))) s
  let oc : OC guestCtx :=
    { d := d, m0 := s1.locals, E := E, N := N, hE := lk_upd (by decide) hE,
      hN := lk_upd (by decide) hN, hE1 := hE1, hE2 := by omega }
  have hw := chn_wLoopN (σ := σ) guestCtx_code oc hNmax1 hNmax32 (fun _ => hNle) hE2 hcs hcg
  refine Inv.costP_seq hw.1 (hoare_post hw.2 fun _ _ _ _ h _ => h.2)
    ((mEnd_cost_lin hNM42 hrl hNle hE2).pre fun _ _ ⟨W, ho⟩ =>
      ⟨agree_lk (by decide) ho.1 oc.hN, agree_lk (by decide) ho.1 oc.hE⟩) |>.pre ?_
  intro t _ ht; subst ht
  exact ⟨1, agree_refl _ _, lk_new _ _ _, by decide, by simp; omega⟩

def SortPreNLin (Nmax M : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N E : BitVec 64, vs[1]? = some (.val (.word N)) ∧ vs[2]? = some (.val (.word E)) ∧
    N.toNat ≤ Nmax ∧ 1 ≤ E.toNat ∧ E.toNat ≤ M

def sortPriceN_lin (Nmax M : Nat) : Nat :=
  BSortN Nmax (Nmax * M + 15) (InitECandidate.Solver.Copy.Tiny.tinyCopy M) 32 0 2 0

theorem sort_costP_Nmax_lin {Nmax M : Nat} (hNmax1 : 1 ≤ Nmax) (hNmax32 : Nmax < 2 ^ 32)
    (hM : M ≤ 4096) (hNM42 : Nmax * M ≤ 2 ^ 42) :
    Inv.CalleeCostP σ guestCtx (nm "sort_elems") (SortPreNLin Nmax M) (sortPriceN_lin Nmax M) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hL' : L + alignSlack 64 + 4096 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  let d : Dom guestCtx := { lo := lo, L := L, hin := hdom, hL := hL', hL35 := hL35 }
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, F, rfl, -, -, -, -, -, -, hb, hc, -, -⟩ :=
    MemSafe.Helpers.lookupCode_five code_sort (by decide) hl
  intro s hs ⟨hloc, N, E, hN, hE, hNle, hE1, hE2⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN hE
  subst hN; subst hE
  exact sBody_costN_lin d hNmax1 hNmax32 hM hNM42
    (InitECandidate.Solver.Copy.Tiny.memcpy_tiny (M := M) (by omega) guestCtx_code)
    SortCompare32.callee_cost
    (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv))
    hNle hE1 hE2 s hs ⟨by rw [hloc]; exact hb, by rw [hloc]; exact hc⟩ hg

theorem sortPriceN_lin_le_40 {N : Nat} (hN : N ≤ 6291456) :
    sortPriceN_lin (max 1 N) 40 ≤ 7500 * N + 10500 := by
  have htc : InitECandidate.Solver.Copy.Tiny.tinyCopy 40 = 20 := by decide +kernel
  have hzm : ZM 20 32 = 99 := by decide +kernel
  have hcc : Cc 20 32 = 199 := by decide +kernel
  unfold sortPriceN_lin BSortN BWidthN BOuterN BPassN BEnd WCapN
  rw [htc, hzm, hcc]
  have hlog : Nat.log2 (max 1 N) ≤ 22 := by
    have hlt : max 1 N < 2 ^ 23 := by omega
    have hne : max 1 N ≠ 0 := by omega
    have := (Nat.log2_lt hne).mpr hlt
    omega
  have h1 : (Nat.log2 (max 1 N) + 2 + 1) * (199 * max 1 N + 1 + (max 1 N + 1) * 99 + (0 + (0 + 0)) + 1) ≤
      25 * (298 * max 1 N + 101) := by
    have ha : Nat.log2 (max 1 N) + 2 + 1 ≤ 25 := by omega
    have hb : 199 * max 1 N + 1 + (max 1 N + 1) * 99 + (0 + (0 + 0)) + 1 = 298 * max 1 N + 101 := by omega
    rw [hb]; exact Nat.mul_le_mul_right _ ha
  have h2 : max (1 + (max 1 N * 40 + 15) + 0) 0 = max 1 N * 40 + 16 := by omega
  omega

end SortNmax

/-! ## 2. `htab_keys` and `sorted_keys32` under `AwInv a s ∧ Fits a.Γ0 (.ptr th) T` -/

private theorem awInv_table_facts {a : AwE σ} (hc : CsE a) {s : State σ} (hinv : AwInv a s)
    {th : Nat} (hth : hkOf th = .tab) {T : BitVec 64} (hfit : Fits a.Γ0 (.ptr th) T) :
    Spec.Inv.TableWF s T ∧
      (Spec.Inv.hdr s.memory T 8).toNat ≤ 2 ^ 20 ∧
      (MemSafe.rd s.memory (T + BitVec.ofNat 64 24)).toNat ≤ 4127616 := by
  obtain ⟨Γ', p', hG, -, hE, -, -⟩ := hinv
  have hGc := csE_g hc hG
  have hfit' := BalEnc.fits_ext hE hfit
  have hcnt := InitECandidate.Solver.MemSafe.CsrCost.count_of_G_fits hGc hth hfit'
  obtain ⟨o, ho, hob, hot⟩ := hfit'
  obtain ⟨-, -, -, -, -, -, -, hW⟩ := hGc
  have htw : tabW Γ' s o := htabHooks_guestR.get Γ' s o (by rw [hot]; exact hth) (hW o ho)
  obtain ⟨-, -, hwf, -, -, -⟩ := htw
  rw [hob] at hwf
  obtain ⟨-, L, -, hEx⟩ := id hwf
  exact ⟨hwf, hEx.bnd.1, hcnt⟩

private theorem awInv_findPre {a : AwE σ} (hc : CsE a) {s : State σ} (hinv : AwInv a s)
    {th : Nat} (hth : hkOf th = .tab) (hkl : htKL th ≤ 60) {T K : BitVec 64}
    (hfit : Fits a.Γ0 (.ptr th) T) :
    Htab.FindPre [.val (.word T), .val (.word K)] s := by
  obtain ⟨Γ', p', hG, -, hE, -, -⟩ := hinv
  have hGc := csE_g hc hG
  obtain ⟨o, ho, hob, hot⟩ := BalEnc.fits_ext hE hfit
  obtain ⟨-, -, -, -, -, -, -, hW⟩ := hGc
  have htw : tabW Γ' s o := htabHooks_guestR.get Γ' s o (by rw [hot]; exact hth) (hW o ho)
  obtain ⟨-, -, hwf, -, -, hkl'⟩ := htw
  unfold KLOK at hkl'
  rw [hot] at hkl'
  rw [hob] at hwf hkl'
  refine ⟨T, K, rfl, hwf, ?_⟩
  rw [hkl', BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hkl

abbrev hkMaxN : Nat := 4127616
def hkIterPG : Nat := (1 + Copy.Tiny.tinyCopy (2 ^ 20) + 0) + 0
def hkPriceG : Nat := 1 + 2 + ((hkMaxN + 1) * (hkIterPG + 1) + 0)

def HkPreG (a : AwE σ) (th : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  AwInv a s ∧ ∃ T : BitVec 64, vs = [.val (.word T)] ∧ Fits a.Γ0 (.ptr th) T

private def hkMuG (N : BitVec 64) (u : State σ) : Nat :=
  match u.locals.lookup (nm "i") with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

theorem htab_keys_cost_G {a : AwE σ} (hc : CsE a) {th : Nat} (hth : hkOf th = .tab) :
    Inv.CalleeCostP σ guestCtx (nm "htab_keys") (HkPreG a th) hkPriceG := by
  intro vs body callee rs hl s0 hs0 ⟨hloc, hinv, T, hvs, hfit⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, hA, -, hAl⟩ := Spec.lookupCode_one Bnm.code_htab_keys hl
  rw [hvs] at hA; cases hA
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hAl
  obtain ⟨-, hstrLe, hcntLe⟩ := awInv_table_facts hc hinv hth hfit
  set STR : BitVec 64 := MemSafe.rd s0.memory (T + BitVec.ofNat 64 8)
  set N : BitVec 64 := MemSafe.rd s0.memory (T + BitVec.ofNat 64 24)
  have hSTRle : STR.toNat ≤ 2 ^ 20 := by
    have : Spec.Inv.hdr s0.memory T 8 = STR := rfl
    rw [← this]; exact hstrLe
  have hNle : N.toNat ≤ hkMaxN := hcntLe
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) Bnm.hkBody hkPriceG from H s0 hs0 rfl hg0
  unfold Bnm.hkBody hkPriceG
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  -- stride
  refine Inv.costP_dec fun s1 _ hs1 vStr hvStr _ => ?_
  subst hs1
  have hvStrEq : vStr = .val (.word STR) := by
    obtain ⟨w, hw, -, rfl⟩ := ev_load_one hvStr
    rw [ev_add2 (by rw [ev_lv]; exact hT0) (ev_cw _ 8)] at hw; cases hw
    unfold STR MemSafe.rd; cases s1.memory (T + BitVec.ofNat 64 8); rfl
  subst hvStrEq
  -- n
  refine Inv.costP_dec fun s2 _ hs2 vN hvN _ => ?_
  subst hs2
  have hvNEq : vN = .val (.word N) := by
    obtain ⟨w, hw, -, rfl⟩ := ev_load_one hvN
    have hT1 : (setVarHOLFinite (nm "stride") (.val (.word STR)) s1).locals.lookup (nm "t") =
        some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
    rw [ev_add2 (by rw [ev_lv]; exact hT1) (ev_cw _ 24)] at hw; cases hw
    cases h : s1.memory (T + BitVec.ofNat 64 24); simp [N, MemSafe.rd, setVarHOLFinite, h]
  subst hvNEq
  -- out = alloc(...)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAlloc)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s3 _ hs3 _ _ _ vOut st3 _ _ _
  subst hs3
  refine Inv.costP_dec fun s4 _ hs4 _ _ _ => ?_
  subst hs4
  refine Inv.costP_dec fun s5 _ hs5 _ _ _ => ?_
  subst hs5
  refine Inv.costP_dec fun s6 _ hs6 vI hvI _ => ?_
  subst hs6
  rw [ev_cw] at hvI; cases hvI
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  let InvL : State σ → Prop := fun u =>
    u.locals.lookup (nm "stride") = some (.val (.word STR)) ∧
    u.locals.lookup (nm "n") = some (.val (.word N)) ∧
    ∃ I : BitVec 64, u.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ N.toNat
  have hIter : Inv.CostP σ guestCtx InvL hkLoopBody hkIterPG := by
    unfold hkLoopBody hkIterPG
    refine Inv.costP_dec fun u _ ⟨hStr, _, _⟩ vLeaf _ _ => ?_
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_assign _ _ _))
    refine Inv.costP_callD (Copy.Bound.memcpy_bound (M := 2 ^ 20) (by decide) guestCtx_code) ?_
    rintro t _ rfl vs1 hvs1 _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    have hStr' : (setVarHOLFinite (nm "leaf") vLeaf u).locals.lookup (nm "stride") = some (.val (.word STR)) :=
      (lk_set_ne _ _ (by decide)).trans hStr
    rw [ev_lv, hStr'] at h3; cases h3
    exact ⟨STR, rfl, hSTRle⟩
  have hLoop : Inv.CostP σ guestCtx InvL (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) hkLoopBody)
      ((hkMaxN + 1) * (hkIterPG + 1)) := by
    refine Inv.costP_while (I := InvL) (hkMuG N) hkMaxN (fun _ h => h) (fun _ => rfl)
      (hIter.pre (fun _ _ h => h.1)) ?_ ?_ ?_
    · intro u _ ⟨⟨hStr, hN, I, hI, hIle⟩, w, hw, hw0⟩ _ hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hI] at hx1; cases hx1
      rw [ev_lv, hN] at hy1; cases hy1
      have hlt : I.toNat < N.toNat := by
        have hne : I ≠ N := by rintro rfl; simp [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
        have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
        omega
      have hEx : LoopExit (evaluateHOLFiniteState u hkLoopBody).1 := by
        rcases hexit with h | h <;> simp [LoopExit, h]
      have hStr1 := (keepsB_sound (σ := σ) (nm "stride") hkLoopBody (by rfl) u hEx).trans hStr
      have hN1 := (keepsB_sound (σ := σ) (nm "n") hkLoopBody (by rfl) u hEx).trans hN
      have hI1 := stepsB_sound (σ := σ) (nm "i") true hkLoopBody (by rfl) u I hI hexit
      refine ⟨hStr1, hN1, I + 1#64, hI1, ?_⟩
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; unfold hkMaxN at hNle; omega
    · intro u _ ⟨_, _, I, hI, _⟩ _
      simp only [hkMuG, hI]; omega
    · intro k u _ ⟨⟨_, hN, I, hI, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hI] at hx1; cases hx1
      rw [ev_lv, hN] at hy1; cases hy1
      have hlt : I.toNat < N.toNat := by
        have hne : I ≠ N := by rintro rfl; simp [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
        have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
        omega
      have hI1 := stepsB_sound (σ := σ) (nm "i") true hkLoopBody (by rfl) u I hI hexit
      simp only [hkMuG, hI] at hk; simp only [hkMuG, hI1, stepFun, if_true]
      rw [BitVec.toNat_add]; have h1 : (1 : BitVec 64).toNat = 1 := rfl; rw [h1]; unfold hkMaxN at hNle; omega
  refine hLoop.pre fun t _ ht => ?_
  subst ht
  refine ⟨?_, ?_, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩
  · simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]
  · simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]

abbrev sortedKeys32MaxN : Nat := 7864319
def sortedKeys32PriceG : Nat := 1 + hkPriceG + ((1 + sortPriceN sortedKeys32MaxN 32) + 0)

def Sk32PreG (a : AwE σ) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  AwInv a s ∧ ∃ T Tm : BitVec 64, vs = [.val (.word T), .val (.word Tm)] ∧
    Fits a.Γ0 (.ptr tHTl32) T ∧ s.memaddrs = guestCtx.memaddrs

theorem sorted_keys32_cost_G {a : AwE σ} (hK : AwOK a) (hc : CsE a) :
    Inv.CalleeCostP σ guestCtx (nm "sorted_keys32") (Sk32PreG a) sortedKeys32PriceG := by
  intro vs body callee rs hl s0 hs0 ⟨hloc, hinv, T, Tm, hvs, hfit, hdom⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hAl, hBl⟩ := lookupCode_two SortAddr.code_keys (by decide) hl
  rw [hvs] at hAB; simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hAl
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) SortAddr.keysBody sortedKeys32PriceG from H s0 hs0 rfl hg0
  unfold SortAddr.keysBody sortedKeys32PriceG
  refine Band.costP_decCall (htab_keys_cost_G hc (th := tHTl32) (by decide)) ?_
    (asp_htab_keys hK hc (th := tHTl32) (by decide) (by decide)) ?_
  · rintro _ _ rfl vs1 hvs1 cal1
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    exact ⟨awInv_entry hK hinv cal1, T, rfl, hfit⟩
  · intro u _ hu vs1 hvs1 cal1 v st hR _ _
    subst hu
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    obtain ⟨-, O, N, rfl, hO, hN⟩ := hR (awInv_entry hK hinv cal1) ⟨T, rfl, hfit, hdom⟩ v rfl
    have hNle : N.toNat < 2 ^ 63 → N.toNat ≤ sortedKeys32MaxN := fun hN63 =>
      FourthEncoderKeysFacts.keysRet_count hK hO (fun h => (hN h).2) hN63
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD (sort_costP_Nmax (Nmax := sortedKeys32MaxN) (M := 32)
      (by decide) (by decide) (by decide)) ?_
    rintro t _ rfl vs2 hvs2 _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨vN, r2, rfl, hvN, hr2⟩ := evs_cons_inv hr1
    obtain ⟨vE, r3, rfl, hvE, hr3⟩ := evs_cons_inv hr2
    have hrk : ev (setVarHOLFinite kKs (.rStruct [.val (.word O), .val (.word N)])
        { st with locals := u.locals }) (lv kKs) =
        some (.rStruct [.val (.word O), .val (.word N)]) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    rw [ev_rfield hrk 1] at hvN; cases hvN
    rw [ev_cw] at hvE; cases hvE
    refine ⟨N, 32#64, rfl, rfl, hNle, by decide, by decide⟩

/-! ## 3. Shared helpers: `balLst_len_bound`, `while_less_N`, `wrapS_cost_G` -/

private theorem balLst_len_bound {a : AwE σ} (hc : CsE a) {s : State σ} (hinv : AwInv a s)
    {T : Nat} (hT : T ∈ Bal.balLstTys) {L : BitVec 64} (hfit : Fits a.Γ0 (.ptr T) L) :
    (MemSafe.rd s.memory (L + BitVec.ofNat 64 8)).toNat * lstE T ≤ heapEnd - heapBase := by
  obtain ⟨Γ', p', hG, -, hE, -, -⟩ := hinv
  have hGc := csE_g hc hG
  obtain ⟨o, ho, hob, hot⟩ := BalEnc.fits_ext hE hfit
  have hTb : o.ty ∈ Bal.balLstTys := by rw [hot]; exact hT
  have hko : o.ty ∈ lstTys := Bal.balLst_in_lst hTb
  obtain ⟨pp, -, hord, hLay, -, -, -, hW⟩ := hGc
  obtain ⟨-, -, hok⟩ := lstHooks_guestR.get Γ' s o hko (hW o ho)
  obtain ⟨-, hNC, -, x, hx, -, hxt, hxs⟩ := hok
  have hxA : x.ty = tLSTAb := Bal.lstAb_of_larr hTb hxt
  obtain ⟨-, -, -, -, hlive⟩ := hLay.1 x hx
  have hreg : (guestC.ty x.ty).region = .heap := by rw [hxA]; decide
  rw [hreg] at hlive
  simp only [Region.Live] at hlive
  unfold Ptrs.Ordered at hord
  have hET : lstE o.ty = lstE T := by rw [hot]
  have hN : Hooks.lN s.memory o = MemSafe.rd s.memory (L + BitVec.ofNat 64 8) := by
    unfold Hooks.lN Obj.cell; rw [hob]
  rw [hN] at hNC
  rw [hET] at hxs
  have hmul : (MemSafe.rd s.memory (L + BitVec.ofNat 64 8)).toNat * lstE T ≤ x.size := by
    have := Nat.mul_le_mul_right (lstE T) hNC
    rw [Nat.mul_comm (lstE T)] at hxs; omega
  omega

abbrev lst40MaxP2 : Nat := 6291456
abbrev lst24MaxN : Nat := 10485760
abbrev lst16MaxN : Nat := 15728640

private def cntMu (N : BitVec 64) (i : MlS) (u : State σ) : Nat :=
  match u.locals.lookup i with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

private theorem while_less_N {i n : MlS} {body : ProgHOL 64} {N : BitVec 64} {M B : Nat}
    (hN : N.toNat ≤ M) (hM : M < 2 ^ 63)
    (hb : Cost σ guestCtx body B)
    (hStep : Steps σ i (· + 1#64) body) (hKeep : Keeps σ n body) :
    Inv.CostP σ guestCtx
      (fun u => u.locals.lookup n = some (.val (.word N)) ∧
        ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
      (.while (.cmp .less (lv i) (lv n)) body) ((M + 1) * (B + 1)) := by
  refine Inv.costP_while
    (I := fun u => u.locals.lookup n = some (.val (.word N)) ∧
      ∃ I : BitVec 64, u.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
    (cntMu N i) M (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
  · intro u _ ⟨⟨hn, I, hi, hIle⟩, w, hw, hw0⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : I.toNat < N.toNat := by
      have hne : I ≠ N := by rintro rfl; simp [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    have hEx : LoopExit (evaluateHOLFiniteState u body).1 := by rcases hexit with h | h <;> simp [LoopExit, h]
    have hi1 := hStep u I hi hexit
    have hn1 := (hKeep u hEx).trans hn
    refine ⟨hn1, I + 1#64, hi1, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  · intro u _ ⟨_, I, hi, _⟩ _
    simp only [cntMu, hi]; omega
  · intro k u _ ⟨⟨hn, I, hi, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : I.toNat < N.toNat := by
      have hne : I ≠ N := by rintro rfl; simp [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      have : I.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h)
      omega
    have hi1 := hStep u I hi hexit
    simp only [cntMu, hi] at hk; simp only [cntMu, hi1]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega

private theorem wrapS_cost_G {a : AwE σ} (hK : AwOK a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {hl b c : MlS} {k : ProgHOL 64} {fs fk : List Fct} {UB Bk : Nat} (hUB : UB ≤ 2 ^ 59)
    (hxf : ∀ f ∈ fs, hl ∉ f.vars)
    (hbc : ∀ m, Hs fs m → ∃ B C : BitVec 64, m.lookup b = some (.val (.word B)) ∧
      m.lookup c = some (.val (.word C)) ∧ a.h0 ≤ B.toNat ∧ B.toNat + 9 ≤ C.toNat ∧ C.toNat ≤ UB)
    (hnew : ∀ (m : Helpers.Locals) (B C B' : BitVec 64), Hs fs m → m.lookup b = some (.val (.word B)) →
      m.lookup c = some (.val (.word C)) → B.toNat + 1 ≤ B'.toNat → B'.toNat ≤ C.toNat →
      B'.toNat ≤ B0 → Hs fk (m.update (b, .val (.word B'))))
    (hk : Inv.CostP σ guestCtx (APre a (Hs fk)) k Bk) :
    Inv.CostP σ guestCtx (APre a (Hs fs)) (MemSafe.BalEnc.wrapS hl b c k) (Bnm.wrapCostFast + Bk) := by
  have hC := SourceCost.guestCtx_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  unfold MemSafe.BalEnc.wrapS
  refine Inv.CostP.mono (B := 1 + AcceptedBalEncodeCore.cL +
      ((1 + CopyS.copyPriceT + 0) + ((1 + 21 + 0) + (0 + Bk)))) ?_
    (by unfold Bnm.wrapCostFast; generalize CopyS.copyPriceT = cp; omega)
  refine FourthEncoderCallerRules.costP_decCallH hK
    (asp_of_footRet hK (footRet_list_header_len hC) (fun vs x hx => hx.elim))
    (Inv.calleeCostP_of_calleeCost hcal.rlp_list_header_len)
    (fx := [Fct.bd hl 1 9]) hxf (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s vs v st hL hvs hRet _
    obtain ⟨B, C, hB, hCc, -, -, -⟩ := hbc _ hL
    obtain ⟨v0, vs', rfl, hv0, -⟩ := evs_cons_inv hvs
    rw [ev_subE (s := ({ s with locals := s.locals } : State σ)) hB hCc] at hv0; cases hv0
    have hv := hRet _ rfl; subst hv
    have hH := hdrLen_le (n := (C - (B + BitVec.ofNat 64 9)).toNat) (BitVec.isLt _)
    have hHH : (BitVec.ofNat 64 (hdrLen (C - (B + BitVec.ofNat 64 9)).toNat)).toNat =
        hdrLen (C - (B + BitVec.ofNat 64 9)).toNat := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    exact hs_cons (bd_new _ _ _ (by omega) (by omega)) (hs_nil _)
  · let R3 : BitVec 64 → BitVec 64 → BitVec 64 → Prop := fun HL B C =>
      C.toNat - (B.toNat + 9) = 0 ∨ B.toNat + HL.toNat + (C.toNat - (B.toNat + 9)) ≤ domTop + 64
    have hfs' : ∀ m, Hs (Fct.bd hl 1 9 :: fs) m → Hs fs m :=
      fun m h => hs_mono h (fun f hf => List.mem_cons_of_mem _ hf)
    have hhl : ∀ m, Hs (Fct.bd hl 1 9 :: fs) m → Bd m hl 1 9 := fun m h => h _ (List.mem_cons_self ..)
    refine FourthEncoderCallerRules.costP_seqA (L' := Hs (Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs))
      (Ret := fun _ => False)
      (Inv.costP_of_cost (AcceptedBalEncodeCore.callD_cost CopyS.memcpy_costT))
      (hoareG_callAs hK (asp_memcpy hK hC hA hT) ?_ ?_) ?_
    · intro s2 _ hP2 vs hvs _
      obtain ⟨B, C, hB, hCc, h1, h2, h3⟩ := hbc _ (hfs' _ hP2.2)
      obtain ⟨HL, hHL, g1, g2⟩ := hhl _ hP2.2
      obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs
      rw [ev_add2 (ev_lw hB) (ev_lw hHL)] at e1; rw [ev_add2 (ev_lw hB) (ev_cw _ 9)] at e2
      rw [ev_subE hB hCc] at e3; cases e1; cases e2; cases e3
      exact ⟨B + HL, C - (B + BitVec.ofNat 64 9), rfl, rfl, by bv_omega, by bv_omega⟩
    · intro s2 vs v st hL hvs hRet
      obtain ⟨B, C, hB, hCc, h1, h2, h3⟩ := hbc _ (hfs' _ hL)
      obtain ⟨HL, hHL, g1, g2⟩ := hhl _ hL
      obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs
      rw [ev_add2 (ev_lw hB) (ev_lw hHL)] at e1; rw [ev_add2 (ev_lw hB) (ev_cw _ 9)] at e2
      rw [ev_subE hB hCc] at e3; cases e1; cases e2; cases e3
      have hr := hRet (B + HL) (C - (B + BitVec.ofNat 64 9)) rfl rfl
      refine hs_cons ⟨HL, B, C, hHL, hB, hCc, ?_⟩ hL
      show C.toNat - (B.toNat + 9) = 0 ∨ B.toNat + HL.toNat + (C.toNat - (B.toNat + 9)) ≤ domTop + 64
      rcases hr with hr | hr
      · left; bv_omega
      · right; bv_omega
    refine FourthEncoderCallerRules.costP_seqA
      (L' := Hs (Fct.bd b 0 (domTop + 7) :: Fct.rel3 hl b c R3 :: Fct.bd hl 1 9 :: fs))
      (Ret := fun _ => False)
      (Inv.costP_of_cost (AcceptedBalEncodeCore.callD_cost RlpSmall.rlp_encode_list_header_cost))
      (hoareG_callAs hK (asp_writer hK (footRet_encode_list_headerA hC hA hT)) ?_ ?_) ?_
    · intro s2 _ hP2 vs hvs _
      obtain ⟨B, C, hB, hCc, h1, h2, h3⟩ := hbc _ (hfs' _ (hs_mono hP2.2 (fun f hf => List.mem_cons_of_mem _ hf)))
      obtain ⟨v1, vs', rfl, e1, -⟩ := evs_cons_inv hvs
      rw [ev_lw hB] at e1; cases e1
      exact ⟨B, rfl, h1, by bv_omega⟩
    · intro s2 vs v st hL hvs hRet
      obtain ⟨B, C, hB, hCc, h1, h2, h3⟩ := hbc _ (hfs' _ (hs_mono hL (fun f hf => List.mem_cons_of_mem _ hf)))
      obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
      rw [ev_lw hB] at e1; rw [ev_subE hB hCc] at e2; cases e1; cases e2
      have hr := (hRet B (C - (B + BitVec.ofNat 64 9)) rfl rfl).1
      unfold InD at hr
      exact hs_cons ⟨B, hB, Nat.zero_le _, by omega⟩ hL
    refine FourthEncoderCallerRules.costP_seqA (L' := Hs fk) (Ret := fun _ => False)
      (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun s _ hL v hv => ?_) hk
    have hL' : Hs (Fct.bd hl 1 9 :: fs) s.locals :=
      hs_mono hL (fun f hf => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf))
    obtain ⟨B, C, hB, hCc, h1, h2, h3⟩ := hbc _ (hfs' _ hL')
    obtain ⟨HL, hHL, g1, g2⟩ := hhl _ hL'
    obtain ⟨X0, Y0, Z0, hX0, hY0, hZ0, hR⟩ := hL (Fct.rel3 hl b c R3) (by simp)
    obtain ⟨B1, hB1, -, hB1'⟩ := hL (Fct.bd b 0 (domTop + 7)) (by simp)
    rw [hHL] at hX0; rw [hB] at hY0 hB1; rw [hCc] at hZ0
    cases hX0; cases hY0; cases hZ0; cases hB1
    rw [ev_add3 (ev_lw hB) (ev_lw hHL) (ev_subE hB hCc)] at hv; cases hv
    refine hnew s.locals B C _ (hfs' _ hL') hB hCc (by bv_omega) (by bv_omega) ?_
    have hdt : domTop = 2 ^ 40 := rfl
    show (B + (HL + (C - (B + BitVec.ofNat 64 9)))).toNat ≤ B0
    rcases hR with hR | hR <;> bv_omega

/-! ## 4. Fast `slotBody`, `listSec`, `keysSec`, and `bal_encode_account` -/

def slotBodyPriceG : Nat :=
  1 + Htab.bGetFast +
    ((1 + sortPriceN lst40MaxP2 40) +
      (1 + U256FromBeFast.bU256FromBe32 +
        ((1 + RlpPutFast.bRlpPutU256Fast) +
          (0 + ((lst40MaxP2 + 1) * (Bnm.entryCostSmall + 1) + (Bnm.wrapCostFast + (Bnm.wrapCostFast + 0)))))))

theorem slotBody_cost_G {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {ex : List Fct} (hSc : scf a.Γ0 ∈ ex) :
    Inv.CostP σ guestCtx (APre a (Hs (sJ a.h0 B0 ex))) MemSafe.BalEnc.slotBody slotBodyPriceG := by
  unfold MemSafe.BalEnc.slotBody slotBodyPriceG
  -- slot
  refine Inv.costP_dec fun s1 _ h1 vSlot _ hshSlot => ?_
  obtain ⟨WSlot, rfl⟩ := val_of_shapeEq_one hshSlot
  -- m = htab_get(sc, slot)
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (asp_htab_get hK hc) ?_
  · rintro _ _ rfl vs1 hvs1 cal1
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs1
    obtain ⟨SC, hSC, hfit⟩ := h1.2 (scf a.Γ0) (by simp [sJ, hSc])
    have hSC1 : (setVarHOLFinite bSlot (.val (.word WSlot)) s1).locals.lookup bSc =
        some (.val (.word SC)) := (lk_set_ne _ _ (by decide)).trans hSC
    rw [ev_lv, hSC1] at e1; cases e1
    have hSl : ev (setVarHOLFinite bSlot (.val (.word WSlot)) s1) (lv bSlot) =
        some (.val (.word WSlot)) := by rw [ev_lv]; exact lk_set_self _ _ _
    rw [hSl] at e2; cases e2
    exact awInv_findPre hc (awInv_entry hK (awInv_same hK h1.1 rfl rfl rfl rfl) cal1)
      (th := tHTl32) (by decide) (by decide) hfit
  · rintro _ _ rfl vs1 hvs1 cal1 vM stM hRM _ hshM
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs1
    obtain ⟨SC, hSC, hfit⟩ := h1.2 (scf a.Γ0) (by simp [sJ, hSc])
    have hSC1 : (setVarHOLFinite bSlot (.val (.word WSlot)) s1).locals.lookup bSc =
        some (.val (.word SC)) := (lk_set_ne _ _ (by decide)).trans hSC
    rw [ev_lv, hSC1] at e1; cases e1
    have hSl : ev (setVarHOLFinite bSlot (.val (.word WSlot)) s1) (lv bSlot) =
        some (.val (.word WSlot)) := by rw [ev_lv]; exact lk_set_self _ _ _
    rw [hSl] at e2; cases e2
    obtain ⟨hinvM, hretM⟩ := hRM (awInv_entry hK (awInv_same hK h1.1 rfl rfl rfl rfl) cal1)
      ⟨SC, WSlot, rfl, hfit⟩ vM rfl
    obtain ⟨Am, Bm, rfl⟩ := rstruct_of_shape' hshM
    have hBm : (Am ≠ 0 → Fits a.Γ0 (.ptr tLSTc) Bm) ∧ (Am = 0 → Bm = 0) := hretM Am Bm rfl
    -- l = m.1
    refine Inv.costP_dec fun s2 _ hs2 vL hvL _ => ?_
    subst hs2
    have hM2 : ev (setVarHOLFinite bM (.rStruct [.val (.word Am), .val (.word Bm)])
        { stM with locals := (setVarHOLFinite bSlot (.val (.word WSlot)) s1).locals }) (lv bM) =
        some (.rStruct [.val (.word Am), .val (.word Bm)]) := by rw [ev_lv]; exact lk_set_self _ _ _
    rw [ev_rfield hM2 1] at hvL; cases hvL
    -- n = lds (l + 8)
    refine Inv.costP_dec fun s3 hs3 hs3eq vN hvN _ => ?_
    subst hs3eq
    obtain ⟨wN, hwN, hdN, rfl⟩ := Struct.ev_load1_inv hvN
    have hL3 : (setVarHOLFinite bL (.val (.word Bm))
        (setVarHOLFinite bM (.rStruct [.val (.word Am), .val (.word Bm)])
          { stM with locals := (setVarHOLFinite bSlot (.val (.word WSlot)) s1).locals })).locals.lookup bL =
        some (.val (.word Bm)) := lk_set_self _ _ _
    rw [ev_add2 (by rw [ev_lv]; exact hL3) (ev_cw _ 8)] at hwN; cases hwN
    have hFitBm : Fits a.Γ0 (.ptr tLSTc) Bm := by
      by_cases hA0 : Am = 0
      · exfalso
        have hB0 : Bm = 0 := hBm.2 hA0
        subst hB0
        have := nullSafe_guestCtx _ (hs3.2.1 ▸ hdN)
        revert this; simp [heapBase]
      · exact hBm.1 hA0
    set N : BitVec 64 := MemSafe.rd stM.memory (Bm + BitVec.ofNat 64 8)
    have hNle : N.toNat ≤ lst40MaxP2 := by
      have hmul := balLst_len_bound hc hinvM (T := tLSTc) (by decide) hFitBm
      have h40 : lstE tLSTc = 40 := by decide
      have hspan : heapEnd - heapBase = 251658240 := by decide
      rw [h40, hspan] at hmul; change N.toNat * 40 ≤ 251658240 at hmul; unfold lst40MaxP2; omega
    -- lp = lds (l + 0)
    refine Inv.costP_dec fun s4 _ hs4 vLp _ _ => ?_
    subst hs4
    -- sort_elems(lp, n, 40, 0, tmp)
    refine Inv.costP_seq (R := fun u => u.locals.lookup bN = some (.val (.word N))) ?_ ?_ ?_
    · refine Inv.costP_callD (sort_costP_Nmax (Nmax := lst40MaxP2) (M := 40)
        (by decide) (by decide) (by decide)) ?_
      rintro t _ rfl vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [ev_lv] at ha2
      simp only [setVarHOLFinite, lookup_update_ne _ _ (by decide : bLp ≠ bN), lookup_update_self] at ha2
      cases ha2
      rw [ev_cw] at ha3; cases ha3
      exact ⟨N, 40#64, rfl, rfl, fun _ => hNle, by decide, by decide⟩
    · refine hoare_callD (funSpec_true _) fun t _ ht _ _ _ _ _ _ _ _ => ?_
      subst ht
      exact (lk_set_ne _ _ (by decide : bLp ≠ bN)).trans (lk_set_self _ _ _)
    -- r = q + 9
    refine Inv.costP_dec fun s5 _ hN5 vR _ _ => ?_
    -- sv = u256_from_be(slot, 32)
    refine Band.costP_decCall (U256FromBeFast.u256_from_be_cost32 (σ := σ)) ?_ (funSpec_true _) ?_
    · rintro t _ rfl vs2 hvs2 _
      obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [ev_cw] at ha2; cases ha2
      exact ⟨v1, 32#64, rfl, by decide⟩
    · rintro _ _ rfl _ _ _ vSv stSv _ _ _
      have hN6 : (setVarHOLFinite bSv vSv { stSv with locals := (setVarHOLFinite bR vR s5).locals }).locals.lookup bN =
          some (.val (.word N)) := (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hN5)
      -- w = rlp_put_u256(r, sv)
      refine Inv.costP_seq (R := fun u => u.locals.lookup bN = some (.val (.word N)))
        (Inv.costP_of_cost (AcceptedBalEncodeCore.callW_cost RlpPutFast.rlp_put_u256_cost))
        (hoare_callA (funSpec_true _) fun t _ ht _ _ _ _ _ _ _ _ _ => by
          subst ht; exact (lk_set_ne _ _ (by decide)).trans hN6) ?_
      -- r = r + w
      refine Inv.costP_seq (R := fun u => u.locals.lookup bN = some (.val (.word N)))
        (Inv.costP_of_cost (cost_assign _ _ _))
        (hoare_assign fun t _ hNt _ _ _ _ => (lk_set_ne _ _ (by decide)).trans hNt) ?_
      -- cs = r + 9
      refine Inv.costP_dec fun s7 _ hN7 vCs _ _ => ?_
      -- j = 0
      refine Inv.costP_dec fun s8 _ hs8 vJ hvJ _ => ?_
      subst hs8
      rw [ev_cw] at hvJ; cases hvJ
      -- entryLoop ; wrapS ; wrapS ; i = i + 1
      refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (Bnm.wrapS_cost_fast hcal (Bnm.wrapS_cost_fast hcal (cost_assign _ _ _))))
      refine (while_less_N hNle (by decide)
        (Bnm.entryBody_slot_cost_small hcal (i := bJ) (b := bCs) (lp := bLp) (e := bE) (c := bC) (hl := bHl) (E := 40)
          (by decide) (by decide) (by decide) (by decide) (by decide))
        (stepsB_sound bJ true _ (by rfl)) (keepsB_sound bN _ (by rfl))).pre ?_
      rintro t _ rfl
      exact ⟨(lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hN7),
        0#64, lk_set_self _ _ _, Nat.zero_le _⟩

/-! ### 4b. Tiny `rlp_put_u256` (`118` ticks) + `entryBody_slot_cost_tiny` (`~200` ticks) + `slotBody_amort` -/

private theorem rlp_encode_bytes_cost32 :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes")
      (fun vs _ => ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 32) 41 := by
  intro vs body callee rs hl s hs ⟨hloc, N, hN0, hN32⟩ hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN0
  subst hN0
  have hn0 : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hcp : Inv.CostP σ guestCtx (fun u => u.locals.lookup (nm "n") = some (.val (.word N)))
      rebBody (0 + (1 + 20 + ((1 + Copy.Tiny.tinyCopy 32 + 0) + 0))) := by
    unfold rebBody
    refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "n") = some (.val (.word N)))
      (Inv.costP_of_cost (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip))
      (fun u _ hu _ hr => (keepsB_sound (σ := σ) (nm "n") _ (by decide) u (Or.inl hr)).trans hu) ?_
    refine Spec.Mpt.costP_decCall RlpSmall.rlp_write_header_cost (funSpec_true _) fun u _ hu _ _ _ v1 st1 _ _ => ?_
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 32) (by decide) guestCtx_code) ?_
    rintro t _ rfl vs2 hvs2 _
    obtain ⟨_, _, v3, rfl, -, -, e3⟩ := evs_three hvs2
    have hun : (setVarHOLFinite (nm "h") v1 { st1 with locals := u.locals }).locals.lookup (nm "n") =
        some (.val (.word N)) := (lk_set_ne _ _ (by decide)).trans hu
    change ev _ (lv (nm "n")) = _ at e3
    rw [ev_lw hun] at e3; cases e3
    exact ⟨N, rfl, hN32⟩
  have htc : Copy.Tiny.tinyCopy 32 = 19 := by decide +kernel
  exact (hcp.mono (by rw [htc])) s hs hn0 hg

def bRlpPutU256Tiny : Nat := 121

private theorem rlp_put_u256_cost_tiny :
    CalleeCost σ guestCtx (nm "rlp_put_u256") bRlpPutU256Tiny := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two RlpPutFast.code_rlp_put_u256 (by decide) hl
  apply Inv.cost_of_costP_true
  unfold MemSafe.Rec.putUBody
  have cMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have cAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have cRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  have hcp : Inv.CostP σ guestCtx (fun _ => True)
      (.decCall (nm "mark") .one (nm "heap_mark") []
        (.decCall (nm "tmp") .one (nm "alloc") [cw 32]
          (.decCall (nm "n") .one (nm "u256_to_be_min") [lv (nm "v"), lv (nm "tmp")]
            (.decCall (nm "w") .one (nm "rlp_encode_bytes") [lv (nm "dst"), lv (nm "tmp"), lv (nm "n")]
              (.seq (.call (some (none, none)) (nm "heap_release") [lv (nm "mark")])
                (.return (lv (nm "w"))))))))
      (1 + 0 + (1 + 2 + (1 + 72 + (1 + 41 + ((1 + 0 + 0) + 0))))) := by
    refine Spec.Mpt.costP_decCall cMark (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
    refine Spec.Mpt.costP_decCall cAlloc (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
    refine Spec.Mpt.costP_decCall RlpPutFast.u256_to_be_min_cost RlpPutFast.u256_to_be_min_spec fun _ _ _ _ _ _ v _ hR _ => ?_
    obtain ⟨n, rfl, hn32⟩ := hR v rfl
    refine FourthConditionalCallCost.costP_decCall rlp_encode_bytes_cost32 ?_
      (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
    · rintro u _ rfl vs' hvs' _
      obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
      obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
      obtain ⟨c, r3, rfl, hc3, h3⟩ := evs_cons_inv h2
      rw [evs_nil] at h3; cases h3
      rw [ev_lv, lk_set_self] at hc3; cases hc3
      exact ⟨n, rfl, hn32⟩
    · exact Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) cRel (by intro _ _ _ _ h; cases h)) (cost_return _))
  exact hcp.mono (by unfold bRlpPutU256Tiny; omega)

def entryCostTiny : Nat := 5 + 20 + bRlpPutU256Tiny + AcceptedBalEncodeCore.cL + Copy.Tiny.tinyCopy 50 + 21

private theorem entryBody_slot_cost_tiny (hc : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {i b lp e c hl : MlS} {E : Nat}
    (hcb : c ≠ b) (hwb : bW ≠ b) (hwc : bW ≠ c) (hhb : hl ≠ b) (hhc : hl ≠ c) :
    Cost σ guestCtx (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])
      entryCostTiny := by
  apply Inv.cost_of_costP_true
  unfold MemSafe.BalEnc.entryBody MemSafe.BalEnc.stepW MemSafe.BalEnc.wrapS
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun s _ _ vc hvc _ => ?_
  obtain ⟨B, c9, hB, h9, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hvc
  change ev s (cw 9) = some (.val (.word c9)) at h9
  rw [ev_cw] at h9; cases h9
  let Q0 (d : BitVec 64) (t : State σ) : Prop :=
    t.locals.lookup b = some (.val (.word B)) ∧
    t.locals.lookup c = some (.val (.word (B + 9#64 + d)))
  have hcp : Inv.CostP σ guestCtx (Q0 0)
      (.seq (callW (nm "rlp_encode_word") [lv c, .load .one (lv e)])
        (.seq (.assign .local c (.op .add [lv c, lv bW]))
          (.seq (callW (nm "rlp_put_u256") [lv c, ld4 e 8])
            (.seq (.assign .local c (.op .add [lv c, lv bW]))
              (.decCall hl .one (nm "rlp_list_header_len") [MemSafe.BalEnc.subE c b]
                (.seq (callD (nm "memcpy") [.op .add [lv b, lv hl], .op .add [lv b, cw 9], MemSafe.BalEnc.subE c b])
                  (.seq (callD (nm "rlp_encode_list_header") [lv b, MemSafe.BalEnc.subE c b])
                    (.seq (.assign .local b (.op .add [lv b, lv hl, MemSafe.BalEnc.subE c b]))
                      (.assign .local i (.op .add [lv i, cw 1]))))))))))
      ((1 + 20 + 0) + (0 + ((1 + bRlpPutU256Tiny + 0) + (0 +
        (1 + AcceptedBalEncodeCore.cL + ((1 + Copy.Tiny.tinyCopy 50 + 0) + ((1 + 21 + 0) + (0 + 0)))))))) := by
    refine Inv.costP_seq (R := fun u => ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ Q0 0 u ∧ u.locals.lookup bW = some (.val (.word w1)))
      (Inv.costP_of_cost (cost_call (Bh := 0) RlpPutFast.rlp_encode_word_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
    · refine hoare_callA RlpPutFast.rlp_encode_word_spec
        fun u _ ⟨huB, huC⟩ _ _ _ v _ hR _ _ _ => ?_
      obtain ⟨w1, rfl, hw1⟩ := hR v rfl
      exact ⟨w1, hw1, ⟨(lk_set_ne _ _ hwb).trans huB, (lk_set_ne _ _ hwc).trans huC⟩, lk_set_self _ _ _⟩
    refine Inv.costP_seq (R := fun u => ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ Q0 w1 u)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · refine hoare_assign fun u _ ⟨w1, hw1, ⟨huB, huC⟩, huW⟩ v hv _ _ => ?_
      rw [ev_add2 (ev_lw huC) (ev_lw huW)] at hv; cases hv
      refine ⟨w1, hw1, (lk_set_ne _ _ hcb).trans huB, ?_⟩
      simpa [BitVec.add_zero] using lk_set_self u c (.val (.word (B + 9#64 + 0 + w1)))
    refine Inv.costP_seq (R := fun u => ∃ w1 w2 : BitVec 64, w1.toNat ≤ 9 ∧ w2.toNat ≤ 41 ∧ Q0 w1 u ∧ u.locals.lookup bW = some (.val (.word w2)))
      (Inv.costP_of_cost (cost_call (Bh := 0) rlp_put_u256_cost_tiny (by intro _ _ _ _ h; cases h))) ?_ ?_
    · refine hoare_callA RlpPutFast.rlp_put_u256_spec
        fun u _ ⟨w1, hw1, huB, huC⟩ _ _ _ v _ hR _ _ _ => ?_
      obtain ⟨w2, rfl, hw2⟩ := hR v rfl
      exact ⟨w1, w2, hw1, hw2, ⟨(lk_set_ne _ _ hwb).trans huB, (lk_set_ne _ _ hwc).trans huC⟩, lk_set_self _ _ _⟩
    refine Inv.costP_seq (R := fun u => ∃ d : BitVec 64, d.toNat ≤ 50 ∧ Q0 d u)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · refine hoare_assign fun u _ ⟨w1, w2, hw1, hw2, ⟨huB, huC⟩, huW⟩ v hv _ _ => ?_
      rw [ev_add2 (ev_lw huC) (ev_lw huW)] at hv; cases hv
      refine ⟨w1 + w2, by rw [BitVec.toNat_add_of_lt (by omega)]; omega, (lk_set_ne _ _ hcb).trans huB, ?_⟩
      rw [← BitVec.add_assoc]; exact lk_set_self _ _ _
    refine Spec.Mpt.costP_decCall hc.rlp_list_header_len (funSpec_true _) fun u _ ⟨d, hd, huB, huC⟩ _ _ _ v1 st1 _ _ => ?_
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) RlpSmall.rlp_encode_list_header_cost (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))
    refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (σ := σ) (M := 50) (by decide) guestCtx_code) ?_
    rintro t _ rfl vs' hvs' _
    obtain ⟨_, _, v3, rfl, -, -, e3⟩ := evs_three hvs'
    have htB : (setVarHOLFinite hl v1 { st1 with locals := u.locals }).locals.lookup b = some (.val (.word B)) :=
      (lk_set_ne _ _ hhb).trans huB
    have htC : (setVarHOLFinite hl v1 { st1 with locals := u.locals }).locals.lookup c = some (.val (.word (B + 9#64 + d))) :=
      (lk_set_ne _ _ hhc).trans huC
    have hsub : ev (setVarHOLFinite hl v1 { st1 with locals := u.locals }) (MemSafe.BalEnc.subE c b) = some (.val (.word d)) := by
      unfold MemSafe.BalEnc.subE
      rw [ev_sub2 (ev_lw htC) (ev_add2 (ev_lw htB) (ev_cw _ 9))]
      congr 3; bv_omega
    rw [hsub] at e3; cases e3
    exact ⟨d, rfl, hd⟩
  refine (hcp.mono (by unfold entryCostTiny; omega)).pre fun t _ ht => ?_
  subst ht
  refine ⟨(lk_set_ne _ _ hcb).trans hB, ?_⟩
  simpa [BitVec.add_zero] using lk_set_self s c (.val (.word (B + 9#64)))

private theorem amortN_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    {P : State σ → Prop} {Post : State σ → State σ → Prop}
    (hk : ∀ s : State σ, InCtx s guestCtx → P s → ∀ v : ValueHOL 64, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      (evaluateHOLFiniteState (setVarHOLFinite x v s) k).1 = none →
      Post s { (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 with
        locals := (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2.locals.resVarEq (x, s.locals.lookup x) }) :
    ∀ s : State σ, InCtx s guestCtx → P s → (evaluateHOLFiniteState s (.dec x sh e k)).1 = none →
      Post s (evaluateHOLFiniteState s (.dec x sh e k)).2 := by
  intro s hs hP hn
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]
  dsimp only
  split
  · intro hn; cases hn
  · rename_i v hv
    split
    · rename_i hsh
      intro hn
      exact hk s hs hP v hv hsh hn
    · intro hn; cases hn

private theorem amortN_seq {p1 p2 : ProgHOL 64} {P : State σ → Prop} {R Post : State σ → State σ → Prop}
    (h1 : ∀ s : State σ, InCtx s guestCtx → P s → (evaluateHOLFiniteState s p1).1 = none →
      R s (evaluateHOLFiniteState s p1).2)
    (h2 : ∀ s t1 : State σ, InCtx s guestCtx → InCtx t1 guestCtx → P s → R s t1 →
      (evaluateHOLFiniteState t1 p2).1 = none → Post s (evaluateHOLFiniteState t1 p2).2) :
    ∀ s : State σ, InCtx s guestCtx → P s → (evaluateHOLFiniteState s (.seq p1 p2)).1 = none →
      Post s (evaluateHOLFiniteState s (.seq p1 p2)).2 := by
  intro s hs hP hn
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p1 p2)]
  dsimp only
  cases he1 : evaluateHOLFiniteState s p1 with
  | mk r1 t1 =>
    cases r1 with
    | some _ => intro hn; cases hn
    | none =>
      dsimp only; intro hn
      have hr1 := h1 s hs hP (by rw [he1])
      rw [he1] at hr1; dsimp only at hr1
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval (X := guestCtx) hs p1; rw [he1] at this; exact this
      exact h2 s t1 hs ht1 hP hr1 hn

private theorem amortN_decCall {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {P : State σ → Prop} {Pre : List (ValueHOL 64) → State σ → Prop}
    {SpecR : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {B : Nat} {Post : State σ → State σ → Prop}
    (hc : Inv.CalleeCostP σ guestCtx f Pre B)
    (hpre : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ cal, Pre vs (callEntryStateHOLFinite s cal))
    (hsp : FunSpec σ guestCtx f SpecR)
    (hk : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ cal v st, SpecR vs (callEntryStateHOLFinite s cal) (.returned v) st →
      s.clock ≤ st.clock + (1 + B) → InCtx st guestCtx →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).1 = none →
      Post s { (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 with
        locals := (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2.locals.resVarEq (x, s.locals.lookup x) }) :
    ∀ s : State σ, InCtx s guestCtx → P s → (evaluateHOLFiniteState s (.decCall x sh f args k)).1 = none →
      Post s (evaluateHOLFiniteState s (.decCall x sh f args k)).2 := by
  intro s hs hP hn
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]
  dsimp only
  split
  · intro hn; cases hn
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro hn; cases hn
    · rename_i bd cal rs hlk
      split
      · intro hn; cases hn
      · rename_i hclk0
        cases he1 : evaluateHOLFiniteState (callEntryStateHOLFinite s cal) bd with
        | mk r1 t1 =>
          cases r1 with
          | none => intro hn; cases hn
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hn
                have hsh1 : shapeEqHOL (shapeOfHOLExact v) sh = true := (Bool.and_eq_true _ _ |>.mp hsh).1
                have hclk1 := hc vs bd cal rs hlk (callEntryStateHOLFinite s cal) hs
                  ⟨rfl, hpre s hs hP vs hvs cal⟩ (by rw [he1]; simp [Good])
                rw [he1] at hclk1; dsimp only at hclk1
                have hce : (callEntryStateHOLFinite s cal).clock + 1 = s.clock := by
                  simp [callEntryStateHOLFinite]; omega
                have hsr := hsp vs bd cal rs hlk (callEntryStateHOLFinite s cal) hs rfl (.returned v) (by rw [he1])
                rw [he1] at hsr; dsimp only at hsr
                have ht1 : InCtx t1 guestCtx := by
                  have := inCtx_eval (X := guestCtx) (s := callEntryStateHOLFinite s cal) hs bd
                  rw [he1] at this; exact this
                exact hk s hs hP vs hvs cal v t1 hsr (by omega) ht1 hsh1 hn
              · intro hn; cases hn
            | _ => intro hn; cases hn

private theorem slotBody_tail_amort {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {s : State σ} {N Q0 R1 : BitVec 64}
    (hs : InCtx s guestCtx) (hAw : AwInv a s)
    (hN : s.locals.lookup bN = some (.val (.word N))) (hNle : N.toNat ≤ lst40MaxP2)
    (hJ : s.locals.lookup bJ = some (.val (.word 0#64)))
    (hQ : s.locals.lookup bQ = some (.val (.word Q0)))
    (hR : s.locals.lookup bR = some (.val (.word R1)))
    (hCs : s.locals.lookup bCs = some (.val (.word (R1 + 9#64))))
    (hQlo : a.h0 ≤ Q0.toNat) (hQR : Q0.toNat + 10 ≤ R1.toNat) (hRhi : R1.toNat ≤ B0)
    (hn : (evaluateHOLFiniteState s
      (.seq (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8])
        (MemSafe.BalEnc.wrapS bHl2 bR bCs (MemSafe.BalEnc.wrapS bHl3 bQ bR (.assign .local bI (.op .add [lv bI, cw 1])))))).1 = none) :
    ∃ Q' : BitVec 64,
      (evaluateHOLFiniteState s
        (.seq (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8])
          (MemSafe.BalEnc.wrapS bHl2 bR bCs (MemSafe.BalEnc.wrapS bHl3 bQ bR (.assign .local bI (.op .add [lv bI, cw 1])))))).2.locals.lookup bQ =
        some (.val (.word Q')) ∧
      Q0.toNat + 3 + 3 * N.toNat ≤ Q'.toNat ∧ Q'.toNat ≤ BalCursorAmort.domTopTight ∧
      s.clock ≤ (evaluateHOLFiniteState s
        (.seq (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8])
          (MemSafe.BalEnc.wrapS bHl2 bR bCs (MemSafe.BalEnc.wrapS bHl3 bQ bR (.assign .local bI (.op .add [lv bI, cw 1])))))).2.clock +
        ((N.toNat + 1) * (entryCostTiny + 1) + 2 * (Q'.toNat - Q0.toNat) + 80 + 2 * AcceptedBalEncodeCore.cL) := by
  have hB0v : B0 = 2 ^ 40 + 128 := rfl
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  cases hel : evaluateHOLFiniteState s (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8]) with
  | mk rl tl =>
    cases rl with
    | some _ => intro hn; cases hn
    | none =>
      dsimp only; intro hn
      have heln : (evaluateHOLFiniteState s (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8])).1 = none := by rw [hel]
      have htl_ctx : InCtx tl guestCtx := by
        have := inCtx_eval (X := guestCtx) hs (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8])
        rw [hel] at this; exact this
      have htl_clk : s.clock ≤ tl.clock + (N.toNat + 1) * (entryCostTiny + 1) := by
        have hel' : evaluateHOLFiniteState s (.while (.cmp .less (lv bJ) (lv bN))
            (MemSafe.BalEnc.entryBody bJ bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8])) = (none, tl) := hel
        have hwl := while_less_N (M := N.toNat) le_rfl (by unfold lst40MaxP2 at hNle; omega)
          (entryBody_slot_cost_tiny hcal (i := bJ) (b := bCs) (lp := bLp) (e := bE) (c := bC) (hl := bHl) (E := 40)
            (by decide) (by decide) (by decide) (by decide) (by decide))
          (stepsB_sound bJ true _ (by rfl)) (keepsB_sound bN _ (by rfl))
          s hs ⟨hN, 0#64, hJ, Nat.zero_le _⟩ (by rw [hel']; simp [Good])
        rw [hel'] at hwl; exact hwl
      have hR19 : (R1 + 9#64).toNat = R1.toNat + 9 := by bv_omega
      obtain ⟨Cs1, hCs1, hCs1lo, hCs1hi⟩ := BalCursorAmort.slotEntryLoop_advance hK hc
        (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
        (by decide) (by decide) (by decide) (by decide) hcal
        (keepsB_sound bN _ (by rfl)) (stepsB_sound bJ true _ (by rfl)) (noContB_sound _ (by rfl))
        N.toNat s N 0#64 (R1 + 9#64) hs hAw hN (by unfold lst40MaxP2 at hNle; omega)
        hJ (Nat.zero_le _) (by simp) hCs (by omega) (by omega) heln
      rw [hel] at hCs1; dsimp only at hCs1
      have htl_Q : tl.locals.lookup bQ = some (.val (.word Q0)) := by
        have hk := keepsB_sound (σ := σ) bQ (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8]) (by decide) s (Or.inl heln)
        rw [hel] at hk; exact hk.trans hQ
      have htl_R : tl.locals.lookup bR = some (.val (.word R1)) := by
        have hk := keepsB_sound (σ := σ) bR (MemSafe.BalEnc.entryLoop bJ bN bCs bLp bE bC bHl 40 (nm "rlp_put_u256") [ld4 bE 8]) (by decide) s (Or.inl heln)
        rw [hel] at hk; exact hk.trans hR
      -- First wrap: `wrapS bHl2 bR bCs (...)`
      obtain ⟨HL2, s2, hHL2a, hHL2b, hs2_clk, hs2_ctx, hs2_loc, hs2_n, hs2_eq, _⟩ :=
        BalCursorAmort.wrapS_step (by decide) (by decide) (by decide) hcal htl_ctx htl_R hCs1 (by omega) (by omega) hn
      set R2 : BitVec 64 := R1 + HL2 + (Cs1 - (R1 + 9#64))
      have hR2nat : R2.toNat = R1.toNat + HL2.toNat + (Cs1.toNat - (R1.toNat + 9)) := by
        show (R1 + HL2 + (Cs1 - (R1 + 9#64))).toNat = _; bv_omega
      have hs2_Q : s2.locals.lookup bQ = some (.val (.word Q0)) := by
        rw [hs2_loc]; show (setVarHOLFinite _ _ _).locals.lookup _ = _
        rw [lk_set_ne _ _ (by decide)]; show (setVarHOLFinite _ _ _).locals.lookup _ = _
        rw [lk_set_ne _ _ (by decide)]; exact htl_Q
      have hs2_R : s2.locals.lookup bR = some (.val (.word R2)) := by
        rw [hs2_loc]; exact lk_set_self _ _ _
      -- Second wrap: `wrapS bHl3 bQ bR (bI = bI + 1)`
      obtain ⟨HL3, s3, hHL3a, hHL3b, hs3_clk, hs3_ctx, hs3_loc, hs3_n, hs3_eq, hQ'ram⟩ :=
        BalCursorAmort.wrapS_step (by decide) (by decide) (by decide) hcal hs2_ctx hs2_Q hs2_R (by omega) (by omega) hs2_n
      set Q' : BitVec 64 := Q0 + HL3 + (R2 - (Q0 + 9#64))
      have hQ'tight : Q'.toNat ≤ BalCursorAmort.domTopTight := hQ'ram (by omega)
      have hQ'nat : Q'.toNat = Q0.toNat + HL3.toNat + (R2.toNat - (Q0.toNat + 9)) := by
        show (Q0 + HL3 + (R2 - (Q0 + 9#64))).toNat = _; bv_omega
      have hinc_clk : s3.clock ≤ (evaluateHOLFiniteState s3 (.assign .local bI (.op .add [lv bI, cw 1]))).2.clock + 0 :=
        ((cost_assign .local bI (.op .add [lv bI, cw 1])) s3 hs3_ctx (by rw [hs3_n]; simp [Good])).1
      have hs3_Q : s3.locals.lookup bQ = some (.val (.word Q')) := by
        rw [hs3_loc]; exact lk_set_self _ _ _
      have hinc_Q : (evaluateHOLFiniteState s3 (.assign .local bI (.op .add [lv bI, cw 1]))).2.locals.lookup bQ =
          some (.val (.word Q')) :=
        (keepsB_sound (σ := σ) bQ _ (by decide) s3 (Or.inl hs3_n)).trans hs3_Q
      have h0nat : (0#64 : BitVec 64).toNat = 0 := rfl
      rw [h0nat, Nat.sub_zero] at hCs1lo
      rw [hs2_eq, hs3_eq]
      refine ⟨Q', ?_, by omega, by omega, ?_⟩
      · dsimp only
        rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide)]
        exact hinc_Q
      · dsimp only; omega

abbrev slotPhiK : Nat := 2600
abbrev slotBnG : Nat := 12000

private theorem slotBody_amort {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {ex : List Fct} (hSc : scf a.Γ0 ∈ ex) (hTmp : wd bTmp ∈ ex)
    {s : State σ} {Q0 : BitVec 64} (hs : InCtx s guestCtx)
    (hP : APre a (Hs (sJ a.h0 B0 ex)) s)
    (hQ0 : s.locals.lookup bQ = some (.val (.word Q0)))
    (hn : (evaluateHOLFiniteState s MemSafe.BalEnc.slotBody).1 = none) :
    ∃ Q' : BitVec 64,
      (evaluateHOLFiniteState s MemSafe.BalEnc.slotBody).2.locals.lookup bQ = some (.val (.word Q')) ∧
      Q'.toNat ≤ BalCursorAmort.domTopTight ∧
      s.clock + slotPhiK * (BalCursorAmort.domTopTight - Q'.toNat) ≤
        (evaluateHOLFiniteState s MemSafe.BalEnc.slotBody).2.clock + slotPhiK * (BalCursorAmort.domTopTight - Q0.toNat) + slotBnG := by
  have hB0v : B0 = 2 ^ 40 + 128 := rfl
  have hQ0bd : a.h0 ≤ Q0.toNat ∧ Q0.toNat ≤ B0 + 16 := by
    obtain ⟨w, hw, h1, h2⟩ := hP.2 (Fct.bd bQ a.h0 (B0 + 16)) (by simp [sJ, cf])
    rw [hQ0] at hw; cases hw; exact ⟨h1, h2⟩
  obtain ⟨SC, hSC, hfitSC⟩ := hP.2 (scf a.Γ0) (by simp [sJ, hSc])
  obtain ⟨Tm, hTm, -, -⟩ := hP.2 (wd bTmp) (by simp [sJ, hTmp])
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := writerOK_put hK (by rw [hc.C, hc.H]; exact put_cs)
  obtain ⟨RetP, hAspP, hRetP⟩ := hwP
  let PostS : State σ → State σ → Prop := fun _ t =>
    ∃ Q' : BitVec 64, t.locals.lookup bQ = some (.val (.word Q')) ∧ Q'.toNat ≤ BalCursorAmort.domTopTight ∧
      s.clock + slotPhiK * (BalCursorAmort.domTopTight - Q'.toNat) ≤ t.clock + slotPhiK * (BalCursorAmort.domTopTight - Q0.toNat) + slotBnG
  have postS_res : ∀ {x : MlS} {o : Option (ValueHOL 64)} {t : State σ}, x ≠ bQ →
      PostS s t → PostS s { t with locals := t.locals.resVarEq (x, o) } := by
    intro x o t hx ⟨Q', hQ', hhi, hclk⟩
    exact ⟨Q', by dsimp only; rw [lookup_resVarEq_ne _ _ hx]; exact hQ', hhi, hclk⟩
  show PostS s (evaluateHOLFiniteState s MemSafe.BalEnc.slotBody).2
  unfold MemSafe.BalEnc.slotBody at hn ⊢
  -- 1. dec bSlot
  refine amortN_dec (P := fun u => s = u) (Post := PostS) ?_ s hs rfl hn
  rintro _ _ rfl vSlot _ hshSlot hn1
  obtain ⟨WSlot, rfl⟩ := val_of_shapeEq_one hshSlot
  set s1 := setVarHOLFinite bSlot (.val (.word WSlot)) s
  have hs1_sc : s1.locals.lookup bSc = some (.val (.word SC)) := (lk_set_ne _ _ (by decide)).trans hSC
  have hs1_sl : s1.locals.lookup bSlot = some (.val (.word WSlot)) := lk_set_self _ _ _
  have hs1_q : s1.locals.lookup bQ = some (.val (.word Q0)) := (lk_set_ne _ _ (by decide)).trans hQ0
  have hs1_tmp : s1.locals.lookup bTmp = some (.val (.word Tm)) := (lk_set_ne _ _ (by decide)).trans hTm
  have hs1_aw : AwInv a s1 := awInv_same hK hP.1 rfl rfl rfl rfl
  -- 2. decCall bM = htab_get(bSc, bSlot)
  refine postS_res (by decide) ?_
  refine amortN_decCall (P := fun u => s1 = u) (Post := PostS) (Htab.htab_get_cost_fast (σ := σ)) ?_ (asp_htab_get hK hc) ?_ s1 hs rfl hn1
  · rintro _ _ rfl vs1 hvs1 cal1
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs1
    rw [ev_lw hs1_sc] at e1; rw [ev_lw hs1_sl] at e2; cases e1; cases e2
    exact awInv_findPre hc (awInv_entry hK hs1_aw cal1) (th := tHTl32) (by decide) (by decide) hfitSC
  · rintro _ _ rfl vs1 hvs1 cal1 vM stM hRM hclkM hctxM hshM hn2
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs1
    rw [ev_lw hs1_sc] at e1; rw [ev_lw hs1_sl] at e2; cases e1; cases e2
    obtain ⟨hinvM, hretM⟩ := hRM (awInv_entry hK hs1_aw cal1) ⟨SC, WSlot, rfl, hfitSC⟩ vM rfl
    obtain ⟨Am, Bm, rfl⟩ := rstruct_of_shape' hshM
    have hBm : (Am ≠ 0 → Fits a.Γ0 (.ptr tLSTc) Bm) ∧ (Am = 0 → Bm = 0) := hretM Am Bm rfl
    set s2 := setVarHOLFinite bM (.rStruct [.val (.word Am), .val (.word Bm)]) { stM with locals := s1.locals }
    -- 3. dec bL = bM.1
    refine postS_res (by decide) ?_
    refine amortN_dec (P := fun u => s2 = u) (Post := PostS) ?_ s2 hctxM rfl hn2
    rintro _ _ rfl vL hvL _ hn3
    have hM2 : ev s2 (lv bM) = some (.rStruct [.val (.word Am), .val (.word Bm)]) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    rw [ev_rfield hM2 1] at hvL; cases hvL
    set s3 := setVarHOLFinite bL (.val (.word Bm)) s2
    -- 4. dec bN = lds (bL + 8)
    refine postS_res (by decide) ?_
    refine amortN_dec (P := fun u => s3 = u) (Post := PostS) ?_ s3 hctxM rfl hn3
    rintro _ hs3 rfl vN hvN _ hn4
    obtain ⟨wN, hwN, hdN, rfl⟩ := Struct.ev_load1_inv hvN
    rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 8)] at hwN; cases hwN
    have hFitBm : Fits a.Γ0 (.ptr tLSTc) Bm := by
      by_cases hA0 : Am = 0
      · exfalso; have hB0z : Bm = 0 := hBm.2 hA0; subst hB0z
        have := nullSafe_guestCtx _ (hs3.2.1 ▸ hdN); revert this; simp [heapBase]
      · exact hBm.1 hA0
    set N : BitVec 64 := MemSafe.rd stM.memory (Bm + BitVec.ofNat 64 8)
    have hNle : N.toNat ≤ lst40MaxP2 := by
      have hmul := balLst_len_bound hc hinvM (T := tLSTc) (by decide) hFitBm
      have h40 : lstE tLSTc = 40 := by decide
      have hspan : heapEnd - heapBase = 251658240 := by decide
      rw [h40, hspan] at hmul; change N.toNat * 40 ≤ 251658240 at hmul; unfold lst40MaxP2; omega
    set s4 := setVarHOLFinite bN (.val (.word N)) s3
    -- 5. dec bLp = lds (bL + 0)
    refine postS_res (by decide) ?_
    refine amortN_dec (P := fun u => s4 = u) (Post := PostS) ?_ s4 hctxM rfl hn4
    rintro _ _ rfl vLp hvLp _ hn5
    obtain ⟨wLp, hwLp, -, rfl⟩ := Struct.ev_load1_inv hvLp
    have hs4_l : s4.locals.lookup bL = some (.val (.word Bm)) :=
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    rw [ev_add2 (ev_lw hs4_l) (ev_cw _ 0)] at hwLp; cases hwLp
    set LP : BitVec 64 := MemSafe.rd stM.memory (Bm + BitVec.ofNat 64 0)
    set s5 := setVarHOLFinite bLp (.val (.word LP)) s4
    have hs5_n : s5.locals.lookup bN = some (.val (.word N)) :=
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    have hs5_lp : s5.locals.lookup bLp = some (.val (.word LP)) := lk_set_self _ _ _
    have hs5_q : s5.locals.lookup bQ = some (.val (.word Q0)) := by
      show (setVarHOLFinite _ _ _).locals.lookup _ = _
      simp only [s5, s4, s3, s2, setVarHOLFinite]
      rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide),
        lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide)]
      exact hs1_q
    have hs5_tmp : s5.locals.lookup bTmp = some (.val (.word Tm)) := by
      show (setVarHOLFinite _ _ _).locals.lookup _ = _
      simp only [s5, s4, s3, s2, setVarHOLFinite]
      rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide),
        lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide)]
      exact hs1_tmp
    have hs5_aw : AwInv a s5 := awInv_same hK hinvM rfl rfl rfl rfl
    -- 6. sort_elems(bLp, bN, 40, 0, bTmp)
    refine postS_res (by decide) ?_
    refine amortN_seq (P := fun u => s5 = u) (Post := PostS)
      (R := fun _ t6 => AwInv a t6 ∧ t6.locals = s5.locals ∧ s5.clock ≤ t6.clock + (1 + sortPriceN_lin (max 1 N.toNat) 40)) ?_ ?_ s5 hctxM rfl hn5
    · rintro _ hs5' rfl hn_sort
      have hsort_c : s5.clock ≤ (evaluateHOLFiniteState s5 (callD (nm "sort_elems") [lv bLp, lv bN, cw 40, cw 0, lv bTmp])).2.clock + (1 + sortPriceN_lin (max 1 N.toNat) 40) := by
        have hcp := Inv.costP_callD (args := [lv bLp, lv bN, cw 40, cw 0, lv bTmp])
          (sort_costP_Nmax_lin (Nmax := max 1 N.toNat) (M := 40)
            (by omega) (by unfold lst40MaxP2 at hNle; omega) (by decide) (by unfold lst40MaxP2 at hNle; omega))
          (P := fun t => s5 = t) (by
            rintro t _ rfl vs2 hvs2 _
            obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
            obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
            obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
            rw [ev_lw hs5_n] at ha2; cases ha2; rw [ev_cw] at ha3; cases ha3
            exact ⟨N, 40#64, rfl, rfl, by omega, by decide, by decide⟩)
        have hn_sort' : (evaluateHOLFiniteState s5 (.call (some (none, none)) (nm "sort_elems") [lv bLp, lv bN, cw 40, cw 0, lv bTmp])).1 = none := hn_sort
        exact hcp s5 hs5' rfl (by rw [hn_sort']; simp [Good])
      have hsort_aw : AwInv a (evaluateHOLFiniteState s5 (callD (nm "sort_elems") [lv bLp, lv bN, cw 40, cw 0, lv bTmp])).2 := by
        have hG := hoareG_callAsP hK (asp_sort_list hK hc)
          (P := fun t => s5 = t) (L := fun _ => True) (L' := fun _ => True) (Ret' := fun _ => False)
          (fun _ _ ht => by subst ht; exact ⟨hs5_aw, trivial⟩)
          (fun t _ ht vs2 hvs2 _ => by
            subst ht
            obtain ⟨v1, v2, v3, v4, v5, rfl, e1, e2, e3, e4, e5⟩ := evs_five hvs2
            rw [ev_lw hs5_lp] at e1; rw [ev_lw hs5_n] at e2; rw [ev_cw] at e3 e4; rw [ev_lw hs5_tmp] at e5
            cases e1; cases e2; cases e3; cases e4; cases e5
            exact ⟨Bm, tLSTc, Tm, by decide, hFitBm, rfl⟩)
          (fun _ _ _ _ _ _ _ => trivial)
        have hn_sort' : (evaluateHOLFiniteState s5 (.call (some (none, none)) (nm "sort_elems") [lv bLp, lv bN, cw (lstE tLSTc), cw 0, lv bTmp])).1 = none := hn_sort
        exact ((hG s5 hs5' rfl (by rw [hn_sort']; simp [Good])).2.1 hn_sort').1
      have hsort_loc : (evaluateHOLFiniteState s5 (callD (nm "sort_elems") [lv bLp, lv bN, cw 40, cw 0, lv bTmp])).2.locals = s5.locals := by
        cases hse : evaluateHOLFiniteState s5 (callD (nm "sort_elems") [lv bLp, lv bN, cw 40, cw 0, lv bTmp]) with
        | mk rs ts =>
          rw [hse] at hn_sort; dsimp only at hn_sort; subst hn_sort
          have hse' : evaluateHOLFiniteState s5 (.call (some (none, none)) (nm "sort_elems") [lv bLp, lv bN, cw 40, cw 0, lv bTmp]) = (none, ts) := hse
          have := Spec.hoare_callD (funSpec_true (σ := σ) (X := guestCtx) (f := nm "sort_elems"))
            (args := [lv bLp, lv bN, cw 40, cw 0, lv bTmp])
            (P := fun t => s5 = t) (Q := fun _ t => t.locals = s5.locals)
            (fun _ _ ht _ _ _ _ _ _ _ => by subst ht; rfl) s5 hs5' rfl (by rw [hse']; trivial)
          rw [hse'] at this; exact this
      exact ⟨hsort_aw, hsort_loc, hsort_c⟩
    · rintro _ t6 _ ht6 rfl ⟨hAw6, hloc6, hclk6⟩ hn6
      have ht6_q : t6.locals.lookup bQ = some (.val (.word Q0)) := by rw [hloc6]; exact hs5_q
      have ht6_n : t6.locals.lookup bN = some (.val (.word N)) := by rw [hloc6]; exact hs5_n
      -- 7. dec bR = bQ + 9
      refine amortN_dec (P := fun u => t6 = u) (Post := PostS) ?_ t6 ht6 rfl hn6
      rintro _ _ rfl vR hvR _ hn7
      rw [ev_add2 (ev_lw ht6_q) (ev_cw _ 9)] at hvR; cases hvR
      set s7 := setVarHOLFinite bR (.val (.word (Q0 + 9#64))) t6
      have hs7_aw : AwInv a s7 := awInv_same hK hAw6 rfl rfl rfl rfl
      -- 8. decCall bSv = u256_from_be(bSlot, 32)
      refine postS_res (by decide) ?_
      refine amortN_decCall (P := fun u => s7 = u) (Post := PostS) (U256FromBeFast.u256_from_be_cost32 (σ := σ)) ?_ (asp_u256_from_be hK hc) ?_ s7 ht6 rfl hn7
      · rintro _ _ rfl vs2 hvs2 _
        obtain ⟨v1, v2, rfl, -, e2⟩ := evs_two hvs2
        rw [ev_cw] at e2; cases e2; exact ⟨v1, 32#64, rfl, by decide⟩
      · rintro _ _ rfl vs2 hvs2 cal2 vSv stSv hRSv hclkSv hctxSv _ hn8
        have hAwSv : AwInv a stSv := (hRSv (awInv_entry hK hs7_aw cal2) trivial vSv rfl).1
        set s8 := setVarHOLFinite bSv vSv { stSv with locals := s7.locals }
        have hs8_aw : AwInv a s8 := awInv_same hK hAwSv rfl rfl rfl rfl
        have hs8_q : s8.locals.lookup bQ = some (.val (.word Q0)) :=
          (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ht6_q)
        have hs8_r : s8.locals.lookup bR = some (.val (.word (Q0 + 9#64))) :=
          (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
        have hs8_n : s8.locals.lookup bN = some (.val (.word N)) :=
          (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ht6_n)
        -- 9. callW rlp_put_u256(bR, bSv) ; bR = bR + bW
        refine postS_res (by decide) ?_
        refine amortN_seq (P := fun u => s8 = u) (Post := PostS)
          (R := fun _ t9 => ∃ k1 : Nat, 1 ≤ k1 ∧ (Q0 + 9#64).toNat + k1 ≤ B0 ∧
            AwInv a t9 ∧ t9.locals = (setVarHOLFinite bW (.val (.word (BitVec.ofNat 64 k1))) s8).locals ∧
            s8.clock ≤ t9.clock + (1 + bRlpPutU256Tiny + 0)) ?_ ?_ s8 hctxSv rfl hn8
        · rintro _ hs8' rfl hn_put
          have hput_c : s8.clock ≤ (evaluateHOLFiniteState s8 (callW (nm "rlp_put_u256") [lv bR, lv bSv])).2.clock + (1 + bRlpPutU256Tiny + 0) := by
            have hn_put' : (evaluateHOLFiniteState s8 (.call (some (some (.local, wN), none)) (nm "rlp_put_u256") [lv bR, lv bSv])).1 = none := hn_put
            exact ((cost_call (Bh := 0) rlp_put_u256_cost_tiny (by intro _ _ _ _ h; cases h)) s8 hs8' (by rw [hn_put']; simp [Good])).1
          cases hp : evaluateHOLFiniteState s8 (callW (nm "rlp_put_u256") [lv bR, lv bSv]) with
          | mk rp tp =>
            rw [hp] at hn_put hput_c; dsimp only at hn_put hput_c; subst hn_put
            unfold callW at hp; rw [evaluateHOLFiniteState_eq_evaluate_def] at hp; dsimp only at hp
            split at hp; · cases hp
            rename_i vs3 hvs3
            rw [hs8'.1] at hp
            split at hp; · cases hp
            rename_i bd3 cal3 rs3 hlk3
            split at hp; · cases hp
            cases hr3 : evaluateHOLFiniteState (callEntryStateHOLFinite s8 cal3) bd3 with
            | mk rr3 tt3 =>
              rw [hr3] at hp
              cases rr3 with
              | none => cases hp
              | some rv3 =>
                cases rv3 with
                | returned vw3 =>
                  dsimp only at hp
                  split at hp
                  · split at hp
                    · cases hp
                      obtain ⟨va, vb, rfl, ea, -⟩ := evs_two hvs3
                      rw [ev_lw hs8_r] at ea; cases ea
                      have hsp3 := hAspP _ bd3 cal3 rs3 hlk3 (callEntryStateHOLFinite s8 cal3)
                        hs8' rfl (.returned vw3) (by rw [hr3]) (awInv_entry hK hs8_aw cal3)
                        ⟨Q0 + 9#64, rfl, by bv_omega, by bv_omega⟩ vw3 rfl
                      obtain ⟨k1, rfl, hk1, hle1, -⟩ := hRetP _ vw3 hsp3.2 _ rfl
                      rw [hr3] at hsp3; dsimp only at hsp3
                      exact ⟨k1, hk1, hle1, awInv_same hK hsp3.1 rfl rfl rfl rfl, rfl, hput_c⟩
                    · cases hp
                  · cases hp
                | _ => cases hp
        · rintro _ t9 _ ht9 rfl ⟨k1, hk1, hle1, hAw9, hloc9, hclk9⟩ hn9
          set R1 : BitVec 64 := Q0 + 9#64 + BitVec.ofNat 64 k1
          have hQ9 : (Q0 + 9#64).toNat = Q0.toNat + 9 := by bv_omega
          have hR1nat : R1.toNat = Q0.toNat + 9 + k1 := by
            show (Q0 + 9#64 + BitVec.ofNat 64 k1).toNat = _
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, hQ9,
              Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
          refine amortN_seq (P := fun u => t9 = u) (Post := PostS)
            (R := fun _ t10 => AwInv a t10 ∧
              t10.locals.lookup bQ = some (.val (.word Q0)) ∧
              t10.locals.lookup bN = some (.val (.word N)) ∧
              t10.locals.lookup bR = some (.val (.word R1)) ∧
              t9.clock ≤ t10.clock) ?_ ?_ t9 ht9 rfl hn9
          · rintro _ ht9' rfl hn_asg
            cases ha : evaluateHOLFiniteState t9 (.assign .local bR (.op .add [lv bR, lv bW])) with
            | mk ra ta =>
              rw [ha] at hn_asg; dsimp only at hn_asg; subst hn_asg
              have ht9_r : t9.locals.lookup bR = some (.val (.word (Q0 + 9#64))) := by
                rw [hloc9]; exact (lk_set_ne _ _ (by decide)).trans hs8_r
              have ht9_w : t9.locals.lookup bW = some (.val (.word (BitVec.ofNat 64 k1))) := by
                rw [hloc9]; exact lk_set_self _ _ _
              rw [evaluateHOLFiniteState_eq_evaluate_def] at ha; dsimp only at ha
              split at ha; · cases ha
              rename_i vadd hvadd
              have hvadd' : ev t9 (.op .add [lv bR, lv bW]) = some vadd := hvadd
              rw [ev_add2 (ev_lw ht9_r) (ev_lw ht9_w)] at hvadd'; cases hvadd'
              split at ha
              · cases ha
                refine ⟨awInv_same hK hAw9 rfl rfl rfl rfl, ?_, ?_, lk_set_self _ _ _, le_rfl⟩
                · show (setVarHOLFinite _ _ _).locals.lookup _ = _
                  rw [lk_set_ne _ _ (by decide), hloc9]; exact (lk_set_ne _ _ (by decide)).trans hs8_q
                · show (setVarHOLFinite _ _ _).locals.lookup _ = _
                  rw [lk_set_ne _ _ (by decide), hloc9]; exact (lk_set_ne _ _ (by decide)).trans hs8_n
              · cases ha
          · rintro _ t10 _ ht10 rfl ⟨hAw10, ht10_q, ht10_n, ht10_r, hclk10⟩ hn10
            -- 10. dec bCs = bR + 9
            refine amortN_dec (P := fun u => t10 = u) (Post := PostS) ?_ t10 ht10 rfl hn10
            rintro _ _ rfl vCs hvCs _ hn11
            rw [ev_add2 (ev_lw ht10_r) (ev_cw _ 9)] at hvCs; cases hvCs
            set s11 := setVarHOLFinite bCs (.val (.word (R1 + 9#64))) t10
            -- 11. dec bJ = 0
            refine postS_res (by decide) ?_
            refine amortN_dec (P := fun u => s11 = u) (Post := PostS) ?_ s11 ht10 rfl hn11
            rintro _ _ rfl vJ hvJ _ hn12
            rw [ev_cw] at hvJ; cases hvJ
            set s12 := setVarHOLFinite bJ (.val (.word 0#64)) s11
            have hs12_aw : AwInv a s12 := awInv_same hK hAw10 rfl rfl rfl rfl
            have hs12_n : s12.locals.lookup bN = some (.val (.word N)) :=
              (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ht10_n)
            have hs12_j : s12.locals.lookup bJ = some (.val (.word 0#64)) := lk_set_self _ _ _
            have hs12_q : s12.locals.lookup bQ = some (.val (.word Q0)) :=
              (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ht10_q)
            have hs12_r : s12.locals.lookup bR = some (.val (.word R1)) :=
              (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ht10_r)
            have hs12_cs : s12.locals.lookup bCs = some (.val (.word (R1 + 9#64))) :=
              (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
            obtain ⟨Q', hQ', hQ'lo, hQ'hi, hclk_tail⟩ := slotBody_tail_amort hK hc hcal
              (s := s12) ht10 hs12_aw hs12_n hNle hs12_j hs12_q hs12_r hs12_cs
              hQ0bd.1 (by omega) (by omega) hn12
            have hsort_lin := sortPriceN_lin_le_40 hNle
            have hec : entryCostTiny = 255 := by decide +kernel
            have hget : Htab.bGetFast ≤ 600 := by decide +kernel
            have hu256 : U256FromBeFast.bU256FromBe32 = 37 := by decide +kernel
            have hcL : AcceptedBalEncodeCore.cL = 67 := by decide +kernel
            have hput : bRlpPutU256Tiny = 121 := rfl
            have hclk_s12 : s12.clock = t10.clock := rfl
            have hclk_s8 : s8.clock = stSv.clock := rfl
            have hclk_s7 : s7.clock = t6.clock := rfl
            have hclk_s5 : s5.clock = stM.clock := rfl
            have hclk_s1 : s1.clock = s.clock := rfl
            refine postS_res (by decide) ⟨Q', hQ', by omega, ?_⟩
            unfold slotPhiK slotBnG
            rw [hec, hcL] at hclk_tail
            rw [hu256] at hclkSv
            rw [hput] at hclk9
            omega

/-- Generic fast cost for a sorted list section (`balSec`, `nonceSec`, `codeSec`). -/
def listSecPriceG (Nmax E EB : Nat) : Nat :=
  (1 + sortPriceN Nmax E + 0) + (0 + (0 + ((Nmax + 1) * (EB + 1) + Bnm.wrapCostFast)))

private theorem av_cons {f : Fct} {fs : List Fct} {x : MlS} (h1 : x ∉ f.vars) (h2 : Av fs x) :
    Av (f :: fs) x := fun g hg => by rcases List.mem_cons.mp hg with rfl | hg; exact h1; exact h2 g hg

private theorem av_append {fs1 fs2 : List Fct} {x : MlS} (h1 : Av fs1 x) (h2 : Av fs2 x) :
    Av (fs1 ++ fs2) x := fun g hg => by rcases List.mem_append.mp hg with hg | hg; exact h1 g hg; exact h2 g hg

private theorem av_nil {x : MlS} : Av [] x := fun _ h => absurd h (List.not_mem_nil)

private theorem av_pf {h0 P : Nat} {x : MlS} (h1 : x ≠ bP) (h2 : x ≠ bDst) : Av (pf h0 P) x :=
  av_cons (by simp [Fct.vars, h1]) (av_cons (by simp [Fct.vars, h1, h2]) av_nil)

private theorem av_cf {h0 P : Nat} {x : MlS} (h1 : x ≠ bP) (h2 : x ≠ bQ) : Av (cf bP bQ h0 P) x :=
  av_cons (by simp [Fct.vars, h2]) (av_cons (by simp [Fct.vars, h1, h2]) av_nil)

private theorem listSec_tail_cost_G {a : AwE σ} (hK : AwOK a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {E Nmax EB Bk : Nat} {l n lp e c hlE hlP : MlS} {f2 : MlS} {args2 : List (ExpHOL 64)}
    {k : ProgHOL 64} {Tt : Nat} {N : BitVec 64} {ex : List Fct}
    (hnm : SecNm l n lp e c hlE hlP) (hNle : N.toNat ≤ Nmax) (hNmax32 : Nmax < 2 ^ 32)
    (hex : ∀ f ∈ ex, ∀ x ∈ [bP, bQ, bI, bW, l, n, lp, e, c, hlE, hlP], x ∉ f.vars)
    (hw2 : WriterOK a guestCtx f2)
    (hBody : Cost σ guestCtx (MemSafe.BalEnc.entryBody bI bQ lp e c hlE E f2 args2) EB)
    (hStep : Steps σ bI (· + 1#64) (MemSafe.BalEnc.entryBody bI bQ lp e c hlE E f2 args2))
    (hKeepN : Keeps σ n (MemSafe.BalEnc.entryBody bI bQ lp e c hlE E f2 args2))
    (hk : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex))) k Bk) :
    Inv.CostP σ guestCtx
      (APre a (Hs (wd lp :: wd n :: Fct.eqv n N ::
        [Fct.prop l (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr Tt) L')] ++ (pf a.h0 B0 ++ ex))))
      (.seq (.assign .local bQ (.op .add [lv bP, cw 9]))
        (.seq (.assign .local bI (cw 0))
          (.seq (MemSafe.BalEnc.entryLoop bI n bQ lp e c hlE E f2 args2)
            (MemSafe.BalEnc.wrapS hlP bP bQ k))))
      (0 + (0 + ((Nmax + 1) * (EB + 1) + (Bnm.wrapCostFast + Bk)))) := by
  have hC := SourceCost.guestCtx_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hwW : WriterOK a guestCtx (nm "rlp_encode_word") := writerOK_word hK hC hA hT
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  have exa : ∀ x ∈ [bP, bQ, bI, bW, l, n, lp, e, c, hlE, hlP], Av ex x := fun x hx f hf => hex f hf x hx
  have hAv_fs0 : ∀ {x : MlS}, x ≠ lp → x ≠ n → x ≠ l → x ≠ bP → x ≠ bDst → Av ex x →
      Av (wd lp :: wd n :: Fct.eqv n N ::
        [Fct.prop l (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr Tt) L')] ++ (pf a.h0 B0 ++ ex)) x :=
    fun hlp hn hl hp hd hex' =>
      av_cons (by simp [wd, Fct.vars, hlp])
        (av_cons (by simp [wd, Fct.vars, hn])
          (av_cons (by simp [Fct.vars, hn])
            (av_append (av_cons (by simp [Fct.vars, hl]) av_nil)
              (av_append (av_pf hp hd) hex'))))
  let fs0 : List Fct := wd lp :: wd n :: Fct.eqv n N ::
    [Fct.prop l (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr Tt) L')] ++ (pf a.h0 B0 ++ ex)
  let fs1 : List Fct := cf bP bQ a.h0 (B0 + 9) ++ fs0
  let fs2 : List Fct := Fct.eqv bI 0#64 :: wd bI :: fs1
  let fs3 : List Fct := wd bI :: fs1
  have hAv_bQ : Av fs0 bQ := hAv_fs0 hnm.lp_bQ.symm hnm.n_bQ.symm hnm.l_bQ.symm (by decide) (by decide) (exa bQ (by simp))
  have hAv_bI : Av fs1 bI := av_append (av_cf (by decide) (by decide))
    (hAv_fs0 hnm.lp_bI.symm hnm.n_bI.symm hnm.l_bI.symm (by decide) (by decide) (exa bI (by simp)))
  have hAv_fs3 : ∀ {x : MlS}, x ≠ bI → x ≠ bP → x ≠ bQ → x ≠ lp → x ≠ n → x ≠ l → x ≠ bDst → Av ex x → Av fs3 x :=
    fun hi hp hq hlp hn hl hd hex' =>
      av_cons (by simp [wd, Fct.vars, hi])
        (av_append (av_cf hp hq) (hAv_fs0 hlp hn hl hp hd hex'))
  -- q = p + 9
  refine FourthEncoderCallerRules.costP_seqA (L' := Hs fs1) (Ret := fun _ => False)
    (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun t _ hL v hv => ?_) ?_
  · obtain ⟨Pv, hPv, h1p, h2p⟩ := hL (Fct.bd bP a.h0 B0) (by simp [pf])
    rw [ev_add2 (ev_lw hPv) (ev_cw _ 9)] at hv; cases hv
    exact hs_append (hs_cf_new (by decide) hPv (by omega) (by omega) (by omega)) (hs_upd hAv_bQ hL)
  -- i = 0
  refine FourthEncoderCallerRules.costP_seqA (L' := Hs fs2) (Ret := fun _ => False)
    (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun t _ hL v hv => ?_) ?_
  · rw [ev_cw] at hv; cases hv
    exact hs_cons (lookup_update_self _ _ _) (hs_cons (bd_wd _ _ _) (hs_upd hAv_bI hL))
  -- entryLoop
  have hELHoare : HoareG σ guestCtx (APre a (Hs fs2))
      (MemSafe.BalEnc.entryLoop bI n bQ lp e c hlE E f2 args2) (AQ a (Hs fs3) (fun _ => False)) := by
    refine hoareG_preA (L' := Hs fs3) ?_ (fun m hm => hs_mono hm (fun f hf => List.mem_cons_of_mem _ hf))
    refine hoareG_entryLoop hK hC hA hT (PB := B0 + 9) hnm.c_bQ hnm.c_bW.symm (by decide) hnm.hlE_bQ hnm.c_hlE.symm hw2 hwW
      (hAv_fs3 hnm.e_bI hnm.e_bP hnm.e_bQ hnm.lp_e.symm hnm.n_e.symm hnm.l_e.symm hnm.e_bDst (exa e (by simp)))
      (hAv_fs3 hnm.c_bI hnm.c_bP hnm.c_bQ hnm.lp_c.symm hnm.n_c.symm hnm.l_c.symm hnm.c_bDst (exa c (by simp)))
      (hAv_fs3 hnm.hlE_bI hnm.hlE_bP hnm.hlE_bQ hnm.lp_hlE.symm hnm.n_hlE.symm hnm.l_hlE.symm hnm.hlE_bDst (exa hlE (by simp)))
      (hAv_fs3 (by decide) (by decide) (by decide) hnm.lp_bW.symm hnm.n_bW.symm hnm.l_bW.symm (by decide) (exa bW (by simp)))
      (by simp [fs3, fs1, cf]) (by omega) (by omega) ?_ (by simp [fs3]) ?_
    · intro f hf hv W hW
      have hAv : Av (wd bI :: fs0) bQ := av_cons (by simp [wd, Fct.vars]; decide) hAv_bQ
      have hf' : f ∈ cf bP bQ a.h0 (B0 + 9) ∨ f ∈ wd bI :: fs0 := by
        simp only [fs3, fs1, List.mem_cons, List.mem_append] at hf ⊢
        rcases hf with rfl | h1 | h2
        · exact Or.inr (Or.inl rfl)
        · exact Or.inl h1
        · exact Or.inr (Or.inr h2)
      rcases hf' with h | h
      · simp only [cf, List.mem_cons, List.not_mem_nil, or_false] at h
        rcases h with rfl | rfl
        · exact ⟨rfl, hW⟩
        · exact ⟨rfl, by decide⟩
      · exact absurd hv (hAv f h)
    · intro f hf hv
      simp only [fs3, List.mem_cons] at hf
      rcases hf with rfl | h
      · rfl
      · exact absurd hv (hAv_bI f h)
  have hELCost : Inv.CostP σ guestCtx (APre a (Hs fs2))
      (MemSafe.BalEnc.entryLoop bI n bQ lp e c hlE E f2 args2) ((Nmax + 1) * (EB + 1)) := by
    unfold MemSafe.BalEnc.entryLoop
    refine (while_less_N hNle (by omega) hBody hStep hKeepN).pre ?_
    intro t _ hP
    exact ⟨hP.2 (Fct.eqv n N) (by simp [fs2, fs1, fs0]), 0#64, hP.2 (Fct.eqv bI 0#64) (by simp [fs2]), Nat.zero_le _⟩
  refine FourthEncoderCallerRules.costP_seqA (L' := Hs fs3) (Ret := fun _ => False) hELCost hELHoare ?_
  -- wrapS hlP bP bQ k
  have hAv_hlP : Av fs3 hlP :=
    hAv_fs3 hnm.hlP_bI hnm.hlP_bP hnm.hlP_bQ hnm.lp_hlP.symm hnm.n_hlP.symm hnm.l_hlP.symm hnm.hlP_bDst (exa hlP (by simp))
  refine wrapS_cost_G hK hcal (UB := B0 + 9) (by omega) hAv_hlP ?_ ?_ hk
  · intro m hm
    obtain ⟨B, hB, hB1, hB2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [fs3, fs1, fs0, pf])
    obtain ⟨C, hC', hC1, hC2⟩ := hm (Fct.bd bQ a.h0 (B0 + 9)) (by simp [fs3, fs1, cf])
    obtain ⟨B', C', hB', hC'', hrel⟩ := hm (Fct.rel bP bQ) (by simp [fs3, fs1, cf])
    rw [hB] at hB'; cases hB'; rw [hC'] at hC''; cases hC''
    exact ⟨B, C, hB, hC', hB1, hrel, hC2⟩
  · intro m B C B' hm hB hCc h1 h2 h3
    obtain ⟨B1, hBB, hB1, hB2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [fs3, fs1, fs0, pf])
    rw [hB] at hBB; cases hBB
    obtain ⟨D, B2, hD, hB2', hrel⟩ := hm (Fct.rel bDst bP) (by simp [fs3, fs1, fs0, pf])
    rw [hB] at hB2'; cases hB2'
    refine hs_append (hs_cons ⟨B', lookup_update_self _ _ _, by omega, by omega⟩
      (hs_cons ⟨D, B', by rw [lookup_update_ne _ _ (by decide)]; exact hD,
        lookup_update_self _ _ _, by omega⟩ (hs_nil _))) ?_
    exact hs_upd (exa bP (by simp)) (hs_mono hm (fun f hf => by simp [fs3, fs1, fs0, hf]))

private theorem listSec_cost_G {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {off E Nmax EB Bk : Nat} {l n lp e c hlE hlP : MlS} {f2 : MlS} {args2 : List (ExpHOL 64)}
    {k : ProgHOL 64}
    (hnm : SecNm l n lp e c hlE hlP) {Tt : Nat} (hTt : Tt ∈ Bal.balLstTys) (hE : lstE Tt = E)
    (hE1 : 1 ≤ E) (hE40 : E ≤ 40) (hNmax1 : 1 ≤ Nmax) (hNmax32 : Nmax < 2 ^ 32)
    (hdiv : (heapEnd - heapBase) / E ≤ Nmax)
    {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD)
    (hslot : (guestC.ty tAD).slot (off / 8) = .ptr Tt) (hoff : off % 8 = 0)
    (hmin : 8 * (off / 8) + 8 ≤ (guestC.ty tAD).minSz)
    {ex : List Fct} (hAd : Fct.eqv bAd A.base ∈ ex) (hTmp : wd bTmp ∈ ex)
    (hex : ∀ f ∈ ex, ∀ x ∈ [bP, bQ, bI, bW, l, n, lp, e, c, hlE, hlP], x ∉ f.vars)
    (hw2 : WriterOK a guestCtx f2)
    (hBody : Cost σ guestCtx (MemSafe.BalEnc.entryBody bI bQ lp e c hlE E f2 args2) EB)
    (hStep : Steps σ bI (· + 1#64) (MemSafe.BalEnc.entryBody bI bQ lp e c hlE E f2 args2))
    (hKeepN : Keeps σ n (MemSafe.BalEnc.entryBody bI bQ lp e c hlE E f2 args2))
    (hk : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex))) k Bk) :
    Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex)))
      (MemSafe.BalEnc.listSec off E l n lp e c hlE hlP f2 args2 k)
      (listSecPriceG Nmax E EB + Bk) := by
  have exa : ∀ x ∈ [bP, bQ, bI, bW, l, n, lp, e, c, hlE, hlP], Av ex x := fun x hx f hf => hex f hf x hx
  unfold MemSafe.BalEnc.listSec listSecPriceG
  refine Inv.CostP.mono (B := (1 + sortPriceN Nmax E + 0) + (0 + (0 + ((Nmax + 1) * (EB + 1) + (Bnm.wrapCostFast + Bk))))) ?_
    (by simp only [Nat.add_assoc, Nat.zero_add]; exact Nat.le_refl _)
  -- l = lds (ad + off)
  refine Inv.costP_dec fun s1 _ h1 vL hvL _ => ?_
  obtain ⟨wL, hwL, -, rfl⟩ := Struct.ev_load1_inv hvL
  have hAdv : s1.locals.lookup bAd = some (.val (.word A.base)) := h1.2 _ (List.mem_append_right _ hAd)
  rw [ev_add2 (ev_lw hAdv) (ev_cw _ off)] at hwL; cases hwL
  set L : BitVec 64 := MemSafe.rd s1.memory (A.base + BitVec.ofNat 64 off)
  have hFitL : Fits a.Γ0 (.ptr Tt) L := by
    have hobj := obj_field hc h1.1 hAm (k := off / 8) (by rw [hAty]; exact hmin)
    rw [hAty, hslot] at hobj
    have e1 : A.cell (off / 8) = A.base + BitVec.ofNat 64 off := by unfold Obj.cell; congr 2; omega
    rw [e1] at hobj; exact hobj
  have hNle : (MemSafe.rd s1.memory (L + BitVec.ofNat 64 8)).toNat ≤ Nmax := by
    have hmul := balLst_len_bound hc h1.1 hTt hFitL
    rw [hE] at hmul
    have hq := (Nat.le_div_iff_mul_le (by omega : 0 < E)).mpr hmul
    omega
  set N : BitVec 64 := MemSafe.rd s1.memory (L + BitVec.ofNat 64 8)
  -- n = lds (l + 8)
  refine Inv.costP_dec fun s2 _ hs2 vN hvN _ => ?_
  subst hs2
  obtain ⟨wN, hwN, -, rfl⟩ := Struct.ev_load1_inv hvN
  have hL2 : (setVarHOLFinite l (.val (.word L)) s1).locals.lookup l = some (.val (.word L)) := lk_set_self _ _ _
  rw [ev_add2 (ev_lw hL2) (ev_cw _ 8)] at hwN; cases hwN
  -- lp = lds (l + 0)
  refine Inv.costP_dec fun s3 _ hs3 vLp hvLp _ => ?_
  subst hs3
  obtain ⟨wLp, hwLp, -, rfl⟩ := Struct.ev_load1_inv hvLp
  have hL3 : (setVarHOLFinite n (.val (.word N)) (setVarHOLFinite l (.val (.word L)) s1)).locals.lookup l =
      some (.val (.word L)) := (lk_set_ne _ _ hnm.l_n.symm).trans (lk_set_self _ _ _)
  have hNmem : MemSafe.rd (setVarHOLFinite l (.val (.word L)) s1).memory (L + BitVec.ofNat 64 8) = N := rfl
  rw [hNmem] at hwLp
  rw [ev_add2 (ev_lw hL3) (ev_cw _ 0)] at hwLp; cases hwLp
  set LP : BitVec 64 := MemSafe.rd s1.memory (L + BitVec.ofNat 64 0)
  let fs0 : List Fct := wd lp :: wd n :: Fct.eqv n N ::
    [Fct.prop l (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr Tt) L')] ++ (pf a.h0 B0 ++ ex)
  have hAv_l : Av (pf a.h0 B0 ++ ex) l := av_append (av_pf hnm.l_bP hnm.l_bDst) (exa l (by simp))
  have hAv_n : Av (pf a.h0 B0 ++ ex) n := av_append (av_pf hnm.n_bP hnm.n_bDst) (exa n (by simp))
  have hAv_lp : Av (pf a.h0 B0 ++ ex) lp := av_append (av_pf hnm.lp_bP hnm.lp_bDst) (exa lp (by simp))
  have hAP0 : APre a (Hs fs0)
      (setVarHOLFinite lp (.val (.word LP)) (setVarHOLFinite n (.val (.word N)) (setVarHOLFinite l (.val (.word L)) s1))) := by
    refine ⟨awInv_same hK h1.1 rfl rfl rfl rfl, ?_⟩
    refine hs_append (hs_cons (bd_wd _ _ _) (hs_cons (bd_upd hnm.n_lp.symm (bd_wd _ _ _))
      (hs_cons (by simp only [Fct.holds, setVarHOLFinite]; rw [lookup_update_ne _ _ hnm.n_lp.symm]; exact lookup_update_self _ _ _)
        (hs_cons ⟨L, by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ hnm.l_lp.symm, lookup_update_ne _ _ hnm.l_n.symm]; exact lookup_update_self _ _ _, Or.inr hFitL⟩
          (hs_nil _))))) (hs_upd hAv_lp (hs_upd hAv_n (hs_upd hAv_l h1.2)))
  -- sort_elems
  have hSortCost : Inv.CostP σ guestCtx (APre a (Hs fs0))
      (callD (nm "sort_elems") [lv lp, lv n, cw E, cw 0, lv bTmp]) (1 + sortPriceN Nmax E + 0) := by
    refine Inv.costP_callD (sort_costP_Nmax (Nmax := Nmax) (M := E) hNmax1 hNmax32 (Nat.le_trans hE40 (by decide))) ?_
    intro t _ hP vs2 hvs2 _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    have hNt : t.locals.lookup n = some (.val (.word N)) :=
      hP.2 (Fct.eqv n N) (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_self ..)))
    rw [ev_lv, hNt] at ha2; cases ha2
    rw [ev_cw] at ha3; cases ha3
    have hE64 : (BitVec.ofNat 64 E).toNat = E := by
      rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt hE40 (by decide))
    exact ⟨N, BitVec.ofNat 64 E, rfl, rfl, fun _ => hNle, hE64.symm ▸ hE1, Nat.le_of_eq hE64⟩
  have hSortHoare : HoareG σ guestCtx
      (fun t => t = setVarHOLFinite lp (.val (.word LP)) (setVarHOLFinite n (.val (.word N)) (setVarHOLFinite l (.val (.word L)) s1)))
      (callD (nm "sort_elems") [lv lp, lv n, cw E, cw 0, lv bTmp]) (AQ a (Hs fs0) (fun _ => False)) := by
    refine hoareG_callAsP hK (asp_sort_list hK hc) (L := Hs fs0) (L' := Hs fs0)
      (fun t _ ht => by subst ht; exact hAP0) ?_ (fun _ _ _ _ hL _ _ => hL)
    intro t _ ht vs2 hvs2 _
    subst ht
    obtain ⟨v1, v2, v3, v4, v5, rfl, e1, e2, e3, e4, e5⟩ := evs_five hvs2
    have hLPt : (setVarHOLFinite lp (.val (.word LP)) (setVarHOLFinite n (.val (.word N)) (setVarHOLFinite l (.val (.word L)) s1))).locals.lookup lp =
        some (.val (.word LP)) := lk_set_self _ _ _
    have hNt : (setVarHOLFinite lp (.val (.word LP)) (setVarHOLFinite n (.val (.word N)) (setVarHOLFinite l (.val (.word L)) s1))).locals.lookup n =
        some (.val (.word N)) := (lk_set_ne _ _ hnm.n_lp.symm).trans (lk_set_self _ _ _)
    obtain ⟨Tm, hTm, -, -⟩ := h1.2 (wd bTmp) (List.mem_append_right _ hTmp)
    have hTmt : (setVarHOLFinite lp (.val (.word LP)) (setVarHOLFinite n (.val (.word N)) (setVarHOLFinite l (.val (.word L)) s1))).locals.lookup bTmp =
        some (.val (.word Tm)) :=
      (lk_set_ne _ _ hnm.lp_bTmp).trans ((lk_set_ne _ _ hnm.n_bTmp).trans ((lk_set_ne _ _ hnm.l_bTmp).trans hTm))
    rw [ev_lw hLPt] at e1; rw [ev_lw hNt] at e2; rw [ev_cw] at e3 e4; rw [ev_lw hTmt] at e5
    cases e1; cases e2; cases e3; cases e4; cases e5
    exact ⟨L, Tt, Tm, hTt, hFitL, by subst hE; rfl⟩
  refine Inv.costP_seq (R := APre a (Hs fs0))
    (hSortCost.pre (fun t _ ht => by subst ht; exact hAP0))
    (fun t ht hP htr hr => (Frames.hoare_of_hoareG hSortHoare t ht hP htr).2.1 hr)
    (listSec_tail_cost_G hK hcal hnm hNle hNmax32 hex hw2 hBody hStep hKeepN hk)

abbrev tailSPriceG : Nat := 1 + AcceptedBalEncodeCore.wrapCost

private theorem tailS_cost_G (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx) :
    Cost σ guestCtx MemSafe.BalEnc.tailS tailSPriceG := by
  unfold MemSafe.BalEnc.tailS tailSPriceG
  exact (cost_seq (cost_call (Bh := 0) hcal.heap_release (by intro _ _ _ _ h; cases h))
    (cost_dec (cost_decCall hcal.rlp_list_header_len
      (cost_seq (cost_call (Bh := 0) hcal.memcpy (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_call (Bh := 0) hcal.rlp_encode_list_header (by intro _ _ _ _ h; cases h))
          (cost_return _)))))).mono (by unfold AcceptedBalEncodeCore.wrapCost; omega)

def codeSecLoopPriceG : Nat :=
  2 * (B0 + 9) + lst24MaxN * (120 + AcceptedBalEncodeCore.cL + 1) + (Bnm.entryCostFast Bnm.cRebT + 1)

def codeSecPriceG : Nat :=
  (1 + sortPriceN lst24MaxN 24 + 0) + (0 + (0 + (codeSecLoopPriceG + Bnm.wrapCostFast)))

private theorem codeSec_tail_cost_G {a : AwE σ} (hK : AwOK a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {Bk : Nat} {k : ProgHOL 64} {N : BitVec 64} {ex : List Fct}
    (hNle : N.toNat ≤ lst24MaxN)
    (hex : ∀ f ∈ ex, ∀ x ∈ [bP, bQ, bI, bW, bL4, bN4, bLp4, bE4, bC4, bHl10, bHl11], x ∉ f.vars)
    (hw2 : WriterOK a guestCtx (nm "rlp_encode_bytes"))
    (hk : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex))) k Bk) :
    Inv.CostP σ guestCtx
      (APre a (Hs (wd bLp4 :: wd bN4 :: Fct.eqv bN4 N ::
        [Fct.prop bL4 (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr tLSTk) L')] ++ (pf a.h0 B0 ++ ex))))
      (.seq (.assign .local bQ (.op .add [lv bP, cw 9]))
        (.seq (.assign .local bI (cw 0))
          (.seq (MemSafe.BalEnc.entryLoop bI bN4 bQ bLp4 bE4 bC4 bHl10 24 (nm "rlp_encode_bytes") [ld1 bE4 8, ld1 bE4 16])
            (MemSafe.BalEnc.wrapS bHl11 bP bQ k))))
      (0 + (0 + (codeSecLoopPriceG + (Bnm.wrapCostFast + Bk)))) := by
  have hC := SourceCost.guestCtx_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hwW : WriterOK a guestCtx (nm "rlp_encode_word") := writerOK_word hK hC hA hT
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  have exa : ∀ x ∈ [bP, bQ, bI, bW, bL4, bN4, bLp4, bE4, bC4, bHl10, bHl11], Av ex x := fun x hx f hf => hex f hf x hx
  have hAv_fs0 : ∀ {x : MlS}, x ≠ bLp4 → x ≠ bN4 → x ≠ bL4 → x ≠ bP → x ≠ bDst → Av ex x →
      Av (wd bLp4 :: wd bN4 :: Fct.eqv bN4 N ::
        [Fct.prop bL4 (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr tLSTk) L')] ++ (pf a.h0 B0 ++ ex)) x :=
    fun hlp hn hl hp hd hex' =>
      av_cons (by simp [wd, Fct.vars, hlp])
        (av_cons (by simp [wd, Fct.vars, hn])
          (av_cons (by simp [Fct.vars, hn])
            (av_append (av_cons (by simp [Fct.vars, hl]) av_nil)
              (av_append (av_pf hp hd) hex'))))
  let fs0 : List Fct := wd bLp4 :: wd bN4 :: Fct.eqv bN4 N ::
    [Fct.prop bL4 (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr tLSTk) L')] ++ (pf a.h0 B0 ++ ex)
  let fs1 : List Fct := cf bP bQ a.h0 (B0 + 9) ++ fs0
  let fs2 : List Fct := Fct.eqv bI 0#64 :: wd bI :: fs1
  let fs3 : List Fct := wd bI :: fs1
  have hAv_bQ : Av fs0 bQ := hAv_fs0 (by decide) (by decide) (by decide) (by decide) (by decide) (exa bQ (by simp))
  have hAv_bI : Av fs1 bI := av_append (av_cf (by decide) (by decide))
    (hAv_fs0 (by decide) (by decide) (by decide) (by decide) (by decide) (exa bI (by simp)))
  have hAv_fs3 : ∀ {x : MlS}, x ≠ bI → x ≠ bP → x ≠ bQ → x ≠ bLp4 → x ≠ bN4 → x ≠ bL4 → x ≠ bDst → Av ex x → Av fs3 x :=
    fun hi hp hq hlp hn hl hd hex' =>
      av_cons (by simp [wd, Fct.vars, hi])
        (av_append (av_cf hp hq) (hAv_fs0 hlp hn hl hp hd hex'))
  -- q = p + 9
  refine FourthEncoderCallerRules.costP_seqA (L' := Hs fs1) (Ret := fun _ => False)
    (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun t _ hL v hv => ?_) ?_
  · obtain ⟨Pv, hPv, h1p, h2p⟩ := hL (Fct.bd bP a.h0 B0) (by simp [pf])
    rw [ev_add2 (ev_lw hPv) (ev_cw _ 9)] at hv; cases hv
    exact hs_append (hs_cf_new (by decide) hPv (by omega) (by omega) (by omega)) (hs_upd hAv_bQ hL)
  -- i = 0
  refine FourthEncoderCallerRules.costP_seqA (L' := Hs fs2) (Ret := fun _ => False)
    (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun t _ hL v hv => ?_) ?_
  · rw [ev_cw] at hv; cases hv
    exact hs_cons (lookup_update_self _ _ _) (hs_cons (bd_wd _ _ _) (hs_upd hAv_bI hL))
  -- entryLoop: cursor-amortized cost!
  have hELHoare : HoareG σ guestCtx (APre a (Hs fs2))
      (MemSafe.BalEnc.entryLoop bI bN4 bQ bLp4 bE4 bC4 bHl10 24 (nm "rlp_encode_bytes") [ld1 bE4 8, ld1 bE4 16])
      (AQ a (Hs fs3) (fun _ => False)) := by
    refine hoareG_preA (L' := Hs fs3) ?_ (fun m hm => hs_mono hm (fun f hf => List.mem_cons_of_mem _ hf))
    refine hoareG_entryLoop hK hC hA hT (PB := B0 + 9) (by decide) (by decide) (by decide) (by decide) (by decide) hw2 hwW
      (hAv_fs3 (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (exa bE4 (by simp)))
      (hAv_fs3 (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (exa bC4 (by simp)))
      (hAv_fs3 (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (exa bHl10 (by simp)))
      (hAv_fs3 (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (exa bW (by simp)))
      (by simp [fs3, fs1, cf]) (by omega) (by omega) ?_ (by simp [fs3]) ?_
    · intro f hf hv W hW
      have hAv : Av (wd bI :: fs0) bQ := av_cons (by simp [wd, Fct.vars]; decide) hAv_bQ
      have hf' : f ∈ cf bP bQ a.h0 (B0 + 9) ∨ f ∈ wd bI :: fs0 := by
        simp only [fs3, fs1, List.mem_cons, List.mem_append] at hf ⊢
        rcases hf with rfl | h1 | h2
        · exact Or.inr (Or.inl rfl)
        · exact Or.inl h1
        · exact Or.inr (Or.inr h2)
      rcases hf' with h | h
      · simp only [cf, List.mem_cons, List.not_mem_nil, or_false] at h
        rcases h with rfl | rfl
        · exact ⟨rfl, hW⟩
        · exact ⟨rfl, by decide⟩
      · exact absurd hv (hAv f h)
    · intro f hf hv
      simp only [fs3, List.mem_cons] at hf
      rcases hf with rfl | h
      · rfl
      · exact absurd hv (hAv_bI f h)
  have hELCost : Inv.CostP σ guestCtx (APre a (Hs fs2))
      (MemSafe.BalEnc.entryLoop bI bN4 bQ bLp4 bE4 bC4 bHl10 24 (nm "rlp_encode_bytes") [ld1 bE4 8, ld1 bE4 16])
      codeSecLoopPriceG := by
    unfold MemSafe.BalEnc.entryLoop codeSecLoopPriceG
    let InvC : State σ → Prop := fun u =>
      u.locals.lookup bN4 = some (.val (.word N)) ∧
      (∃ I0 : BitVec 64, u.locals.lookup bI = some (.val (.word I0)) ∧ I0.toNat ≤ N.toNat) ∧
      (∃ Q0 : BitVec 64, u.locals.lookup bQ = some (.val (.word Q0)) ∧ Q0.toNat ≤ B0 + 9)
    let ΦC : State σ → Nat := fun u =>
      match u.locals.lookup bQ with
      | some (.val (.word Q)) => 2 * (B0 + 9 - Q.toNat)
      | _ => 0
    refine (BalCursorAmort.amort_while_cursor (I := InvC) ΦC (cntMu N bI) (2 * (B0 + 9)) lst24MaxN
      (120 + AcceptedBalEncodeCore.cL) (Bnm.entryCostFast Bnm.cRebT)
      (fun _ h => h) (fun _ => rfl) (fun _ => rfl)
      (fun u _ => by unfold ΦC; split <;> omega)
      (fun u ⟨_, ⟨I0, hI0, _⟩, _⟩ _ => by simp only [cntMu, hI0]; omega) ?_).pre ?_
    · intro u hu ⟨hNu, ⟨I0, hI0, hI0le⟩, ⟨Q0, hQ0, hQ0le⟩⟩ ⟨w, hw, hw0⟩ hg
      constructor
      · intro hn
        obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
        rw [ev_lw hI0] at hx1; cases hx1; rw [ev_lw hNu] at hy1; cases hy1
        have hlt : I0.toNat < N.toNat := by
          have hne : I0 ≠ N := by rintro rfl; simp [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
          have : I0.toNat ≠ N.toNat := fun h => hne (BitVec.eq_of_toNat_eq h); omega
        obtain ⟨Q', hQ', _, hQ'le, hclk⟩ := BalCursorAmort.codeEntryBody_amort
          (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          hcal hu hQ0 hQ0le hn
        have hN1 := (keepsB_sound bN4 _ (by rfl) u (Or.inl hn)).trans hNu
        have hI1 := stepsB_sound bI true _ (by rfl) u I0 hI0 (Or.inl hn)
        have hIp1 : (I0 + 1).toNat = I0.toNat + 1 := by
          rw [BitVec.toNat_add]; have h1 : (1 : BitVec 64).toNat = 1 := rfl; rw [h1]; unfold lst24MaxN at hNle; omega
        refine ⟨by simp only [ΦC, hQ0, hQ']; exact hclk, ⟨hN1, ⟨I0 + 1, hI1, by omega⟩, ⟨Q', hQ', hQ'le⟩⟩, ?_⟩
        simp only [cntMu, hI0, hI1, stepFun, if_true]; omega
      · intro hne
        exact ⟨noContB_sound _ (by rfl) u,
          ((Bnm.entryBody_cost_fast hcal Bnm.rlp_encode_bytes_costT) u hu hg).1⟩
    · intro u _ hPu
      obtain ⟨Q0, hQ0, _, hQ0le⟩ := hPu.2 (Fct.bd bQ a.h0 (B0 + 9)) (by simp [fs2, fs1, cf])
      exact ⟨hPu.2 (Fct.eqv bN4 N) (by simp [fs2, fs1, fs0]),
        ⟨0#64, hPu.2 (Fct.eqv bI 0#64) (by simp [fs2]), Nat.zero_le _⟩, ⟨Q0, hQ0, hQ0le⟩⟩
  refine FourthEncoderCallerRules.costP_seqA (L' := Hs fs3) (Ret := fun _ => False) hELCost hELHoare ?_
  have hAv_hlP : Av fs3 bHl11 :=
    hAv_fs3 (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (exa bHl11 (by simp))
  refine wrapS_cost_G hK hcal (UB := B0 + 9) (by omega) hAv_hlP ?_ ?_ hk
  · intro m hm
    obtain ⟨B, hB, hB1, _⟩ := hm (Fct.bd bP a.h0 B0) (by simp [fs3, fs1, fs0, pf])
    obtain ⟨C, hC', _, hC2⟩ := hm (Fct.bd bQ a.h0 (B0 + 9)) (by simp [fs3, fs1, cf])
    obtain ⟨B', C', hB', hC'', hrel⟩ := hm (Fct.rel bP bQ) (by simp [fs3, fs1, cf])
    rw [hB] at hB'; cases hB'; rw [hC'] at hC''; cases hC''
    exact ⟨B, C, hB, hC', hB1, hrel, hC2⟩
  · intro m B C B' hm hB hCc h1 h2 h3
    obtain ⟨B1, hBB, hB1, _⟩ := hm (Fct.bd bP a.h0 B0) (by simp [fs3, fs1, fs0, pf])
    rw [hB] at hBB; cases hBB
    obtain ⟨D, B2, hD, hB2', hrel⟩ := hm (Fct.rel bDst bP) (by simp [fs3, fs1, fs0, pf])
    rw [hB] at hB2'; cases hB2'
    refine hs_append (hs_cons ⟨B', lookup_update_self _ _ _, by omega, by omega⟩
      (hs_cons ⟨D, B', by rw [lookup_update_ne _ _ (by decide)]; exact hD,
        lookup_update_self _ _ _, by omega⟩ (hs_nil _))) ?_
    exact hs_upd (exa bP (by simp)) (hs_mono hm (fun f hf => by simp [fs3, fs1, fs0, hf]))

private theorem codeSec_cost_G {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {Bk : Nat} {k : ProgHOL 64} {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD)
    {ex : List Fct} (hAd : Fct.eqv bAd A.base ∈ ex) (hTmp : wd bTmp ∈ ex)
    (hex : ∀ f ∈ ex, ∀ x ∈ [bP, bQ, bI, bW, bL4, bN4, bLp4, bE4, bC4, bHl10, bHl11], x ∉ f.vars)
    (hw2 : WriterOK a guestCtx (nm "rlp_encode_bytes"))
    (hk : Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex))) k Bk) :
    Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex)))
      (MemSafe.BalEnc.listSec 32 24 bL4 bN4 bLp4 bE4 bC4 bHl10 bHl11 (nm "rlp_encode_bytes") [ld1 bE4 8, ld1 bE4 16] k)
      (codeSecPriceG + Bk) := by
  have exa : ∀ x ∈ [bP, bQ, bI, bW, bL4, bN4, bLp4, bE4, bC4, bHl10, bHl11], Av ex x := fun x hx f hf => hex f hf x hx
  unfold MemSafe.BalEnc.listSec codeSecPriceG
  refine Inv.CostP.mono (B := (1 + sortPriceN lst24MaxN 24 + 0) + (0 + (0 + (codeSecLoopPriceG + (Bnm.wrapCostFast + Bk))))) ?_
    (by simp only [Nat.add_assoc, Nat.zero_add]; exact Nat.le_refl _)
  refine Inv.costP_dec fun s1 _ h1 vL hvL _ => ?_
  obtain ⟨wL, hwL, -, rfl⟩ := Struct.ev_load1_inv hvL
  have hAdv : s1.locals.lookup bAd = some (.val (.word A.base)) := h1.2 _ (List.mem_append_right _ hAd)
  rw [ev_add2 (ev_lw hAdv) (ev_cw _ 32)] at hwL; cases hwL
  set L : BitVec 64 := MemSafe.rd s1.memory (A.base + BitVec.ofNat 64 32)
  have hFitL : Fits a.Γ0 (.ptr tLSTk) L := by
    have hobj := obj_field hc h1.1 hAm (k := 4) (by rw [hAty]; decide)
    rw [hAty, show (guestC.ty tAD).slot 4 = .ptr tLSTk from rfl] at hobj
    have e1 : A.cell 4 = A.base + BitVec.ofNat 64 32 := by unfold Obj.cell; congr 2
    rw [e1] at hobj; exact hobj
  have hNle : (MemSafe.rd s1.memory (L + BitVec.ofNat 64 8)).toNat ≤ lst24MaxN := by
    have hmul := balLst_len_bound hc h1.1 (T := tLSTk) (by decide) hFitL
    have h24 : lstE tLSTk = 24 := by decide
    have hspan : heapEnd - heapBase = 251658240 := by decide
    rw [h24, hspan] at hmul; unfold lst24MaxN; omega
  set N : BitVec 64 := MemSafe.rd s1.memory (L + BitVec.ofNat 64 8)
  refine Inv.costP_dec fun s2 _ hs2 vN hvN _ => ?_
  subst hs2
  obtain ⟨wN, hwN, -, rfl⟩ := Struct.ev_load1_inv hvN
  rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 8)] at hwN; cases hwN
  refine Inv.costP_dec fun s3 _ hs3 vLp hvLp _ => ?_
  subst hs3
  obtain ⟨wLp, hwLp, -, rfl⟩ := Struct.ev_load1_inv hvLp
  have hL3 : (setVarHOLFinite bN4 (.val (.word N)) (setVarHOLFinite bL4 (.val (.word L)) s1)).locals.lookup bL4 =
      some (.val (.word L)) := (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hNmem : MemSafe.rd (setVarHOLFinite bL4 (.val (.word L)) s1).memory (L + BitVec.ofNat 64 8) = N := rfl
  rw [hNmem] at hwLp
  rw [ev_add2 (ev_lw hL3) (ev_cw _ 0)] at hwLp; cases hwLp
  set LP : BitVec 64 := MemSafe.rd s1.memory (L + BitVec.ofNat 64 0)
  let fs0 : List Fct := wd bLp4 :: wd bN4 :: Fct.eqv bN4 N ::
    [Fct.prop bL4 (fun L' => L' = 0 ∨ Fits a.Γ0 (.ptr tLSTk) L')] ++ (pf a.h0 B0 ++ ex)
  have hAv_l : Av (pf a.h0 B0 ++ ex) bL4 := av_append (av_pf (by decide) (by decide)) (exa bL4 (by simp))
  have hAv_n : Av (pf a.h0 B0 ++ ex) bN4 := av_append (av_pf (by decide) (by decide)) (exa bN4 (by simp))
  have hAv_lp : Av (pf a.h0 B0 ++ ex) bLp4 := av_append (av_pf (by decide) (by decide)) (exa bLp4 (by simp))
  have hAP0 : APre a (Hs fs0)
      (setVarHOLFinite bLp4 (.val (.word LP)) (setVarHOLFinite bN4 (.val (.word N)) (setVarHOLFinite bL4 (.val (.word L)) s1))) := by
    refine ⟨awInv_same hK h1.1 rfl rfl rfl rfl, ?_⟩
    refine hs_append (hs_cons (bd_wd _ _ _) (hs_cons (bd_upd (by decide) (bd_wd _ _ _))
      (hs_cons (by simp only [Fct.holds, setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact lookup_update_self _ _ _)
        (hs_cons ⟨L, by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide)]; exact lookup_update_self _ _ _, Or.inr hFitL⟩
          (hs_nil _))))) (hs_upd hAv_lp (hs_upd hAv_n (hs_upd hAv_l h1.2)))
  have hSortCost : Inv.CostP σ guestCtx (APre a (Hs fs0))
      (callD (nm "sort_elems") [lv bLp4, lv bN4, cw 24, cw 0, lv bTmp]) (1 + sortPriceN lst24MaxN 24 + 0) := by
    refine Inv.costP_callD (sort_costP_Nmax (Nmax := lst24MaxN) (M := 24) (by decide) (by decide) (by decide)) ?_
    intro t _ hP vs2 hvs2 _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    have hNt : t.locals.lookup bN4 = some (.val (.word N)) :=
      hP.2 (Fct.eqv bN4 N) (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_self ..)))
    rw [ev_lv, hNt] at ha2; cases ha2; rw [ev_cw] at ha3; cases ha3
    exact ⟨N, 24#64, rfl, rfl, fun _ => hNle, by decide, by decide⟩
  have hSortHoare : HoareG σ guestCtx
      (fun t => t = setVarHOLFinite bLp4 (.val (.word LP)) (setVarHOLFinite bN4 (.val (.word N)) (setVarHOLFinite bL4 (.val (.word L)) s1)))
      (callD (nm "sort_elems") [lv bLp4, lv bN4, cw 24, cw 0, lv bTmp]) (AQ a (Hs fs0) (fun _ => False)) := by
    refine hoareG_callAsP hK (asp_sort_list hK hc) (L := Hs fs0) (L' := Hs fs0)
      (fun t _ ht => by subst ht; exact hAP0) ?_ (fun _ _ _ _ hL _ _ => hL)
    intro t _ ht vs2 hvs2 _
    subst ht
    obtain ⟨v1, v2, v3, v4, v5, rfl, e1, e2, e3, e4, e5⟩ := evs_five hvs2
    have hLPt : (setVarHOLFinite bLp4 (.val (.word LP)) (setVarHOLFinite bN4 (.val (.word N)) (setVarHOLFinite bL4 (.val (.word L)) s1))).locals.lookup bLp4 =
        some (.val (.word LP)) := lk_set_self _ _ _
    have hNt : (setVarHOLFinite bLp4 (.val (.word LP)) (setVarHOLFinite bN4 (.val (.word N)) (setVarHOLFinite bL4 (.val (.word L)) s1))).locals.lookup bN4 =
        some (.val (.word N)) := (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    obtain ⟨Tm, hTm, -, -⟩ := h1.2 (wd bTmp) (List.mem_append_right _ hTmp)
    have hTmt : (setVarHOLFinite bLp4 (.val (.word LP)) (setVarHOLFinite bN4 (.val (.word N)) (setVarHOLFinite bL4 (.val (.word L)) s1))).locals.lookup bTmp =
        some (.val (.word Tm)) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hTm))
    rw [ev_lw hLPt] at e1; rw [ev_lw hNt] at e2; rw [ev_cw] at e3 e4; rw [ev_lw hTmt] at e5
    cases e1; cases e2; cases e3; cases e4; cases e5
    exact ⟨L, tLSTk, Tm, by decide, hFitL, rfl⟩
  refine Inv.costP_seq (R := APre a (Hs fs0))
    (hSortCost.pre (fun t _ ht => by subst ht; exact hAP0))
    (fun t ht hP htr hr => (Frames.hoare_of_hoareG hSortHoare t ht hP htr).2.1 hr)
    (codeSec_tail_cost_G hK hcal hNle hex hw2 hk)

def balTailPriceG : Nat :=
  listSecPriceG lst40MaxP2 40 Bnm.entryCostSmall +
    (listSecPriceG lst16MaxN 16 Bnm.entryCostNonce +
      (codeSecPriceG + tailSPriceG))

private theorem secNm_b2 : SecNm bL2 bN2 bLp2 bE2 bC2 bHl6 bHl7 := by
  constructor <;> decide
private theorem secNm_b3 : SecNm bL3 bN3 bLp3 bE3 bC3 bHl8 bHl9 := by
  constructor <;> decide
private theorem secNm_b4 : SecNm bL4 bN4 bLp4 bE4 bC4 bHl10 bHl11 := by
  constructor <;> decide

private theorem balSec_cost_G {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD) {dst : BitVec 64} :
    Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      MemSafe.BalEnc.balSec balTailPriceG := by
  have hC := SourceCost.guestCtx_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := writerOK_put hK (by rw [hc.C, hc.H]; exact put_cs)
  have hwW : WriterOK a guestCtx (nm "rlp_encode_word") := writerOK_word hK hC hA hT
  have hwB : WriterOK a guestCtx (nm "rlp_encode_bytes") := writerOK_bytes hK hC hA hT
  have hAdM : Fct.eqv bAd A.base ∈ ex3 a.Γ0 a.p0.hp a.h0 A dst := by simp [ex3]
  have hTmpM : wd bTmp ∈ ex3 a.Γ0 a.p0.hp a.h0 A dst := by simp [ex3]
  unfold MemSafe.BalEnc.balSec MemSafe.BalEnc.nonceSec MemSafe.BalEnc.codeSec balTailPriceG
  refine listSec_cost_G hK hc hcal (off := 16) (E := 40) (Nmax := lst40MaxP2)
    secNm_b2 (Tt := tLSTc) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) hAm hAty rfl (by decide) (by decide) hAdM hTmpM
    (fun f hf x hx => ex3_avoid _ _ _ _ _ (x := x)
      ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bL2, bN2, bLp2, bE2, bC2, bHl6, bHl7],
        y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf)
    hwP (Bnm.entryBody_slot_cost_small hcal (by decide) (by decide) (by decide) (by decide) (by decide))
    (stepsB_sound bI true _ (by rfl)) (keepsB_sound bN2 _ (by rfl)) ?_
  refine listSec_cost_G hK hc hcal (off := 24) (E := 16) (Nmax := lst16MaxN)
    secNm_b3 (Tt := tLSTn) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) hAm hAty rfl (by decide) (by decide) hAdM hTmpM
    (fun f hf x hx => ex3_avoid _ _ _ _ _ (x := x)
      ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bL3, bN3, bLp3, bE3, bC3, bHl8, bHl9],
        y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf)
    hwW (Bnm.entryBody_nonce_cost_small hcal (by decide) (by decide) (by decide) (by decide) (by decide))
    (stepsB_sound bI true _ (by rfl)) (keepsB_sound bN3 _ (by rfl)) ?_
  refine codeSec_cost_G hK hc hcal hAm hAty hAdM hTmpM
    (fun f hf x hx => ex3_avoid _ _ _ _ _ (x := x)
      ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bL4, bN4, bLp4, bE4, bC4, bHl10, bHl11],
        y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf)
    hwB (Inv.costP_of_cost (tailS_cost_G hcal))

def filterBodyPriceG : Nat := 1 + Htab.bGetFast + (max (0 + 0) 0 + 0)
abbrev keptMaxN : Nat := 8255232

def keysSecPriceG : Nat :=
  1 + hkPriceG +
    ((sortedKeys32MaxN + 1) * (filterBodyPriceG + 1) +
      ((1 + sortPriceN keptMaxN 32) +
        (0 + (0 + ((keptMaxN + 1) * (Bnm.keysBodyCostFast + 1) + (Bnm.wrapCostFast + balTailPriceG))))))

private def fltMuG (u : State σ) : Nat :=
  match u.locals.lookup bI with
  | some (.val (.word I)) => sortedKeys32MaxN - I.toNat
  | _ => 0

private theorem keysSec_cost_G {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {A : Obj} (hAm : A ∈ a.Γ0) (hAty : A.ty = tAD) {dst : BitVec 64} :
    Inv.CostP σ guestCtx (APre a (Hs (pf a.h0 B0 ++ ex3 a.Γ0 a.p0.hp a.h0 A dst)))
      MemSafe.BalEnc.keysSec keysSecPriceG := by
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  have hC := SourceCost.guestCtx_code
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := writerOK_put hK (by rw [hc.C, hc.H]; exact put_cs)
  let ex := ex3 a.Γ0 a.p0.hp a.h0 A dst
  have hAdM : Fct.eqv bAd A.base ∈ ex := by simp [ex, ex3]
  have hTmpM : wd bTmp ∈ ex := by simp [ex, ex3]
  have hScM : scf a.Γ0 ∈ ex := by simp [ex, ex3]
  have exAvoid : ∀ x ∈ [bP, bQ, bI, bW, bSr, bRk, bKept, bHasw, bSv2, bHl5], Av ex x :=
    fun x hx => ex3_avoid _ _ _ _ _ (x := x)
      ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bSr, bRk, bKept, bHasw, bSv2, bHl5],
        y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx)
  have exbP := exAvoid bP (by simp)
  have exbQ := exAvoid bQ (by simp)
  have exbI := exAvoid bI (by simp)
  have exbW := exAvoid bW (by simp)
  have exbSr := exAvoid bSr (by simp)
  have exbRk := exAvoid bRk (by simp)
  have exbKept := exAvoid bKept (by simp)
  have exbHasw := exAvoid bHasw (by simp)
  have exbSv2 := exAvoid bSv2 (by simp)
  have exbHl5 := exAvoid bHl5 (by simp)
  rw [MemSafe.BalEnc.keysSec_eq]
  unfold MemSafe.BalEnc.keysSecG keysSecPriceG
  -- sr = lds (ad + 8)
  refine Inv.costP_dec fun s1 _ h1 vSr hvSr _ => ?_
  obtain ⟨wSr, hwSr, -, rfl⟩ := Struct.ev_load1_inv hvSr
  have hAdv : s1.locals.lookup bAd = some (.val (.word A.base)) := h1.2 _ (List.mem_append_right _ hAdM)
  rw [ev_add2 (ev_lw hAdv) (ev_cw _ 8)] at hwSr; cases hwSr
  have hFitSr : Fits a.Γ0 (.ptr tHTh32) (MemSafe.rd s1.memory (A.base + BitVec.ofNat 64 8)) := by
    have hobj := obj_field hc h1.1 hAm (k := 1) (by rw [hAty]; decide)
    rw [hAty, show (guestC.ty tAD).slot 1 = .ptr tHTh32 from rfl] at hobj
    have e1 : A.cell 1 = A.base + BitVec.ofNat 64 8 := by unfold Obj.cell; congr 2
    rw [e1] at hobj; exact hobj
  let fsSr : List Fct := Fct.prop bSr (fun T => Fits a.Γ0 (.ptr tHTh32) T) :: (pf a.h0 B0 ++ ex)
  have hAv_sr : Av (pf a.h0 B0 ++ ex) bSr := av_append (av_pf (by decide) (by decide)) exbSr
  have hAPsr : APre a (Hs fsSr)
      (setVarHOLFinite bSr (.val (.word (MemSafe.rd s1.memory (A.base + BitVec.ofNat 64 8)))) s1) :=
    ⟨awInv_same hK h1.1 rfl rfl rfl rfl, hs_cons ⟨_, lookup_update_self _ _ _, hFitSr⟩ (hs_upd hAv_sr h1.2)⟩
  -- rk = htab_keys(sr)
  refine Inv.CostP.pre (P := APre a (Hs fsSr)) ?_ (fun t _ ht => by subst ht; exact hAPsr)
  refine Band.costP_decCall (htab_keys_cost_G hc (th := tHTh32) (by decide)) ?_
    (asp_htab_keys2 hK hc (th := tHTh32) (by decide) (by decide)) ?_
  · intro s _ hP vs1 hvs1 cal1
    obtain ⟨SR, hSR, hfit⟩ := hP.2 (Fct.prop bSr (fun T => Fits a.Γ0 (.ptr tHTh32) T)) (by simp [fsSr])
    have := evs_one (ev_lw hSR) hvs1; subst this
    exact ⟨awInv_entry hK hP.1 cal1, SR, rfl, hfit⟩
  · intro s hs hP vs1 hvs1 cal1 vRk stRk hRRk _ _
    obtain ⟨SR, hSR, hfit⟩ := hP.2 (Fct.prop bSr (fun T => Fits a.Γ0 (.ptr tHTh32) T)) (by simp [fsSr])
    have := evs_one (ev_lw hSR) hvs1; subst this
    obtain ⟨hinvRk, O, N, rfl, hO, hOhe, hN⟩ := hRRk (awInv_entry hK hP.1 cal1) ⟨SR, rfl, hfit, hs.2.1⟩ vRk rfl
    have hAv_fsSr : ∀ {x : MlS}, x ≠ bSr → x ≠ bP → x ≠ bDst → Av ex x → Av fsSr x :=
      fun hsr hp hd hex' => av_cons (by simp [Fct.vars, hsr]) (av_append (av_pf hp hd) hex')
    have hAv_rk : Av fsSr bRk := hAv_fsSr (by decide) (by decide) (by decide) exbRk
    have hAv_kept : Av fsSr bKept := hAv_fsSr (by decide) (by decide) (by decide) exbKept
    have hAv_i : Av fsSr bI := hAv_fsSr (by decide) (by decide) (by decide) exbI
    have hAv_hasw : Av fsSr bHasw := hAv_fsSr (by decide) (by decide) (by decide) exbHasw
    have hAv_q : Av fsSr bQ := hAv_fsSr (by decide) (by decide) (by decide) exbQ
    have hAv_w : Av fsSr bW := hAv_fsSr (by decide) (by decide) (by decide) exbW
    have hAv_sv2 : Av fsSr bSv2 := hAv_fsSr (by decide) (by decide) (by decide) exbSv2
    have hAv_hl5 : Av fsSr bHl5 := hAv_fsSr (by decide) (by decide) (by decide) exbHl5
    -- kept = 0
    refine Inv.costP_dec fun s2 _ hs2 vK hvK _ => ?_
    subst hs2; rw [ev_cw] at hvK; cases hvK
    -- i = 0
    rw [← Nat.zero_add ((sortedKeys32MaxN + 1) * (filterBodyPriceG + 1) +
      ((1 + sortPriceN keptMaxN 32) +
        (0 + (0 + ((keptMaxN + 1) * (Bnm.keysBodyCostFast + 1) + (Bnm.wrapCostFast + balTailPriceG))))))]
    have hAP_p3 : ∀ t : State σ, t = setVarHOLFinite bI (.val (.word 0#64))
        (setVarHOLFinite bKept (.val (.word 0#64)) (setVarHOLFinite bRk (.rStruct [.val (.word O), .val (.word N)])
          { stRk with locals := s.locals })) → APre a (Hs (rkf P3 a.p0.hp :: fsSr)) t := by
      intro t ht; subst ht
      refine ⟨awInv_same hK hinvRk rfl rfl rfl rfl, hs_cons ?_ (hs_upd hAv_i (hs_upd hAv_kept (hs_upd hAv_rk hP.2)))⟩
      refine ⟨O, N, 0#64, 0#64,
        (lookup_update_ne _ _ (by decide)).trans ((lookup_update_ne _ _ (by decide)).trans (lookup_update_self _ _ _)),
        lookup_update_self _ _ _,
        (lookup_update_ne _ _ (by decide)).trans (lookup_update_self _ _ _),
        hO, hOhe, by simp, by simp, fun hN63 => ⟨(hN hN63).1, (hN hN63).2, by simp⟩, fun _ => ⟨rfl, rfl⟩⟩
    refine Inv.costP_seq (R := APre a (Hs (rkf P3 a.p0.hp :: fsSr)))
      (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun t _ ht v hv _ => fun _ => by subst ht; rw [ev_cw] at hv; cases hv; exact hAP_p3 _ rfl) ?_
    -- filterLoop: CostP using Tight2.htab_has_cost_fast + HoareG using hoareG_filterLoop!
    let fBody : ProgHOL 64 := match MemSafe.BalEnc.filterLoop with | .while _ b => b | p => p
    have hFBodyCost : Inv.CostP σ guestCtx
        (fun u => APre a (Hs (rkf P3 a.p0.hp :: fsSr)) u ∧
          CondTrue u (.cmp .less (lv bI) (.rfield 1 (lv bRk)))) fBody filterBodyPriceG := by
      unfold fBody MemSafe.BalEnc.filterLoop filterBodyPriceG
      refine Band.costP_decCall (Tight2.htab_has_cost_fast (σ := σ)) ?_ (funSpec_true _) ?_
      · intro u _ ⟨hPu, _⟩ vs2 hvs2 cal2
        obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs2
        obtain ⟨SC, hSC, hfitSC⟩ := hPu.2 (scf a.Γ0) (by simp [fsSr, hScM])
        rw [ev_lv, hSC] at e1; cases e1
        obtain ⟨K2, rfl⟩ := Spec.ev_op_word e2
        exact awInv_findPre hc (awInv_entry hK hPu.1 cal2) (th := tHTl32) (by decide) (by decide) hfitSC
      · intro _ _ _ _ _ _ _ _ _ _ _
        exact Inv.costP_of_cost (cost_seq (cost_ite (cost_seq (cost_store _ _) (cost_assign _ _ _)) cost_skip) (cost_assign _ _ _))
    have hFBodyHoare : HoareG σ guestCtx
        (fun u => APre a (Hs (rkf P3 a.p0.hp :: fsSr)) u ∧
          CondTrue u (.cmp .less (lv bI) (.rfield 1 (lv bRk))))
        fBody (AQ a (Hs (rkf P3 a.p0.hp :: fsSr)) (fun _ => False)) := by
      have hT := domBelow_guestCtx
      have hle := hK.hle
      refine hoareG_pre (P := APre a (Hs (rkf P4 a.p0.hp :: fsSr))) ?_ (fun u _ ⟨hPu, w, hw, hw0⟩ => ?_)
      · unfold fBody MemSafe.BalEnc.filterLoop
        refine hoareG_decCallH hK (asp_htab_has hK hc) (rn := bHasw) (fx := [])
          (fo := rkf P3 a.p0.hp :: fsSr) (fb := rkf P3 a.p0.hp :: fsSr)
          (fun f hf => by
            rcases List.mem_cons.mp hf with rfl | hf
            · simp only [rkf, Fct.vars, List.mem_cons, List.not_mem_nil, or_false, not_or]
              exact ⟨by decide, by decide, by decide⟩
            · exact hAv_hasw f hf)
          (fun f hf => by
            rcases List.mem_cons.mp hf with rfl | hf
            · simp only [rkf, Fct.vars, List.mem_cons, List.not_mem_nil, or_false, not_or]
              exact ⟨by decide, by decide, by decide⟩
            · exact hAv_hasw f hf)
          (fun _ _ _ vs2 hvs2 _ => let ⟨v1, v2, h, _, _⟩ := evs_two hvs2; ⟨v1, v2, h⟩)
          (fun _ _ _ _ _ _ _ _ => hs_nil _) ?_ (fun _ hf => hf)
        refine hoareG_seqA (L2 := Hs (rkf Pm a.p0.hp :: fsSr)) ?_ ?_
        · refine hoareG_iteA ?_ ?_
          · refine hoareG_seqA (L2 := Hs (rkf P4 a.p0.hp :: fsSr))
              (hoareG_storeAD hK hT fun u _ hL w hw => ?_) (hoareG_assignA hK fun u _ hL v hv => ?_)
            · obtain ⟨O1, N1, I1, K1, hrk, hI, hKk, ⟨⟨hpO, hOe, hKI, hI63, hb1, hb2⟩, hIN, hN63⟩⟩ := hL (rkf P4 a.p0.hp) (by simp)
              have e0 : ev u (.rfield 0 (lv bRk)) = some (.val (.word O1)) := by rw [ev_rfield (Struct.ev_lw' hrk) 0]; rfl
              rw [ev_add2 e0 (ev_mul2 (ev_lw hKk) (ev_cw _ 32))] at hw; cases hw
              have := hb1 hN63
              have hhe : heapEnd < 2 ^ 32 := by decide
              have hmul : (K1 * 32#64).toNat = K1.toNat * 32 := by
                rw [BitVec.toNat_mul, BitVec.toNat_ofNat]; omega
              rw [BitVec.toNat_add, hmul]; omega
            · obtain ⟨O1, N1, I1, K1, hrk, hI, hKk, ⟨⟨hpO, hOe, hKI, hI63, hb1, hb2⟩, hIN, hN63⟩⟩ := hL (rkf P4 a.p0.hp) (by simp)
              rw [ev_add2 (ev_lw hKk) (ev_cw _ 1)] at hv; cases hv
              have := hb1 hN63
              refine hs_cons ⟨O1, N1, I1, K1 + 1#64,
                (lookup_update_ne _ _ (by decide)).trans hrk,
                (lookup_update_ne _ _ (by decide)).trans hI, lookup_update_self _ _ _,
                hpO, by bv_omega, hIN, hN63, this.1, this.2.1⟩
                (hs_upd hAv_kept (hs_mono hL (fun f hf => List.mem_cons_of_mem _ hf)))
          · refine hoareG_skipA fun m hm => ?_
            obtain ⟨O1, N1, I1, K1, hrk, hI, hKk, ⟨⟨hpO, hOe, hKI, hI63, hb1, hb2⟩, hIN, hN63⟩⟩ := hm (rkf P4 a.p0.hp) (by simp)
            have := hb1 hN63
            exact hs_cons ⟨O1, N1, I1, K1, hrk, hI, hKk, hpO, by omega, hIN, hN63, this.1, this.2.1⟩
              (hs_mono hm (fun f hf => List.mem_cons_of_mem _ hf))
        · refine hoareG_assignA hK fun u _ hL v hv => ?_
          obtain ⟨O1, N1, I1, K1, hrk, hI, hKk, hpO, hKI, hIN, hN63, hb3, hb4⟩ := hL (rkf Pm a.p0.hp) (by simp)
          rw [ev_add2 (ev_lw hI) (ev_cw _ 1)] at hv; cases hv
          refine hs_cons ⟨O1, N1, I1 + 1#64, K1,
            (lookup_update_ne _ _ (by decide)).trans hrk, lookup_update_self _ _ _,
            (lookup_update_ne _ _ (by decide)).trans hKk, hpO, by omega, by bv_omega, by bv_omega,
            fun _ => ⟨hb3, hb4, by bv_omega⟩, fun h => by omega⟩
            (hs_upd hAv_i (hs_mono hL (fun f hf => List.mem_cons_of_mem _ hf)))
      · obtain ⟨O1, N1, I1, K1, hrk, hI, hKk, hp3⟩ := hPu.2 (rkf P3 a.p0.hp) (by simp)
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
        rw [ev_lw hI] at hx; cases hx
        rw [ev_rfield (Struct.ev_lw' hrk) 1] at hy
        simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
        obtain ⟨hN63, hlt⟩ := less_lt hp3.2.2.2.1 hxy
        exact ⟨hPu.1, hs_cons ⟨O1, N1, I1, K1, hrk, hI, hKk, hp3, hlt, hN63⟩
          (hs_mono hPu.2 (fun f hf => List.mem_cons_of_mem _ hf))⟩
    have hFltCost : Inv.CostP σ guestCtx (APre a (Hs (rkf P3 a.p0.hp :: fsSr)))
        MemSafe.BalEnc.filterLoop ((sortedKeys32MaxN + 1) * (filterBodyPriceG + 1)) := by
      change Inv.CostP σ guestCtx _ (.while (.cmp .less (lv bI) (.rfield 1 (lv bRk))) fBody) _
      refine Inv.costP_while (I := APre a (Hs (rkf P3 a.p0.hp :: fsSr))) fltMuG sortedKeys32MaxN
        (fun u h => ⟨awInv_same hK h.1 rfl rfl rfl rfl, h.2⟩) (fun _ => rfl) hFBodyCost ?_ ?_ ?_
      · intro u hu hP' _ hexit
        rcases hexit with h | h
        · exact (hFBodyHoare u hu hP' (by rw [h]; simp [Good])).2.1 h
        · exact absurd h (noContB_sound fBody (by rfl) u)
      · intro u _ _ _
        unfold fltMuG; split <;> omega
      · intro k u hu ⟨hPu, ⟨w, hw, hw0⟩, hk⟩ _ hexit
        rcases hexit with h | h
        · obtain ⟨O1, N1, I1, K1, hrk, hI, -, hpO, -, -, hI63, hb1, -⟩ := hPu.2 (rkf P3 a.p0.hp) (by simp)
          obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
          rw [ev_lw hI] at hx; cases hx
          rw [ev_rfield (Struct.ev_lw' hrk) 1] at hy
          simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
          obtain ⟨hN63, hlt⟩ := less_lt hI63 hxy
          have hNmax : N1.toNat ≤ sortedKeys32MaxN :=
            FourthEncoderKeysFacts.keysRet_count hK hpO (fun hn => (hb1 hn).2.1) hN63
          have hI1 := stepsB_sound (σ := σ) bI true fBody (by rfl) u I1 hI (Or.inl h)
          have h1 : (1 : BitVec 64).toNat = 1 := rfl
          simp only [fltMuG, hI] at hk; simp only [fltMuG, hI1, stepFun, if_true]
          rw [BitVec.toNat_add, h1]; unfold sortedKeys32MaxN at *; omega
        · exact absurd h (noContB_sound fBody (by rfl) u)
    have hFltHoare : HoareG σ guestCtx (APre a (Hs (rkf P3 a.p0.hp :: fsSr)))
        MemSafe.BalEnc.filterLoop (AQ a (Hs (rkf P5 a.p0.hp :: fsSr)) (fun _ => False)) :=
      hoareG_filterLoop hK hc (base := fsSr) (fun f hf x hx => by
        simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
        rcases hx with rfl | rfl | rfl | rfl
        · exact hAv_rk f hf
        · exact hAv_i f hf
        · exact hAv_kept f hf
        · exact hAv_hasw f hf)
    refine FourthEncoderCallerRules.costP_seqA hFltCost hFltHoare ?_
    -- sort_elems(rk.0, kept, 32, 2, tmp)
    have hSortCost : Inv.CostP σ guestCtx (APre a (Hs (rkf P5 a.p0.hp :: fsSr)))
        (callD (nm "sort_elems") [.rfield 0 (lv bRk), lv bKept, cw 32, cw 2, lv bTmp])
        (1 + sortPriceN keptMaxN 32) := by
      refine Inv.costP_callD (sort_costP_Nmax (Nmax := keptMaxN) (M := 32) (by decide) (by decide) (by decide)) ?_
      intro u _ hPu vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      obtain ⟨O1, N1, I1, K1, -, -, hKk, hpO, hK1⟩ := hPu.2 (rkf P5 a.p0.hp) (by simp)
      rw [ev_lw hKk] at ha2; cases ha2; rw [ev_cw] at ha3; cases ha3
      refine ⟨K1, 32#64, rfl, rfl, fun hK63 => ?_, by decide, by decide⟩
      have h1 := (hK1 hK63).2.2
      have hbase : heapBase ≤ O1.toNat := Nat.le_trans hK.hbase (Nat.le_trans hK.hle hpO)
      have hb : heapBase = 2701131776 := rfl
      have hse : scratchEnd = 2965299200 := rfl
      unfold keptMaxN; omega
    have hSortHoare : HoareG σ guestCtx (APre a (Hs (rkf P5 a.p0.hp :: fsSr)))
        (callD (nm "sort_elems") [.rfield 0 (lv bRk), lv bKept, cw 32, cw 2, lv bTmp])
        (AQ a (Hs (rkf P5 a.p0.hp :: fsSr)) (fun _ => False)) := by
      refine hoareG_callH hK (asp_sort_keys hK hc) ?_
      intro u _ hPu vs2 hvs2 _
      obtain ⟨v1, v2, v3, v4, v5, rfl, f1, f2, f3, f4, f5⟩ := evs_five hvs2
      obtain ⟨O1, N1, I1, K1, hrk, hI, hKk, hpO, hb⟩ := hPu.2 (rkf P5 a.p0.hp) (by simp)
      obtain ⟨Tm, hTm, -, -⟩ := hPu.2 (wd bTmp) (by simp [fsSr, hTmpM])
      rw [ev_rfield (Struct.ev_lw' hrk) 0] at f1; simp only [List.getElem?_cons_zero] at f1
      rw [ev_lw hKk] at f2; rw [ev_cw] at f3 f4; rw [ev_lw hTm] at f5
      cases f1; cases f2; cases f3; cases f4; cases f5
      have hle := hK.hle; exact ⟨O1, K1, Tm, rfl, by omega, hb⟩
    refine FourthEncoderCallerRules.costP_seqA hSortCost hSortHoare ?_
    -- q = p + 9
    let kfFact : Fct := Fct.prop bKept (fun K => K.toNat < 2 ^ 63 → K.toNat ≤ keptMaxN)
    have hAv_q_kf : Av (kfFact :: fsSr) bQ := av_cons (by simp [kfFact, Fct.vars]; decide) hAv_q
    have hAv_i_kf : Av (cf bP bQ a.h0 (B0 + 9) ++ (kfFact :: fsSr)) bI :=
      av_append (av_cf (by decide) (by decide)) (av_cons (by simp [kfFact, Fct.vars]; decide) hAv_i)
    refine FourthEncoderCallerRules.costP_seqA
      (L' := Hs (cf bP bQ a.h0 (B0 + 9) ++ (kfFact :: fsSr))) (Ret := fun _ => False)
      (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun u _ hL v hv => ?_) ?_
    · obtain ⟨Pv, hPv, h1p, h2p⟩ := hL (Fct.bd bP a.h0 B0) (by simp [fsSr, pf])
      obtain ⟨O1, N1, I1, K1, -, -, hKk, hpO, hK1⟩ := hL (rkf P5 a.p0.hp) (by simp)
      rw [ev_add2 (ev_lw hPv) (ev_cw _ 9)] at hv; cases hv
      have hKbound : K1.toNat < 2 ^ 63 → K1.toNat ≤ keptMaxN := by
        intro hK63; have h1 := (hK1 hK63).2.2
        have hbase : heapBase ≤ O1.toNat := Nat.le_trans hK.hbase (Nat.le_trans hK.hle hpO)
        have hb : heapBase = 2701131776 := rfl; have hse : scratchEnd = 2965299200 := rfl
        unfold keptMaxN; omega
      exact hs_append (hs_cf_new (by decide) hPv (by omega) (by omega) (by omega))
        (hs_upd hAv_q_kf (hs_cons ⟨K1, hKk, hKbound⟩ (hs_mono hL (fun f hf => List.mem_cons_of_mem _ hf))))
    -- i = 0
    refine FourthEncoderCallerRules.costP_seqA
      (L' := Hs (Fct.eqv bI 0#64 :: kfFact :: kJ a.h0 B0 fsSr)) (Ret := fun _ => False)
      (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun u _ hL v hv => ?_) ?_
    · rw [ev_cw] at hv; cases hv
      have hkf : kfFact.holds (u.locals.update (bI, .val (.word 0#64))) := by
        obtain ⟨K1, hK1, hKb⟩ := hL kfFact (by simp)
        exact ⟨K1, (lookup_update_ne _ _ (by decide)).trans hK1, hKb⟩
      have hcf' := hs_upd (v := .val (.word 0#64)) (av_cf (x := bI) (by decide) (by decide))
        (hs_mono hL (fun f hf => List.mem_append_left _ hf))
      have hfs' := hs_upd (v := .val (.word 0#64)) hAv_i (hs_mono hL (fun f hf => List.mem_append_right _ (List.mem_cons_of_mem _ hf)))
      exact hs_cons (lookup_update_self _ _ _) (hs_cons hkf (hs_append hcf' (hs_cons (bd_wd _ _ _) hfs')))
    -- keysLoop
    have hKLCost : Inv.CostP σ guestCtx (APre a (Hs (Fct.eqv bI 0#64 :: kfFact :: kJ a.h0 B0 fsSr)))
        MemSafe.BalEnc.keysLoop ((keptMaxN + 1) * (Bnm.keysBodyCostFast + 1)) := by
      intro u hu hPu hg
      obtain ⟨K1, hK1, hKbound⟩ := hPu.2 kfFact (by simp)
      have hI0 : u.locals.lookup bI = some (.val (.word 0#64)) := hPu.2 (Fct.eqv bI 0#64) (by simp)
      by_cases hK63 : K1.toNat < 2 ^ 63
      · have hKle := hKbound hK63
        exact while_less_N hKle (by decide) Bnm.keysBody_cost_fast
          (stepsB_sound bI true Bnm.keysBody' (by rfl))
          (keepsB_sound bKept Bnm.keysBody' (by rfl))
          u hu ⟨hK1, 0#64, hI0, Nat.zero_le _⟩ hg
      · -- Negative signed `kept`: `0 < kept` is false immediately (0 iterations)
        have hnot : ∀ t : State σ, t.locals = u.locals → ¬ CondTrue t (.cmp .less (lv bI) (lv bKept)) := by
          intro t ht ⟨w, hw, hw0⟩
          obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
          rw [ev_lw (ht.symm ▸ hI0)] at hx; rw [ev_lw (ht.symm ▸ hK1)] at hy; cases hx; cases hy
          simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
          rw [if_pos (by decide), if_neg (by omega)] at hxy; cases hxy
        exact ((Inv.costP_while (I := fun t => t.locals = u.locals) (fun _ => 0) 0 (Bb := 0)
          (fun _ h => h) (fun _ => rfl)
          (fun t _ ⟨ht, hc⟩ _ => (hnot t ht hc).elim)
          (fun t _ ⟨ht, hc⟩ _ _ => (hnot t ht hc).elim)
          (fun _ _ _ _ => Nat.le_refl _)
          (fun _ t _ ⟨ht, hc, _⟩ _ _ => (hnot t ht hc).elim)).mono
          (Nat.mul_le_mul (Nat.succ_le_succ (Nat.zero_le _)) (Nat.succ_le_succ (Nat.zero_le _)))) u hu rfl hg
    have hKLHoare : HoareG σ guestCtx (APre a (Hs (Fct.eqv bI 0#64 :: kfFact :: kJ a.h0 B0 fsSr)))
        MemSafe.BalEnc.keysLoop (AQ a (Hs (kJ a.h0 B0 fsSr)) (fun _ => False)) := by
      refine hoareG_preA (L' := Hs (kJ a.h0 B0 fsSr)) ?_
        (fun m hm => hs_mono hm (fun f hf => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hf)))
      exact hoareG_keysLoop hK hc le_rfl (by omega) (base := fsSr) (fun f hf x hx => by
        simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
        rcases hx with rfl | rfl | rfl | rfl
        · exact hAv_q f hf
        · exact hAv_i f hf
        · exact hAv_w f hf
        · exact hAv_sv2 f hf) hwP
    refine FourthEncoderCallerRules.costP_seqA hKLCost hKLHoare ?_
    -- wrapS bHl5 bP bQ balSec
    have hAv_hl5_kJ : Av (kJ a.h0 B0 fsSr) bHl5 :=
      av_append (av_cf (by decide) (by decide)) (av_cons (by simp [wd, Fct.vars]; decide) hAv_hl5)
    refine wrapS_cost_G hK hcal (UB := B0 + 9) (by omega) hAv_hl5_kJ ?_ ?_ (balSec_cost_G hK hc hcal hAm hAty (dst := dst))
    · intro m hm
      obtain ⟨B, hB, h1, h2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [kJ, cf, fsSr, pf])
      obtain ⟨C, hC', hC1, hC2⟩ := hm (Fct.bd bQ a.h0 (B0 + 9)) (by simp [kJ, cf])
      obtain ⟨B', C', hB', hC'', hrel⟩ := hm (Fct.rel bP bQ) (by simp [kJ, cf])
      rw [hB] at hB'; cases hB'; rw [hC'] at hC''; cases hC''
      exact ⟨B, C, hB, hC', h1, hrel, hC2⟩
    · intro m B C B' hm hB hCc h1 h2 h3
      obtain ⟨B1, hBB, hB1, hB2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [kJ, cf, fsSr, pf])
      rw [hB] at hBB; cases hBB
      obtain ⟨D, B2, hD, hB2', hrel⟩ := hm (Fct.rel bDst bP) (by simp [kJ, fsSr, pf])
      rw [hB] at hB2'; cases hB2'
      refine hs_append (hs_cons ⟨B', lookup_update_self _ _ _, by omega, by omega⟩
        (hs_cons ⟨D, B', by rw [lookup_update_ne _ _ (by decide)]; exact hD,
          lookup_update_self _ _ _, by omega⟩ (hs_nil _))) ?_
      exact hs_upd exbP (hs_mono hm (fun f hf => by simp [kJ, fsSr, ex, hf]))

def slotLoopPriceG : Nat :=
  slotPhiK * BalCursorAmort.domTopTight + FourthBalEncodeContinuation.slotLimit * (slotBnG + 1) + (slotBodyPriceG + 1)

def storSecPriceG : Nat :=
  slotLoopPriceG + (Bnm.wrapCostFast + keysSecPriceG)

def balEncodePriceG : Nat :=
  1 + Bnm.cRebT + (1 + 0 + (1 + sortedKeys32PriceG + storSecPriceG))

private def slotsMuG (u : State σ) : Nat :=
  match u.locals.lookup bI with
  | some (.val (.word I)) => FourthBalEncodeContinuation.slotLimit - I.toNat
  | _ => 0

theorem bal_encode_account_cost_fast {a : AwE σ} (hK : AwOK a) (hc : CsE a) :
    Inv.CalleeCostP σ guestCtx (nm "bal_encode_account")
      (fun vs s => AwInv a s ∧ FourthEncoderCallerBody.EncoderArgs a vs s) balEncodePriceG := by
  have hC := SourceCost.guestCtx_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hB0v : B0 = 2 ^ 40 + 128 := by unfold B0 domTop; rfl
  have hcal := AcceptedBalEncodeCallee.accepted_callees (σ := σ)
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := writerOK_put hK (by rw [hc.C, hc.H]; exact put_cs)
  have hwB := writerOK_bytes hK hC hA hT
  intro vs body callee rs hl s0 hs0 ⟨hloc, hinv0, dst, addr, ad, tmp, hvs, hFit, hd1, hd2⟩ hg0
  rw [hC] at hl
  obtain ⟨rfl, -, A1, B1, C1, D1, hvs0, l1, l2, l3, l4⟩ := Mpt.lookupCode_four
    code_bal_encode_account (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  rw [hvs] at hvs0; simp only [List.cons.injEq, and_true] at hvs0
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs0
  have hL0 : Hs [Fct.bd bDst a.h0 (2 ^ 60 - 16), Fct.eqv bDst dst, wd bAddr, Fct.eqv bAd ad, wd bTmp] s0.locals := by
    intro f hf
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl | rfl | rfl | rfl
    · exact ⟨dst, by rw [hloc]; exact l1, hd1, by omega⟩
    · show _ = _; rw [hloc]; exact l1
    · exact bd_wide (by rw [hloc]; exact l2)
    · show _ = _; rw [hloc]; exact l3
    · exact bd_wide (by rw [hloc]; exact l4)
  suffices H : Inv.CostP σ guestCtx
      (APre a (Hs [Fct.bd bDst a.h0 (2 ^ 60 - 16), Fct.eqv bDst dst, wd bAddr, Fct.eqv bAd ad, wd bTmp]))
      MemSafe.BalEnc.balBody balEncodePriceG from H s0 hs0 ⟨hinv0, hL0⟩ hg0
  unfold MemSafe.BalEnc.balBody balEncodePriceG
  -- p = dst + 9
  refine Inv.costP_dec fun s1 _ h1 vP hvP _ => ?_
  obtain ⟨D, hD, h1d, h2d⟩ := h1.2 (Fct.bd bDst a.h0 (2 ^ 60 - 16)) (by simp)
  rw [ev_add2 (ev_lw hD) (ev_cw _ 9)] at hvP; cases hvP
  let fs1 : List Fct := [Fct.bd bP a.h0 (2 ^ 60 - 7), Fct.rel bDst bP] ++
    [Fct.bd bDst a.h0 (2 ^ 60 - 16), Fct.eqv bDst dst, wd bAddr, Fct.eqv bAd ad, wd bTmp]
  have hAP1 : APre a (Hs fs1) (setVarHOLFinite bP (.val (.word (D + 9#64))) s1) := by
    refine ⟨awInv_same hK h1.1 rfl rfl rfl rfl,
      hs_append (hs_cons ⟨D + 9#64, lookup_update_self _ _ _, by bv_omega, by bv_omega⟩
        (hs_cons ⟨D, D + 9#64, (lookup_update_ne _ _ (by decide)).trans hD, lookup_update_self _ _ _, by bv_omega⟩ (hs_nil _)))
        (hs_upd (by av_p2) h1.2)⟩
  refine Inv.CostP.pre (P := APre a (Hs fs1)) ?_ (fun t _ ht => by subst ht; exact hAP1)
  -- w = rlp_encode_bytes(p, addr, 20)
  obtain ⟨RetF, hfB, hRetK⟩ := hwB
  refine FourthEncoderCallerRules.costP_decCallH hK hfB
    (Inv.calleeCostP_of_calleeCost Bnm.rlp_encode_bytes_costT)
    (fx := [Fct.rel2 bP bW Rw]) (by dsimp only [fs1]; av_p2) ?_ ?_ ?_
  · intro s _ hP vs1 hvs1 _
    obtain ⟨v1, v2, v3, rfl, e1, -, -⟩ := evs_three hvs1
    obtain ⟨P0, hP0, h1p, h2p⟩ := hP.2 (Fct.bd bP a.h0 (2 ^ 60 - 7)) (by simp [fs1])
    rw [ev_lw hP0] at e1; cases e1
    exact ⟨P0, rfl, h1p, by omega⟩
  · intro s vs1 v st hL hvs1 hRet _
    obtain ⟨v1, v2, v3, rfl, e1, -, -⟩ := evs_three hvs1
    obtain ⟨P0, hP0, h1p, h2p⟩ := hL (Fct.bd bP a.h0 (2 ^ 60 - 7)) (by simp [fs1])
    rw [ev_lw hP0] at e1; cases e1
    obtain ⟨k, hk, hk1, hk2, hk3⟩ := hRetK _ v hRet P0 rfl; subst hk
    exact hs_cons ⟨P0, BitVec.ofNat 64 k, (lookup_update_ne _ _ (by decide)).trans hP0,
      lookup_update_self _ _ _, k, rfl, hk1, hk2, hk3⟩ (hs_nil _)
  -- p = p + w
  let fs2 : List Fct := pf a.h0 B0 ++ [Fct.bd bDst a.h0 (2 ^ 60 - 16), Fct.eqv bDst dst, wd bAddr, Fct.eqv bAd ad, wd bTmp]
  rw [← Nat.zero_add (1 + 0 + (1 + sortedKeys32PriceG + storSecPriceG))]
  refine FourthEncoderCallerRules.costP_seqA (L' := Hs fs2) (Ret := fun _ => False)
    (Inv.costP_of_cost (cost_assign _ _ _)) (hoareG_assignA hK fun s _ hL v hv => ?_) ?_
  · obtain ⟨P0, W, hP0, hW, k, hWk, hk1, hk2, hk3⟩ := hL (Fct.rel2 bP bW Rw) (by simp)
    obtain ⟨D2, B1, hD2, hB1, hrel⟩ := hL (Fct.rel bDst bP) (by simp [fs1])
    obtain ⟨D1, hD1, h1d', h2d'⟩ := hL (Fct.bd bDst a.h0 (2 ^ 60 - 16)) (by simp [fs1])
    rw [hP0] at hB1; cases hB1; rw [hD2] at hD1; cases hD1
    rw [ev_add2 (ev_lw hP0) (ev_lw hW)] at hv; cases hv; subst hWk
    have hdt : domTop = 2 ^ 40 := rfl; have hk64 : k < 2 ^ 64 := by omega
    refine hs_append (hs_cons ⟨P0 + BitVec.ofNat 64 k, lookup_update_self _ _ _, by bv_omega, by bv_omega⟩
      (hs_cons ⟨D2, P0 + BitVec.ofNat 64 k, (lookup_update_ne _ _ (by decide)).trans hD2, lookup_update_self _ _ _, by bv_omega⟩ (hs_nil _)))
      (hs_upd (by av_p2)
        (hs_mono hL (fun f hf => by
          simp only [fs1, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf ⊢
          exact Or.inr (Or.inr hf))))
  -- mark = heap_mark()
  refine FourthEncoderCallerRules.costP_decCallH hK (asp_mark hK hC)
    (Inv.calleeCostP_of_calleeCost hcal.heap_mark)
    (fx := [markf a.p0.hp]) (by dsimp only [fs2]; av_p2)
    (fun _ _ _ _ hvs1 _ => Option.some.inj (hvs1.symm.trans evs_nil))
    (fun _ _ _ _ _ _ hRet _ => let ⟨w, _, hw, _, _, h1, h2, h3⟩ := hRet; hw ▸ hs_cons ⟨w, lookup_update_self _ _ _, h1, h2, h3⟩ (hs_nil _)) ?_
  -- sc = lds (ad + 0)
  refine Inv.costP_dec fun s2 hs2 h2 vSc hvSc _ => ?_
  obtain ⟨wSc, hwSc, hdSc, rfl⟩ := Struct.ev_load1_inv hvSc
  have hAdv : s2.locals.lookup bAd = some (.val (.word ad)) := h2.2 (Fct.eqv bAd ad) (by simp [fs2])
  rw [ev_add2 (ev_lw hAdv) (ev_cw _ 0)] at hwSc; cases hwSc
  rcases hFit with hnull | ⟨A, hAm, hAb, hAty⟩
  · exfalso
    have := nullSafe_guestCtx _ (hs2.2.1 ▸ hdSc)
    have h2' : (ad + 0#64).toNat = ad.toNat := by simp
    unfold nullMax heapBase at *; omega
  subst hAb
  have hFitSc : Fits a.Γ0 (.ptr tHTl32) (MemSafe.rd s2.memory (A.base + 0#64)) := by
    have hobj := obj_field hc h2.1 hAm (k := 0) (by rw [hAty]; decide)
    rw [hAty, show (guestC.ty tAD).slot 0 = .ptr tHTl32 from rfl] at hobj
    exact hobj
  let ex := ex3 a.Γ0 a.p0.hp a.h0 A dst
  have hAPex : APre a (Hs (pf a.h0 B0 ++ ex))
      (setVarHOLFinite bSc (.val (.word (MemSafe.rd s2.memory (A.base + 0#64)))) s2) := by
    refine ⟨awInv_same hK h2.1 rfl rfl rfl rfl, ?_⟩
    have hsub : Hs (scf a.Γ0 :: (markf a.p0.hp :: fs2)) (setVarHOLFinite bSc (.val (.word (MemSafe.rd s2.memory (A.base + 0#64)))) s2).locals :=
      hs_cons ⟨_, lookup_update_self _ _ _, hFitSc⟩ (hs_upd (by dsimp only [fs2]; av_p2) h2.2)
    exact hs_mono hsub (fun f hf => by
      simp only [ex, ex3, fs2, List.mem_cons, List.mem_append, List.not_mem_nil, or_false] at hf ⊢
      rcases hf with hpf | rfl | rfl | rfl | rfl | rfl | rfl | rfl
      · exact Or.inr (Or.inr (Or.inl hpf))
      · exact Or.inl rfl
      · exact Or.inr (Or.inl rfl)
      · exact Or.inr (Or.inr (Or.inr (Or.inl rfl)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inl rfl))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl rfl)))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inl rfl))))))
      · exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr (Or.inr rfl)))))))
  refine Inv.CostP.pre (P := APre a (Hs (pf a.h0 B0 ++ ex))) ?_ (fun t _ ht => by subst ht; exact hAPex)
  -- slots = sorted_keys32(sc, tmp)
  refine Band.costP_decCall (sorted_keys32_cost_G hK hc) ?_
    (PackedKeys.slot_keys Hooks.htabHooks_guestR (a := a) (fun h => csE_g hc h) (asp_sorted_keys32 hK hc)) ?_
  · intro s hs hP vs1 hvs1 cal1
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs1
    obtain ⟨T, hT', hfit⟩ := hP.2 (scf a.Γ0) (by simp [ex, ex3])
    obtain ⟨Tm, hTm, -, -⟩ := hP.2 (wd bTmp) (by simp [ex, ex3])
    rw [ev_lw hT'] at e1; rw [ev_lw hTm] at e2; cases e1; cases e2
    exact ⟨awInv_entry hK hP.1 cal1, T, Tm, rfl, hfit, hs.2.1⟩
  · intro s hs hP vs1 hvs1 cal1 vSlots stSlots hRSlots _ _
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs1
    obtain ⟨T, hT', hfit⟩ := hP.2 (scf a.Γ0) (by simp [ex, ex3])
    obtain ⟨Tm, hTm, -, -⟩ := hP.2 (wd bTmp) (by simp [ex, ex3])
    rw [ev_lw hT'] at e1; rw [ev_lw hTm] at e2; cases e1; cases e2
    obtain ⟨hinvSl, ⟨O, N, rfl, _, _⟩, hCnt⟩ :=
      hRSlots (awInv_entry hK hP.1 cal1) ⟨T, Tm, rfl, hfit, hs.2.1⟩ vSlots rfl
    have hNle : N.toNat ≤ FourthBalEncodeContinuation.slotLimit := hCnt O N rfl
    have hAv_slots : Av (pf a.h0 B0 ++ ex) bSlots :=
      av_append (av_pf (by decide) (by decide)) (ex3_avoid _ _ _ _ _ (by decide))
    have hAv_q_sl : Av (Fct.str2 bSlots (fun _ N' => N' = N) :: (pf a.h0 B0 ++ ex)) bQ :=
      av_cons (by simp [Fct.vars]; decide) (av_append (av_pf (by decide) (by decide)) (ex3_avoid _ _ _ _ _ (by decide)))
    have hAv_i_sl : Av (cf bP bQ a.h0 (B0 + 16) ++ (Fct.str2 bSlots (fun _ N' => N' = N) :: (pf a.h0 B0 ++ ex))) bI :=
      av_append (av_cf (by decide) (by decide))
        (av_cons (by simp [Fct.vars]; decide) (av_append (av_pf (by decide) (by decide)) (ex3_avoid _ _ _ _ _ (by decide))))
    -- q = p + 9
    unfold storSecPriceG
    refine Inv.costP_dec fun s3 _ hs3 vQ hvQ _ => ?_
    subst hs3
    have hP3 : (setVarHOLFinite bSlots (.rStruct [.val (.word O), .val (.word N)]) { stSlots with locals := s.locals }).locals.lookup bP =
        s.locals.lookup bP := lookup_update_ne _ _ (by decide)
    obtain ⟨B, hB, hB1, hB2⟩ := hP.2 (Fct.bd bP a.h0 B0) (by simp [pf])
    rw [ev_add2 (by rw [ev_lv, hP3]; exact hB) (ev_cw _ 9)] at hvQ; cases hvQ
    -- i = 0
    refine Inv.costP_dec fun s4 _ hs4 vI hvI _ => ?_
    subst hs4; rw [ev_cw] at hvI; cases hvI
    let fsSl : List Fct := Fct.str2 bSlots (fun _ N' => N' = N) :: sJ a.h0 B0 ex
    have hAPsl : APre a (Hs fsSl)
        (setVarHOLFinite bI (.val (.word 0#64)) (setVarHOLFinite bQ (.val (.word (B + 9#64)))
          (setVarHOLFinite bSlots (.rStruct [.val (.word O), .val (.word N)]) { stSlots with locals := s.locals }))) := by
      refine ⟨awInv_same hK hinvSl rfl rfl rfl rfl, ?_⟩
      have hSl0 : Hs (Fct.str2 bSlots (fun _ N' => N' = N) :: (pf a.h0 B0 ++ ex))
          (setVarHOLFinite bSlots (.rStruct [.val (.word O), .val (.word N)]) { stSlots with locals := s.locals }).locals :=
        hs_cons ⟨O, N, lookup_update_self _ _ _, rfl⟩ (hs_upd hAv_slots hP.2)
      have hQ0 : Hs (cf bP bQ a.h0 (B0 + 16) ++ (Fct.str2 bSlots (fun _ N' => N' = N) :: (pf a.h0 B0 ++ ex)))
          (setVarHOLFinite bQ (.val (.word (B + 9#64)))
            (setVarHOLFinite bSlots (.rStruct [.val (.word O), .val (.word N)]) { stSlots with locals := s.locals })).locals :=
        hs_append (hs_cf_new (by decide) (by rw [hP3]; exact hB) (by omega) (by omega) (by omega))
          (hs_upd hAv_q_sl hSl0)
      have hI0 : Hs (wd bI :: (cf bP bQ a.h0 (B0 + 16) ++ (Fct.str2 bSlots (fun _ N' => N' = N) :: (pf a.h0 B0 ++ ex))))
          (setVarHOLFinite bI (.val (.word 0#64))
            (setVarHOLFinite bQ (.val (.word (B + 9#64)))
              (setVarHOLFinite bSlots (.rStruct [.val (.word O), .val (.word N)]) { stSlots with locals := s.locals }))).locals :=
        hs_cons (bd_wd _ _ _) (hs_upd hAv_i_sl hQ0)
      exact hs_mono hI0 (fun f hf => by
        simp only [fsSl, sJ, List.mem_cons, List.mem_append] at hf ⊢
        rcases hf with rfl | rfl | hcf | hpf | hex'
        · exact Or.inr (Or.inr (Or.inl rfl))
        · exact Or.inl rfl
        · exact Or.inr (Or.inl hcf)
        · exact Or.inr (Or.inr (Or.inr (Or.inl hpf)))
        · exact Or.inr (Or.inr (Or.inr (Or.inr hex'))))
    -- slotLoop: CostP + HoareG
    have hSlotEx : ∀ f ∈ ex, ∀ x ∈ [bP, bQ, bI, bW, bSlot, bM, bL, bN, bLp, bR, bSv, bCs, bJ, bE, bC, bHl, bHl2, bHl3], x ∉ f.vars :=
      fun f hf x hx => ex3_avoid _ _ _ _ _ (x := x)
        ((by decide : ∀ y ∈ [bP, bQ, bI, bW, bSlot, bM, bL, bN, bLp, bR, bSv, bCs, bJ, bE, bC, bHl, bHl2, bHl3],
          y ∉ [bSc, bMark, bDst, bAddr, bAd, bTmp]) x hx) f hf
    have hSlotEx2 : ∀ f ∈ (Fct.str2 bSlots (fun _ N' => N' = N) :: ex),
        ∀ x ∈ [bP, bQ, bI, bW, bSlot, bM, bL, bN, bLp, bR, bSv, bCs, bJ, bE, bC, bHl, bHl2, bHl3], x ∉ f.vars := by
      intro f hf x hx
      rcases List.mem_cons.mp hf with rfl | hf
      · simp only [Fct.vars, List.mem_singleton]
        exact (by decide : ∀ y ∈ [bP, bQ, bI, bW, bSlot, bM, bL, bN, bLp, bR, bSv, bCs, bJ, bE, bC, bHl, bHl2, bHl3], y ≠ bSlots) x hx
      · exact hSlotEx f hf x hx
    have hSBHoare : HoareG σ guestCtx (APre a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex))))
        MemSafe.BalEnc.slotBody (AQ a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex))) (fun _ => False)) :=
      hoareG_slotBody hK hc le_rfl (by omega) (by simp [ex, ex3, scf]) (by simp [ex, ex3]) hSlotEx2 hwP
    have hLoopCost : Inv.CostP σ guestCtx (fun u => APre a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex))) u ∧
          ∃ I : BitVec 64, u.locals.lookup bI = some (.val (.word I)) ∧ I.toNat ≤ FourthBalEncodeContinuation.slotLimit)
        (.while (.cmp .less (lv bI) (.rfield 1 (lv bSlots))) MemSafe.BalEnc.slotBody)
        slotLoopPriceG := by
      unfold slotLoopPriceG
      let ΦS : State σ → Nat := fun u =>
        match u.locals.lookup bQ with
        | some (.val (.word Q)) => slotPhiK * (BalCursorAmort.domTopTight - Q.toNat)
        | _ => 0
      refine BalCursorAmort.amort_while_cursor
        (I := fun u => APre a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex))) u ∧
          ∃ I : BitVec 64, u.locals.lookup bI = some (.val (.word I)) ∧ I.toNat ≤ FourthBalEncodeContinuation.slotLimit)
        ΦS slotsMuG (slotPhiK * BalCursorAmort.domTopTight) FourthBalEncodeContinuation.slotLimit slotBnG slotBodyPriceG
        (fun u ⟨h1, h2⟩ => ⟨⟨awInv_same hK h1.1 rfl rfl rfl rfl, h1.2⟩, h2⟩) (fun _ => rfl) (fun _ => rfl)
        (fun u _ => by
          unfold ΦS
          split
          · exact Nat.mul_le_mul_left _ (Nat.sub_le _ _)
          · exact Nat.zero_le _)
        (fun u _ _ => by unfold slotsMuG; split <;> omega) ?_
      intro u hu ⟨hPu, I, hI, hIle⟩ ⟨w, hw, hw0⟩ hg
      constructor
      · intro hn
        obtain ⟨Q0, hQ0, _, _⟩ := hPu.2 (Fct.bd bQ a.h0 (B0 + 16)) (by simp [sJ, cf])
        obtain ⟨Q', hQ', _, hclk⟩ := slotBody_amort hK hc hcal
          (ex := Fct.str2 bSlots (fun _ N' => N' = N) :: ex) (by simp [ex, ex3]) (by simp [ex, ex3])
          hu hPu hQ0 hn
        have hPost := (hSBHoare u hu hPu (by rw [hn]; simp [Good])).2.1 hn
        obtain ⟨O1, N1, hSl, hN1eq⟩ := hPu.2 (Fct.str2 bSlots (fun _ N' => N' = N)) (by simp [sJ])
        rw [hN1eq] at hSl
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
        rw [ev_lw hI] at hx; cases hx
        rw [ev_rfield (Struct.ev_lw' hSl) 1] at hy
        simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hy; cases hy
        have h63 := FourthBalEncodeContinuation.slotLimit_small
        have hIlt : I.toNat < N.toNat := (less_lt (by omega) hxy).2
        have hI1 := stepsB_sound (σ := σ) bI true MemSafe.BalEnc.slotBody AcceptedBalEncodeCore.slot_steps u I hI (Or.inl hn)
        have hIp1 : (I + 1).toNat = I.toNat + 1 := by
          rw [BitVec.toNat_add]; have h1 : (1 : BitVec 64).toNat = 1 := rfl; rw [h1]; omega
        refine ⟨by simp only [ΦS, hQ0, hQ']; exact hclk, ⟨hPost, I + 1, hI1, by omega⟩, ?_⟩
        simp only [slotsMuG, hI, hI1, stepFun, if_true]; omega
      · intro hne
        exact ⟨noContB_sound MemSafe.BalEnc.slotBody (by rfl) u,
          (slotBody_cost_G hK hc hcal (ex := Fct.str2 bSlots (fun _ N' => N' = N) :: ex) (by simp [ex, ex3])) u hu hPu hg⟩
    have hLoopHoare : HoareG σ guestCtx (APre a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex))))
        (.while (.cmp .less (lv bI) (.rfield 1 (lv bSlots))) MemSafe.BalEnc.slotBody)
        (AQ a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex))) (fun _ => False)) :=
      hoareG_whileA hK (hoareG_pre hSBHoare (fun _ _ h => h.1)) (fun _ _ h _ => h)
    have hAPsl_sJ : APre a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex)))
        (setVarHOLFinite bI (.val (.word 0#64)) (setVarHOLFinite bQ (.val (.word (B + 9#64)))
          (setVarHOLFinite bSlots (.rStruct [.val (.word O), .val (.word N)]) { stSlots with locals := s.locals }))) :=
      ⟨hAPsl.1, hs_mono hAPsl.2 (fun f hf => by
        simp only [fsSl, sJ, List.mem_cons, List.mem_append] at hf ⊢
        rcases hf with rfl | hcf | hpf | rfl | hex'
        · exact Or.inr (Or.inl rfl)
        · exact Or.inr (Or.inr (Or.inl hcf))
        · exact Or.inr (Or.inr (Or.inr (Or.inl hpf)))
        · exact Or.inl rfl
        · exact Or.inr (Or.inr (Or.inr (Or.inr hex'))))⟩
    refine Inv.costP_seq (R := APre a (Hs (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex))))
      (hLoopCost.pre fun t _ ht => by
        subst ht; exact ⟨hAPsl_sJ, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩)
      (fun t ht ht' htr hr => (Frames.hoare_of_hoareG hLoopHoare t ht (by subst ht'; exact hAPsl_sJ) htr).2.1 hr) ?_
    -- wrapS bHl4 bP bQ keysSec
    have hAv_hl4 : Av (sJ a.h0 B0 (Fct.str2 bSlots (fun _ N' => N' = N) :: ex)) bHl4 :=
      av_cons (by simp [wd, Fct.vars]; decide)
        (av_append (av_cf (by decide) (by decide))
          (av_append (av_pf (by decide) (by decide))
            (av_cons (by simp [Fct.vars]; decide) (ex3_avoid _ _ _ _ _ (by decide)))))
    refine wrapS_cost_G hK hcal (UB := B0 + 16) (by omega) hAv_hl4 ?_ ?_ (keysSec_cost_G hK hc hcal hAm hAty (dst := dst))
    · intro m hm
      obtain ⟨B1, hB1, h1, h2⟩ := hm (Fct.bd bP a.h0 B0) (by simp [sJ, pf])
      obtain ⟨C1, hC1, hC1a, hC1b⟩ := hm (Fct.bd bQ a.h0 (B0 + 16)) (by simp [sJ, cf])
      obtain ⟨B2, C2, hB2, hC2, hrel⟩ := hm (Fct.rel bP bQ) (by simp [sJ, cf])
      rw [hB1] at hB2; cases hB2; rw [hC1] at hC2; cases hC2
      exact ⟨B1, C1, hB1, hC1, h1, hrel, hC1b⟩
    · intro m B1 C1 B' hm hB1 hC1 h1 h2 h3
      obtain ⟨B2, hB2, _, _⟩ := hm (Fct.bd bP a.h0 B0) (by simp [sJ, pf])
      rw [hB1] at hB2; cases hB2
      obtain ⟨D1, B3, hD1, hB3, _⟩ := hm (Fct.rel bDst bP) (by simp [sJ, pf])
      rw [hB1] at hB3; cases hB3
      refine hs_append (hs_cons ⟨B', lookup_update_self _ _ _, by omega, by omega⟩
        (hs_cons ⟨D1, B', (lookup_update_ne _ _ (by decide)).trans hD1, lookup_update_self _ _ _, by omega⟩ (hs_nil _))) ?_
      exact hs_upd (ex3_avoid _ _ _ _ _ (by decide)) (hs_mono hm (fun f hf => by simp [sJ, ex, hf]))

/-! ## 5. Plugging directly into `FourthEncoderTypedPhase2.phase2_cost` -/

def phase2BoundFast : Nat :=
  FourthEncoderTypedPhase2.phase2Bound balEncodePriceG

theorem phase2_cost_tight {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    (hgw : a.gw = []) (hBA : Bal.BalNN a.s0 a.Γ0) :
    Inv.CostP σ guestCtx (AwInv a) MemSafe.BalEnc.phase2 phase2BoundFast :=
  FourthEncoderTypedPhase2.phase2_cost hK hc hgw hBA (bal_encode_account_cost_fast hK hc)

end InitECandidate.Solver.Tight2
