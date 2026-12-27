import InitECandidate.Solver.Ssz.Mp2
import InitECandidate.Solver.Ssz.MerkleFast

/-!
# Tighter `merkleize_progressive` via 16-level geometric induction

Uses `Ssz.MerkleFast.merkleize_cost_le` for levels `j = 0..14` (`cnt ≤ size = 4^j ≤ 2^28`),
`Ssz.MerkleFast.merkleize_cost_fast` + `merkleize_no_return_30` at level `j = 15` (`size = 2^30`,
where `cnt = 2^30` cannot return normally and `cnt < 2^30` forces `off' = (4^16 - 1)/3 > n` so the
loop exits immediately with `k = 16`), and bounds `mpLoop2` by `k ≤ 16`.

Total `mp2PriceFast ≈ 2.557 × 10^{10}` (down from `5.824 × 10^{12}`, a `227×` drop).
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

/-! ## Basic helpers -/

private theorem tight_tbl {f : MlS} {B : Nat}
    (h : InitECandidate.Solver.Tight.tblT f = some B) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Tight.tblT_sound f B h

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

private theorem mpRestIt_cost : Cost σ guestCtx mpRestIt 0 :=
  Cost.mono (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by omega)

def mpItBFast : Nat := 1 + mkPriceFast

theorem mpIt_cost_fast : Cost σ guestCtx mpIt mpItBFast := by
  have h1 : Cost σ guestCtx (.ite (.cmp .lower (vv "size") (vv "cnt")) (.assign .local (nm "cnt") (vv "size")) .skip) 0 :=
    Cost.mono (cost_ite (cost_assign _ _ _) cost_skip) (by omega)
  have h3 : Cost σ guestCtx mpCall (1 + mkPriceFast + 0) :=
    cost_call (Bh := 0) merkleize_cost_fast (by intro _ _ _ _ h; cases h)
  exact Cost.mono (cost_dec (cost_seq h1 (cost_seq h3 mpRestIt_cost))) (by unfold mpItBFast; omega)

/-! ## 16-level geometric invariant -/

def offAt (j : Nat) : Nat := (4 ^ j - 1) / 3
def szAt (j : Nat) : Nat := 2 ^ (2 * j)

private theorem dvd_three_four_pow (j : Nat) : 3 ∣ 4 ^ j - 1 := by
  induction j with
  | zero => exact ⟨0, rfl⟩
  | succ k ih =>
    obtain ⟨m, hm⟩ := ih
    refine ⟨4 * m + 1, ?_⟩
    have hpos : 1 ≤ 4 ^ k := Nat.one_le_pow k 4 (by omega)
    rw [pow_succ]
    omega

private theorem offAt_succ (j : Nat) : offAt (j + 1) = offAt j + szAt j := by
  obtain ⟨m, hm⟩ := dvd_three_four_pow j
  have hpos : 1 ≤ 4 ^ j := Nat.one_le_pow j 4 (by omega)
  have hsz : szAt j = 4 ^ j := by unfold szAt; rw [pow_mul]; rfl
  have h4 : 4 ^ (j + 1) - 1 = 3 * (m + 4 ^ j) := by rw [pow_succ]; omega
  unfold offAt
  rw [hsz, hm, h4, Nat.mul_div_right _ (by decide), Nat.mul_div_right _ (by decide)]

private theorem szAt_shl2 (j : Nat) :
    (BitVec.ofNat 64 (szAt j)) <<< (2 : Nat) = BitVec.ofNat 64 (szAt (j + 1)) := by
  unfold szAt
  exact shl_pow (2 * j)

private def Level (j : Nat) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup (nm "k") = some (.val (.word (BitVec.ofNat 64 j))) ∧
  s.locals.lookup (nm "off") = some (.val (.word (BitVec.ofNat 64 (offAt j)))) ∧
  s.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (szAt j))))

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

