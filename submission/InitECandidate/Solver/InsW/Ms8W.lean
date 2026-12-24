import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.InsW.Cost
import InitECandidate.Solver.InsW.InsNd
import InitECandidate.Solver.KeyL.InsNode
import InitECandidate.Solver.Keccak.Bloom
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Band2.DeleteNodeFast
import InitECandidate.Solver.Band7.Ms8

/-!
# `mpt_set` with a key of at most 32 bytes: `NdShape`/`NdDisj` insertion + short-key `mpt_nibble_key`

`ms8_condCostW` upgrades `ms8_condCostAt` (`Band7/Ms8.lean`) under `MsPre8K` (`klen ≤ 32`):
1. `mpt_nibble_key(m, key, klen)` prices `keccak256(key, klen, mpt_hash_scratch)` via
   `Keccak.small_callee_fast` (`65,729` ticks instead of `3.15 × 10^21`), cutting `bMnk` from
   `3.23 × 10^21` to `bMnkSmall = 137,439,019,246`.
2. `_mpt_insert_node(root, nb, L, 0, vptr, vlen)` uses `InsW.insert_cost_nd` (`NdShape` + `NdDisj`
   + `KeyNib` from `G` after `mpt_nibble_key`), cutting `priceW` from `8.71 × 10^25` to
   `priceD = 10,778,032,618,426`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.InsW
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (State Ptrs ptrsOf gword heapBase heapEnd nullMax AllocOK rd Gam
  Obj Fits InObj G Hooks Sig SumCore Ext CondCost ArgsOK ArgCells WCell ProtCell FoldOK CSumm)
open InitECandidate.Solver.MemSafe.Types (guestC nodeU tB40)
open InitECandidate.Solver.Band4 InitECandidate.Solver.Band7

variable {σ : Type}

/-! ## `key_to_nibbles` with `n ≤ 32` (`42` ticks!) and `mpt_nibble_key` with `klen ≤ 32` -/

def bK2n : Nat := 42

def K2nPre32 (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ n : BitVec 64, vs[1]? = some (.val (.word n)) ∧ n.toNat ≤ 32

private theorem nibPair_cost {b : MlS} {k : Nat} {rest : ProgHOL 64}
    (h : Cost σ guestCtx rest 0) : Cost σ guestCtx (MemSafe.Helpers.nibPair b k rest) 0 :=
  Cost.mono (cost_dec (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _) h))) (by omega)

private theorem storeByte_none {u : State σ} {a e : ExpHOL 64} {r1 : Option (PanSemResultExact 64)} {t1 : State σ}
    (h : evaluateHOLFiniteState u (.storeByte a e) = (r1, t1)) :
    (r1 = none → t1.locals = u.locals) ∧ (∀ rv, r1 = some rv → rv = .error) := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · split at h
    · split at h
      · cases h; exact ⟨fun _ => rfl, fun _ hc => (by cases hc)⟩
      · cases h; exact ⟨fun hc => (by cases hc), fun _ hc => by cases hc; rfl⟩
    · cases h; exact ⟨fun hc => (by cases hc), fun _ hc => by cases hc; rfl⟩
  · cases h; exact ⟨fun hc => (by cases hc), fun _ hc => by cases hc; rfl⟩

private theorem nibPair_step4 {J : BitVec 64} {b : MlS} {k : Nat} {r : ProgHOL 64}
    (hbi : b ≠ MemSafe.Helpers.iN)
    (ihr : ∀ u : State σ, u.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) →
      Completes u r →
      (evaluateHOLFiniteState u r).2.locals.lookup MemSafe.Helpers.iN =
        some (.val (.word (J + BitVec.ofNat 64 4)))) :
    ∀ u : State σ, u.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) →
      Completes u (MemSafe.Helpers.nibPair b k r) →
      (evaluateHOLFiniteState u (MemSafe.Helpers.nibPair b k r)).2.locals.lookup MemSafe.Helpers.iN =
        some (.val (.word (J + BitVec.ofNat 64 4))) := by
  intro u hu hcu
  unfold Completes at hcu
  unfold MemSafe.Helpers.nibPair at hcu ⊢
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hcu ⊢; dsimp only at hcu ⊢
  split at *
  · rcases hcu with h | h <;> simp at h
  · rename_i v hv
    split_ifs at hcu ⊢
    · rw [lookup_resVarEq_ne _ _ hbi]
      set u1 := setVarHOLFinite b v u
      have hu1 : u1.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) := by
        rw [lk_set_ne _ _ hbi]; exact hu
      rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq _ _)] at hcu ⊢; dsimp only at hcu ⊢
      cases h1 : evaluateHOLFiniteState u1 (.storeByte _ _) with
      | mk r1 t1 =>
        rw [h1] at hcu; dsimp only at hcu ⊢
        cases r1 with
        | some rv =>
          have herr := (storeByte_none h1).2 rv rfl; subst herr
          rcases hcu with h | h <;> simp at h
        | none =>
          have ht1 := (storeByte_none h1).1 rfl
          rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.seq _ _)] at hcu ⊢; dsimp only at hcu ⊢
          cases h2 : evaluateHOLFiniteState t1 (.storeByte _ _) with
          | mk r2 t2 =>
            rw [h2] at hcu; dsimp only at hcu ⊢
            cases r2 with
            | some rv =>
              have herr := (storeByte_none h2).2 rv rfl; subst herr
              rcases hcu with h | h <;> simp at h
            | none =>
              have ht2 := (storeByte_none h2).1 rfl
              exact ihr t2 (by rw [ht2, ht1]; exact hu1) hcu
    · rcases hcu with h | h <;> simp at h

