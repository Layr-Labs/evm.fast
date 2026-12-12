import InitECandidate.Solver.BalR.RemoveK
import InitECandidate.Solver.MemSafe.Bal.RemoveStorage
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Spec.Mpt.Leaves.Common

/-!
# Split-result `bal_list_remove_idx` and fast `remove_storage_write` (`BalR/RemoveFast.lean`)

In `bal_list_remove_idx(l, esz, idx)`, the loop body `blrLB` only calls `memcpy` inside the
`if *(p + i*esz) == idx` branch (`blrThen`), which always ends in `.return 0`.
Therefore:
- every **continuing** iteration (`r = none ∨ r = some .continue`) skips `blrThen` and costs **`0`** ticks;
- at most **one exiting** iteration can execute `blrThen` and cost `blrB = 16,393` ticks.

Thus `blrPKFast m = ((2^35 + 8 + (m - 1)) / m + 1) + blrB`:
- for `m = 40`: `859,009,854` (down from `14.08T`, **`16,390×`** drop!);
- for `m = 16`: `2,147,500,043` (down from `35.20T`, **`16,390×`** drop!).

Combined with `Walk.hFind23` (`htab_get` / `htab_del` = `44.02B` vs `1.24T`),
`remove_storage_write` drops from `17.79T` to `132.9B` (**`134×`** drop!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.BalR
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

/-- While-loop rule with split body cost: continuing iterations cost `Bc`, and the single
final exiting iteration costs `Be` (`Bc ≤ Be`). Total: `M * (Bc + 1) + (Be + 1)`. -/
theorem costP_while_split {I : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    {Bc Be : Nat} (μ : PanSemStateFiniteExact 64 σ → Nat) (M : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hdec : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbc : ∀ s, InCtx s X → I s → CondTrue s c → Completes s body →
      s.clock ≤ (evaluateHOLFiniteState s body).2.clock + Bc)
    (hbe : Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body Be)
    (hinv : ∀ s, InCtx s X → I s ∧ CondTrue s c → 0 < s.clock → Completes (decClockHOLFinite s) body →
      I (evaluateHOLFiniteState (decClockHOLFinite s) body).2)
    (hM : ∀ s, InCtx s X → I s → CondTrue s c → μ s ≤ M)
    (hdrop : ∀ k s, InCtx s X → I s ∧ CondTrue s c ∧ μ s = k → 0 < s.clock →
      Completes (decClockHOLFinite s) body →
      μ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 < k) :
    Inv.CostP σ X I (.while c body) (M * (Bc + 1) + (Be + 1)) := by
  suffices H : ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s →
      (CondTrue s c → μ s < n) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + (n - 1) * (Bc + 1) + (Be + 1) by
    intro s hs hI hg
    have h1 := H (M + 1) s hs hI (fun hc => by have := hM s hs hI hc; omega) hg
    simp only [Nat.add_sub_cancel] at h1
    omega
  intro n
  induction n with
  | zero =>
    intro s hs hI hμ hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        exact absurd (hμ ⟨w, hw, hne⟩) (Nat.not_lt_zero _)
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega
  | succ n ih =>
    intro s hs hI hμ hg
    revert hg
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
          have hpos : 0 < s.clock := Nat.pos_of_ne_zero hclock
          have hdecs : InCtx (decClockHOLFinite s) X := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
            simp [decClockHOLFinite]; omega
          have hI' : I (decClockHOLFinite s) := hclk s hI
          have hcond' : CondTrue (decClockHOLFinite s) c := Spec.condTrue_decClock.mpr hcond
          have hμs : μ s < n + 1 := hμ hcond
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []
            intro hto
            have hcomp : Completes (decClockHOLFinite s) body := Or.inl ho
            have b1 := hbc (decClockHOLFinite s) hdecs hI' hcond' hcomp
            have hctx' : InCtx (evaluateHOLFiniteState (decClockHOLFinite s) body).2 X :=
              inCtx_eval hdecs body
            have hI2 := hinv s hs ⟨hI, hcond⟩ hpos hcomp
            have hlt := hdrop (μ s) s hs ⟨hI, hcond, rfl⟩ hpos hcomp
            cases n with
            | zero => omega
            | succ n' =>
              have r1 := ih _ hctx' hI2 (fun _ => by omega) hto
              simp only [Nat.add_sub_cancel] at r1 ⊢
              have hmul : (n' + 1) * (Bc + 1) = n' * (Bc + 1) + (Bc + 1) := Nat.succ_mul n' (Bc + 1)
              omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []
              intro hto
              have hcomp : Completes (decClockHOLFinite s) body := Or.inr ho
              have b1 := hbc (decClockHOLFinite s) hdecs hI' hcond' hcomp
              have hctx' : InCtx (evaluateHOLFiniteState (decClockHOLFinite s) body).2 X :=
                inCtx_eval hdecs body
              have hI2 := hinv s hs ⟨hI, hcond⟩ hpos hcomp
              have hlt := hdrop (μ s) s hs ⟨hI, hcond, rfl⟩ hpos hcomp
              cases n with
              | zero => omega
              | succ n' =>
                have r1 := ih _ hctx' hI2 (fun _ => by omega) hto
                simp only [Nat.add_sub_cancel] at r1 ⊢
                have hmul : (n' + 1) * (Bc + 1) = n' * (Bc + 1) + (Bc + 1) := Nat.succ_mul n' (Bc + 1)
                omega
            | «break» =>
              simp only []
              intro _
              have b1 := hbe (decClockHOLFinite s) hdecs ⟨hI', hcond'⟩ (by rw [ho]; simp [Good])
              omega
            | _ =>
              simp only []
              intro hto
              have b1 := hbe (decClockHOLFinite s) hdecs ⟨hI', hcond'⟩ (by rw [ho]; exact hto)
              omega
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega

/-- Continuing iterations of `blrLB` never enter `blrThen` (which always returns), so they cost `0`. -/
theorem blr_lb_cont_zero {t : PanSemStateFiniteExact 64 σ} (ht : InCtx t guestCtx) (hc : Completes t blrLB) :
    t.clock ≤ (evaluateHOLFiniteState t blrLB).2.clock := by
  have hite : (evaluateHOLFiniteState t (.ite blrC blrThen .skip)).1 = none :=
    seq_completes (noContB_sound _ (by decide_cbv))
      (show Completes t (.seq (.ite blrC blrThen .skip)
        (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 1]))) from hc)
  have hzero : ev t blrC = some (.val (.word 0)) := by
    revert hite
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i h0; intro _; simpa [ev, h0] using hw
      · rename_i hne
        intro hnone
        have he := Rlp.endsRet_sound blrThen (fun _ => True) (by decide) t ht trivial (by rw [hnone]; simp [Good])
        exact absurd hnone he
    · intro h; simp at h
  -- Now evaluate `blrLB` directly: `ite` takes `.skip` (0 ticks), then `.assign` (0 ticks).
  rw [e_lb, evaluateHOLFiniteState_eq_evaluate_def t (.seq _ _)]
  dsimp only
  have hskip : evaluateHOLFiniteState t (.ite blrC blrThen .skip) = (none, t) := by
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    unfold ev at hzero
    rw [hzero]
    simp [evaluateHOLFiniteState_skip]
  rw [hskip]
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split <;> (try split) <;> simp [setKvarHOLFinite, setVarHOLFinite]

/-- Strided address-loop rule with split body cost `Bc = 0`, exit cost `Be`. -/
theorem costP_while_addrIK_split {I : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    {Be : Nat} (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K m : Nat) (hm : 1 ≤ m) (hLK : L + K ≤ 2 ^ 64)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbc : ∀ s, InCtx s X → I s → CondTrue s c → Completes s body →
      s.clock ≤ (evaluateHOLFiniteState s body).2.clock)
    (hbe : Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body Be)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → I t → CondTrue t c → Completes t body →
      I (evaluateHOLFiniteState t body).2 ∧
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, m ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Inv.CostP σ X I (.while c body) ((L + (m - 1)) / m + (Be + 1)) := by
  have hmp : 0 < m := by omega
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s => match addr s with
    | some w => (L - (w - lo).toNat + (m - 1)) / m
    | none => 0
  refine (costP_while_split (Bc := 0) (Be := Be) μ ((L + (m - 1)) / m) hclk
    (fun s => by simp only [μ, hdecA])
    (fun s hs hI hc hcomp => by simpa using hbc s hs hI hc hcomp)
    hbe ?_ ?_ ?_).mono (by omega)
  · intro s hs ⟨hI, hc⟩ _ hr
    exact (hacc (decClockHOLFinite s) hs (hclk s hI) (Spec.condTrue_decClock.mpr hc) hr).1
  · intro s _ _ _
    simp only [μ]
    split
    · exact Nat.div_le_div_right (by omega)
    · exact Nat.zero_le _
  · intro k s hs ⟨hI, hc, hk⟩ _ hr
    obtain ⟨-, w, hw, hwL, d, hd1, hdK, hw'⟩ :=
      hacc (decClockHOLFinite s) hs (hclk s hI) (Spec.condTrue_decClock.mpr hc) hr
    rw [hdecA] at hw
    subst hk
    simp only [μ, hw, hw']
    have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
      rw [add_sub_comm', BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    rw [hsum]
    generalize (w - lo).toNat = o at hwL ⊢
    generalize d.toNat = e at hd1 hdK ⊢
    by_cases hle : o + e ≤ L
    · have h1 : (L - (o + e) + (m - 1) + m) / m = (L - (o + e) + (m - 1)) / m + 1 :=
        Nat.add_div_right _ hmp
      have h2 : (L - (o + e) + (m - 1) + m) / m ≤ (L - o + (m - 1)) / m :=
        Nat.div_le_div_right (by omega)
      omega
    · have h1 : (L - (o + e) + (m - 1)) / m = 0 := by
        rw [show L - (o + e) = 0 by omega]
        exact Nat.div_eq_of_lt (by omega)
      have h2 : 1 ≤ (L - o + (m - 1)) / m := by
        rw [Nat.le_div_iff_mul_le hmp]; omega
      omega

abbrev blrPKFast (m : Nat) : Nat := (2 ^ 35 + 8 + (m - 1)) / m + (blrB + 1) + 0

theorem blr_calleeK_fast (m : Nat) (hm : 1 ≤ m) :
    Inv.CalleeCostP σ guestCtx (nm "bal_list_remove_idx") (BlrPreK m) (blrPKFast m) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    lookupCode_three code_blr (by decide) (by decide) (by decide) hl
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  intro s hs ⟨hloc, E, hE, hE1, hE2⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hE
  subst hE
  have hEs : s.locals.lookup (nm "esz") = some (.val (.word E)) := by rw [hloc]; exact hB
  revert hg
  apply Inv.CostP.mono (P := fun t => t.locals.lookup (nm "esz") = some (.val (.word E)))
    (B := (L + 8 + (m - 1)) / m + (blrB + 1) + 0) ?_
    (by
      have := Nat.div_le_div_right (c := m) (show L + 8 + (m - 1) ≤ 2 ^ 35 + 8 + (m - 1) by omega)
      unfold blrPKFast; omega) s hs hEs
  rw [e_blr]
  refine Inv.costP_dec fun s _ hE v _ _ => Inv.CostP.pre (P := fun t => t.locals.lookup (nm "esz") =
    some (.val (.word E))) ?_ (fun t _ ht => by subst ht; rw [lk_set_ne _ _ (by decide)]; exact hE)
  refine Inv.costP_dec fun s _ hE v _ hsh => ?_
  obtain ⟨P, rfl⟩ := val_of_shapeEq_one hsh
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "esz") = some (.val (.word E)) ∧
    t.locals.lookup (nm "p") = some (.val (.word P))) ?_ (fun t _ ht => by
      subst ht; exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hE, lk_set_self _ _ _⟩)
  refine Inv.costP_dec fun s _ ⟨hE, hP⟩ v hv _ => Inv.CostP.pre (P := BI E P) ?_ (fun t _ ht => by
    subst ht; rw [ev_cw] at hv; cases hv
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hE, by rw [lk_set_ne _ _ (by decide)]; exact hP, _,
      lk_set_self _ _ _⟩)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine costP_while_addrIK_split (baddr E) lo (L + 8) 4096 m hm (by unfold addrStepMax at hL; omega)
    (fun s h => h) (fun s hs _ _ hcomp => blr_lb_cont_zero hs hcomp) (blr_lb_cost hE2) (fun s => rfl) ?_
  intro t ht hI _ hc
  obtain ⟨hI', w, hw, hm', hw'⟩ := blr_step ht hI hc
  refine ⟨hI', w, hw, ?_, E, hE1, hE2, hw'⟩
  have := hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm'))
  rw [hsl] at this
  exact this

/-! ## Fast `remove_storage_write` (`rswPFast = 132.9B`, down from `17.79T`) -/

abbrev hgPFast : Nat := 44023414832
abbrev hdPFast : Nat := 44023414832

abbrev rswPFast : Nat :=
  1 + hgPFast + (max 0 0 + (1 + hgPFast + (max 0 0 + ((1 + blrPKFast 40 + 0) + (max (1 + hdPFast + 0) 0 + 0)))))

theorem blr_call_fast (a c : ExpHOL 64) :
    Cost σ guestCtx (.call (some (none, none)) (nm "bal_list_remove_idx") [a, cw 40, c])
      (1 + blrPKFast 40 + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (blr_calleeK_fast 40 (by decide)) ?_
  intro s _ _ vs he _
  obtain ⟨va, vb, vc, rfl, _, hb, _⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_three_inv' he
  rw [ev_cw] at hb
  cases hb
  exact ⟨BitVec.ofNat 64 40, rfl, by decide, by decide⟩

theorem rsw_callee_fast : CalleeCost σ guestCtx (nm "remove_storage_write") rswPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_three MemSafe.Bal.code_remove_storage_write (by decide) (by decide) (by decide) hl
  have hg : CalleeCost σ guestCtx (nm "htab_get") hgPFast :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hd : CalleeCost σ guestCtx (nm "htab_del") hdPFast :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  unfold MemSafe.Bal.rsBody MemSafe.Bal.rsMid MemSafe.Bal.rsTail rswPFast
  exact cost_decCall hg (cost_seq (cost_ite (cost_return _) cost_skip) (cost_dec
    (cost_decCall hg (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_seq (blr_call_fast _ _) (cost_seq (cost_ite (cost_call (Bh := 0) hd (by intro _ _ _ _ h; cases h)) cost_skip)
        (cost_return _)))))))

#eval ("blrPKFast 16", blrPKFast 16)
#eval ("blrPKFast 40", blrPKFast 40)
#eval ("rswPFast", rswPFast)

end InitECandidate.Solver.BalR

#print axioms InitECandidate.Solver.BalR.blr_calleeK_fast
#print axioms InitECandidate.Solver.BalR.rsw_callee_fast