private theorem mpIt_step_level {j : Nat} :
    Hoare σ guestCtx (Level j) mpIt (fun r t => r = none → Level (j + 1) t) := by
  rw [eMpIt]
  refine hoare_dec fun s _ hL _ _ _ => ?_
  refine hoare_pre (P := Level j) ?_ (by
    rintro t _ rfl
    exact ⟨(lk_set_ne _ _ (by decide)).trans hL.1,
      (lk_set_ne _ _ (by decide)).trans hL.2.1,
      (lk_set_ne _ _ (by decide)).trans hL.2.2⟩)
  have keepL : ∀ p : ProgHOL 64, keepsB (nm "k") p = true → keepsB (nm "off") p = true →
      keepsB (nm "size") p = true → Hoare σ guestCtx (Level j) p (fun r t => r = none → Level j t) := by
    intro p hk hoff hsz t _ ht _ hr
    exact ⟨(keepsB_sound _ _ hk t (Or.inl hr)).trans ht.1,
      (keepsB_sound _ _ hoff t (Or.inl hr)).trans ht.2.1,
      (keepsB_sound _ _ hsz t (Or.inl hr)).trans ht.2.2⟩
  refine hoare_seq (R := fun r t => r = none → Level j t)
    (keepL mpIte (by decide) (by decide) (by decide))
    (fun _ _ _ hr _ _ hn => absurd hn hr) (hoare_pre ?_ fun _ _ h => h rfl)
  refine hoare_seq (R := fun r t => r = none → Level j t)
    (keepL mpCall (by decide) (by decide) (by decide))
    (fun _ _ _ hr _ _ hn => absurd hn hr) (hoare_pre ?_ fun _ _ h => h rfl)
  unfold mpRestIt
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "k") = some (.val (.word (BitVec.ofNat 64 j))) ∧
      t.locals.lookup (nm "off") = some (.val (.word (BitVec.ofNat 64 (offAt (j + 1))))) ∧
      t.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (szAt j)))))
    ?_ (fun _ _ _ hr _ _ hn => absurd hn hr) (hoare_pre ?_ fun _ _ h => h rfl)
  · refine hoare_assign fun t _ hL v hv _ _ => ?_
    have hev : ev t (.op .add [lv (nm "off"), lv (nm "size")]) =
        some (.val (.word (BitVec.ofNat 64 (offAt j) + BitVec.ofNat 64 (szAt j)))) :=
      ev_add2 (by rw [ev_lv]; exact hL.2.1) (by rw [ev_lv]; exact hL.2.2)
    change ev t (.op .add [lv (nm "off"), lv (nm "size")]) = some v at hv
    rw [hev] at hv; cases hv
    have hadd : BitVec.ofNat 64 (offAt j) + BitVec.ofNat 64 (szAt j) = BitVec.ofNat 64 (offAt (j + 1)) := by
      rw [offAt_succ]; simp [BitVec.ofNat_add]
    refine ⟨(lk_set_ne _ _ (by decide)).trans hL.1, by rw [hadd]; exact lk_set_self _ _ _,
      (lk_set_ne _ _ (by decide)).trans hL.2.2⟩
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "k") = some (.val (.word (BitVec.ofNat 64 j))) ∧
      t.locals.lookup (nm "off") = some (.val (.word (BitVec.ofNat 64 (offAt (j + 1))))) ∧
      t.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (szAt (j + 1))))))
    ?_ (fun _ _ _ hr _ _ hn => absurd hn hr) (hoare_pre ?_ fun _ _ h => h rfl)
  · refine hoare_assign fun t _ hL v hv _ _ => ?_
    have hev : ev t (.shift .lsl (lv (nm "size")) (cw 2)) =
        some (.val (.word ((BitVec.ofNat 64 (szAt j)) <<< (2 : Nat)))) := by
      rw [ev_shift (by rw [ev_lv]; exact hL.2.2) (ev_cw _ 2)]
      simp [wordShiftHOL]
    change ev t (.shift .lsl (lv (nm "size")) (cw 2)) = some v at hv
    rw [hev] at hv; cases hv
    rw [szAt_shl2]
    exact ⟨(lk_set_ne _ _ (by decide)).trans hL.1, (lk_set_ne _ _ (by decide)).trans hL.2.1, lk_set_self _ _ _⟩
  refine hoare_assign fun t _ hL v hv _ _ => ?_
  have hev : ev t (.op .add [lv (nm "k"), cw 1]) =
      some (.val (.word (BitVec.ofNat 64 j + BitVec.ofNat 64 1))) :=
    ev_add2 (by rw [ev_lv]; exact hL.1) (ev_cw _ 1)
  change ev t (.op .add [lv (nm "k"), cw 1]) = some v at hv
  rw [hev] at hv; cases hv
  have hk1 : BitVec.ofNat 64 j + BitVec.ofNat 64 1 = BitVec.ofNat 64 (j + 1) := by simp [BitVec.ofNat_add]
  dsimp only [Level]
  rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide)]
  exact ⟨by rw [hk1]; exact lk_set_self _ _ _,
    (lk_set_ne _ _ (by decide)).trans hL.2.1, (lk_set_ne _ _ (by decide)).trans hL.2.2⟩