private theorem k2n_loop1_bd_step {J : BitVec 64} (s : State σ)
    (hJ : s.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)))
    (hc : Completes s (MemSafe.Helpers.nibPair (nm "b0") 0 (MemSafe.Helpers.nibPair (nm "b1") 1
      (MemSafe.Helpers.nibPair (nm "b2") 2 (MemSafe.Helpers.nibPair (nm "b3") 3
        (MemSafe.Helpers.incI MemSafe.Helpers.iN 4)))))) :
    (evaluateHOLFiniteState s (MemSafe.Helpers.nibPair (nm "b0") 0 (MemSafe.Helpers.nibPair (nm "b1") 1
      (MemSafe.Helpers.nibPair (nm "b2") 2 (MemSafe.Helpers.nibPair (nm "b3") 3
        (MemSafe.Helpers.incI MemSafe.Helpers.iN 4)))))).2.locals.lookup MemSafe.Helpers.iN =
      some (.val (.word (J + BitVec.ofNat 64 4))) := by
  have hbase : ∀ t : State σ, t.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) →
      Completes t (MemSafe.Helpers.incI MemSafe.Helpers.iN 4) →
      (evaluateHOLFiniteState t (MemSafe.Helpers.incI MemSafe.Helpers.iN 4)).2.locals.lookup MemSafe.Helpers.iN =
        some (.val (.word (J + BitVec.ofNat 64 4))) := by
    intro t ht hct
    unfold Completes at hct
    unfold MemSafe.Helpers.incI at hct ⊢
    rw [evaluateHOLFiniteState_eq_evaluate_def] at hct ⊢; dsimp only at hct ⊢
    have hev : ev t (.op .add [lv MemSafe.Helpers.iN, cw 4]) = some (.val (.word (J + BitVec.ofNat 64 4))) :=
      ev_add2 (ev_lw ht) (ev_cw t 4)
    simp only [ev] at hev; rw [hev] at hct ⊢; dsimp only at hct ⊢
    split_ifs at hct ⊢
    · exact lk_set_self _ _ _
    · rcases hct with h | h <;> simp at h
  exact nibPair_step4 (by decide) (nibPair_step4 (by decide) (nibPair_step4 (by decide)
    (nibPair_step4 (by decide) hbase))) s hJ hc

private theorem ge4_of_cond {N J : BitVec 64} (hN : N.toNat ≤ 32) (hle : J.toNat ≤ N.toNat)
    {s : State σ}
    (hns : s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)))
    (hjs : s.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)))
    (hc : CondTrue s (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN 4)) :
    J.toNat + 4 ≤ N.toNat := by
  obtain ⟨v, hv, hv0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_add2 (ev_lw hjs) (ev_cw s 4)] at hy; cases hy
  rw [ev_lw hns] at hx; cases hx
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true',
    decide_eq_false_iff_not, BitVec.lt_def] at hxy
  have h4 : (J + BitVec.ofNat 64 4).toNat = J.toNat + 4 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 4 < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega)]
  omega

