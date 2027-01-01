import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.Improvements.AcceptedTransactionCountFacts
import InitECandidate.Solver.MemSafe.TxnCost.Bounds
import InitECandidate.Solver.MemSafe.Eb.Cost16
import InitECandidate.Solver.MemSafe.Eb.Loop14

/-! Adapted from the promoted Apache-2.0 Eb.Cost17 cost walk.
The frame hypothesis only requires positive allocation on a continuing transaction. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace HeapRankedLoop
open InitECandidate.Solver.MemSafe.Eb
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

def frontier {σ : Type} (s : State σ) : Nat := ((ptrsOf s).map Ptrs.hp).getD 0

theorem frontier_bounds {σ : Type} {E : EbE σ} {En : Env} {S : FS} {s : State σ}
    (hp : PA E En S s) : heapBase ≤ frontier s ∧ frontier s ≤ heapEnd := by
  obtain ⟨Γ, p, hr, _⟩ := hp.1
  have hord := ordered_of_G (ebRun_G hr) (ebRun_ptrs hr)
  simpa only [frontier, ebRun_ptrs hr, Option.map_some, Option.getD_some] using
    (show heapBase ≤ p.hp ∧ p.hp ≤ heapEnd from ⟨hord.1, hord.2.1⟩)

section uniform
open InitECandidate.Solver.Tight2
open InitECandidate.Solver.Wit.WstAmort (IsNorm)
/-- Specialization of `Tight2.amhp_while_exact` for a common normal and
abnormal price. A terminal abnormal exit still uses one of the slots paid
by the positive guard rank. -/
private theorem amhp_while_uniform {X : Ctx 64} {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    {Bn : Nat} (μ : State σ → Nat) (M : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hdec : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : AmortHp σ X (fun s => I s ∧ CondTrue s c) body Bn Bn)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s c) body (fun r t => r = none ∨ r = some .continue → I t))
    (hnc : ∀ s, InCtx s X → I s → CondTrue s c → (evaluateHOLFiniteState s body).1 ≠ some .continue)
    (hnb : ∀ s, InCtx s X → I s → CondTrue s c → (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hM : ∀ s, InCtx s X → I s → CondTrue s c → μ s ≤ M)
    (hpos : ∀ s, InCtx s X → I s → CondTrue s c → 0 < μ s)
    (hdrop : ∀ k, Hoare σ X (fun s => I s ∧ CondTrue s c ∧ μ s = k) body
      (fun r t => r = none ∨ r = some .continue → μ t < k)) :
    AmortHp σ X I (.while c body) (M * (Bn + 1)) (M * (Bn + 1)) := by
  have aux : ∀ n s, InCtx s X → I s → (CondTrue s c → μ s ≤ n) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      (IsNorm (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock + hpPotPure (evaluateHOLFiniteState s (.while c body)).2 ≤
          (evaluateHOLFiniteState s (.while c body)).2.clock + hpPotPure s + n * (Bn + 1)) ∧
      (¬ IsNorm (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + hpPotPure s + (n * (Bn + 1))) := by
    intro n
    induction n with
    | zero =>
      intro s hs hI hμ hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        by_cases h0 : w = 0
        · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _
          exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
        · exfalso
          have h1 := hpos s hs hI ⟨w, hw, h0⟩
          have h2 := hμ ⟨w, hw, h0⟩
          omega
      · intro hg; exact absurd rfl hg.2
    | succ n ih =>
      intro s hs hI hμ hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        by_cases h0 : w = 0
        · subst h0; rw [if_neg (not_not.mpr rfl)]; intro _
          exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
        · rw [if_pos h0]
          split
          · intro hg; exact absurd rfl hg.1
          · rename_i hclk0
            have hc : CondTrue s c := ⟨w, hw, h0⟩
            have hs' : InCtx (decClockHOLFinite s) X := hs
            have hI' : I (decClockHOLFinite s) := hclk s hI
            have hc' : CondTrue (decClockHOLFinite s) c := InitECandidate.Solver.Spec.condTrue_decClock.mpr hc
            have hck : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
            have hdpot : hpPotPure (decClockHOLFinite s) = hpPotPure s := rfl
            have hmul : (n + 1) * (Bn + 1) = n * (Bn + 1) + (Bn + 1) := by ring
            cases hb : evaluateHOLFiniteState (decClockHOLFinite s) body with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none =>
                intro hgw
                have hb1 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; simp [Good])).1
                  (by rw [hb]; exact Or.inl rfl)
                rw [hb] at hb1; dsimp only at hb1
                have hIt1 : I t1 := by
                  have := hinv (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; trivial)
                  rw [hb] at this; exact this (Or.inl rfl)
                have hμt1 : μ t1 < μ s := by
                  have := hdrop (μ s) (decClockHOLFinite s) hs' ⟨hI', hc', hdec s⟩ (by rw [hb]; trivial)
                  rw [hb] at this; exact this (Or.inl rfl)
                have hμs : μ s ≤ n + 1 := hμ hc
                have ht1 : InCtx t1 X := by have := inCtx_eval hs' body; rw [hb] at this; exact this
                have hrec := ih t1 ht1 hIt1 (fun _ => by omega) hgw
                refine ⟨fun hN => ?_, fun hA => ?_⟩
                · have h2 := hrec.1 hN
                  change s.clock + hpPotPure (evaluateHOLFiniteState t1 (.while c body)).2 ≤
                    (evaluateHOLFiniteState t1 (.while c body)).2.clock + hpPotPure s + (n + 1) * (Bn + 1)
                  omega
                · have h2 := hrec.2 hA
                  change s.clock ≤ (evaluateHOLFiniteState t1 (.while c body)).2.clock + hpPotPure s +
                    ((n + 1) * (Bn + 1))
                  omega
              | some rv =>
                cases rv with
                | «continue» =>
                  exfalso; exact hnc (decClockHOLFinite s) hs' hI' hc' (by rw [hb])
                | «break» =>
                  exfalso; exact hnb (decClockHOLFinite s) hs' hI' hc' (by rw [hb])
                | returned v =>
                  intro _
                  have hb1 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; simp [Good])).1
                    (by rw [hb]; exact Or.inr ⟨v, rfl⟩)
                  rw [hb] at hb1; dsimp only at hb1
                  exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inr ⟨v, rfl⟩) hA⟩
                | exception eid ev =>
                  intro hg
                  have hb2 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; exact hg)).2
                    (by rw [hb]; rintro (h | ⟨_, h⟩) <;> cases h)
                  rw [hb] at hb2; dsimp only at hb2
                  refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
                  rcases hN with h | ⟨_, h⟩ <;> cases h
                | finalFfi ev =>
                  intro hg
                  have hb2 := (hbody (decClockHOLFinite s) hs' ⟨hI', hc'⟩ (by rw [hb]; exact hg)).2
                    (by rw [hb]; rintro (h | ⟨_, h⟩) <;> cases h)
                  rw [hb] at hb2; dsimp only at hb2
                  refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
                  rcases hN with h | ⟨_, h⟩ <;> cases h
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
      · intro hg; exact absurd rfl hg.2
  intro s hs hI hg
  exact aux M s hs hI (fun hc => hM s hs hI hc) hg

end uniform

/-- The journal and the output arrays are always live. With a nonzero
transaction count, the payload also owns a disjoint input slice array. -/
theorem array_space {E : EbE σ} {En : Env} {S : FS} {s : State σ} {k : Nat}
    {w t r lg rl be0 c0 wd0 ntx0 nwd0 pl0 : BitVec 64}
    (hJrn : HasJournal E.Γ0)
    (h : Led S w t r lg rl be0 c0 wd0 ntx0 nwd0 0)
    (hpl : S (Fct.obj pl0 tPL 136)) (h40 : S (Fct.pcv (pl0 + BitVec.ofNat 64 40) ntx0))
    (hp : PA E En (SLs S t r k) s) :
    heapBase + 16777216 + 32 + 48 * ntx0.toNat ≤ frontier s := by
  obtain ⟨Γ, p, hr, hL⟩ := hp.1
  obtain ⟨q, hq, _, lay, -, -, -, hwf⟩ := ebRun_G hr
  have hqp := Option.some.inj (hq.symm.trans (ebRun_ptrs hr))
  subst q
  obtain ⟨o, ho, hob, hot, hos⟩ := hL _ (Or.inl h.otxs)
  obtain ⟨u, hu, hub, hut, hus⟩ := hL _ (Or.inl h.orcs)
  obtain ⟨j, hj, hjt, hjs⟩ := hJrn.ext (ebRun_ext hr)
  have htr : t ≠ r := hL _ (Or.inl h.tr)
  have hGam := Hooks.gamOK_of_layout lay
  have dis := Frames.layout_disj lay ho hu (by rw [hob, hub]; exact htr)
  have djo := hGam.2 j hj o ho (by intro he; rw [he, hot] at hjt; contradiction)
  have dju := hGam.2 j hj u hu (by intro he; rw [he, hut] at hjt; contradiction)
  have hoLive := (live_of lay ho).1 (by rw [hot]; decide)
  have huLive := (live_of lay hu).1 (by rw [hut]; decide)
  have hjLive := (live_of lay hj).1 (by rw [hjt]; decide)
  obtain ⟨pl, hpm, hpb, hpt, -⟩ := hL _ (Or.inl hpl)
  have hcount := (hL _ (Or.inl h40)).1
  have hsub := (Hooks.plW_of_wf hpt (hwf pl hpm)).2.2.2.2.1.1
  have htx : Hooks.txF s.memory pl 5 = ntx0 := by
    unfold Hooks.txF Obj.cell
    rw [hpb]
    exact hcount
  rw [htx] at hsub
  simp only [frontier, ebRun_ptrs hr, Option.map_some, Option.getD_some]
  unfold Obj.hi Obj.lo at *
  rcases hsub with hz | ⟨a, ha, -, hat, has, -⟩
  · omega
  · have dao := hGam.2 a ha o ho (by intro he; rw [he, hot] at hat; contradiction)
    have dau := hGam.2 a ha u hu (by intro he; rw [he, hut] at hat; contradiction)
    have daj := hGam.2 a ha j hj (by intro he; rw [he, hjt] at hat; contradiction)
    have haLive := (live_of lay ha).1 (by rw [hat]; decide)
    unfold Obj.hi Obj.lo at dao dau daj haLive
    omega

/-- Conversion to an absolute cost can only spend potential above this frontier. -/
def loopPotMax : Nat :=
  InitECandidate.Solver.Tight2.hpU_pure * (heapEnd - (heapBase + 16777216 + 32))

def loopIndex (s : State σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word i)) => i.toNat
  | _ => 0