private theorem mpIt_cost_le {j : Nat} (hj : j ≤ 14) :
    Inv.CostP σ guestCtx (Level j) mpIt (1 + mkPriceLe (2 * j)) := by
  have h2j : 2 * j ≤ 28 := by omega
  have hsz_toNat : (BitVec.ofNat 64 (szAt j)).toNat = 2 ^ (2 * j) := pow_toNat (by omega)
  rw [eMpIt]
  refine Inv.costP_dec fun s _ hL _ _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (szAt j))))) ?_ (by
    rintro t _ rfl; exact (lk_set_ne _ _ (by decide)).trans hL.2.2)
  have hseq : Inv.CostP σ guestCtx
      (fun t => t.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (szAt j)))))
      (.seq mpIte (.seq mpCall mpRestIt)) (0 + ((1 + mkPriceLe (2 * j) + 0) + 0)) := by
    refine Inv.costP_seq (R := fun t => ∃ C : BitVec 64,
        t.locals.lookup (nm "cnt") = some (.val (.word C)) ∧ C.toNat ≤ 2 ^ (2 * j))
      (Inv.costP_of_cost (Cost.mono (cost_ite (cost_assign _ _ _) cost_skip) (by omega))) ?_ ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_assign fun t _ ⟨hsz, _⟩ w hw _ _ => ?_
        change ev t (lv (nm "size")) = some w at hw
        rw [ev_lv, hsz] at hw; cases hw
        exact ⟨BitVec.ofNat 64 (szAt j), lk_set_self _ _ _, by omega⟩
      · refine hoare_skip fun t _ ⟨hsz, hf⟩ _ => ?_
        simp only [ev, evalHOLExact, vv, lv] at hf
        split at hf
        · rename_i x y hx hy
          rw [hsz] at hx; cases hx
          simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
          have hfalse : wordCmpHOL .lower (BitVec.ofNat 64 (szAt j)) y = false := by
            cases hc : wordCmpHOL .lower (BitVec.ofNat 64 (szAt j)) y
            · rfl
            · rw [hc] at hf; simp at hf
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hfalse
          exact ⟨y, hy, by omega⟩
        · simp at hf
    · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost mpRestIt_cost)
      rw [eMpCall]
      refine Inv.costP_callD (merkleize_cost_le (E := 2 * j) h2j) fun t _ ⟨C, hC, hCle⟩ vs hvs _ => ?_
      obtain ⟨v0, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
      obtain ⟨v1, vs2, rfl, h2, -⟩ := Spec.evs_cons_inv h1
      change ev t (lv (nm "cnt")) = some v1 at h2
      rw [ev_lv, hC] at h2; cases h2
      exact ⟨C, rfl, hCle⟩
  exact hseq.mono (by omega)