private theorem k2n_loop1_cost {N : BitVec 64} (hN : N.toNat ≤ 32) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) ∧
        ∃ I : BitVec 64, s.locals.lookup MemSafe.Helpers.iN = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
      (.while (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN 4)
        (MemSafe.Helpers.nibPair (nm "b0") 0 (MemSafe.Helpers.nibPair (nm "b1") 1
          (MemSafe.Helpers.nibPair (nm "b2") 2 (MemSafe.Helpers.nibPair (nm "b3") 3
            (MemSafe.Helpers.incI MemSafe.Helpers.iN 4))))))
      ((8 + 1) * (0 + 1)) := by
  let bd := MemSafe.Helpers.nibPair (nm "b0") 0 (MemSafe.Helpers.nibPair (nm "b1") 1
    (MemSafe.Helpers.nibPair (nm "b2") 2 (MemSafe.Helpers.nibPair (nm "b3") 3
      (MemSafe.Helpers.incI MemSafe.Helpers.iN 4))))
  let I : State σ → Prop := fun s =>
    s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) ∧
    ∃ J : BitVec 64, s.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) ∧ J.toNat ≤ N.toNat
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup MemSafe.Helpers.iN with
    | some (.val (.word J)) => (N.toNat - J.toNat) / 4
    | _ => 0
  have hcb : Cost σ guestCtx bd 0 :=
    nibPair_cost (nibPair_cost (nibPair_cost (nibPair_cost (cost_assign _ _ _))))
  have hkn : Keeps σ MemSafe.Helpers.nN bd :=
    keepsB_sound MemSafe.Helpers.nN bd (by decide_cbv)
  refine Inv.costP_while (I := I) μ 8 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hcb) ?_ ?_ ?_
  · intro s _ ⟨⟨hns, J, hjs, hle⟩, hc⟩ _ hexit
    have h4 := ge4_of_cond hN hle hns hjs hc
    have hle' : LoopExit (evaluateHOLFiniteState s bd).1 := by
      rcases hexit with h | h; exact Or.inl h; exact Or.inr (Or.inl h)
    have hn1 := hkn s hle'
    have hj1 := k2n_loop1_bd_step s hjs hexit
    refine ⟨hn1.trans hns, J + BitVec.ofNat 64 4, hj1, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 4 < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega)]; omega
  · intro s _ ⟨_, J, hjs, _⟩ _
    simp only [μ, hjs]; omega
  · intro k s _ ⟨⟨hns, J, hjs, hle⟩, hc, hk⟩ _ hexit
    have h4 := ge4_of_cond hN hle hns hjs hc
    have hj1 := k2n_loop1_bd_step s hjs hexit
    simp only [μ, hjs] at hk
    simp only [μ, hj1]
    have hadd : (J + BitVec.ofNat 64 4).toNat = J.toNat + 4 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 4 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
    rw [hadd]; omega

private theorem k2n_loop2_cost {N : BitVec 64} (hN : N.toNat ≤ 32) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) ∧
        ∃ I : BitVec 64, s.locals.lookup MemSafe.Helpers.iN = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
      (.while (MemSafe.Helpers.ltN MemSafe.Helpers.iN MemSafe.Helpers.nN)
        (MemSafe.Helpers.nibPair (nm "b") 0 (MemSafe.Helpers.incI MemSafe.Helpers.iN 1)))
      ((32 + 1) * (0 + 1)) := by
  let bd := MemSafe.Helpers.nibPair (nm "b") 0 (MemSafe.Helpers.incI MemSafe.Helpers.iN 1)
  let I : State σ → Prop := fun s =>
    s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) ∧
    ∃ J : BitVec 64, s.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) ∧ J.toNat ≤ N.toNat
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup MemSafe.Helpers.iN with
    | some (.val (.word J)) => N.toNat - J.toNat
    | _ => 0
  have hcb : Cost σ guestCtx bd 0 := nibPair_cost (cost_assign _ _ _)
  have hkn : Keeps σ MemSafe.Helpers.nN bd := keepsB_sound MemSafe.Helpers.nN bd (by decide_cbv)
  have hsi : Steps σ MemSafe.Helpers.iN (· + 1) bd := by
    have h := stepsB_sound (σ := σ) MemSafe.Helpers.iN true bd (by decide_cbv)
    simpa [stepFun] using h
  have hlt : ∀ (s : State σ) (J : BitVec 64),
      s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) →
      s.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) →
      CondTrue s (MemSafe.Helpers.ltN MemSafe.Helpers.iN MemSafe.Helpers.nN) →
      J.toNat < N.toNat := by
    intro s J hns hjs ⟨v, hv, hv0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
    rw [ev_lw hjs] at hx; cases hx
    rw [ev_lw hns] at hy; cases hy
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy
    exact hxy
  refine Inv.costP_while (I := I) μ 32 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hcb) ?_ ?_ ?_
  · intro s _ ⟨⟨hns, J, hjs, _⟩, hc⟩ _ hexit
    have hlt' := hlt s J hns hjs hc
    have hle' : LoopExit (evaluateHOLFiniteState s bd).1 := by
      rcases hexit with h | h; exact Or.inl h; exact Or.inr (Or.inl h)
    have hn1 := hkn s hle'
    have hj1 := hsi s J hjs hexit
    refine ⟨hn1.trans hns, J + 1, hj1, ?_⟩
    have hadd : (J + 1).toNat = J.toNat + 1 := by
      rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
    omega
  · intro s _ ⟨_, J, hjs, _⟩ _
    simp only [μ, hjs]; omega
  · intro k s _ ⟨⟨hns, J, hjs, _⟩, hc, hk⟩ _ hexit
    have hlt' := hlt s J hns hjs hc
    have hj1 := hsi s J hjs hexit
    dsimp only [bd] at hj1
    simp only [μ, hjs] at hk
    simp only [μ, hj1]
    have hadd : (J + 1).toNat = J.toNat + 1 := by
      rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
    rw [hadd]; omega