section lw17
variable {E : EbE σ} {En : Env} {M : Nat} {QT : Option (PanSemResultExact 64) → State σ → Prop}

/-- The cost of the loop and what follows it. -/
def heapLoopBudget (BT Bn : Nat) : Nat :=
  loopPotMax + (7747 * (bLB BT + 1)) + Bn

theorem cw_heap_loop_walk {BT Bn : Nat} (hPtC : HypJrPtCost σ M BT) (hJrn : HasJournal E.Γ0) (hK : HypKeepG σ) (hE0 : ∀ o ∈ E.Γ0, KeepTy o.ty)
    (hPt : HypPt σ M) (hM : 2 ^ 24 + 2 ≤ M)
    {S : FS} {Z : List MlS} {w t r lg rl be0 c0 wd0 ntx0 nwd0 pl0 ptxs0 X : BitVec 64}
    (hled : Led S w t r lg rl be0 c0 wd0 ntx0 nwd0 0) (hS : SafeS S) (hT : Tidy Z S)
    (hzt : ∀ g ∈ Z, ¬ (tabW.contains g = true)) (hzp : ∀ g ∈ Z, ¬ (ptW.contains g = true))
    (hpl : S (Fct.obj pl0 tPL 136)) (h32 : S (Fct.pcv (pl0 + BitVec.ofNat 64 32) ptxs0))
    (h40 : S (Fct.pcv (pl0 + BitVec.ofNat 64 40) ntx0)) (hEn : En (nm "tx") = none)
    (hntx : En (nm "ntx") = some (.val (.word ntx0)))
    (hGrowth : ∀ (iv : BitVec 64) (hp0 : Nat), iv.toNat < ntx0.toNat →
      Hoare σ guestCtx (fun s => PA E (EnL En X ptxs0 iv) (SLs S t r iv.toNat) s ∧
        frontier s = hp0) ebS29
        (fun r' u => r' = none ∨ r' = some .continue → hp0 + 30272 ≤ frontier u))
    (hnext : CW (PA E (EnL En X ptxs0 ntx0) (SLs S t r ntx0.toNat)) ebS33 Bn QT) :
    CW (PA E (EnL En X ptxs0 0) (SLs S t r 0)) ebS27 (heapLoopBudget BT Bn) QT := by
  have hb50 := hled.bt24
  have hnt : ∀ iv, (EnL En X ptxs0 iv) (nm "ntx") = some (.val (.word ntx0)) := fun iv => by
    simp (config := { decide := true }) [EnL, Env.set, hntx]
  have hi : ∀ iv, (EnL En X ptxs0 iv) (nm "i") = some (.val (.word iv)) := fun iv => by
    simp (config := { decide := true }) [EnL, Env.set]
  have hH : HN (PA E (EnL En X ptxs0 0) (SLs S t r 0)) ebS28 (PA E (EnL En X ptxs0 ntx0) (SLs S t r ntx0.toNat)) := by
   unfold ebS28
   let I : State σ → Prop := fun s => ∃ iv : BitVec 64, iv.toNat ≤ ntx0.toNat ∧
     PA E (EnL En X ptxs0 iv) (SLs S t r iv.toNat) s
   have hadd : ∀ iv : BitVec 64, iv.toNat < ntx0.toNat → (iv + BitVec.ofNat 64 1).toNat = iv.toNat + 1 := by
     intro iv hlt
     have h1 : (BitVec.ofNat 64 1).toNat = 1 := by decide
     rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
   refine hoare_pre (P := I) (hoare_while (I := I) ?_ ?_ ?_) ?_
   · rintro s ⟨iv, hiv, hp⟩
     exact ⟨iv, hiv, pa_decClock hp⟩
   · refine hoare_pre (hoare_exists (P := fun (iv : BitVec 64) s => (iv.toNat ≤ ntx0.toNat ∧
       PA E (EnL En X ptxs0 iv) (SLs S t r iv.toNat) s) ∧ CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "ntx")))) ?_)
       (fun s _ ⟨⟨iv, hiv, hp⟩, hc⟩ => ⟨iv, ⟨hiv, hp⟩, hc⟩)
     intro iv s hs ⟨⟨hiv, hp⟩, hc⟩ ht
     obtain ⟨w', hw, hne⟩ := hc
     obtain ⟨x, y, hx, hy, hcmp⟩ := cmp_true hw hne
     have ex := evI_lv_pa hp (hi iv) _ hx
     have ey := evI_lv_pa hp (hnt iv) _ hy
     simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at ex ey
     subst ex; subst ey
     have hlt : x.toNat < y.toNat := less_true' (by omega) (by omega) hcmp
     have hbody := (cw_loop_body hPtC hJrn hK hE0 hPt hM hled hS hT hzt hzp hpl h32 h40 hEn hlt).2 s hs hp ht
     obtain ⟨hr, hp'⟩ := hbody
     refine ⟨fun _ => ⟨x + BitVec.ofNat 64 1, by rw [hadd x hlt]; omega, by rw [hadd x hlt]; exact hp'⟩, fun h => ?_, fun h => ?_, fun v h => ?_⟩
     all_goals (rw [hr] at h; cases h)
   · intro s _ ⟨iv, hiv, hp⟩ hc
     obtain ⟨x, y, hx, hy, hcmp⟩ := cmp_false hc
     have ex := evI_lv_pa hp (hi iv) _ hx
     have ey := evI_lv_pa hp (hnt iv) _ hy
     simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at ex ey
     subst ex; subst ey
     have hge : y.toNat ≤ x.toNat := less_false' (by omega) (by omega) hcmp
     have : x = y := BitVec.eq_of_toNat_eq (by omega)
     subst this
     exact ⟨rfl, hp⟩
   · intro s _ hp
     exact ⟨0, Nat.zero_le _, hp⟩


  have hadd : ∀ iv : BitVec 64, iv.toNat < ntx0.toNat → (iv + BitVec.ofNat 64 1).toNat = iv.toNat + 1 := by
    intro iv hlt
    have h1 : (BitVec.ofNat 64 1).toNat = 1 := by decide
    rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
  have hC : Inv.CostP σ guestCtx (PA E (EnL En X ptxs0 0) (SLs S t r 0)) ebS28
      (loopPotMax + (7747 * (bLB BT + 1))) := by
    unfold ebS28
    let I : State σ → Prop := fun s => ∃ iv : BitVec 64, iv.toNat ≤ ntx0.toNat ∧
      PA E (EnL En X ptxs0 iv) (SLs S t r iv.toNat) s
    -- Each iteration consumes at least 30272 new heap bytes and one
    -- preallocated 16-byte slice in each of the three separate arrays.
    let μ (s : State σ) :=
      (heapEnd - frontier s + 48 * (ntx0.toNat - loopIndex s)) / 30320 + 1
    have hlt_of : ∀ (iv : BitVec 64) (s : State σ), iv.toNat ≤ ntx0.toNat → PA E (EnL En X ptxs0 iv) (SLs S t r iv.toNat) s →
        CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "ntx"))) → iv.toNat < ntx0.toNat := by
      intro iv s hiv hp hc
      obtain ⟨w', hw, hne⟩ := hc
      obtain ⟨x, y, hx, hy, hcmp⟩ := cmp_true hw hne
      have ex := evI_lv_pa hp (hi iv) _ hx
      have ey := evI_lv_pa hp (hnt iv) _ hy
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at ex ey
      subst ex; subst ey
      exact less_true' (by omega) (by omega) hcmp
    have hAm : InitECandidate.Solver.Tight2.AmortHp σ guestCtx I
        (.while (.cmp .less (lv (nm "i")) (lv (nm "ntx"))) ebS29)
        (7747 * (bLB BT + 1)) (7747 * (bLB BT + 1)) := by
      refine amhp_while_uniform (I := I) μ 7747
        (fun s ⟨iv, hiv, hp⟩ => ⟨iv, hiv, pa_decClock hp⟩) (fun _ => rfl) ?_ ?_ ?_ ?_ ?_ ?_ ?_
      · intro s hs ⟨⟨iv, hiv, hp⟩, hc⟩ hg
        have hlt := hlt_of iv s hiv hp hc
        exact (cw_loop_body (X := X) hPtC hJrn hK hE0 hPt hM hled hS hT hzt hzp hpl h32 h40 hEn hlt).1 s hs hp hg
      · intro s hs ⟨⟨iv, hiv, hp⟩, hc⟩ ht h
        have hlt := hlt_of iv s hiv hp hc
        obtain ⟨hr, hp'⟩ := (cw_loop_body hPtC hJrn hK hE0 hPt hM hled hS hT hzt hzp hpl h32 h40 hEn hlt).2 s hs hp ht
        rcases h with h | h
        · exact ⟨iv + BitVec.ofNat 64 1, by rw [hadd iv hlt]; omega, by rw [hadd iv hlt]; exact hp'⟩
        · rw [hr] at h; cases h
      · intro s hs ⟨iv, hiv, hp⟩ hc hEq
        have hlt := hlt_of iv s hiv hp hc
        have hr := ((cw_loop_body hPtC hJrn hK hE0 hPt hM hled hS hT hzt hzp hpl h32 h40 hEn hlt).2 s hs hp
          (by rw [hEq]; simp)).1
        rw [hEq] at hr; cases hr
      · intro s hs ⟨iv, hiv, hp⟩ hc hEq
        have hlt := hlt_of iv s hiv hp hc
        have hr := ((cw_loop_body hPtC hJrn hK hE0 hPt hM hled hS hT hzt hzp hpl h32 h40 hEn hlt).2 s hs hp
          (by rw [hEq]; simp)).1
        rw [hEq] at hr; cases hr
      · intro s _ ⟨iv, hiv, hp⟩ _
        obtain ⟨hl, hu⟩ := frontier_bounds hp
        have hspace := array_space hJrn hled hpl h40 hp
        change 2701131776 + 16777216 + 32 + 48 * ntx0.toNat ≤ frontier s at hspace
        change frontier s ≤ 2952790016 at hu
        change (2952790016 - frontier s + 48 * (ntx0.toNat - loopIndex s)) / 30320 + 1 ≤ 7747
        omega
      · intro s _ _ _
        exact Nat.zero_lt_succ _
      · intro k s hs ⟨⟨iv, hiv, hp⟩, hc, hk⟩ ht h
        have hlt := hlt_of iv s hiv hp hc
        obtain ⟨hr, hp'⟩ := (cw_loop_body hPtC hJrn hK hE0 hPt hM hled hS hT hzt hzp hpl h32 h40 hEn hlt).2 s hs hp ht
        have hg := hGrowth iv (frontier s) hlt s hs ⟨hp, rfl⟩ ht h
        obtain ⟨_, hmax⟩ := frontier_bounds hp'
        let u := (s.evaluateHOLFiniteState ebS29).2
        change frontier s + 30272 ≤ frontier u at hg
        change frontier u ≤ 2952790016 at hmax
        have hix : loopIndex s = iv.toNat := by
          simp only [loopIndex, hp.2 _ _ (hi iv)]
        have hix' : loopIndex u = iv.toNat + 1 := by
          unfold loopIndex u
          rw [hp'.2 _ _ (hi _)]
          exact hadd iv hlt
        change (2952790016 - frontier s + 48 * (ntx0.toNat - loopIndex s)) / 30320 + 1 = k at hk
        change (2952790016 - frontier u + 48 * (ntx0.toNat - loopIndex u)) / 30320 + 1 < k
        omega
    intro s hs hp hg
    have hspace := array_space hJrn hled hpl h40 hp
    have heq : InitECandidate.Solver.HpAm.hpOf s = frontier s := by
      obtain ⟨Γ, p, hr, _⟩ := hp.1
      simp only [InitECandidate.Solver.HpAm.hpOf_of (ebRun_ptrs hr), frontier,
        ebRun_ptrs hr, Option.map_some, Option.getD_some]
    have hple : InitECandidate.Solver.Tight2.hpPotPure s ≤ loopPotMax := by
      unfold InitECandidate.Solver.Tight2.hpPotPure loopPotMax
      exact Nat.mul_le_mul_left _ (by omega)
    have hb := hAm s hs ⟨0, Nat.zero_le _, hp⟩ hg
    by_cases hN : InitECandidate.Solver.Wit.WstAmort.IsNorm (evaluateHOLFiniteState s ebS28).1
    · have := hb.1 hN; omega
    · have := hb.2 hN; omega
  exact cw_seq ⟨hC, hH⟩ hnext

end lw17

end HeapRankedLoop

#print axioms HeapRankedLoop.cw_heap_loop_walk