private theorem mpIt_no_complete_15_ge {N : BitVec 64} (hN : offAt 16 ≤ N.toNat) :
    Hoare σ guestCtx
      (fun t => Level 15 t ∧ t.locals.lookup (nm "n") = some (.val (.word N)))
      mpIt (fun _ _ => False) := by
  have h15 : offAt 15 = 357913941 := by decide
  have h16 : offAt 16 = 1431655765 := by decide
  have hsz15 : szAt 15 = 2 ^ 30 := by decide
  have hoff15_toNat : (BitVec.ofNat 64 (offAt 15)).toNat = offAt 15 := by rw [h15]; decide
  have hsz15_toNat : (BitVec.ofNat 64 (2 ^ 30)).toNat = 2 ^ 30 := by decide
  rw [eMpIt]
  refine hoare_dec fun s _ ⟨hL, hn⟩ v hv _ => ?_
  have hsub : ev s (.op .sub [lv (nm "n"), lv (nm "off")]) =
      some (.val (.word (N - BitVec.ofNat 64 (offAt 15)))) :=
    ev_op2 (o := .sub) (by rw [ev_lv]; exact hn) (by rw [ev_lv]; exact hL.2.1)
  change ev s (.op .sub [lv (nm "n"), lv (nm "off")]) = some v at hv
  rw [hsub] at hv; cases hv
  set C0 : BitVec 64 := N - BitVec.ofNat 64 (offAt 15)
  have hC0_ge : 2 ^ 30 ≤ C0.toNat := by
    have hle : BitVec.ofNat 64 (offAt 15) ≤ N := by
      show (BitVec.ofNat 64 (offAt 15)).toNat ≤ N.toNat; omega
    have hsubN : C0.toNat = N.toNat - (BitVec.ofNat 64 (offAt 15)).toNat := BitVec.toNat_sub_of_le hle
    omega
  refine hoare_pre (P := fun t =>
      t.locals.lookup (nm "cnt") = some (.val (.word C0)) ∧
      t.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30))))) ?_ (by
    rintro t _ rfl
    exact ⟨lk_set_self _ _ _, by rw [← hsz15]; exact (lk_set_ne _ _ (by decide)).trans hL.2.2⟩)
  refine hoare_seq (R := fun r t => r = none ∧
      t.locals.lookup (nm "cnt") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))))
    ?_ (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre ?_ fun _ _ h => h.2)
  · unfold mpIte
    refine hoare_ite ?_ ?_
    · refine hoare_assign fun t _ ⟨⟨_, hsz⟩, _⟩ w hw _ => ?_
      change ev t (lv (nm "size")) = some w at hw
      rw [ev_lv, hsz] at hw; cases hw
      exact ⟨rfl, lk_set_self _ _ _⟩
    · refine hoare_skip fun t _ ⟨⟨hcnt, hsz⟩, hf⟩ => ?_
      have hev := ev_cmp (o := .lower) (s := t) (a := lv (nm "size")) (b := lv (nm "cnt"))
        (by rw [ev_lv]; exact hsz) (by rw [ev_lv]; exact hcnt)
      change ev t (.cmp .lower (lv (nm "size")) (lv (nm "cnt"))) = some (.val (.word 0)) at hf
      rw [hev] at hf
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
      have hfalse : wordCmpHOL .lower (BitVec.ofNat 64 (2 ^ 30)) C0 = false := by
        cases hc : wordCmpHOL .lower (BitVec.ofNat 64 (2 ^ 30)) C0
        · rfl
        · rw [hc] at hf; simp at hf
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hfalse
      have hC0_eq : C0 = BitVec.ofNat 64 (2 ^ 30) := BitVec.eq_of_toNat_eq (by omega)
      exact ⟨rfl, hC0_eq ▸ hcnt⟩
  · refine hoare_seq (R := fun _ _ => False) ?_ (fun _ _ _ _ _ h => h) (hoare_false fun _ h => h)
    rw [eMpCall]
    refine hoare_callD merkleize_no_return_30 fun t _ hcnt vs hvs _ v _ hRet _ => ?_
    obtain ⟨v0, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
    obtain ⟨v1, vs2, rfl, h2, -⟩ := Spec.evs_cons_inv h1
    change ev t (lv (nm "cnt")) = some v1 at h2
    rw [ev_lv, hcnt] at h2; cases h2
    exact hRet rfl v rfl