private theorem k2n_loop1_noBreak (s : State σ) :
    (evaluateHOLFiniteState s (MemSafe.Helpers.nibPair (nm "b0") 0 (MemSafe.Helpers.nibPair (nm "b1") 1
      (MemSafe.Helpers.nibPair (nm "b2") 2 (MemSafe.Helpers.nibPair (nm "b3") 3
        (MemSafe.Helpers.incI MemSafe.Helpers.iN 4)))))).1 ≠ some .break := by
  have hnbPair : ∀ (b : MlS) (k : Nat) (r : ProgHOL 64), (∀ v : State σ, (evaluateHOLFiniteState v r).1 ≠ some .break) →
      ∀ v : State σ, (evaluateHOLFiniteState v (MemSafe.Helpers.nibPair b k r)).1 ≠ some .break := by
    intro b k r ihr v
    unfold MemSafe.Helpers.nibPair
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · rename_i w _
      split
      · rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        cases h1 : evaluateHOLFiniteState (setVarHOLFinite b w v) (.storeByte _ _) with
        | mk r1 t1 =>
          cases r1 with
          | some rv =>
            have herr := (storeByte_none h1).2 rv rfl; subst herr; simp
          | none =>
            rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
            cases h2 : evaluateHOLFiniteState t1 (.storeByte _ _) with
            | mk r2 t2 =>
              cases r2 with
              | some rv =>
                have herr := (storeByte_none h2).2 rv rfl; subst herr; simp
              | none => exact ihr t2
      · simp
  have hnbInc : ∀ v : State σ,
      (evaluateHOLFiniteState v (MemSafe.Helpers.incI MemSafe.Helpers.iN 4)).1 ≠ some .break := by
    intro v; unfold MemSafe.Helpers.incI
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split <;> simp
  exact hnbPair _ 0 _ (hnbPair _ 1 _ (hnbPair _ 2 _ (hnbPair _ 3 _ hnbInc))) s

theorem k2n_cost_small : Inv.CalleeCostP σ guestCtx (nm "key_to_nibbles") K2nPre32 bK2n := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen MemSafe.Helpers.code_key_to_nibbles hl
  intro s hs ⟨hloc, N, hN, hN32⟩ hg
  have h1 : 1 < vs.length := by rcases vs with _ | ⟨_, _ | _⟩ <;> simp_all
  have hN_lk : s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) := by
    rw [hloc]
    have := (hbind 1 (by rw [hlen]; exact h1) h1).1
    rw [List.getElem?_eq_getElem h1] at hN; simp only [Option.some.injEq] at hN
    rw [← hN]; exact this
  let bd := MemSafe.Helpers.nibPair (nm "b0") 0 (MemSafe.Helpers.nibPair (nm "b1") 1
    (MemSafe.Helpers.nibPair (nm "b2") 2 (MemSafe.Helpers.nibPair (nm "b3") 3
      (MemSafe.Helpers.incI MemSafe.Helpers.iN 4))))
  let I : State σ → Prop := fun t =>
    t.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) ∧
    ∃ J : BitVec 64, t.locals.lookup MemSafe.Helpers.iN = some (.val (.word J)) ∧ J.toNat ≤ N.toNat
  have hL1_hoare : Hoare σ guestCtx I
      (.while (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN 4) bd)
      (fun r t => r = none → I t) := by
    have hkn : Keeps σ MemSafe.Helpers.nN bd := keepsB_sound MemSafe.Helpers.nN bd (by decide_cbv)
    have hnc : NoCont σ bd := noContB_sound bd (by decide_cbv)
    intro t0 ht0 hI0 htr0 hr0
    suffices ∀ k (t : State σ), t.clock ≤ k → InCtx t guestCtx → I t →
        (evaluateHOLFiniteState t (.while (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN 4) bd)).1 = none →
        I (evaluateHOLFiniteState t (.while (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN 4) bd)).2 from
      this t0.clock t0 (le_refl _) ht0 hI0 hr0
    intro k
    induction k using Nat.strongRecOn with
    | ind k ih =>
      intro t hk ht hIt hrt
      revert hrt
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.while _ _)]; dsimp only
      split
      · rename_i w hw
        by_cases h0 : w = 0
        · subst h0; simp [hIt]
        · rw [if_pos h0]
          split
          · intro hrt; cases hrt
          · rename_i hclk0
            have hc : CondTrue (decClockHOLFinite t) (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN 4) :=
              Inv.condTrue_decClock.mpr ⟨w, hw, h0⟩
            have htd : InCtx (decClockHOLFinite t) guestCtx := ht
            have hclk_lt : (decClockHOLFinite t).clock < k := by simp only [decClockHOLFinite]; omega
            cases hbd : evaluateHOLFiniteState (decClockHOLFinite t) bd with
            | mk r1 s1 =>
              dsimp only
              have hclk1 : s1.clock ≤ (decClockHOLFinite t).clock := by
                have := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) bd; rwa [hbd] at this
              have hs1 : InCtx s1 guestCtx := by have := inCtx_eval htd bd; rwa [hbd] at this
              cases r1 with
              | none =>
                dsimp only; intro hrt
                obtain ⟨hns, J, hjs, hle⟩ := hIt
                have h4 := ge4_of_cond hN32 hle hns hjs hc
                have hcomp : Completes (decClockHOLFinite t) bd := Or.inl (by rw [hbd])
                have hn1 := hkn (decClockHOLFinite t) (Or.inl (by rw [hbd]))
                have hj1 := k2n_loop1_bd_step (decClockHOLFinite t) hjs hcomp
                rw [hbd] at hn1 hj1
                have hadd : (J + BitVec.ofNat 64 4).toNat = J.toNat + 4 := by
                  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 4 < 2 ^ 64),
                    Nat.mod_eq_of_lt (by omega)]
                exact ih s1.clock (by omega) s1 (le_refl _) hs1 ⟨hn1.trans hns, J + BitVec.ofNat 64 4, hj1, by omega⟩ hrt
              | some rv =>
                cases rv with
                | «continue» => exact absurd (by rw [hbd]) (hnc (decClockHOLFinite t))
                | «break» => exact absurd (by rw [hbd]) (k2n_loop1_noBreak (decClockHOLFinite t))
                | _ => intro hrt; cases hrt
      · intro hrt; cases hrt
  have hP : Inv.CostP σ guestCtx (fun t => t.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)))
      MemSafe.Helpers.k2nBody bK2n := by
    unfold MemSafe.Helpers.k2nBody bK2n
    refine Inv.costP_dec fun t _ htn v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine (Inv.costP_seq (R := I) (k2n_loop1_cost hN32)
      (fun u hu hI htr hn => hL1_hoare u hu hI htr hn)
      (Inv.costP_seq (R := fun _ => True) (k2n_loop2_cost hN32) (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _)))).pre ?_
    rintro u _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact htn, 0, lk_set_self _ _ _, Nat.zero_le _⟩
  exact hP s hs hN_lk hg