/-! ## Level-by-level induction on `.while mpC mpIt` -/

def mpLoopCost : Nat → Nat
  | 0 => 1 + mpItBFast
  | d + 1 => (1 + (1 + mkPriceLe (2 * (14 - d)))) + mpLoopCost d

private theorem loop_from_15 (s : PanSemStateFiniteExact 64 σ) (hs : InCtx s guestCtx) (hL : Level 15 s) :
    (Good (evaluateHOLFiniteState s (.while mpC mpIt)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while mpC mpIt)).2.clock + mpLoopCost 0) ∧
    ((evaluateHOLFiniteState s (.while mpC mpIt)).1 = none →
      ∃ K : BitVec 64, (evaluateHOLFiniteState s (.while mpC mpIt)).2.locals.lookup (nm "k") = some (.val (.word K)) ∧
        K.toNat ≤ 16) := by
  have h16_toNat : (BitVec.ofNat 64 (offAt 16)).toNat = offAt 16 := by decide
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · rename_i w hw
    split
    · rename_i hne
      have hc : CondTrue s mpC := condTrue_iff.mpr ⟨w, hw, hne⟩
      obtain ⟨X, N, hX, hN, hXN⟩ := cond_lt hc
      split
      · exact ⟨fun hg => absurd rfl hg.1, fun h => by cases h⟩
      · rename_i hclk0
        have hdecs : InCtx (decClockHOLFinite s) guestCtx := hs
        have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
        have hL_d : Level 15 (decClockHOLFinite s) := hL
        have hN_d : (decClockHOLFinite s).locals.lookup (nm "n") = some (.val (.word N)) := hN
        have hcost := mpIt_cost_fast (decClockHOLFinite s) hdecs
        by_cases hge : offAt 16 ≤ N.toNat
        · have hnc := mpIt_no_complete_15_ge hge (decClockHOLFinite s) hdecs ⟨hL_d, hN_d⟩
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) mpIt).1 with
          | none =>
            exact absurd (hnc (by rw [ho]; trivial)) False.elim
          | some r =>
            cases r with
            | «continue» => exact absurd (hnc (by rw [ho]; trivial)) False.elim
            | «break» => exact absurd (hnc (by rw [ho]; trivial)) False.elim
            | returned _ => exact absurd (hnc (by rw [ho]; trivial)) False.elim
            | exception _ _ =>
              dsimp only
              refine ⟨fun hg => ?_, fun h => by cases h⟩
              have hc1 := (hcost (by rw [ho]; exact hg)).1
              unfold mpLoopCost; omega
            | timeOut =>
              dsimp only
              refine ⟨fun hg => ?_, fun h => by cases h⟩
              have hc1 := (hcost (by rw [ho]; exact hg)).1
              unfold mpLoopCost; omega
            | error =>
              dsimp only
              refine ⟨fun hg => ?_, fun h => by cases h⟩
              have hc1 := (hcost (by rw [ho]; exact hg)).1
              unfold mpLoopCost; omega
            | finalFfi _ =>
              dsimp only
              refine ⟨fun hg => ?_, fun h => by cases h⟩
              have hc1 := (hcost (by rw [ho]; exact hg)).1
              unfold mpLoopCost; omega
        · cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) mpIt).1 with
          | none =>
            dsimp only
            set st := (evaluateHOLFiniteState (decClockHOLFinite s) mpIt).2
            have hL16 : Level 16 st := mpIt_step_level (decClockHOLFinite s) hdecs hL_d (by rw [ho]; trivial) ho
            have hN' : st.locals.lookup (nm "n") = some (.val (.word N)) :=
              (keepsB_sound (nm "n") mpIt (by decide) (decClockHOLFinite s) (Or.inl ho)).trans hN_d
            have hfalse : ev st mpC = some (.val (.word 0)) := by
              rw [mpC, ev_cmp (by unfold vv; rw [ev_lv]; exact hL16.2.1) (by unfold vv; rw [ev_lv]; exact hN')]
              have hcmp : wordCmpHOL .lower (BitVec.ofNat 64 (offAt 16)) N = false := by
                simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def]; omega
              rw [hcmp]; rfl
            rw [evaluateHOLFiniteState_eq_evaluate_def st (.while mpC mpIt)]; dsimp only
            split
            · rename_i w2 hw2
              have hw20 : w2 = 0#64 := by
                have h' : ev st mpC = some (.val (.word w2)) := hw2
                rw [hfalse] at h'; cases h'; rfl
              subst hw20
              rw [if_neg (by decide)]; dsimp only
              refine ⟨fun _ => ?_, fun _ => ⟨BitVec.ofNat 64 16, hL16.1, by decide⟩⟩
              have hc1 := (hcost (by rw [ho]; simp [Good])).1
              unfold mpLoopCost; omega
            · rename_i hno
              exact absurd hfalse (hno 0#64)
          | some r =>
            cases r with
            | «continue» =>
              have hnone := mpIt_none (decClockHOLFinite s) hdecs trivial (by rw [ho]; trivial)
              rw [ho] at hnone; cases hnone
            | «break» =>
              have hnone := mpIt_none (decClockHOLFinite s) hdecs trivial (by rw [ho]; trivial)
              rw [ho] at hnone; cases hnone
            | _ =>
              dsimp only
              refine ⟨fun hg => ?_, fun h => by cases h⟩
              have hc1 := (hcost (by rw [ho]; exact hg)).1
              unfold mpLoopCost; omega
    · refine ⟨fun _ => by dsimp only; omega, fun _ => ⟨BitVec.ofNat 64 15, hL.1, by decide⟩⟩
  · exact ⟨fun hg => absurd rfl hg.2, fun h => by cases h⟩

private theorem loop_from :
    ∀ d (_hd : d ≤ 15) (s : PanSemStateFiniteExact 64 σ),
      InCtx s guestCtx → Level (15 - d) s →
      (Good (evaluateHOLFiniteState s (.while mpC mpIt)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while mpC mpIt)).2.clock + mpLoopCost d) ∧
      ((evaluateHOLFiniteState s (.while mpC mpIt)).1 = none →
        ∃ K : BitVec 64, (evaluateHOLFiniteState s (.while mpC mpIt)).2.locals.lookup (nm "k") = some (.val (.word K)) ∧
          K.toNat ≤ 16) := by
  intro d
  induction d with
  | zero =>
    intro _ s hs hL
    exact loop_from_15 s hs hL
  | succ k ih =>
    intro hd s hs hL
    have hj : 15 - (k + 1) = 14 - k := by omega
    have hj1 : 15 - (k + 1) + 1 = 15 - k := by omega
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        split
        · exact ⟨fun hg => absurd rfl hg.1, fun h => by cases h⟩
        · rename_i hclk0
          have hdecs : InCtx (decClockHOLFinite s) guestCtx := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hL_d : Level (15 - (k + 1)) (decClockHOLFinite s) := hL
          have hcost := mpIt_cost_le (j := 14 - k) (by omega) (decClockHOLFinite s) hdecs (hj ▸ hL_d)
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) mpIt).1 with
          | none =>
            dsimp only
            have hL' : Level (15 - k) (evaluateHOLFiniteState (decClockHOLFinite s) mpIt).2 :=
              hj1 ▸ mpIt_step_level (decClockHOLFinite s) hdecs hL_d (by rw [ho]; trivial) ho
            have hnext := ih (by omega) _ (inCtx_eval hdecs mpIt) hL'
            refine ⟨fun hg => ?_, hnext.2⟩
            have hc1 := hcost (by rw [ho]; simp [Good])
            have hc2 := hnext.1 hg
            unfold mpLoopCost; omega
          | some r =>
            cases r with
            | «continue» =>
              have hnone := mpIt_none (decClockHOLFinite s) hdecs trivial (by rw [ho]; trivial)
              rw [ho] at hnone; cases hnone
            | «break» =>
              have hnone := mpIt_none (decClockHOLFinite s) hdecs trivial (by rw [ho]; trivial)
              rw [ho] at hnone; cases hnone
            | _ =>
              dsimp only
              refine ⟨fun hg => ?_, fun h => by cases h⟩
              have hc1 := hcost (by rw [ho]; exact hg)
              unfold mpLoopCost; omega
      · refine ⟨fun _ => by dsimp only; omega, fun _ => ⟨BitVec.ofNat 64 (15 - (k + 1)), hL.1, ?_⟩⟩
        rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega
    · exact ⟨fun hg => absurd rfl hg.2, fun h => by cases h⟩

/-! ## Fast `mpLoop2` and `mpTail` under `k ≤ 16` -/

def bLoop2Fast : Nat := (16 + 1) * ((1 + 0 + 0) + 1)
def bTailFast : Nat := (1 + tinyCopy 32 + 0) + (bLoop2Fast + ((1 + tinyCopy 32 + 0) + ((1 + 0 + 0) + 0)))

private theorem mpLoop2_cost :
    Inv.CostP σ guestCtx
      (fun s => ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ 16)
      mpLoop2 bLoop2Fast := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup (nm "k") with
    | some (.val (.word K)) => K.toNat
    | _ => 0
  have hsha : CalleeCost σ guestCtx (nm "sha256_pair") 0 :=
    tight_tbl (f := nm "sha256_pair") (B := 0) (by decide_cbv)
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
  refine Inv.costP_while μ 16 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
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
      (fun s => ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ 16)
      mpTail bTailFast := by
  let PK : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ 16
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
        (cost_call (Bh := 0) (tight_tbl (f := nm "heap_release") (B := 0) (by decide_cbv)) (by intro _ _ _ _ h; cases h))
        (cost_return _))
    exact Inv.costP_seq (R := fun _ => True) mpLoop2_cost (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hrest)

def mp2PriceFast : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + (mpLoopCost 15 + bTailFast)))