def bMnkSmall : Nat :=
  max ((1 + Keccak.smallPFast + 0) + (1 + 2 + ((1 + bK2n + 0) + 0))) 0 +
    (1 + 2 + ((1 + bK2n + 0) + 0))

def MnkPre32 (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ kl : BitVec 64, vs[2]? = some (.val (.word kl)) ∧ kl.toNat ≤ 32

theorem mnk_cost_small : Inv.CalleeCostP σ guestCtx (nm "mpt_nibble_key") MnkPre32 bMnkSmall := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen MemSafe.MptH.code_mpt_nibble_key hl
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    MemSafe.Wire.calleeCost_guest (f := nm "alloc") (B := 2) rfl
  intro s hs ⟨hloc, kl, hkl, hkl32⟩ hg
  have h2 : 2 < vs.length := by rcases vs with _ | ⟨_, _ | ⟨_, _ | _⟩⟩ <;> simp_all
  have hkl_lk : s.locals.lookup (nm "klen") = some (.val (.word kl)) := by
    rw [hloc]
    have := (hbind 2 (by rw [hlen]; exact h2) h2).1
    rw [List.getElem?_eq_getElem h2] at hkl
    simp only [Option.some.injEq] at hkl
    rw [← hkl]; exact this
  have hP : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "klen") = some (.val (.word kl)))
      MemSafe.MptH.mnkBody bMnkSmall := by
    unfold MemSafe.MptH.mnkBody bMnkSmall
    refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "klen") = some (.val (.word kl)))
      (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
      · refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
        rintro t _ ⟨htk, -⟩ vs' hvs' callee'
        obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
        obtain ⟨v1, r2, rfl, hv1, -⟩ := evs_cons_inv h1
        rw [ev_lw htk] at hv1; cases hv1
        exact ⟨kl, rfl, hkl32⟩
      · refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc)
          (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
        refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
          (Inv.costP_of_cost (cost_return _))
        refine Inv.costP_callD (k2n_cost_small (σ := σ)) ?_
        rintro t _ _ vs' hvs' _
        obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
        obtain ⟨_, r2, rfl, hv1, -⟩ := evs_cons_inv h1
        rw [ev_cw] at hv1; cases hv1
        exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
    · intro t _ htk _ hnone
      rw [evaluateHOLFiniteState_eq_evaluate_def] at hnone ⊢; dsimp only at hnone ⊢
      split at *
      · split_ifs at hnone ⊢
        · rw [evaluateHOLFiniteState_eq_evaluate_def]; exact htk
        · exfalso
          rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq _ _)] at hnone; try dsimp only at hnone
          cases h1 : evaluateHOLFiniteState t (callD (nm "keccak256") _) with
          | mk r1 t1 =>
            rw [h1] at hnone; try dsimp only at hnone
            cases r1 with
            | some _ => cases hnone
            | none =>
              rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.decCall _ _ _ _ _)] at hnone; try dsimp only at hnone
              split at hnone
              · cases hnone
              · split at hnone
                · cases hnone
                · rename_i body callee rs _
                  split at hnone
                  · cases hnone
                  · cases h2 : evaluateHOLFiniteState (callEntryStateHOLFinite t1 callee) body with
                    | mk r2 t2 =>
                      rw [h2] at hnone; try dsimp only at hnone
                      cases r2 with
                      | none => cases hnone
                      | some rv =>
                        cases rv with
                        | returned _ =>
                          try dsimp only at hnone; split at hnone
                          · rw [evaluateHOLFiniteState_eq_evaluate_def _ (.seq _ _)] at hnone; try dsimp only at hnone
                            cases h3 : evaluateHOLFiniteState _ (callD (nm "key_to_nibbles") _) with
                            | mk r3 t3 =>
                              rw [h3] at hnone; try dsimp only at hnone
                              cases r3 with
                              | some _ => cases hnone
                              | none =>
                                rw [evaluateHOLFiniteState_eq_evaluate_def t3 (.return _)] at hnone; try dsimp only at hnone
                                split at hnone
                                · cases hnone
                                · split_ifs at hnone <;> cases hnone
                          · cases hnone
                        | _ => cases hnone
      · cases hnone
    · refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc)
        (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun u _ huk _ _ _ v st _ _ _ => ?_
      refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))
      refine Inv.costP_callD (k2n_cost_small (σ := σ)) ?_
      rintro t _ rfl vs' hvs' _
      obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
      obtain ⟨_, r2, rfl, hv1, -⟩ := evs_cons_inv h1
      have hkl2 : (setVarHOLFinite (nm "nb2") v { st with locals := u.locals }).locals.lookup (nm "klen") = some (.val (.word kl)) := by
        rw [lk_set_ne _ _ (by decide)]; exact huk
      rw [ev_lw hkl2] at hv1; cases hv1
      exact ⟨kl, rfl, hkl32⟩
  exact hP s hs hkl_lk hg