theorem mp2_cost_fast : CalleeCost σ guestCtx (nm "merkleize_progressive") mp2PriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_mp] at hc
  have : actual = mpBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this, eMpBody]
  unfold mp2PriceFast
  refine cost_decCall (tight_tbl (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (cost_decCall (tight_tbl (f := nm "alloc") (B := 2) (by decide_cbv))
    (cost_decCall (tight_tbl (f := nm "alloc") (B := 2) (by decide_cbv)) ?_))
  apply Inv.cost_of_costP_true
  refine Inv.costP_dec fun s _ _ vk hvk _ => ?_
  rw [ev_cw] at hvk; cases hvk
  refine Inv.costP_dec fun s1 _ hs1 voff hvoff _ => ?_
  subst hs1
  rw [ev_cw] at hvoff; cases hvoff
  refine Inv.costP_dec fun s2 _ hs2 vsz hvsz _ => ?_
  subst hs2
  rw [ev_cw] at hvsz; cases hvsz
  refine Inv.costP_seq (R := fun s => ∃ K : BitVec 64, s.locals.lookup (nm "k") = some (.val (.word K)) ∧ K.toNat ≤ 16)
    (fun t ht hEq hg => (loop_from 15 (le_refl _) t ht ?_).1 hg)
    (fun t ht hEq _ hr => (loop_from 15 (le_refl _) t ht ?_).2 hr)
    mpTail_cost
  · subst hEq
    exact ⟨(lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _), lk_set_self _ _ _⟩
  · subst hEq
    exact ⟨(lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _), lk_set_self _ _ _⟩

#eval ("mp2PriceFast", mp2PriceFast)
#print axioms mp2_cost_fast

end InitECandidate.Solver.Ssz.Mp2Fast