/-! ## `mpt_set` with `klen ≤ 32` -/

/-- The insertion price under `NdShape`/`NdDisj`/`KeyNib` (`InsNd.priceD = 10,778,032,618,426`). -/
abbrev priceW : Nat := priceD

def msPriceW : Nat := 1 + bMnkSmall + (max (1 + Band2.DeleteNodeFast.dnBFast + 0) (1 + priceW + 0) + (0 + 0))

/-- `MsPre8` and a key of at most 32 bytes. -/
def MsPre8K (vs : List (ValueHOL 64)) (s : State σ) (Γ : Gam) : Prop :=
  MsPre8 vs s Γ ∧ ∃ kl : BitVec 64, vs[2]? = some (.val (.word kl)) ∧ kl.toNat ≤ 32

theorem ms8_condCostW {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H)
    (hK : CSumm σ guestCtx guestC H (nm "keccak256") (MemSafe.WaveHelpers.sigKeccak 32 false) [])
    (hExtPos : ∀ (Γ : Gam) (s : State σ), G guestC H Γ s → ∀ o ∈ Γ, o.ty = MemSafe.Types.tNEXT →
      rd s.memory (o.base + 40) ≠ 0) :
    CondCost σ guestCtx guestC H (nm "mpt_set") msSig MsPre8K msPriceW := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_ms hl
  unfold msBody msPriceW
  refine Band.costP_decCall (Pre := MnkPre32)
    mnk_cost_small ?_
    ((MemSafe.MptH.sumSpec_mpt_nibble_key hF hK).and ret_mpt_nibble_key) ?_
  · rintro s _ ⟨hloc, Γ, p, hG, hp, -, ⟨m, key, klen, vptr, vlen, rfl, hrec, hkl2⟩, kl, hkl, hkl32⟩
      vs' hvs' callee'
    have hm : s.locals.lookup (nm "m") = some (.val (.word m)) := by
      rw [hloc]; exact (hbind 0 (by decide) (by simp)).1
    have hkey : s.locals.lookup (nm "key") = some (.val (.word key)) := by
      rw [hloc]; exact (hbind 1 (by decide) (by simp)).1
    have hklen : s.locals.lookup (nm "klen") = some (.val (.word klen)) := by
      rw [hloc]; exact (hbind 2 (by decide) (by simp)).1
    rw [evs_cons (ev_lw hm) (evs_cons (ev_lw hkey) (evs_cons (ev_lw hklen) evs_nil))] at hvs'
    cases hvs'
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq,
      ValueHOL.val.injEq, HolWordLab.word.injEq] at hkl
    subst hkl
    exact ⟨klen, rfl, hkl32⟩
  rintro s _ ⟨hloc, Γ, p, hG, hp, -, ⟨m, key, klen, vptr, vlen, rfl, hrec, hkl2⟩, kl, hkl, hkl32⟩ vs' hvs'
    callee' v st ⟨hS, hRet⟩ _ _
  have hm : s.locals.lookup (nm "m") = some (.val (.word m)) := by
    rw [hloc]; exact (hbind 0 (by decide) (by simp)).1
  have hkey : s.locals.lookup (nm "key") = some (.val (.word key)) := by
    rw [hloc]; exact (hbind 1 (by decide) (by simp)).1
  have hklen : s.locals.lookup (nm "klen") = some (.val (.word klen)) := by
    rw [hloc]; exact (hbind 2 (by decide) (by simp)).1
  have hvp : s.locals.lookup (nm "vptr") = some (.val (.word vptr)) := by
    rw [hloc]; exact (hbind 3 (by decide) (by simp)).1
  have hvl : s.locals.lookup (nm "vlen") = some (.val (.word vlen)) := by
    rw [hloc]; exact (hbind 4 (by decide) (by simp)).1
  rw [evs_cons (ev_lw hm) (evs_cons (ev_lw hkey) (evs_cons (ev_lw hklen) evs_nil))] at hvs'
  cases hvs'
  -- the entry state of `mpt_nibble_key`
  have hG1 : G guestC H Γ (callEntryStateHOLFinite s callee') :=
    MemSafe.G_congr (s := s) (t := callEntryStateHOLFinite s callee') hF.hH rfl rfl rfl rfl hG
  have hp1 : ptrsOf (callEntryStateHOLFinite s callee') = some p := by
    rw [mnk_ptrs (t := callEntryStateHOLFinite s callee') (s := s) rfl]; exact hp
  obtain ⟨Γ', p1, p', hcore, -⟩ := hS (mnk_good_ret v) (by simp [MemSafe.Abortive]) Γ hG1
    ⟨p, hp1, mnk_argsOK rfl⟩ (fun KL h => by cases h; exact hkl2)
  have hp1e : p1 = p := by
    have := hcore.1; rw [hp1] at this; cases this; rfl
  subst hp1e
  have hG' : G guestC H Γ' st := hcore.2.2.2.2.2.1
  have hext : Ext Γ Γ' := hcore.2.2.2.1
  obtain ⟨nb, L, rfl, hbe, hnb8, -, hnbL, hsec1, hsec2, hnib⟩ :=
    hRet m key klen rfl (mnkIn_of_G hG1 hkl2) v rfl
  -- the root slot is kept
  obtain ⟨pr, hpr, hm8, hm1, hm16, hmno, -, hroot⟩ := hrec
  rw [hp] at hpr
  cases hpr
  have hkeep : st.memory m = s.memory m :=
    mnk_cell_kept hcore hG1 hm1 (by omega) hmno
  have hroot' : Fits Γ' nodeU (rd st.memory m) := by
    unfold rd; rw [hkeep]; exact MemSafe.fits_ext hext hroot
  -- the continuation
  refine Inv.costP_dec fun t _ ht w hw _ => ?_
  subst ht
  have hmt : (setVarHOLFinite (nm "nk") (.rStruct [.val (.word nb), .val (.word L)])
      { st with locals := s.locals }).locals.lookup (nm "m") = some (.val (.word m)) := by
    rw [lk_set_ne _ _ (by decide)]; exact hm
  have hw' := Band2.ev_lds_lv hmt hw
  subst hw'
  have e0 : m + BitVec.ofNat 64 0 = m := by simp
  rw [e0]
  have hkl' : kl = klen := by
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq,
      ValueHOL.val.injEq, HolWordLab.word.injEq] at hkl
    exact hkl.symm
  subst hkl'
  have hL64 : L.toNat ≤ 64 := by
    by_cases h0 : rd (callEntryStateHOLFinite s callee').memory (m + BitVec.ofNat 64 8) = 0
    · have := hsec2 h0; omega
    · have := hsec1 h0; omega
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  · -- delete
    refine Inv.costP_call (Bh := 0) Band2.DeleteNodeFast.mpt_delete_node_costP_fast ?_ (by intro _ _ _ _ h; cases h)
    rintro u _ ⟨hu, cw', hc, hc0⟩ vs2 hvs2 callee2
    have hl_root : u.locals.lookup (nm "root") = some (.val (.word (rd st.memory m))) := by
      rw [hu]; exact lk_set_self _ _ _
    have hl_nk : u.locals.lookup (nm "nk") = some (.rStruct [.val (.word nb), .val (.word L)]) := by
      rw [hu, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnkv : ev u (lv (nm "nk")) = some (.rStruct [.val (.word nb), .val (.word L)]) := hl_nk
    rw [evs_cons (ev_lw hl_root) (evs_cons (ev_rfield hnkv 0) (evs_cons (ev_rfield hnkv 1)
      (evs_cons (ev_cw _ 0) evs_nil)))] at hvs2
    cases hvs2
    have hum : (callEntryStateHOLFinite u callee2).memory = st.memory := by rw [hu]; rfl
    have hug : (callEntryStateHOLFinite u callee2).globals = st.globals := by rw [hu]; rfl
    have hud : (callEntryStateHOLFinite u callee2).memaddrs = st.memaddrs := by rw [hu]; rfl
    have hub : (callEntryStateHOLFinite u callee2).be = st.be := by rw [hu]; rfl
    have hKN := keyNib_of_nib hnbL hnib
    have hKN' : Mpt.KeyNib (callEntryStateHOLFinite u callee2).be (callEntryStateHOLFinite u callee2).memory nb L
        (BitVec.ofNat 64 0) := by
      rw [hum, hub, hbe]; exact hKN
    exact ⟨Band.delPre_of_G (MemSafe.G_congr hF.hH hum hug hud hub hG') hroot' hKN', L, rfl, hL64⟩
  · -- insert (`InsNd.insert_cost_nd`)
    refine Inv.costP_call (Bh := 0) insert_cost_nd ?_ (by intro _ _ _ _ h; cases h)
    rintro u _ ⟨hu, hc⟩ vs2 hvs2 callee2
    have hl_root : u.locals.lookup (nm "root") = some (.val (.word (rd st.memory m))) := by
      rw [hu]; exact lk_set_self _ _ _
    have hl_nk : u.locals.lookup (nm "nk") = some (.rStruct [.val (.word nb), .val (.word L)]) := by
      rw [hu, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnkv : ev u (lv (nm "nk")) = some (.rStruct [.val (.word nb), .val (.word L)]) := hl_nk
    obtain ⟨va, vs3, rfl, ha1, hvs3⟩ := evs_cons_inv hvs2
    obtain ⟨vb, vs4, rfl, hb2, hvs4⟩ := evs_cons_inv hvs3
    obtain ⟨vc, vs5, rfl, hc3, hvs5⟩ := evs_cons_inv hvs4
    obtain ⟨vd, vs6, rfl, hd4, -⟩ := evs_cons_inv hvs5
    rw [ev_lw hl_root] at ha1
    rw [ev_rfield hnkv 0] at hb2
    rw [ev_rfield hnkv 1] at hc3
    rw [ev_cw] at hd4
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at ha1 hb2 hc3 hd4
    subst ha1 hb2 hc3 hd4
    have hum : (callEntryStateHOLFinite u callee2).memory = st.memory := by rw [hu]; rfl
    have hug : (callEntryStateHOLFinite u callee2).globals = st.globals := by rw [hu]; rfl
    have hud : (callEntryStateHOLFinite u callee2).memaddrs = st.memaddrs := by rw [hu]; rfl
    have hub : (callEntryStateHOLFinite u callee2).be = st.be := by rw [hu]; rfl
    have hGu : G guestC H Γ' (callEntryStateHOLFinite u callee2) :=
      MemSafe.G_congr hF.hH hum hug hud hub hG'
    obtain ⟨pu, hpu, hordu, -⟩ := id hGu
    have hKN := keyNib_of_nib hnbL hnib
    have hKN' : Mpt.KeyNib (callEntryStateHOLFinite u callee2).be (callEntryStateHOLFinite u callee2).memory nb L
        (BitVec.ofNat 64 0) := by
      rw [hum, hub, hbe]; exact hKN
    refine ⟨rd st.memory m, nb, L, BitVec.ofNat 64 0, Band.NdOf Γ', pu.hp,
      rfl, rfl, rfl, rfl, by simpa using hL64, hordu.2.1,
      Band.ndShape_of_G hGu hpu, Band.ndDisj_of_G hGu, Band.nullOrNd_of_fits hroot', hKN', ?_⟩
    rintro a ⟨o, ho, rfl, hot⟩ hM2 hM40
    obtain ⟨-, -, -, -, -, hk⟩ := Band.node_facts hGu ho hot
    have hrd2 : rd (callEntryStateHOLFinite u callee2).memory o.base = 2 := by unfold rd; rw [hM2]
    have hty : o.ty = MemSafe.Types.tNEXT := by
      rcases hk with ⟨-, hr, -⟩ | ⟨-, hr, -⟩ | ⟨ht, -⟩ | ⟨-, hr, -⟩
      · exact absurd (hr.symm.trans hrd2) (by decide)
      · exact absurd (hr.symm.trans hrd2) (by decide)
      · exact ht
      · exact absurd (hr.symm.trans hrd2) (by decide)
    have hne := hExtPos Γ' (callEntryStateHOLFinite u callee2) hGu o ho hty
    apply hne; unfold rd; rw [hM40]

theorem ms8_condCostW_R :
    CondCost σ guestCtx guestC (MemSafe.Hooks.guestHooksR (σ := σ)) (nm "mpt_set") msSig MsPre8K
      msPriceW :=
  ms8_condCostW MemSafe.Rec.foldOK_guestR
    (MemSafe.WaveHelpers.csumm_keccak256 MemSafe.Rec.foldOK_guestR Mpt.Leaves.domTop_guestCtx (le_refl _) false)
    (fun _ _ hG _ ho hot => MemSafe.Hooks.ext_len_ne_zero hG ho hot)

#eval ("bMnkSmall", bMnkSmall)
#eval ("msPriceW", msPriceW)
#print axioms ms8_condCostW_R

end InitECandidate.Solver.InsW
