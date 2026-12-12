import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.Spec.Inv.HtabSet
import InitECandidate.Solver.Spec.Inv.HtabDelCode
import InitECandidate.Solver.Spec.Inv.HtabGw
import InitECandidate.Solver.MemSafe.HtabEntries.Set
import InitECandidate.Solver.MemSafe.Helpers.Mem
import InitECandidate.Solver.MemSafe.Rec.WireR
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Fast hash-table operation costs under `G` (`Htab/FastG.lean`)

Uses the crit-bit tree invariant `Spec.Inv.TableWF` (already carried by `G` via `HtabHooks`) and
`Copy.Bound.memcpy_aligned` / `Copy.Tiny.memeq_tiny`:

- `sk_make_cost_fast`: `37` ticks (unconditional; vs `19.33B`, **522M× drop**).
- `first_diff_cost_fast`: `610` ticks for `klen ≤ 60` (vs `34.36B`, **56M× drop**).
- `find_leaf_cost_fast`: `481` ticks under `TableWF ∧ klen ≤ 60` (strictly increasing `KIND < KB ≤ 480`;
  vs `34.36B`, **71M× drop**).
- `htab_get_cost_fast` / `htab_del_cost_fast`: `509` ticks (vs `44.02B`, **86M× drop**).
- `htab_grow_cost_fast`: `11,796,534` ticks (`11.80M`; 8-aligned `memcpy` bounded via `funSpec_alloc`).
- `htab_set_cost_fast`: `23,594,715` ticks (`23.59M` vs `180.39B`, **7,645× drop**).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Htab
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.Copy.Bound
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Types

variable {σ : Type}

/-! ## 0. Helper rules -/

/-- `if c { a } ; q` where `a` always exits (`r ≠ none`) costs `max Ba Bq` (preconditioned). -/
theorem costP_seq_iteRet {P : State σ → Prop} {c : ExpHOL 64} {a q : ProgHOL 64} {Ba Bq : Nat}
    (ha : Inv.CostP σ guestCtx (fun s => P s ∧ CondTrue s c) a Ba)
    (hne : Hoare σ guestCtx (fun s => P s ∧ CondTrue s c) a (fun r _ => r ≠ none))
    (hq : Inv.CostP σ guestCtx (fun s => P s ∧ ev s c = some (.val (.word 0))) q Bq) :
    Inv.CostP σ guestCtx P (.seq (.ite c a .skip) q) (max Ba Bq) := by
  intro s hs hP hto
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c a .skip) q)] at hto ⊢
  dsimp only at hto ⊢
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)] at hto ⊢
  dsimp only at hto ⊢
  classical
  cases hc : evalHOLExact s.toExact c with
  | none =>
      simp only [hc] at hto; exact absurd hto (by simp [Good])
  | some v =>
      cases v with
      | val wl =>
          cases wl with
          | word w =>
              simp only [hc] at hto ⊢
              by_cases hw : w = 0
              · subst hw
                simp only [↓reduceIte, evaluateHOLFiniteState_skip] at hto ⊢
                have h1 := hq s hs ⟨hP, hc⟩ hto
                exact le_trans h1 (Nat.add_le_add_left (Nat.le_max_right _ _) _)
              · simp only [hw, ↓reduceIte] at hto ⊢
                have hct : CondTrue s c := ⟨w, hc, hw⟩
                cases ha_res : (evaluateHOLFiniteState s a).1 with
                | none =>
                    have hne1 := hne s hs ⟨hP, hct⟩ (by rw [ha_res]; trivial)
                    exact absurd ha_res hne1
                | some r =>
                    simp only [ha_res] at hto ⊢
                    have h1 := ha s hs ⟨hP, hct⟩ (by rw [ha_res]; exact hto)
                    exact le_trans h1 (Nat.add_le_add_left (Nat.le_max_left _ _) _)
      | rStruct _ => simp only [hc] at hto; exact absurd hto (by simp [Good])
      | nStruct _ => simp only [hc] at hto; exact absurd hto (by simp [Good])

private theorem cmp_true' {s : State σ} {op} {a b : ExpHOL 64} {w : BitVec 64}
    (hw : ev s (.cmp op a b) = some (.val (.word w))) (hw0 : w ≠ 0) :
    ∃ x y : BitVec 64, ev s a = some (.val (.word x)) ∧ ev s b = some (.val (.word y)) ∧
      wordCmpHOL op x y = true := by
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  refine ⟨x, y, hx, hy, ?_⟩
  by_cases h : wordCmpHOL op x y
  · exact h
  · simp [h] at hxy; exact absurd hxy hw0

private theorem hoare_seq_ret {P : State σ → Prop} {a b : ProgHOL 64}
    (hb : Hoare σ guestCtx (fun _ => True) b (fun r _ => r ≠ none)) :
    Hoare σ guestCtx P (.seq a b) (fun r _ => r ≠ none) :=
  hoare_seq (R := fun r _ => r = none ∨ r ≠ none) (fun _ _ _ _ => Classical.em _)
    (fun _ _ _ hr _ _ => hr) (hoare_pre hb (fun _ _ _ => trivial))

private theorem hoare_ret_ne {P : State σ → Prop} {e : ExpHOL 64} :
    Hoare σ guestCtx P (.return e) (fun r _ => r ≠ none) :=
  hoare_return fun _ _ _ _ _ => by simp

private theorem hoare_decCall_ret {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    (hk : Hoare σ guestCtx (fun _ => True) k (fun r _ => r ≠ none)) :
    Hoare σ guestCtx P (.decCall x sh f args k) (fun r _ => r ≠ none) :=
  Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h)
    (fun _ _ _ _ _ _ _ _ _ _ _ => hoare_pre hk (fun _ _ _ => trivial))

/-! ## 1. `sk_make` (`37` ticks, unconditional) -/

def skBody : ProgHOL 64 :=
  .seq (callD (nm "memcpy") [.var .global (nm "sk_buf"), lv (nm "addr"), cw 20])
    (.seq (callD (nm "memcpy") [.op .add [.var .global (nm "sk_buf"), cw 20], lv (nm "key"), cw 32])
      (.return (.var .global (nm "sk_buf"))))

def skParams : List (MlS × ShapeHOL) := [(nm "addr", .one), (nm "key", .one)]

theorem entry_sk_make : fnEntry Guest.Software.guestFn_sk_make =
    (nm "sk_make", skParams, skBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

theorem code_sk_make : guestCode (nm "sk_make") = some (skParams, skBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 360) (by decide)) ⟨_, rfl⟩
    entry_sk_make

abbrev bSkMakeFast : Nat := (1 + tinyCopy 20 + 0) + ((1 + tinyCopy 32 + 0) + 0)

theorem sk_make_cost_fast : CalleeCost σ guestCtx (nm "sk_make") bSkMakeFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -⟩ := lookupCode_two code_sk_make (by decide) hl
  refine Inv.cost_of_costP_true ?_
  unfold skBody bSkMakeFast
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD (memcpy_tiny (M := 20) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD (memcpy_tiny (M := 32) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

/-! ## 2. `htab_first_diff` under `key_len ≤ 60` (`610` ticks vs `34.36B`) -/

def FdPre (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ A B KL : BitVec 64, vs = [.val (.word A), .val (.word B), .val (.word KL)] ∧ KL.toNat ≤ 60

abbrev bFdInner : Nat := (8 + 1) * (0 + 1)
abbrev bFdFast : Nat := (60 + 1) * (max bFdInner 0 + 1)

private theorem fdInner_cost : Cost σ guestCtx fdInner 0 :=
  cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)

private theorem fdJLoop_cost :
    Inv.CostP σ guestCtx (fun s => ∃ j : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word j)) ∧ j.toNat ≤ 8)
      fdJLoop bFdInner := by
  let I : State σ → Prop := fun s => ∃ j : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word j)) ∧ j.toNat ≤ 8
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup (nm "j") with | some (.val (.word j)) => 8 - j.toNat | _ => 0
  have hst : Steps σ (nm "j") (· + BitVec.ofNat 64 1) fdInner :=
    steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
      (Copy.steps_add_k (nm "j") 1)
  have hlt : ∀ (s : State σ) (j : BitVec 64), s.locals.lookup (nm "j") = some (.val (.word j)) → j.toNat ≤ 8 →
      CondTrue s (.cmp .less (lv (nm "j")) (cw 8)) → j.toNat < 8 := by
    intro s j hj hle ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true' hw hw0
    rw [ev_lv, hj] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess,
      show (64 : Nat) - 1 = 63 by decide,
      show j.toNat < 2 ^ 63 by omega, show (BitVec.ofNat 64 8).toNat < 2 ^ 63 by decide,
      ↓reduceIte, decide_eq_true_eq] at hxy
    simpa using hxy
  unfold fdJLoop bFdInner
  refine Inv.costP_while (I := I) μ 8 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost fdInner_cost) ?_ ?_ ?_
  · intro s _ ⟨⟨j, hj, hle⟩, hc⟩ _ hr
    have hlt' := hlt s j hj hle hc
    have hj' := hst s j hj hr
    have hadd : (j + BitVec.ofNat 64 1).toNat = j.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
    exact ⟨j + BitVec.ofNat 64 1, hj', by omega⟩
  · intro s _ ⟨j, hj, _⟩ _; simp only [μ, hj]; omega
  · intro k s _ ⟨⟨j, hj, hle⟩, hc, hk⟩ _ hr
    have hlt' := hlt s j hj hle hc
    have hj' := hst s j hj hr
    have hadd : (j + BitVec.ofNat 64 1).toNat = j.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
    simp only [μ, hj, hj', hadd] at hk ⊢; omega

private theorem fdOuter_cost : Cost σ guestCtx fdOuter (max bFdInner 0) := by
  refine Inv.cost_of_costP_true ?_
  unfold fdOuter
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.CostP.mono (B := max bFdInner 0 + 0) ?_ (by omega)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  exact fdJLoop_cost.pre fun t _ ht => by
    subst ht; exact ⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩

theorem first_diff_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_first_diff") FdPre bFdFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, KL, rfl, -, -, -, -, -, hKL⟩ :=
    Spec.lookupCode_three code_first_diff (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, A', B', KL', hvs, hKLle⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hKL0 : s0.locals.lookup (nm "key_len") = some (.val (.word KL')) := by rw [hloc]; exact hKL
  let I : State σ → Prop := fun s =>
    s.locals.lookup (nm "key_len") = some (.val (.word KL')) ∧
    ∃ i : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word i)) ∧ i.toNat ≤ KL'.toNat
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup (nm "i") with | some (.val (.word i)) => KL'.toNat - i.toNat | _ => 0
  have hst : Steps σ (nm "i") (· + BitVec.ofNat 64 1) fdOuter := by
    unfold fdOuter
    refine steps_dec (by decide) ?_
    exact steps_seq_right (keepsB_sound _ _ (by decide_cbv)) (noContB_sound _ (by decide_cbv))
      (Copy.steps_add_k (nm "i") 1)
  have hkp : Keeps σ (nm "key_len") fdOuter := keepsB_sound _ _ (by decide_cbv)
  have hlt : ∀ (s : State σ) (i : BitVec 64), s.locals.lookup (nm "key_len") = some (.val (.word KL')) →
      s.locals.lookup (nm "i") = some (.val (.word i)) →
      CondTrue s (.cmp .lower (lv (nm "i")) (lv (nm "key_len"))) → i.toNat < KL'.toNat := by
    intro s i hkl hi ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true' hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hkl] at hy; cases hy
    simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy
    exact hxy
  suffices H : Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "key_len") = some (.val (.word KL')))
      fdBody bFdFast from H s0 hs0 hKL0 hg0
  unfold fdBody
  refine Inv.costP_dec fun s _ hkl v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := I) ?_ (fun t _ ht => by
    subst ht
    exact ⟨(lk_set_ne _ _ (by decide)).trans hkl, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩)
  refine Inv.CostP.mono (B := bFdFast + 0) ?_ (by omega)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  unfold bFdFast
  refine Inv.costP_while (I := I) μ 60 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost fdOuter_cost) ?_ ?_ ?_
  · intro s _ ⟨⟨hkl', i, hi, hle⟩, hc⟩ _ hr
    have hlt' := hlt s i hkl' hi hc
    have hi' := hst s i hi hr
    have hkl'' := hkp s (by rcases hr with h | h <;> simp [LoopExit, h])
    have hadd : (i + BitVec.ofNat 64 1).toNat = i.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
    exact ⟨hkl''.trans hkl', i + BitVec.ofNat 64 1, hi', by omega⟩
  · intro s _ ⟨_, i, hi, _⟩ _; simp only [μ, hi]; omega
  · intro k s _ ⟨⟨hkl', i, hi, hle⟩, hc, hk⟩ _ hr
    have hlt' := hlt s i hkl' hi hc
    have hi' := hst s i hi hr
    have hadd : (i + BitVec.ofNat 64 1).toNat = i.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
    simp only [μ, hi, hi', hadd] at hk ⊢; omega

/-! ## 3. `htab_find_leaf` under `TableWF ∧ klen ≤ 60` (`481` ticks vs `34.36B`) -/

def FindPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ T K : BitVec 64, vs = [.val (.word T), .val (.word K)] ∧
    TableWF s T ∧ (hdr s.memory T 0).toNat ≤ 60

abbrev bFindFast : Nat := (480 + 1) * (0 + 1)

private theorem findLoopBody_cost : Cost σ guestCtx findLoopBody 0 :=
  cost_dec (cost_seq (cost_ite cost_break cost_skip) (cost_ite (cost_assign _ _ _) (cost_assign _ _ _)))

/-- One continuing iteration of `findLoopBody` steps from live node `n` to `LEFT n` or `RIGHT n`
with `KIND n ≠ KB`, keeping memory, `nodes`, and `keybits` unchanged. -/
private theorem findLoopBody_step {m0 : Mem} {T : BitVec 64} {s : State σ} {n : BitVec 64}
    (hm : s.memory = m0)
    (hnds : s.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))))
    (hkb : s.locals.lookup (nm "keybits") = some (.val (.word (KB m0 T))))
    (hn : s.locals.lookup (nm "n") = some (.val (.word n)))
    (hr : (evaluateHOLFiniteState s findLoopBody).1 = none ∨
          (evaluateHOLFiniteState s findLoopBody).1 = some .continue) :
    let u := (evaluateHOLFiniteState s findLoopBody).2
    u.memory = m0 ∧
    u.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) ∧
    u.locals.lookup (nm "keybits") = some (.val (.word (KB m0 T))) ∧
    KIND m0 T n ≠ KB m0 T ∧
    (u.locals.lookup (nm "n") = some (.val (.word (LEFT m0 T n))) ∨
     u.locals.lookup (nm "n") = some (.val (.word (RIGHT m0 T n)))) := by
  have hmw : (evaluateHOLFiniteState s findLoopBody).2.memory = s.memory :=
    mw_preserved (S := []) (fun _ hc => by simp at hc) findLoopBody s (by decide_cbv) rfl
  have hkn : Keeps σ (nm "nodes") findLoopBody := keepsB_sound _ _ (by decide_cbv)
  have hkk : Keeps σ (nm "keybits") findLoopBody := keepsB_sound _ _ (by decide_cbv)
  have hu_mem : (evaluateHOLFiniteState s findLoopBody).2.memory = m0 := hmw.trans hm
  have hu_nds : (evaluateHOLFiniteState s findLoopBody).2.locals.lookup (nm "nodes") =
      some (.val (.word (hdr m0 T 40))) :=
    (hkn s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hnds
  have hu_kb : (evaluateHOLFiniteState s findLoopBody).2.locals.lookup (nm "keybits") =
      some (.val (.word (KB m0 T))) :=
    (hkk s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hkb
  refine ⟨hu_mem, hu_nds, hu_kb, ?_⟩
  unfold findLoopBody at hr ⊢
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "b") _ _ _)] at hr ⊢
  dsimp only at hr ⊢
  classical
  cases hbv : evalHOLExact s.toExact (.load .one (nodeAddr 24)) with
  | none => simp only [hbv] at hr; cases hr <;> simp_all
  | some vb =>
      simp only [hbv] at hr ⊢
      obtain ⟨w24, hw24, hmem24, rfl⟩ := ev_load_one hbv
      have hna24 : ev s (nodeAddr 24) = some (.val (.word (na (hdr m0 T 40) n 24))) := by
        unfold nodeAddr na
        simpa [BitVec.add_assoc] using
          ev_add3 (by rw [ev_lv]; exact hnds) (ev_mul2 (by rw [ev_lv]; exact hn) (ev_cw s 32)) (ev_cw s 24)
      rw [hna24] at hw24; cases hw24
      have hkind : s.memory (na (hdr m0 T 40) n 24) = .word (KIND m0 T n) := by
        rw [hm]; exact mem_word m0 _
      rw [hkind] at hr ⊢
      simp only [shapeEqHOL, shapeOfHOLExact, ↓reduceIte] at hr ⊢
      set s1 := setVarHOLFinite (nm "b") (.val (.word (KIND m0 T n))) s with hs1
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq _ _)] at hr ⊢
      dsimp only at hr ⊢
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite _ .break .skip)] at hr ⊢
      dsimp only at hr ⊢
      have hcmp_ev : evalHOLExact s1.toExact (.cmp .equal (lv (nm "b")) (lv (nm "keybits"))) =
          some (.val (.word (if wordCmpHOL .equal (KIND m0 T n) (KB m0 T) then 1 else 0))) := by
        have hb1 : s1.locals.lookup (nm "b") = some (.val (.word (KIND m0 T n))) := lk_set_self _ _ _
        have hkb1 : s1.locals.lookup (nm "keybits") = some (.val (.word (KB m0 T))) :=
          (lk_set_ne _ _ (by decide)).trans hkb
        exact ev_cmp (by rw [ev_lv]; exact hb1) (by rw [ev_lv]; exact hkb1)
      rw [hcmp_ev] at hr ⊢
      by_cases heq : KIND m0 T n = KB m0 T
      · simp only [heq, wordCmpHOL, beq_self_eq_true, ↓reduceIte,
          show (1 : BitVec 64) ≠ 0 by decide, evaluateHOLFiniteState_break] at hr
        rcases hr with h | h <;> cases h
      · have hne_beq : (KIND m0 T n == KB m0 T) = false := beq_false_of_ne heq
        simp only [wordCmpHOL, hne_beq, Bool.false_eq_true, ↓reduceIte,
          evaluateHOLFiniteState_skip] at hr ⊢
        refine ⟨heq, ?_⟩
        rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite bitZero _ _)] at hr ⊢
        dsimp only at hr ⊢
        have hnds1 : s1.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) :=
          (lk_set_ne _ _ (by decide)).trans hnds
        have hn1 : s1.locals.lookup (nm "n") = some (.val (.word n)) :=
          (lk_set_ne _ _ (by decide)).trans hn
        have hlk_restore : ∀ (w : BitVec 64),
            (setVarHOLFinite (nm "n") (.val (.word w)) s1).locals.lookup (nm "n") = some (.val (.word w)) :=
          fun w => lk_set_self _ _ _
        have hdrop : ∀ (u : State σ) (w : BitVec 64),
            u.locals.lookup (nm "n") = some (.val (.word w)) →
            (u.locals.resVarEq (nm "b", s.locals.lookup (nm "b"))).lookup (nm "n") =
              some (.val (.word w)) := fun _ _ hu => (lookup_restore (by decide)).trans hu
        cases hbz : evalHOLExact s1.toExact bitZero with
        | none => simp only [hbz] at hr; rcases hr with h | h <;> cases h
        | some vb0 =>
            cases vb0 with
            | val wl0 =>
                cases wl0 with
                | word w0 =>
                    simp only [hbz] at hr ⊢
                    by_cases hw0 : w0 = 0
                    · subst hw0
                      simp only [↓reduceIte] at hr ⊢
                      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.assign .local (nm "n") (.load .one (nodeAddr 16)))] at hr ⊢
                      dsimp only at hr ⊢
                      cases hl16 : evalHOLExact s1.toExact (.load .one (nodeAddr 16)) with
                      | none => simp only [hl16] at hr; rcases hr with h | h <;> cases h
                      | some v16 =>
                          simp only [hl16] at hr ⊢
                          obtain ⟨w16, hw16, _, rfl⟩ := ev_load_one hl16
                          have hna16 : ev s1 (nodeAddr 16) = some (.val (.word (na (hdr m0 T 40) n 16))) := by
                            unfold nodeAddr na
                            simpa [BitVec.add_assoc] using
                              ev_add3 (by rw [ev_lv]; exact hnds1) (ev_mul2 (by rw [ev_lv]; exact hn1) (ev_cw s1 32)) (ev_cw s1 16)
                          rw [hna16] at hw16; cases hw16
                          have hright : s1.memory (na (hdr m0 T 40) n 16) = .word (RIGHT m0 T n) := by
                            change s.memory _ = _; rw [hm]; exact mem_word m0 _
                          rw [hright] at hr ⊢
                          simp only [isValidValueHOLFinite, lookupKvarHOLFinite, hn1, shapeOfHOLExact, shapeEqHOL, ↓reduceIte,
                            setKvarHOLFinite] at hr ⊢
                          exact Or.inr (hdrop _ _ (hlk_restore _))
                    · simp only [hw0, ↓reduceIte] at hr ⊢
                      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.assign .local (nm "n") (.load .one (nodeAddr 8)))] at hr ⊢
                      dsimp only at hr ⊢
                      cases hl8 : evalHOLExact s1.toExact (.load .one (nodeAddr 8)) with
                      | none => simp only [hl8] at hr; rcases hr with h | h <;> cases h
                      | some v8 =>
                          simp only [hl8] at hr ⊢
                          obtain ⟨w8, hw8, _, rfl⟩ := ev_load_one hl8
                          have hna8 : ev s1 (nodeAddr 8) = some (.val (.word (na (hdr m0 T 40) n 8))) := by
                            unfold nodeAddr na
                            simpa [BitVec.add_assoc] using
                              ev_add3 (by rw [ev_lv]; exact hnds1) (ev_mul2 (by rw [ev_lv]; exact hn1) (ev_cw s1 32)) (ev_cw s1 8)
                          rw [hna8] at hw8; cases hw8
                          have hleft : s1.memory (na (hdr m0 T 40) n 8) = .word (LEFT m0 T n) := by
                            change s.memory _ = _; rw [hm]; exact mem_word m0 _
                          rw [hleft] at hr ⊢
                          simp only [isValidValueHOLFinite, lookupKvarHOLFinite, hn1, shapeOfHOLExact, shapeEqHOL, ↓reduceIte,
                            setKvarHOLFinite] at hr ⊢
                          exact Or.inl (hdrop _ _ (hlk_restore _))
            | rStruct _ => simp only [hbz] at hr; rcases hr with h | h <;> cases h
            | nStruct _ => simp only [hbz] at hr; rcases hr with h | h <;> cases h

theorem find_leaf_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_find_leaf") FindPre bFindFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', rfl, -, -, hT', -⟩ := lookupCode_two code_htab_find_leaf (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, hvs, hwf, hkl⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  obtain ⟨hsep, L, hshape, _⟩ := hwf
  have hKB_le : (KB s0.memory T).toNat ≤ 480 := by
    unfold KB
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := 8) (by decide),
      Nat.mod_eq_of_lt (by omega)]
    omega
  set m0 := s0.memory
  let I : State σ → Prop := fun s =>
    s.memory = m0 ∧
    s.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) ∧
    s.locals.lookup (nm "keybits") = some (.val (.word (KB m0 T))) ∧
    ∃ n : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word n)) ∧ (n = 0 ∨ L n)
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup (nm "n") with
    | some (.val (.word n)) => (KB m0 T).toNat - (KIND m0 T n).toNat
    | _ => 0
  suffices H : Inv.CostP σ guestCtx (fun s => s.memory = m0 ∧ s.locals.lookup (nm "t") = some (.val (.word T)))
      findBody bFindFast from H s0 hs0 ⟨rfl, hT0⟩ hg0
  unfold findBody
  refine Inv.costP_dec fun s1 _ ⟨hm1, hT1⟩ v1 hv1 _ => ?_
  have hv1_eq : v1 = .val (.word (KB m0 T)) := by
    obtain ⟨a, b, ha, hb, hab⟩ := ev_mul2_inv hv1
    rw [ev_cw] at hb; cases hb
    obtain ⟨w, hw, _, hmem⟩ := ev_load_one ha
    rw [ev_add2 (by rw [ev_lv]; exact hT1) (ev_cw s1 0)] at hw; cases hw
    rw [hm1, mem_word m0] at hmem
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hmem
    subst hmem
    rw [hab]; rfl
  subst hv1_eq
  refine Inv.costP_dec fun s2 _ h2 v2 hv2 _ => ?_
  subst h2
  have hT2 : (setVarHOLFinite (nm "keybits") (.val (.word (KB m0 T))) s1).locals.lookup (nm "t") =
      some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT1
  have hv2_eq : v2 = .val (.word (hdr m0 T 40)) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv2
    rw [ev_add2 (by rw [ev_lv]; exact hT2) (ev_cw _ 40)] at hw; cases hw
    change ValueHOL.val (s1.memory _) = _; rw [hm1, mem_word m0]; rfl
  subst hv2_eq
  refine Inv.costP_dec fun s3 _ h3 v3 hv3 _ => ?_
  subst h3
  have hT3 : (setVarHOLFinite (nm "nodes") (.val (.word (hdr m0 T 40)))
      (setVarHOLFinite (nm "keybits") (.val (.word (KB m0 T))) s1)).locals.lookup (nm "t") =
      some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT2
  have hv3_eq : v3 = .val (.word (hdr m0 T 56)) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv3
    rw [ev_add2 (by rw [ev_lv]; exact hT3) (ev_cw _ 56)] at hw; cases hw
    change ValueHOL.val (s1.memory _) = _; rw [hm1, mem_word m0]; rfl
  subst hv3_eq
  refine Inv.CostP.pre (P := I) ?_ (fun t _ ht => by
    subst ht
    refine ⟨hm1, (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
      hdr m0 T 56, lk_set_self _ _ _, ?_⟩
    by_cases hr0 : hdr m0 T 56 = 0
    · exact Or.inl hr0
    · exact Or.inr (hshape.root_live hr0).1)
  refine Inv.CostP.mono (B := bFindFast + 0) ?_ (by omega)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  unfold bFindFast
  refine Inv.costP_while (I := I) μ 480 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost findLoopBody_cost) ?_ ?_ ?_
  · intro s _ ⟨⟨hm, hnds, hkb, n, hn, hLn⟩, hc⟩ _ hr
    have hn0 : n ≠ 0 := by
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true' hw hw0
      rw [ev_lv, hn] at hx; cases hx; rw [ev_cw] at hy; cases hy
      intro h; subst h; simp [wordCmpHOL] at hxy
    have hL : L n := hLn.resolve_left hn0
    obtain ⟨hm', hnds', hkb', hne, hch⟩ := findLoopBody_step hm hnds hkb hn hr
    have hint := hshape.internal n hL hne
    rcases hch with hl' | hr'
    · exact ⟨hm', hnds', hkb', LEFT m0 T n, hl', Or.inr hint.1⟩
    · exact ⟨hm', hnds', hkb', RIGHT m0 T n, hr', Or.inr hint.2.1⟩
  · intro s _ ⟨_, _, _, n, hn, _⟩ _; simp only [μ, hn]; have := hKB_le; omega
  · intro k s _ ⟨⟨hm, hnds, hkb, n, hn, hLn⟩, hc, hk⟩ _ hr
    have hn0 : n ≠ 0 := by
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true' hw hw0
      rw [ev_lv, hn] at hx; cases hx; rw [ev_cw] at hy; cases hy
      intro h; subst h; simp [wordCmpHOL] at hxy
    have hL : L n := hLn.resolve_left hn0
    obtain ⟨_, _, _, hne, hch⟩ := findLoopBody_step hm hnds hkb hn hr
    have hint := hshape.internal n hL hne
    have hkle_n := hshape.kind_le n hL
    rcases hch with hl' | hr'
    · have hkle_l := hshape.kind_le _ hint.1
      have hlt_l := hint.2.2.2.2.2.1
      simp only [μ, hn, hl'] at hk ⊢; have := hKB_le; omega
    · have hkle_r := hshape.kind_le _ hint.2.1
      have hlt_r := hint.2.2.2.2.2.2
      simp only [μ, hn, hr'] at hk ⊢; have := hKB_le; omega

/-! ## 4. `htab_get` and `htab_del` under `TableWF ∧ klen ≤ 60` (`509` ticks vs `44.02B`) -/

def getBody : ProgHOL 64 :=
  .decCall (nm "leaf") .one (nm "htab_find_leaf") [lv (nm "t"), lv (nm "key")]
    (.seq (.ite (.cmp .equal (lv (nm "leaf")) (cw 0)) (.return (.rstruct [cw 0, cw 0])) .skip)
      (.dec (nm "klen") .one (tLoad 0)
        (.dec (nm "stride") .one (tLoad 8)
          (.dec (nm "keys") .one (tLoad 32)
            (.decCall (nm "eq") .one (nm "memeq") [setKey, lv (nm "key"), lv (nm "klen")]
              (.seq (.ite (.cmp .equal (lv (nm "eq")) (cw 0)) (.return (.rstruct [cw 0, cw 0])) .skip)
                (.return (.rstruct [cw 1, .load .one (.op .add [tLoad 40, .panop .mul [lv (nm "leaf"), cw 32], cw 8])]))))))))

def getParams : List (MlS × ShapeHOL) := [(nm "t", .one), (nm "key", .one)]

theorem entry_htab_get : fnEntry Guest.Software.guestFn_htab_get =
    (nm "htab_get", getParams, getBody, .comb [.one, .one]) := by
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

theorem code_htab_get : guestCode (nm "htab_get") = some (getParams, getBody, .comb [.one, .one]) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 132) (by decide)) ⟨_, rfl⟩
    entry_htab_get

abbrev bGetFast : Nat := 1 + bFindFast + (0 + (1 + tinyCopy 60 + 0))

theorem htab_get_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_get") FindPre bGetFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', rfl, -, -, hT', hK'⟩ := lookupCode_two code_htab_get (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, hvs, hwf, hkl⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hK0 : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hK'
  let m0 := s0.memory
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) getBody bGetFast from H s0 hs0 rfl hg0
  unfold getBody bGetFast
  refine Band.costP_decCall (find_leaf_cost_fast (σ := σ)) ?_ (funSpec_find_leaf_mw guestCtx_code) ?_
  · rintro _ _ rfl vs1 hvs1 cal1
    rw [evs_cons (by rw [ev_lv]; exact hT0) (evs_cons (by rw [ev_lv]; exact hK0) evs_nil)] at hvs1
    cases hvs1
    exact ⟨T, K, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite s0 cal1) T rfl rfl rfl hwf, hkl⟩
  · rintro _ _ rfl vs1 _ cal1 v1 st1 hm1 _ _
    set u1 := setVarHOLFinite (nm "leaf") v1 { st1 with locals := s0.locals }
    have hu1_m : u1.memory = m0 := hm1
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
    refine Inv.CostP.pre (P := fun t => t.memory = m0 ∧ t.locals.lookup (nm "t") = some (.val (.word T))) ?_
      (by rintro _ _ rfl; exact ⟨hu1_m, hu1_T⟩)
    refine Inv.costP_seq (R := fun t => t.memory = m0 ∧ t.locals.lookup (nm "t") = some (.val (.word T)))
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
      (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)) ?_
    refine Inv.costP_dec fun s1 _ ⟨hm1', hT1⟩ vk hvk _ => ?_
    have hvk_eq : vk = .val (.word (hdr m0 T 0)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvk
      rw [ev_add2 (by rw [ev_lv]; exact hT1) (ev_cw s1 0)] at hw; cases hw; rw [hm1', mem_word m0]; rfl
    subst hvk_eq
    refine Inv.costP_dec fun s2 _ h2 vstr _ _ => ?_
    subst s2
    refine Inv.costP_dec fun s3 _ h3 vkeys _ _ => ?_
    subst s3
    refine Band.costP_decCall (memeq_tiny (M := 60) (by decide)) ?_ (funSpec_true _) ?_
    · rintro t _ rfl vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have hkl_lk : (setVarHOLFinite (nm "keys") vkeys (setVarHOLFinite (nm "stride") vstr
          (setVarHOLFinite (nm "klen") (.val (.word (hdr m0 T 0))) s1))).locals.lookup (nm "klen") =
          some (.val (.word (hdr m0 T 0))) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _))
      rw [ev_lv, hkl_lk] at ha3; cases ha3
      exact ⟨hdr m0 T 0, rfl, hkl⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_seq (Bp := 0) (Bq := 0) (cost_ite (Ba := 0) (Bb := 0) (cost_return _) cost_skip) (cost_return _))

abbrev bDelFast : Nat := 1 + bFindFast + (0 + (1 + tinyCopy 60 + 0))

private theorem delTail_cost : Cost σ guestCtx delTail 0 := by
  unfold delTail delHole delSplice
  refine cost_dec (X := guestCtx) (cost_dec (X := guestCtx) (cost_dec (X := guestCtx)
    (cost_seq (Bp := 0) (Bq := 0) (cost_ite (Ba := 0) (Bb := 0) ?_ cost_skip)
      (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
        (cost_seq (Bp := 0) (Bq := 0) (cost_ite (Ba := 0) (Bb := 0) (cost_store _ _) ?_)
          (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
            (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))))))
  · exact cost_dec (X := guestCtx) (cost_dec (X := guestCtx) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_store _ _)))
  · exact cost_dec (X := guestCtx) (cost_dec (X := guestCtx) (cost_dec (X := guestCtx)
      (cost_seq (Bp := 0) (Bq := 0) (cost_ite (Ba := 0) (Bb := 0) (cost_assign _ _ _) cost_skip)
        (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
          (cost_seq (Bp := 0) (Bq := 0) (cost_ite (Ba := 0) (Bb := 0) (cost_store _ _)
            (cost_ite (Ba := 0) (Bb := 0) (cost_store _ _) (cost_store _ _)))
            (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_store _ _)))))))

theorem htab_del_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_del") FindPre bDelFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', rfl, -, -, hT', hK'⟩ := lookupCode_two code_htab_del (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, hvs, hwf, hkl⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hK0 : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hK'
  let m0 := s0.memory
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) delBody bDelFast from H s0 hs0 rfl hg0
  unfold delBody bDelFast
  refine Inv.costP_dec fun s1 _ h1 vk hvk _ => ?_
  subst s1
  have hvk_eq : vk = .val (.word (hdr m0 T 0)) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvk
    rw [ev_add2 (by rw [ev_lv]; exact hT0) (ev_cw s0 0)] at hw; cases hw
    change ValueHOL.val (m0 _) = _; rw [mem_word m0]; rfl
  subst hvk_eq
  refine Inv.costP_dec fun s2 _ h2 vstr _ _ => ?_
  subst s2
  refine Band.costP_decCall (find_leaf_cost_fast (σ := σ)) ?_ (funSpec_find_leaf_mw guestCtx_code) ?_
  · intro t _ ht vs1 hvs1 cal1
    subst t
    have hT2 : (setVarHOLFinite (nm "stride") vstr (setVarHOLFinite (nm "klen") (.val (.word (hdr m0 T 0))) s0)).locals.lookup (nm "t") =
        some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT0)
    have hK2 : (setVarHOLFinite (nm "stride") vstr (setVarHOLFinite (nm "klen") (.val (.word (hdr m0 T 0))) s0)).locals.lookup (nm "key") =
        some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hK0)
    rw [evs_cons (by rw [ev_lv]; exact hT2) (evs_cons (by rw [ev_lv]; exact hK2) evs_nil)] at hvs1
    cases hvs1
    exact ⟨T, K, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite _ cal1) T rfl rfl rfl hwf, hkl⟩
  · intro t _ ht vs1 _ cal1 v1 st1 hm1 _ _
    subst t
    have hkl_u1 : (setVarHOLFinite (nm "leaf") v1 { st1 with locals := (setVarHOLFinite (nm "stride") vstr
        (setVarHOLFinite (nm "klen") (.val (.word (hdr m0 T 0))) s0)).locals }).locals.lookup (nm "klen") =
        some (.val (.word (hdr m0 T 0))) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _))
    refine Inv.CostP.pre (P := fun u => u.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0)))) ?_
      (fun u _ hu => by subst hu; exact hkl_u1)
    refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))))
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
      (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)) ?_
    refine Inv.costP_dec fun s3 _ hkl3 _ _ _ => ?_
    refine Band.costP_decCall (memeq_tiny (M := 60) (by decide)) ?_ (funSpec_true _) ?_
    · rintro u _ rfl vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      rw [ev_lv, (lk_set_ne _ _ (by decide)).trans hkl3] at ha3; cases ha3
      exact ⟨hdr m0 T 0, rfl, hkl⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_seq (Bp := 0) (Bq := 0) (cost_ite (cost_return _) cost_skip) delTail_cost)

/-! ## 5. `htab_grow`, `htab_new_node`, `htab_new_leaf`, `htab_new_internal` (`11.80M` ticks!) -/

abbrev growMaxCopy : Nat := (2 * (MemSafe.heapEnd - MemSafe.heapBase)) / 3

/-- Precondition for `htab_grow` / `htab_new_node` / `htab_new_internal`. -/
def GrowPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ T P0 : BitVec 64, vs.head? = some (.val (.word T)) ∧
    Sep s.memory T ∧ (hdr s.memory T 8).toNat ≤ 2 ^ 20 ∧
    1 ≤ CAP s.memory T ∧ CAP s.memory T ≤ 2 ^ 32 ∧
    s.globals.lookup hpN = some (.val (.word P0)) ∧
    MemSafe.heapBase ≤ P0.toNat ∧ P0.toNat ≤ MemSafe.heapEnd ∧ P0.toNat % 8 = 0 ∧
    (∀ a, TableRegion s.memory T a → ¬ (P0.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd))

abbrev bGrowStep (M : Nat) : Nat := 1 + 2 + ((1 + alignedCopy M + 0) + 0)
abbrev bGrowFast : Nat := bGrowStep growMaxCopy + (bGrowStep growMaxCopy + bGrowStep growMaxCopy)

private theorem copy_le_growMax {ncapVal kv P0 : BitVec 64}
    (h1 : 1 ≤ ncapVal.toNat) (h32 : ncapVal.toNat ≤ 2 ^ 32) (hk20 : kv.toNat ≤ 2 ^ 20)
    (hP0lo : MemSafe.heapBase ≤ P0.toNat) (hP0hi : P0.toNat ≤ MemSafe.heapEnd)
    (hNle : ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat ≤
      (BitVec.ofNat 64 MemSafe.heapEnd - P0).toNat) :
    ((ncapVal + BitVec.ofNat 64 1) * kv).toNat ≤ growMaxCopy := by
  have hhe : (BitVec.ofNat 64 MemSafe.heapEnd - P0).toNat = MemSafe.heapEnd - P0.toNat := by
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def, BitVec.toNat_ofNat]; simp [MemSafe.heapEnd] at *; omega)]
    simp [MemSafe.heapEnd]
  rw [hhe] at hNle
  have hprod2 : ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat =
      (2 * ncapVal.toNat + 1) * kv.toNat := by
    have hmul2 : (ncapVal * BitVec.ofNat 64 2).toNat = 2 * ncapVal.toNat := by
      rw [BitVec.toNat_mul, BitVec.toNat_ofNat]; simp; omega
    have hadd1 : (ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1).toNat = 2 * ncapVal.toNat + 1 := by
      rw [BitVec.toNat_add, hmul2, BitVec.toNat_ofNat]; simp; omega
    rw [BitVec.toNat_mul, hadd1]
    have : (2 * ncapVal.toNat + 1) * kv.toNat < 2 ^ 64 := by
      have : (2 * ncapVal.toNat + 1) ≤ 2 ^ 34 := by omega
      calc (2 * ncapVal.toNat + 1) * kv.toNat ≤ 2 ^ 34 * 2 ^ 20 := Nat.mul_le_mul this hk20
        _ < 2 ^ 64 := by decide
    exact Nat.mod_eq_of_lt this
  have hprod1 : ((ncapVal + BitVec.ofNat 64 1) * kv).toNat = (ncapVal.toNat + 1) * kv.toNat := by
    have hadd1 : (ncapVal + BitVec.ofNat 64 1).toNat = ncapVal.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
    rw [BitVec.toNat_mul, hadd1]
    have : (ncapVal.toNat + 1) * kv.toNat < 2 ^ 64 := by
      have : ncapVal.toNat + 1 ≤ 2 ^ 33 := by omega
      calc (ncapVal.toNat + 1) * kv.toNat ≤ 2 ^ 33 * 2 ^ 20 := Nat.mul_le_mul this hk20
        _ < 2 ^ 64 := by decide
    exact Nat.mod_eq_of_lt this
  rw [hprod2] at hNle; rw [hprod1]
  have h3 : 3 * ((ncapVal.toNat + 1) * kv.toNat) ≤ 2 * ((2 * ncapVal.toNat + 1) * kv.toNat) := by
    have : 3 * (ncapVal.toNat + 1) ≤ 2 * (2 * ncapVal.toNat + 1) := by omega
    calc 3 * ((ncapVal.toNat + 1) * kv.toNat) = (3 * (ncapVal.toNat + 1)) * kv.toNat := by ring
      _ ≤ (2 * (2 * ncapVal.toNat + 1)) * kv.toNat := Nat.mul_le_mul_right _ this
      _ = 2 * ((2 * ncapVal.toNat + 1) * kv.toNat) := by ring
  unfold growMaxCopy MemSafe.heapEnd MemSafe.heapBase
  unfold MemSafe.heapBase at hP0lo
  unfold MemSafe.heapEnd at hNle
  omega

/-- Generic cost step for one `gArr x off k rest` in `growBody`. -/
private theorem grow_arr_cost {T ncapVal strideVal kv : BitVec 64} {off M : Nat} {keep : List Nat}
    {x : String} {k : ExpHOL 64} {rest : ProgHOL 64} {Brest : Nat}
    (hoff : off < 88) (hM : M ≤ 2 ^ 60)
    (hkeep : ∀ j ∈ keep, j < 88 ∧ j % 8 = 0 ∧ j ≠ off)
    (hx_ne : nm x ≠ nm "t" ∧ nm x ≠ nm "nodecap" ∧ nm x ≠ nm "ncap" ∧ nm x ≠ nm "stride")
    (hk_ev : ∀ s : State σ, s.locals.lookup (nm "stride") = some (.val (.word strideVal)) →
      ev s k = some (.val (.word kv)))
    (hk_le : ∀ P0 : BitVec 64, MemSafe.heapBase ≤ P0.toNat → P0.toNat ≤ MemSafe.heapEnd →
      ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat ≤
        (BitVec.ofNat 64 MemSafe.heapEnd - P0).toNat →
      ((ncapVal + BitVec.ofNat 64 1) * kv).toNat ≤ M ∧
      ((ncapVal + BitVec.ofNat 64 1) * kv).toNat ≤
        ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat)
    (hrest : Inv.CostP σ guestCtx (fun s =>
      s.locals.lookup (nm "t") = some (.val (.word T)) ∧
      s.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) ∧
      s.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) ∧
      s.locals.lookup (nm "stride") = some (.val (.word strideVal)) ∧
      T.toNat % 8 = 0 ∧ T.toNat + 88 ≤ 2 ^ 64 ∧
      (∀ j ∈ keep, (hdr s.memory T j).toNat % 8 = 0) ∧
      ∃ P1 : BitVec 64, s.globals.lookup hpN = some (.val (.word P1)) ∧
        MemSafe.heapBase ≤ P1.toNat ∧ P1.toNat ≤ MemSafe.heapEnd ∧ P1.toNat % 8 = 0 ∧
        (∀ a : BitVec 64, InR a T 88 → ¬ (P1.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)))
      rest Brest) :
    Inv.CostP σ guestCtx (fun s =>
      s.locals.lookup (nm "t") = some (.val (.word T)) ∧
      s.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) ∧
      s.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) ∧
      s.locals.lookup (nm "stride") = some (.val (.word strideVal)) ∧
      T.toNat % 8 = 0 ∧ T.toNat + 88 ≤ 2 ^ 64 ∧
      (hdr s.memory T off).toNat % 8 = 0 ∧
      (∀ j ∈ keep, (hdr s.memory T j).toNat % 8 = 0) ∧
      ∃ P0 : BitVec 64, s.globals.lookup hpN = some (.val (.word P0)) ∧
        MemSafe.heapBase ≤ P0.toNat ∧ P0.toNat ≤ MemSafe.heapEnd ∧ P0.toNat % 8 = 0 ∧
        (∀ a : BitVec 64, InR a T 88 → ¬ (P0.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)))
      (gArr x off k rest) (bGrowStep M + Brest) := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hF := Rec.foldOK_guestR (σ := σ)
  unfold gArr bGrowStep
  refine Inv.CostP.mono (B := 1 + 2 + ((1 + alignedCopy M + 0) + (0 + Brest))) ?_ (by omega)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc) (fun _ _ _ _ _ _ => trivial)
    (funSpec_alloc guestCtx_code) ?_
  intro s hs ⟨hT, hnc, hnc2, hstr, hT8, hT64, hoff_al, h4048, P0, hP0, hP0lo, hP0hi, hP08, hTdisj⟩
    vs1 hvs1 cal1 v1 st1 hRet1 _ _
  have hkv := hk_ev s hstr
  have hga : ev s (gAlloc k) = some (.val (.word ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv))) := by
    unfold gAlloc
    exact ev_mul2 (ev_add2 (by rw [ev_lv]; exact hnc2) (ev_cw s 1)) hkv
  rw [evs_cons hga evs_nil] at hvs1; cases hvs1
  obtain ⟨N1, P0', Q1, hvs1', hP0', hv1, hQ1, _, hm1, hN1le, hQ1eq, hQ1hi⟩ := hRet1 v1 rfl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs1'
  subst hvs1' hv1
  change s.globals.lookup hpN = _ at hP0'
  rw [hP0] at hP0'; cases hP0'
  have hhe : (BitVec.ofNat 64 MemSafe.heapEnd - P0).toNat = MemSafe.heapEnd - P0.toNat := by
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def, BitVec.toNat_ofNat]; simp [MemSafe.heapEnd] at *; omega)]
    simp [MemSafe.heapEnd]
  have hN1le' : ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat ≤
      (BitVec.ofNat 64 MemSafe.heapEnd - P0).toNat := hN1le
  have hQ1hi' : Q1.toNat ≤ MemSafe.heapEnd := hQ1hi
  have hQ1lo : P0.toNat ≤ Q1.toNat := by
    set sz := (ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv
    have hsz_le : sz.toNat ≤ MemSafe.heapEnd - P0.toNat := by rw [← hhe]; exact hN1le'
    have hsum : (P0 + (sz + BitVec.ofNat 64 7)).toNat = P0.toNat + sz.toNat + 7 := by
      have : MemSafe.heapEnd < 2 ^ 32 := by decide
      rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat]
      simp only [Nat.reducePow]
      rw [Nat.mod_eq_of_lt (a := 7) (by decide), Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      omega
    rw [hQ1eq, hsum]; omega
  have hQ18 : Q1.toNat % 8 = 0 := by rw [hQ1eq]; omega
  obtain ⟨hCopyLe, hCopyLeN1⟩ := hk_le P0 hP0lo hP0hi hN1le'
  set u1 := setVarHOLFinite (nm x) (.val (.word P0)) { st1 with locals := s.locals } with hu1
  have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ hx_ne.1).trans hT
  have hu1_nc : u1.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) := (lk_set_ne _ _ hx_ne.2.1).trans hnc
  have hu1_nc2 : u1.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) :=
    (lk_set_ne _ _ hx_ne.2.2.1).trans hnc2
  have hu1_str : u1.locals.lookup (nm "stride") = some (.val (.word strideVal)) :=
    (lk_set_ne _ _ hx_ne.2.2.2).trans hstr
  have hu1_x : u1.locals.lookup (nm x) = some (.val (.word P0)) := lk_set_self _ _ _
  have hkv_u1 : ev u1 k = some (.val (.word kv)) := hk_ev u1 hu1_str
  refine Inv.CostP.pre (P := fun t => t = u1) ?_ (fun _ _ h => h)
  refine Inv.costP_seq (R := fun t =>
      t.locals = u1.locals ∧ t.globals.lookup hpN = some (.val (.word Q1)) ∧
      (∀ j ∈ keep, (hdr t.memory T j).toNat % 8 = 0)) ?_ ?_ ?_
  · unfold gCopy
    refine Inv.costP_callD (memcpy_aligned (M := M) hM guestCtx_code) ?_
    rintro t _ rfl vs2 hvs2 _
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_lv, hu1_x] at ha1; cases ha1
    obtain ⟨wsrc, hwsrc, _, rfl⟩ := ev_load_one ha2
    rw [ev_add2 (by rw [ev_lv]; exact hu1_T) (ev_cw u1 off)] at hwsrc; cases hwsrc
    have hmsrc : u1.memory (T + BitVec.ofNat 64 off) = .word (hdr s.memory T off) := by
      change st1.memory _ = _; rw [hm1]; exact mem_word s.memory _
    rw [hmsrc]
    have hsz : ev u1 (gCopySz k) = some (.val (.word ((ncapVal + BitVec.ofNat 64 1) * kv))) := by
      unfold gCopySz; exact ev_mul2 (ev_add2 (by rw [ev_lv]; exact hu1_nc) (ev_cw u1 1)) hkv_u1
    rw [hsz] at ha3; cases ha3
    exact ⟨P0, hdr s.memory T off, (ncapVal + BitVec.ofNat 64 1) * kv, rfl, hP08, hoff_al, hCopyLe⟩
  · unfold gCopy
    refine hoare_callD (MemSafe.Helpers.foot_memcpy guestCtx_code hF.hal) ?_
    rintro t _ rfl vs2 hvs2 cal2 v2 st2 hfoot _ _
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_lv, hu1_x] at ha1; cases ha1
    have hsz : ev u1 (gCopySz k) = some (.val (.word ((ncapVal + BitVec.ofNat 64 1) * kv))) := by
      unfold gCopySz; exact ev_mul2 (ev_add2 (by rw [ev_lv]; exact hu1_nc) (ev_cw u1 1)) hkv_u1
    rw [hsz] at ha3; cases ha3
    have hno_ovf : P0.toNat + ((ncapVal + BitVec.ofNat 64 1) * kv).toNat ≤ scratchEnd := by
      have : MemSafe.heapEnd ≤ scratchEnd := by decide
      omega
    obtain ⟨hg2, hmod2⟩ := hfoot (by simp [Good])
      ⟨P0, (ncapVal + BitVec.ofNat 64 1) * kv, rfl, rfl, Or.inr hno_ovf⟩
    refine ⟨rfl, by rw [hg2]; exact hQ1, fun j hj => ?_⟩
    obtain ⟨hj88, hj8, _⟩ := hkeep j hj
    have hj_tn : (T + BitVec.ofNat 64 j).toNat = T.toNat + j := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := j) (by omega), Nat.mod_eq_of_lt (by omega)]
    have hj_in : InR (T + BitVec.ofNat 64 j) T 88 := by unfold InR; omega
    have hmem_eq : st2.memory (T + BitVec.ofNat 64 j) = u1.memory (T + BitVec.ofNat 64 j) := by
      apply hmod2
      rintro ⟨D', N', hD', hN', h8, hlo, hhi⟩
      simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
        Option.some.injEq] at hD' hN'
      subst hD' hN'
      have ha8 : (T + BitVec.ofNat 64 j).toNat % 8 = 0 := by omega
      have hP0_le : P0.toNat ≤ (T + BitVec.ofNat 64 j).toNat := by omega
      have ha_lt : (T + BitVec.ofNat 64 j).toNat < MemSafe.heapEnd := by omega
      exact hTdisj (T + BitVec.ofNat 64 j) hj_in ⟨hP0_le, ha_lt⟩
    have hrd_eq : hdr st2.memory T j = hdr s.memory T j := by
      unfold hdr rd; rw [hmem_eq]; change (match st1.memory _ with | .word v => v) = _; rw [hm1]; rfl
    rw [hrd_eq]; exact h4048 j hj
  · refine Inv.costP_seq (R := fun t =>
        t.locals.lookup (nm "t") = some (.val (.word T)) ∧
        t.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) ∧
        t.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) ∧
        t.locals.lookup (nm "stride") = some (.val (.word strideVal)) ∧
        T.toNat % 8 = 0 ∧ T.toNat + 88 ≤ 2 ^ 64 ∧
        (∀ j ∈ keep, (hdr t.memory T j).toNat % 8 = 0) ∧
        ∃ P1 : BitVec 64, t.globals.lookup hpN = some (.val (.word P1)) ∧
          MemSafe.heapBase ≤ P1.toNat ∧ P1.toNat ≤ MemSafe.heapEnd ∧ P1.toNat % 8 = 0 ∧
          (∀ a : BitVec 64, InR a T 88 → ¬ (P1.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)))
      (Inv.costP_of_cost (cost_store _ _)) ?_ hrest
    refine hoare_store_w (fun _ => T + BitVec.ofNat 64 off) (fun _ => P0) ?_ ?_ ?_
    · rintro t _ ⟨hloc, _, _⟩ w hw
      have hT_t : t.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hu1_T
      have hta : ev t (tAddr off) = some (.val (.word (T + BitVec.ofNat 64 off))) :=
        ev_add2 (by rw [ev_lv]; exact hT_t) (ev_cw t off)
      rw [hta] at hw; exact (word_inj hw).symm
    · rintro t _ ⟨hloc, _, _⟩ v hv
      have hx_t : t.locals.lookup (nm x) = some (.val (.word P0)) := by rw [hloc]; exact hu1_x
      rw [ev_lv, hx_t] at hv; exact (Option.some.injEq _ _ ▸ hv).symm
    · rintro t _ ⟨hloc, hg, h40⟩ _
      refine ⟨by rw [hloc]; exact hu1_T, by rw [hloc]; exact hu1_nc,
        by rw [hloc]; exact hu1_nc2, by rw [hloc]; exact hu1_str, hT8, hT64, fun j hj => ?_,
        Q1, hg, le_trans hP0lo hQ1lo, hQ1hi', hQ18, fun a ha hQ1a => hTdisj a ha ⟨le_trans hQ1lo hQ1a.1, hQ1a.2⟩⟩
      obtain ⟨hj88, _, hne⟩ := hkeep j hj
      have hne_addr : T + BitVec.ofNat 64 j ≠ T + BitVec.ofNat 64 off := by
        intro heq
        have := congrArg BitVec.toNat heq
        rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (a := j) (by omega), Nat.mod_eq_of_lt (a := off) (by omega),
          Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at this
        omega
      have hrd : hdr (upd t.memory (T + BitVec.ofNat 64 off) P0) T j = hdr t.memory T j := by
        unfold hdr; rw [rd_upd_ne hne_addr]
      rw [hrd]; exact h40 j hj

private theorem growTail_cost : Cost σ guestCtx growTail 0 :=
  cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _))

theorem htab_grow_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_grow") GrowPre bGrowFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', rfl, -, hT'⟩ := lookupCode_one code_htab_grow hl
  intro s0 hs0 ⟨hloc, T, P0, hvs, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩ hg0
  simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs
  subst hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hT8 := hsep.1
  have hN8 := hsep.2.1
  have hO8 := hsep.2.2.1
  have hK8 := hsep.2.2.2.1
  have hT64 := hsep.2.2.2.2.2.2.1
  let ncV := hdr s0.memory T 80
  let stV := hdr s0.memory T 8
  have hnc1 : 1 ≤ ncV.toNat := hcap1
  have hnc32 : ncV.toNat ≤ 2 ^ 32 := hcap32
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) growBody bGrowFast from H s0 hs0 rfl hg0
  unfold growBody bGrowFast
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1e : v1 = .val (.word ncV) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv1
    rw [ev_add2 (by rw [ev_lv]; exact hT0) (ev_cw s0 80)] at hw; cases hw
    rw [mem_word s0.memory]; rfl
  subst hv1e
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst s2
  have hv2e : v2 = .val (.word (ncV * BitVec.ofNat 64 2)) := by
    rw [ev_mul2 (by rw [ev_lv]; exact lk_set_self _ _ _) (ev_cw _ 2)] at hv2; cases hv2; rfl
  subst hv2e
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  have hT3 : (setVarHOLFinite (nm "ncap") (.val (.word (ncV * BitVec.ofNat 64 2)))
      (setVarHOLFinite (nm "nodecap") (.val (.word ncV)) s0)).locals.lookup (nm "t") = some (.val (.word T)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT0)
  have hv3e : v3 = .val (.word stV) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv3
    rw [ev_add2 (by rw [ev_lv]; exact hT3) (ev_cw _ 8)] at hw; cases hw
    change ValueHOL.val (s0.memory _) = _; rw [mem_word s0.memory]; rfl
  subst hv3e
  have hle_gen : ∀ (kv : BitVec 64), kv.toNat ≤ 2 ^ 20 →
      ∀ P : BitVec 64, MemSafe.heapBase ≤ P.toNat → P.toNat ≤ MemSafe.heapEnd →
        ((ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat ≤ (BitVec.ofNat 64 MemSafe.heapEnd - P).toNat →
        ((ncV + BitVec.ofNat 64 1) * kv).toNat ≤ growMaxCopy ∧
        ((ncV + BitVec.ofNat 64 1) * kv).toNat ≤ ((ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat := by
    intro kv hkv P hPlo hPhi hNle
    have h1 := copy_le_growMax hnc1 hnc32 hkv hPlo hPhi hNle
    have hmul2 : (ncV * BitVec.ofNat 64 2).toNat = 2 * ncV.toNat := by
      rw [BitVec.toNat_mul, BitVec.toNat_ofNat]; simp; omega
    have hadd2 : (ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1).toNat = 2 * ncV.toNat + 1 := by
      rw [BitVec.toNat_add, hmul2, BitVec.toNat_ofNat]; simp; omega
    have hadd1 : (ncV + BitVec.ofNat 64 1).toNat = ncV.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
    have hp1 : ((ncV + BitVec.ofNat 64 1) * kv).toNat = (ncV.toNat + 1) * kv.toNat := by
      rw [BitVec.toNat_mul, hadd1]
      exact Nat.mod_eq_of_lt (lt_of_le_of_lt (Nat.mul_le_mul (by omega : ncV.toNat + 1 ≤ 2 ^ 33) hkv) (by decide))
    have hp2 : ((ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat = (2 * ncV.toNat + 1) * kv.toNat := by
      rw [BitVec.toNat_mul, hadd2]
      exact Nat.mod_eq_of_lt (lt_of_le_of_lt (Nat.mul_le_mul (by omega : 2 * ncV.toNat + 1 ≤ 2 ^ 34) hkv) (by decide))
    exact ⟨h1, by rw [hp1, hp2]; exact Nat.mul_le_mul_right _ (by omega)⟩
  refine (grow_arr_cost (T := T) (ncapVal := ncV) (strideVal := stV) (kv := stV)
      (off := 32) (M := growMaxCopy) (keep := [40, 48]) (x := "keys") (k := lv (nm "stride"))
      (by decide) (by decide) (by decide) (by decide)
      (fun s hs => by rw [ev_lv]; exact hs) (hle_gen stV hstr20) ?_).pre ?_
  · refine (grow_arr_cost (T := T) (ncapVal := ncV) (strideVal := stV) (kv := BitVec.ofNat 64 32)
        (off := 40) (M := growMaxCopy) (keep := [48]) (x := "nodes") (k := cw 32)
        (by decide) (by decide) (by decide) (by decide)
        (fun s _ => ev_cw s 32) (hle_gen (BitVec.ofNat 64 32) (by decide)) ?_).pre ?_
    · refine (Inv.CostP.mono (B := bGrowStep growMaxCopy + 0)
        (grow_arr_cost (T := T) (ncapVal := ncV) (strideVal := stV) (kv := BitVec.ofNat 64 8)
          (off := 48) (M := growMaxCopy) (keep := []) (x := "order") (k := cw 8)
          (by decide) (by decide) (by decide) (by decide)
          (fun s _ => ev_cw s 8) (hle_gen (BitVec.ofNat 64 8) (by decide))
          (Inv.costP_of_cost growTail_cost)) (by omega)).pre ?_
      rintro t _ ⟨hT, hnc, hnc2, hstr, hT8', hT64', h48, P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
      exact ⟨hT, hnc, hnc2, hstr, hT8', hT64', h48 48 (by simp), (fun _ h => by cases h),
        P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
    · rintro t _ ⟨hT, hnc, hnc2, hstr, hT8', hT64', h4048, P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
      exact ⟨hT, hnc, hnc2, hstr, hT8', hT64', h4048 40 (by simp),
        fun j hj => h4048 j (by simp only [List.mem_cons, List.not_mem_nil, or_false] at hj ⊢; exact Or.inr hj),
        P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
  · rintro t _ rfl
    refine ⟨(lk_set_ne _ _ (by decide)).trans hT3,
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
      lk_set_self _ _ _, hT8, hT64, hK8, fun j hj => ?_,
      P0, hP0, hP0lo, hP0hi, hP08, fun a ha => hdisj a (Or.inl ha)⟩
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hj
    rcases hj with rfl | rfl
    · exact hN8
    · exact hO8

abbrev bNewNodeFast : Nat := max 0 (max (1 + bGrowFast + 0) 0 + 0)

theorem htab_new_node_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_new_node") GrowPre bNewNodeFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', rfl, -, hT'⟩ := lookupCode_one code_new_node hl
  intro s0 hs0 ⟨hloc, T, P0, hvs, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩ hg0
  simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs
  subst hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) nnBody bNewNodeFast from H s0 hs0 rfl hg0
  unfold nnBody bNewNodeFast
  refine Inv.costP_dec fun s1 _ hs1 vf _ _ => ?_
  subst s1
  refine costP_seq_iteRet ?_ ?_ ?_
  · exact Inv.costP_of_cost (by unfold nnPop; exact cost_dec (X := guestCtx) (cost_dec (X := guestCtx) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))
  · unfold nnPop
    exact hoare_dec (fun _ _ _ _ _ _ => hoare_dec (fun _ _ _ _ _ _ => hoare_seq_ret hoare_ret_ne))
  · unfold nnNext
    refine Inv.costP_dec fun s2 _ ⟨hs2, _⟩ vnext _ _ => ?_
    subst s2
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_dec (X := guestCtx) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))
    refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
    refine Inv.costP_callD (htab_grow_cost_fast (σ := σ)) ?_
    intro t _ ⟨ht, _⟩ vs1 hvs1 _
    subst t
    have hT2 : (setVarHOLFinite (nm "next") vnext (setVarHOLFinite (nm "f") vf s0)).locals.lookup (nm "t") =
        some (.val (.word T)) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT0)
    rw [evs_cons (by rw [ev_lv]; exact hT2) evs_nil] at hvs1; cases hvs1
    exact ⟨T, P0, rfl, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩

abbrev bNewLeafFast : Nat := 1 + bNewNodeFast + ((1 + tinyCopy 60 + 0) + 0)

/-- Precondition for `htab_new_leaf` (adds `klen ≤ 60` + `TableWF` so `NNPost` holds on return). -/
def NewLeafPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ T K V P0 : BitVec 64, vs = [.val (.word T), .val (.word K), .val (.word V)] ∧
    TableWF s T ∧ (hdr s.memory T 0).toNat ≤ 60 ∧
    s.globals.lookup hpN = some (.val (.word P0)) ∧
    MemSafe.heapBase ≤ P0.toNat ∧ P0.toNat ≤ MemSafe.heapEnd ∧ P0.toNat % 8 = 0 ∧
    (∀ a, TableRegion s.memory T a → ¬ (P0.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)) ∧
    (∀ a, TableRegion s.memory T a → a.toNat < scratchEnd)

private theorem nnPre_of_newLeaf {s : State σ} {T P0 : BitVec 64} (hwf : TableWF s T)
    (hP0hi : P0.toNat ≤ MemSafe.heapEnd) (hP08 : P0.toNat % 8 = 0)
    (hdisj : ∀ a, TableRegion s.memory T a → ¬ (P0.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)) :
    ∃ fl, NNPre s.memory T fl P0 := by
  obtain ⟨hsep, L, hsh, hex⟩ := hwf
  obtain ⟨fl, hch, _, hflr, _⟩ := hex.free
  exact ⟨fl, ⟨hsep, hex.bnd.1, hex.bnd.2.1, hex.bnd.2.2, hex.nx_pos, hex.nx_le, hch,
    fun x hx => ⟨(hflr x hx).1, (hflr x hx).2.1⟩, hP0hi, hP08, hdisj⟩⟩

private theorem nlTail_cost : Cost σ guestCtx nlTail 0 := by
  unfold nlTail
  exact cost_dec (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
    (cost_dec (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
      (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))))))

theorem htab_new_leaf_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_new_leaf") NewLeafPre bNewLeafFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', V', rfl, -, -, -, hT', -, -⟩ :=
    Spec.lookupCode_three code_new_leaf (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, V, P0, hvs, hwf, hkl, hP0, hP0lo, hP0hi, hP08, hdisj, _⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  obtain ⟨fl, hnnPre⟩ := nnPre_of_newLeaf hwf hP0hi hP08 hdisj
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) nlBody bNewLeafFast from H s0 hs0 rfl hg0
  unfold nlBody bNewLeafFast
  refine Band.costP_decCall (htab_new_node_cost_fast (σ := σ)) ?_ (funSpec_new_node guestCtx_code) ?_
  · intro t _ ht vs1 hvs1 _
    subst t
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    exact ⟨T, P0, rfl, hnnPre.sep, hnnPre.s20, hnnPre.c1, hnnPre.c32, hP0, hP0lo, hP0hi, hP08, hdisj⟩
  · intro t _ ht vs1 hvs1 cal1 v1 st1 hRet1 _ _
    subst t
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    obtain ⟨n1, H1, rfl, _, hpost1, _⟩ := hRet1 T P0 fl rfl hnnPre hP0 v1 rfl
    have hkl1 : hdr st1.memory T 0 = hdr s0.memory T 0 := hpost1.keep.h0
    set u1 := setVarHOLFinite (nm "n") (.val (.word n1)) { st1 with locals := s0.locals }
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
    refine Inv.costP_dec fun s2 _ hs2 vkl hvkl _ => ?_
    subst s2
    have hvkl_e : vkl = .val (.word (hdr s0.memory T 0)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvkl
      rw [ev_add2 (by rw [ev_lv]; exact hu1_T) (ev_cw _ 0)] at hw; cases hw
      change ValueHOL.val (st1.memory _) = _; rw [mem_word st1.memory]
      show ValueHOL.val (HolWordLab.word (hdr st1.memory T 0)) = ValueHOL.val (HolWordLab.word (hdr s0.memory T 0))
      rw [← hkl1]
    subst hvkl_e
    refine Inv.costP_dec fun s3 _ hs3 vstr _ _ => ?_
    subst s3
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost nlTail_cost)
    refine Inv.costP_callD (memcpy_tiny (M := 60) (by decide) guestCtx_code) ?_
    rintro u _ rfl vs2 hvs2 _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    have hkl_lk : (setVarHOLFinite (nm "stride") vstr (setVarHOLFinite (nm "klen")
        (.val (.word (hdr s0.memory T 0))) u1)).locals.lookup (nm "klen") = some (.val (.word (hdr s0.memory T 0))) :=
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    rw [ev_lv, hkl_lk] at ha3; cases ha3
    exact ⟨hdr s0.memory T 0, rfl, hkl⟩

/-- `htab_new_leaf` preserves `GrowPre` on return (without needing `key` disjoint from free heap!). -/
private theorem funSpec_new_leaf_grow :
    FunSpec σ guestCtx (nm "htab_new_leaf") (fun vs s r u =>
      NewLeafPre vs s → ∀ v, r = .returned v →
      ∃ T : BitVec 64, vs.head? = some (.val (.word T)) ∧ GrowPre [.val (.word T)] u) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl s0 hs0 hloc r hr ⟨T, K, V, P0, hvs, hwf, hkl, hP0, hP0lo, hP0hi, hP08, hdisj, hltScr⟩ v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', V', rfl, -, -, -, hT', hK', hV'⟩ :=
    Spec.lookupCode_three code_new_leaf (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hV0 : s0.locals.lookup (nm "value") = some (.val (.word V)) := by rw [hloc]; exact hV'
  obtain ⟨fl, hnnPre⟩ := nnPre_of_newLeaf hwf hP0hi hP08 hdisj
  have H : Hoare σ guestCtx (fun s => s0 = s) nlBody (fun r u =>
      ∀ v', r = some (.returned v') → GrowPre [.val (.word T)] u) := by
    unfold nlBody
    refine Mpt.Leaves.hoare_decCallL (funSpec_new_node guestCtx_code) (fun _ _ _ h v' hv' => h v' hv') ?_
    intro t _ ht vs1 hvs1 cal1 v1 st1 hRet1 _ _
    subst t
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    obtain ⟨n1, H1, rfl, hH1g, hpost1, _⟩ := hRet1 T P0 fl rfl hnnPre hP0 v1 rfl
    have hdisj1 : ∀ a, TableRegion st1.memory T a → ¬ (H1.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd) := by
      intro a ha ⟨h1, h2⟩
      rcases hpost1.region a ha with hr | ⟨_, hlt⟩
      · exact hdisj a hr ⟨le_trans hpost1.hle h1, h2⟩
      · omega
    have hkl1 : hdr st1.memory T 0 = hdr s0.memory T 0 := hpost1.keep.h0
    have hstr1 : hdr st1.memory T 8 = hdr s0.memory T 8 := hpost1.keep.h8
    set u1 := setVarHOLFinite (nm "n") (.val (.word n1)) { st1 with locals := s0.locals }
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
    have hu1_n : u1.locals.lookup (nm "n") = some (.val (.word n1)) := lk_set_self _ _ _
    have hu1_V : u1.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hV0
    refine hoare_dec fun s2 _ hs2 vkl hvkl _ => ?_
    subst s2
    have hvkl_e : vkl = .val (.word (hdr st1.memory T 0)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvkl
      rw [ev_add2 (by rw [ev_lv]; exact hu1_T) (ev_cw _ 0)] at hw; cases hw
      change ValueHOL.val (st1.memory _) = _; rw [mem_word st1.memory]; rfl
    subst hvkl_e
    refine hoare_dec fun s3 _ hs3 vstr hvstr _ => ?_
    subst s3
    have hT3 : (setVarHOLFinite (nm "klen") (.val (.word (hdr st1.memory T 0))) u1).locals.lookup (nm "t") =
        some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu1_T
    have hvstr_e : vstr = .val (.word (hdr st1.memory T 8)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvstr
      rw [ev_add2 (by rw [ev_lv]; exact hT3) (ev_cw _ 8)] at hw; cases hw
      change ValueHOL.val (st1.memory _) = _; rw [mem_word st1.memory]; rfl
    subst hvstr_e
    set u3 := setVarHOLFinite (nm "stride") (.val (.word (hdr st1.memory T 8)))
      (setVarHOLFinite (nm "klen") (.val (.word (hdr st1.memory T 0))) u1)
    refine hoare_seq (R := fun r t => r = none ∧
        t.locals = u3.locals ∧ t.globals.lookup hpN = some (.val (.word H1)) ∧
        (∀ j < 88, j % 8 = 0 → hdr t.memory T j = hdr st1.memory T j)) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callD (MemSafe.Helpers.foot_memcpy guestCtx_code hF.hal) ?_
      rintro u _ rfl vs2 hvs2 cal2 v2 st2 hfoot _
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have hu3_T : u3.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT3
      have hu3_n : u3.locals.lookup (nm "n") = some (.val (.word n1)) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu1_n)
      have hu3_kl : u3.locals.lookup (nm "klen") = some (.val (.word (hdr st1.memory T 0))) :=
        (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
      have hu3_str : u3.locals.lookup (nm "stride") = some (.val (.word (hdr st1.memory T 8))) := lk_set_self _ _ _
      rw [ev_lv, hu3_kl] at ha3; cases ha3
      obtain ⟨x1, y1, hx1, hy1, hxy1⟩ := ev_add2_inv ha1
      obtain ⟨w32, hw32, _, hx1_eq⟩ := ev_load_one hx1
      rw [ev_add2 (by rw [ev_lv]; exact hu3_T) (ev_cw u3 32)] at hw32; cases hw32
      have hm32 : u3.memory (T + BitVec.ofNat 64 32) = .word (hdr st1.memory T 32) := by
        change st1.memory _ = _; rw [mem_word st1.memory]; rfl
      rw [hm32] at hx1_eq; cases hx1_eq
      rw [ev_mul2 (by rw [ev_lv]; exact hu3_n) (by rw [ev_lv]; exact hu3_str)] at hy1; cases hy1
      subst hxy1
      have hsep1 := hpost1.sep
      have hS8 : (hdr st1.memory T 8).toNat % 8 = 0 := hsep1.2.2.2.2.1
      have hklS : (hdr st1.memory T 0).toNat ≤ (hdr st1.memory T 8).toNat := hsep1.2.2.2.2.2.1
      have hK64 : (hdr st1.memory T 32).toNat + (hdr st1.memory T 8).toNat * (CAP st1.memory T + 1) ≤ 2 ^ 64 :=
        hsep1.2.2.2.2.2.2.2.2.2.1
      have hDisjTK : Disj T.toNat 88 (hdr st1.memory T 32).toNat ((hdr st1.memory T 8).toNat * (CAP st1.memory T + 1)) :=
        hsep1.2.2.2.2.2.2.2.2.2.2.2.2.1
      have hmul_lt : n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 0).toNat ≤
          (hdr st1.memory T 8).toNat * (CAP st1.memory T + 1) := by
        have hnc := hpost1.nc
        have : n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 8).toNat =
            (hdr st1.memory T 8).toNat * (n1.toNat + 1) := by ring
        have : (hdr st1.memory T 8).toNat * (n1.toNat + 1) ≤ (hdr st1.memory T 8).toNat * (CAP st1.memory T + 1) :=
          Nat.mul_le_mul_left _ (by omega)
        omega
      have hltScr1 : ∀ a, TableRegion st1.memory T a → a.toNat < scratchEnd := by
        intro a ha
        rcases hpost1.region a ha with hr | ⟨_, hlt⟩
        · exact hltScr a hr
        · have : H1.toNat ≤ MemSafe.heapEnd := hpost1.hend
          have : MemSafe.heapEnd ≤ scratchEnd := by decide
          omega
      have hbufPre : MemSafe.Helpers.BufPre 0 2
          [.val (.word (hdr st1.memory T 32 + n1 * hdr st1.memory T 8)), a2, .val (.word (hdr st1.memory T 0))] := by
        refine ⟨hdr st1.memory T 32 + n1 * hdr st1.memory T 8, hdr st1.memory T 0, rfl, rfl, ?_⟩
        by_cases hkl0 : (hdr st1.memory T 0).toNat = 0
        · exact Or.inl hkl0
        · right
          have hdst_tn : (hdr st1.memory T 32 + n1 * hdr st1.memory T 8).toNat =
              (hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat := by
            have hm1 : (n1 * hdr st1.memory T 8).toNat = n1.toNat * (hdr st1.memory T 8).toNat := by
              rw [BitVec.toNat_mul, Nat.mod_eq_of_lt (by omega)]
            rw [BitVec.toNat_add, hm1, Nat.mod_eq_of_lt (by omega)]
          let last : BitVec 64 := BitVec.ofNat 64
            ((hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 0).toNat - 1)
          have hlast_tn : last.toNat =
              (hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 0).toNat - 1 := by
            simp only [last, BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
          have hlast_reg : TableRegion st1.memory T last :=
            Or.inr (Or.inr (Or.inr (by unfold InR; omega)))
          have hlast_lt := hltScr1 last hlast_reg
          omega
      obtain ⟨hg2, hmod2⟩ := hfoot (by simp [Good]) hbufPre
      refine ⟨rfl, rfl, by rw [hg2]; exact hH1g, fun j hj hj8 => ?_⟩
      have hT64 := hsep1.2.2.2.2.2.2.1
      have hj_tn : (T + BitVec.ofNat 64 j).toNat = T.toNat + j := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := j) (by omega), Nat.mod_eq_of_lt (by omega)]
      have hmem_eq : st2.memory (T + BitVec.ofNat 64 j) = u3.memory (T + BitVec.ofNat 64 j) := by
        apply hmod2
        rintro ⟨D', N', hD', hN', _, hlo, hhi⟩
        simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
          Option.some.injEq] at hD' hN'
        subst hD' hN'
        have hT8 := hsep1.1; have hK8 := hsep1.2.2.2.1
        by_cases hkl0 : (hdr st1.memory T 0).toNat = 0
        · have hdst8 : (hdr st1.memory T 32 + n1 * hdr st1.memory T 8).toNat % 8 = 0 := by
            rw [BitVec.toNat_add, BitVec.toNat_mul]
            have h1 : (n1.toNat * (hdr st1.memory T 8).toNat) % 8 = 0 := by
              rw [Nat.mul_mod, hS8, Nat.mul_zero, Nat.zero_mod]
            have h2 : (n1.toNat * (hdr st1.memory T 8).toNat % 2 ^ 64) % 8 = 0 := by omega
            omega
          omega
        · have hdst_tn : (hdr st1.memory T 32 + n1 * hdr st1.memory T 8).toNat =
              (hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat := by
            have hm1 : (n1 * hdr st1.memory T 8).toNat = n1.toNat * (hdr st1.memory T 8).toNat := by
              rw [BitVec.toNat_mul, Nat.mod_eq_of_lt (by omega)]
            rw [BitVec.toNat_add, hm1, Nat.mod_eq_of_lt (by omega)]
          unfold Disj at hDisjTK
          omega
      unfold hdr rd; rw [hmem_eq]; rfl
    · intro u hu hpre htru v' hv'
      obtain ⟨_, hloc3, hg3, hhdr3⟩ := hpre
      have hT_u : DLk u "t" T := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans hT3
      have hn_u : DLk u "n" n1 := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu1_n)
      have hV_u : DLk u "value" V := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu1_V)
      have hkl_u : DLk u "klen" (hdr st1.memory T 0) := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
      have htail := nlTail_hoare u hT_u hn_u hV_u hkl_u u hu rfl htru v' hv'
      obtain ⟨_, hm_end, hg_end, _, _⟩ := htail
      -- `nlMem` writes only nodes[n1] (fields 0,8,16,24), order[pos], and T+24: all disjoint from T+0,8,32,40,48,80!
      have hsep_u : Sep u.memory T := sep_congr (hhdr3 0 (by decide) (by decide)) (hhdr3 8 (by decide) (by decide))
        (hhdr3 32 (by decide) (by decide)) (hhdr3 40 (by decide) (by decide)) (hhdr3 48 (by decide) (by decide))
        (hhdr3 80 (by decide) (by decide)) hpost1.sep
      have hl_u := lay_of_sep hsep_u
      have hnc_u : n1.toNat ≤ CAP u.memory T := by
        unfold CAP; rw [hhdr3 80 (by decide) (by decide)]; exact hpost1.nc
      have hhdr_m2 : ∀ j < 88, hdr (nlM2 u.memory T n1 V) T j = hdr u.memory T j := fun j hj => by
        unfold nlM2 hdr
        have h8 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 8 := hdrNaNe hl_u hnc_u (o := 8) (by decide) hj
        have h0 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 0 := hdrNaNe hl_u hnc_u (o := 0) (by decide) hj
        rw [rd_upd_ne h8, rd_upd_ne h0]
      have hhdr_m4 : ∀ j < 88, hdr (nlM4 u.memory T n1 V (hdr st1.memory T 0)) T j = hdr u.memory T j := fun j hj => by
        unfold nlM4 hdr
        have h24 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 24 := hdrNaNe hl_u hnc_u (o := 24) (by decide) hj
        have h16 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 16 := hdrNaNe hl_u hnc_u (o := 16) (by decide) hj
        rw [rd_upd_ne h24, rd_upd_ne h16]
        exact hhdr_m2 j hj
      have hhdr_m5 : ∀ j < 88, hdr (nlM5 u.memory T n1 V (hdr st1.memory T 0)) T j = hdr u.memory T j := fun j hj => by
        unfold nlM5 hdr
        have h48 : rd (nlM4 u.memory T n1 V (rd st1.memory (T + 0#64))) (T + 48#64) = hdr u.memory T 48 := hhdr_m4 48 (by decide)
        rw [h48]
        have hcnt_le : (nlPos u.memory T n1 V).toNat ≤ CAP u.memory T := by
          unfold nlPos
          have : rd (nlM2 u.memory T n1 V) (T + 24#64) = hdr u.memory T 24 := hhdr_m2 24 (by decide)
          rw [this, hhdr3 24 (by decide) (by decide)]
          have hcnt1 : CNT st1.memory T = CNT s0.memory T := by unfold CNT; rw [hpost1.keep.h24]; rfl
          have hcnt0 : CNT s0.memory T ≤ CAP s0.memory T := hwf.2.choose_spec.1.cnt_le
          have hcap1' : CAP s0.memory T ≤ CAP st1.memory T := hpost1.cap
          unfold CAP CNT at *; rw [hhdr3 80 (by decide) (by decide)]; omega
        have hoa : T + BitVec.ofNat 64 j ≠ hdr u.memory T 48 + nlPos u.memory T n1 V * 8#64 :=
          (oaHdrNe hl_u hcnt_le hj).symm
        rw [rd_upd_ne hoa]
        exact hhdr_m4 j hj
      have hhdr_end : ∀ j < 88, j % 8 = 0 → j ≠ 24 → hdr (evaluateHOLFiniteState u nlTail).2.memory T j = hdr st1.memory T j := by
        intro j hj hj8 hne24
        rw [hm_end]; unfold nlMem hdr
        rw [rd_upd_ne (hdrNe hl_u hj (by decide) hne24)]
        exact (hhdr_m5 j hj).trans (hhdr3 j hj hj8)
      have hsep_end : Sep (evaluateHOLFiniteState u nlTail).2.memory T :=
        sep_congr (hhdr_end 0 (by decide) (by decide) (by decide)) (hhdr_end 8 (by decide) (by decide) (by decide))
          (hhdr_end 32 (by decide) (by decide) (by decide)) (hhdr_end 40 (by decide) (by decide) (by decide))
          (hhdr_end 48 (by decide) (by decide) (by decide)) (hhdr_end 80 (by decide) (by decide) (by decide)) hpost1.sep
      have hreg_end : TableRegion (evaluateHOLFiniteState u nlTail).2.memory T = TableRegion st1.memory T :=
        tableRegion_congr (hhdr_end 8 (by decide) (by decide) (by decide)) (hhdr_end 32 (by decide) (by decide) (by decide))
          (hhdr_end 40 (by decide) (by decide) (by decide)) (hhdr_end 48 (by decide) (by decide) (by decide))
          (hhdr_end 80 (by decide) (by decide) (by decide))
      exact ⟨T, H1, rfl, hsep_end, by rw [hhdr_end 8 (by decide) (by decide) (by decide), hstr1]; exact hnnPre.s20,
        by unfold CAP; rw [hhdr_end 80 (by decide) (by decide) (by decide)]; exact le_trans hnnPre.c1 hpost1.cap,
        by unfold CAP; rw [hhdr_end 80 (by decide) (by decide) (by decide)]; exact hpost1.c32,
        by rw [hg_end]; exact hg3, le_trans hP0lo hpost1.hle, hpost1.hend, hpost1.h8,
        fun a ha => hdisj1 a (hreg_end ▸ ha)⟩
  have htr : Tracked (evaluateHOLFiniteState s0 nlBody).1 := by rw [hr, hv]; simp [Tracked]
  have := H s0 hs0 rfl htr v (by rw [hr, hv])
  exact ⟨T, rfl, this⟩

abbrev bNewInternalFast : Nat := 1 + bNewNodeFast + 0

theorem htab_new_internal_cost_fast :
    Inv.CalleeCostP σ guestCtx (nm "htab_new_internal") GrowPre bNewInternalFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', B', rfl, -, -, hT', -⟩ := lookupCode_two code_new_internal (by decide) hl
  intro s0 hs0 ⟨hloc, T, P0, hvs, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩ hg0
  simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs
  subst hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) niBody bNewInternalFast from H s0 hs0 rfl hg0
  unfold niBody bNewInternalFast
  refine Band.costP_decCall (htab_new_node_cost_fast (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro _ _ rfl vs1 hvs1 _
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    exact ⟨T, P0, rfl, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_dec (X := guestCtx) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
      (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
        (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
          (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))))

/-! ## 6. `htab_set` under `NewLeafPre` (`31.46M` ticks vs `180.39B`, **5,734× drop**!) -/

private theorem setLoopBody_cost : Cost σ guestCtx setLoopBody 0 :=
  cost_dec (cost_seq (cost_ite cost_break cost_skip)
    (cost_seq (cost_assign _ _ _) (cost_ite (cost_assign _ _ _) (cost_assign _ _ _))))

private theorem setLoopBody_step {m0 : Mem} {T d : BitVec 64} {s : State σ} {n : BitVec 64}
    (hm : s.memory = m0)
    (hnds : s.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))))
    (hd : s.locals.lookup (nm "d") = some (.val (.word d)))
    (hn : s.locals.lookup (nm "n") = some (.val (.word n)))
    (hr : (evaluateHOLFiniteState s setLoopBody).1 = none ∨
          (evaluateHOLFiniteState s setLoopBody).1 = some .continue) :
    let u := (evaluateHOLFiniteState s setLoopBody).2
    u.memory = m0 ∧
    u.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) ∧
    u.locals.lookup (nm "d") = some (.val (.word d)) ∧
    (KIND m0 T n).toNat < d.toNat ∧
    (u.locals.lookup (nm "n") = some (.val (.word (LEFT m0 T n))) ∨
     u.locals.lookup (nm "n") = some (.val (.word (RIGHT m0 T n)))) := by
  have hmw : (evaluateHOLFiniteState s setLoopBody).2.memory = s.memory :=
    mw_preserved (S := []) (fun _ hc => by simp at hc) setLoopBody s (by decide_cbv) rfl
  have hkn : Keeps σ (nm "nodes") setLoopBody := keepsB_sound _ _ (by decide_cbv)
  have hkd : Keeps σ (nm "d") setLoopBody := keepsB_sound _ _ (by decide_cbv)
  have hu_mem : (evaluateHOLFiniteState s setLoopBody).2.memory = m0 := hmw.trans hm
  have hu_nds : (evaluateHOLFiniteState s setLoopBody).2.locals.lookup (nm "nodes") =
      some (.val (.word (hdr m0 T 40))) :=
    (hkn s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hnds
  have hu_d : (evaluateHOLFiniteState s setLoopBody).2.locals.lookup (nm "d") = some (.val (.word d)) :=
    (hkd s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hd
  refine ⟨hu_mem, hu_nds, hu_d, ?_⟩
  unfold setLoopBody at hr ⊢
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "b") _ _ _)] at hr ⊢
  dsimp only at hr ⊢
  classical
  cases hbv : evalHOLExact s.toExact (.load .one (nA "n" 24)) with
  | none => simp only [hbv] at hr; cases hr <;> simp_all
  | some vb =>
      simp only [hbv] at hr ⊢
      obtain ⟨w24, hw24, _, rfl⟩ := ev_load_one hbv
      have hna24 : ev s (nA "n" 24) = some (.val (.word (na (hdr m0 T 40) n 24))) := by
        unfold nA na
        simpa [BitVec.add_assoc] using
          ev_add3 (by rw [ev_lv]; exact hnds) (ev_mul2 (by rw [ev_lv]; exact hn) (ev_cw s 32)) (ev_cw s 24)
      rw [hna24] at hw24; cases hw24
      have hkind : s.memory (na (hdr m0 T 40) n 24) = .word (KIND m0 T n) := by
        rw [hm]; exact mem_word m0 _
      rw [hkind] at hr ⊢
      simp only [shapeEqHOL, shapeOfHOLExact, ↓reduceIte] at hr ⊢
      set s1 := setVarHOLFinite (nm "b") (.val (.word (KIND m0 T n))) s with hs1
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq _ _)] at hr ⊢
      dsimp only at hr ⊢
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite _ .break .skip)] at hr ⊢
      dsimp only at hr ⊢
      have hcmp_ev : evalHOLExact s1.toExact (.cmp .notLower (lv (nm "b")) (lv (nm "d"))) =
          some (.val (.word (if wordCmpHOL .notLower (KIND m0 T n) d then 1 else 0))) := by
        have hb1 : s1.locals.lookup (nm "b") = some (.val (.word (KIND m0 T n))) := lk_set_self _ _ _
        have hd1 : s1.locals.lookup (nm "d") = some (.val (.word d)) := (lk_set_ne _ _ (by decide)).trans hd
        exact ev_cmp (by rw [ev_lv]; exact hb1) (by rw [ev_lv]; exact hd1)
      rw [hcmp_ev] at hr ⊢
      by_cases hge : d.toNat ≤ (KIND m0 T n).toNat
      · have hnl : wordCmpHOL .notLower (KIND m0 T n) d = true := by
          simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def]; omega
        simp only [hnl, ↓reduceIte, show (1 : BitVec 64) ≠ 0 by decide, evaluateHOLFiniteState_break] at hr
        rcases hr with h | h <;> cases h
      · have hlt : (KIND m0 T n).toNat < d.toNat := by omega
        have hnl : wordCmpHOL .notLower (KIND m0 T n) d = false := by
          simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def]; exact hlt
        simp only [hnl, Bool.false_eq_true, ↓reduceIte, evaluateHOLFiniteState_skip] at hr ⊢
        refine ⟨hlt, ?_⟩
        rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.assign .local (nm "p") (lv (nm "n"))) _)] at hr ⊢
        dsimp only at hr ⊢
        have hn1 : s1.locals.lookup (nm "n") = some (.val (.word n)) := (lk_set_ne _ _ (by decide)).trans hn
        rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.assign .local (nm "p") (lv (nm "n")))] at hr ⊢
        dsimp only at hr ⊢
        have hev_n : evalHOLExact s1.toExact (lv (nm "n")) = some (.val (.word n)) := by rw [← ev]; rw [ev_lv]; exact hn1
        rw [hev_n] at hr ⊢
        cases hvp : s1.isValidValueHOLFinite .local (nm "p") (.val (.word n)) with
        | false =>
            simp only [hvp, Bool.false_eq_true, ↓reduceIte] at hr; rcases hr with h | h <;> cases h
        | true =>
            simp only [hvp, ↓reduceIte, setKvarHOLFinite] at hr ⊢
            set s2 := setVarHOLFinite (nm "p") (.val (.word n)) s1 with hs2
            have hnds2 : s2.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) :=
              (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hnds)
            have hn2 : s2.locals.lookup (nm "n") = some (.val (.word n)) :=
              (lk_set_ne _ _ (by decide)).trans hn1
            have hdrop : ∀ (u : State σ) (w : BitVec 64),
                u.locals.lookup (nm "n") = some (.val (.word w)) →
                (u.locals.resVarEq (nm "b", s.locals.lookup (nm "b"))).lookup (nm "n") =
                  some (.val (.word w)) := fun _ _ hu => (lookup_restore (by decide)).trans hu
            rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.ite (bitZ "b") _ _)] at hr ⊢
            dsimp only at hr ⊢
            cases hbz : evalHOLExact s2.toExact (bitZ "b") with
            | none => simp only [hbz] at hr; rcases hr with h | h <;> cases h
            | some vb0 =>
                cases vb0 with
                | val wl0 =>
                    cases wl0 with
                    | word w0 =>
                        simp only [hbz] at hr ⊢
                        by_cases hw0 : w0 = 0
                        · subst hw0
                          simp only [↓reduceIte] at hr ⊢
                          rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.assign .local (nm "n") (.load .one (nA "n" 16)))] at hr ⊢
                          dsimp only at hr ⊢
                          cases hl16 : evalHOLExact s2.toExact (.load .one (nA "n" 16)) with
                          | none => simp only [hl16] at hr; rcases hr with h | h <;> cases h
                          | some v16 =>
                              simp only [hl16] at hr ⊢
                              obtain ⟨w16, hw16, _, rfl⟩ := ev_load_one hl16
                              have hna16 : ev s2 (nA "n" 16) = some (.val (.word (na (hdr m0 T 40) n 16))) := by
                                unfold nA na
                                simpa [BitVec.add_assoc] using
                                  ev_add3 (by rw [ev_lv]; exact hnds2) (ev_mul2 (by rw [ev_lv]; exact hn2) (ev_cw s2 32)) (ev_cw s2 16)
                              rw [hna16] at hw16; cases hw16
                              have hright : s2.memory (na (hdr m0 T 40) n 16) = .word (RIGHT m0 T n) := by
                                change s.memory _ = _; rw [hm]; exact mem_word m0 _
                              rw [hright] at hr ⊢
                              simp only [isValidValueHOLFinite, lookupKvarHOLFinite, hn2, shapeOfHOLExact, shapeEqHOL, ↓reduceIte,
                                setKvarHOLFinite] at hr ⊢
                              exact Or.inr (hdrop _ _ (lk_set_self _ _ _))
                        · simp only [hw0, ↓reduceIte] at hr ⊢
                          rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.assign .local (nm "n") (.load .one (nA "n" 8)))] at hr ⊢
                          dsimp only at hr ⊢
                          cases hl8 : evalHOLExact s2.toExact (.load .one (nA "n" 8)) with
                          | none => simp only [hl8] at hr; rcases hr with h | h <;> cases h
                          | some v8 =>
                              simp only [hl8] at hr ⊢
                              obtain ⟨w8, hw8, _, rfl⟩ := ev_load_one hl8
                              have hna8 : ev s2 (nA "n" 8) = some (.val (.word (na (hdr m0 T 40) n 8))) := by
                                unfold nA na
                                simpa [BitVec.add_assoc] using
                                  ev_add3 (by rw [ev_lv]; exact hnds2) (ev_mul2 (by rw [ev_lv]; exact hn2) (ev_cw s2 32)) (ev_cw s2 8)
                              rw [hna8] at hw8; cases hw8
                              have hleft : s2.memory (na (hdr m0 T 40) n 8) = .word (LEFT m0 T n) := by
                                change s.memory _ = _; rw [hm]; exact mem_word m0 _
                              rw [hleft] at hr ⊢
                              simp only [isValidValueHOLFinite, lookupKvarHOLFinite, hn2, shapeOfHOLExact, shapeEqHOL, ↓reduceIte,
                                setKvarHOLFinite] at hr ⊢
                              exact Or.inl (hdrop _ _ (lk_set_self _ _ _))
                | rStruct _ => simp only [hbz] at hr; rcases hr with h | h <;> cases h
                | nStruct _ => simp only [hbz] at hr; rcases hr with h | h <;> cases h

private theorem setStores_cost : Cost σ guestCtx setStores 0 := by
  unfold setStores
  exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_ite (cost_seq (cost_store _ _) (cost_store _ _)) (cost_seq (cost_store _ _) (cost_store _ _)))
      (cost_seq (cost_ite (cost_store _ _) (cost_ite (cost_store _ _) (cost_store _ _))) (cost_return _)))))

abbrev bSetFast : Nat :=
  1 + bFindFast + max (1 + bNewLeafFast + 0)
    (1 + tinyCopy 60 + max 0 (1 + bFdFast + (bFindFast + (1 + bNewLeafFast + (1 + bNewInternalFast + 0)))))

theorem htab_set_cost_fast : Inv.CalleeCostP σ guestCtx (nm "htab_set") NewLeafPre bSetFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', V', rfl, -, -, -, hT', hK', hV'⟩ :=
    Spec.lookupCode_three code_htab_set (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, V, P0, hvs, hwf, hkl, hP0, hP0lo, hP0hi, hP08, hdisj, hltScr⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hK0 : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hK'
  have hV0 : s0.locals.lookup (nm "value") = some (.val (.word V)) := by rw [hloc]; exact hV'
  obtain ⟨hsep, L, hshape, hex⟩ := id hwf
  set m0 := s0.memory
  have hKB_le : (KB m0 T).toNat ≤ 480 := by
    unfold KB
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := 8) (by decide),
      Nat.mod_eq_of_lt (by omega)]
    omega
  suffices H : Inv.CostP σ guestCtx (fun s => s0 = s) setBody bSetFast from H s0 hs0 rfl hg0
  unfold setBody bSetFast
  refine Inv.costP_dec fun s1 _ hs1 vk hvk _ => ?_
  subst s1
  have hvk_e : vk = .val (.word (hdr m0 T 0)) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvk
    rw [ev_add2 (by rw [ev_lv]; exact hT0) (ev_cw s0 0)] at hw; cases hw
    change ValueHOL.val (m0 _) = _; rw [mem_word m0]; rfl
  subst hvk_e
  refine Inv.costP_dec fun s2 _ hs2 vstr hvstr _ => ?_
  subst s2
  set u0 := setVarHOLFinite (nm "stride") vstr (setVarHOLFinite (nm "klen") (.val (.word (hdr m0 T 0))) s0)
  have hu0_T : u0.locals.lookup (nm "t") = some (.val (.word T)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT0)
  have hu0_K : u0.locals.lookup (nm "key") = some (.val (.word K)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hK0)
  have hu0_V : u0.locals.lookup (nm "value") = some (.val (.word V)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hV0)
  have hu0_kl : u0.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  -- Step 1: `leaf := htab_find_leaf(t, key)`
  refine Band.costP_decCall (find_leaf_cost_fast (σ := σ)) ?_
    ((funSpec_find_leaf_mw guestCtx_code).and ((funSpec_find_gw guestCtx_code).and
      ((Frames.funSpec_dom _).and (funSpec_be _)))) ?_
  · rintro t _ rfl vs1 hvs1 cal1
    rw [evs_cons (by rw [ev_lv]; exact hu0_T) (evs_cons (by rw [ev_lv]; exact hu0_K) evs_nil)] at hvs1
    cases hvs1
    exact ⟨T, K, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite u0 cal1) T rfl rfl rfl hwf, hkl⟩
  · rintro _ _ rfl vs1 _ cal1 v1 st1 ⟨hm1, hgw1, hd1, hbe1⟩ _ _
    set u1 := setVarHOLFinite (nm "leaf") v1 { st1 with locals := u0.locals }
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu0_T
    have hu1_K : u1.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu0_K
    have hu1_V : u1.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu0_V
    have hu1_kl : u1.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) := (lk_set_ne _ _ (by decide)).trans hu0_kl
    refine Inv.costP_dec fun s3 _ hs3 vkeys _ _ => ?_
    subst hs3
    set u2 := setVarHOLFinite (nm "keys") vkeys u1
    have hu2_T : u2.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu1_T
    have hu2_K : u2.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu1_K
    have hu2_V : u2.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu1_V
    have hu2_kl : u2.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) := (lk_set_ne _ _ (by decide)).trans hu1_kl
    have hu2_m : u2.memory = m0 := hm1
    have hu2_hp : u2.globals.lookup hpN = some (.val (.word P0)) := (hgw1 hpN).trans hP0
    have hu2_wf : TableWF u2 T := tableWF_memOnly s0 u2 T hm1 hd1.1 hbe1 hwf
    -- Step 2: `if leaf == 0 { setA }; setB`
    refine costP_seq_iteRet ?_ ?_ ?_
    · -- `setA`: `nl := htab_new_leaf(t, key, value); st t+56, nl; return 0`
      unfold setA
      refine Band.costP_decCall (htab_new_leaf_cost_fast (σ := σ)) ?_ (funSpec_true _)
        (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _)))
      rintro u _ ⟨rfl, _⟩ vs2 hvs2 cal2
      rw [evs_cons (by rw [ev_lv]; exact hu2_T) (evs_cons (by rw [ev_lv]; exact hu2_K)
        (evs_cons (by rw [ev_lv]; exact hu2_V) evs_nil))] at hvs2; cases hvs2
      exact ⟨T, K, V, P0, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite u2 cal2) T hm1 hd1.1 hbe1 hwf,
        by change (hdr st1.memory T 0).toNat ≤ _; rw [hm1]; exact hkl,
        hu2_hp, hP0lo, hP0hi, hP08,
        fun a ha => hdisj a (by change TableRegion st1.memory T a at ha; rw [hm1] at ha; exact ha),
        fun a ha => hltScr a (by change TableRegion st1.memory T a at ha; rw [hm1] at ha; exact ha)⟩
    · unfold setA; exact hoare_decCall_ret (hoare_seq_ret hoare_ret_ne)
    · -- `setB`: `eq := memeq(..., klen); if eq != 0 { ... return 0 }; setC`
      unfold setB
      refine Band.costP_decCall (memeq_tiny (M := 60) (by decide)) ?_
        ((funSpec_memeq_mw guestCtx_code).and ((funSpec_memeq_gw guestCtx_code).and
          ((Frames.funSpec_dom _).and (funSpec_be _)))) ?_
      · rintro u _ ⟨rfl, _⟩ vs2 hvs2 _
        obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
        obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        rw [ev_lv, hu2_kl] at ha3; cases ha3
        exact ⟨hdr m0 T 0, rfl, hkl⟩
      · rintro u _ ⟨rfl, _⟩ vs2 _ cal2 v2 st2 ⟨hm2, hgw2, hd2, hbe2⟩ _ _
        have hm2' : st2.memory = m0 := hm2.trans hm1
        have hhd2' : st2.memaddrs = s0.memaddrs := hd2.1.trans hd1.1
        have hbe2' : st2.be = s0.be := hbe2.trans hbe1
        have hhp2' : st2.globals.lookup hpN = some (.val (.word P0)) := (hgw2 hpN).trans hu2_hp
        set u3 := setVarHOLFinite (nm "eq") v2 { st2 with locals := u2.locals }
        have hu3_T : u3.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu2_T
        have hu3_K : u3.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu2_K
        have hu3_V : u3.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu2_V
        have hu3_kl : u3.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) := (lk_set_ne _ _ (by decide)).trans hu2_kl
        refine costP_seq_iteRet ?_ ?_ ?_
        · exact Inv.costP_of_cost (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))
        · exact hoare_seq_ret hoare_ret_ne
        · -- `setC`: `d := htab_first_diff(...); nodes := t[40]; p := 0; n := t[56]; while ...; setSplice`
          unfold setC
          refine Band.costP_decCall (first_diff_cost_fast (σ := σ)) ?_
            ((funSpec_first_diff guestCtx_code).and ((funSpec_first_diff_mw guestCtx_code).and
              ((funSpec_first_diff_gw guestCtx_code).and ((Frames.funSpec_dom _).and (funSpec_be _))))) ?_
          · rintro u' _ ⟨rfl, _⟩ vs3 hvs3 _
            obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs3
            obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
            obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
            rw [evs_nil] at hr3; cases hr3
            rw [ev_lv, hu3_K] at ha1; cases ha1
            rw [ev_lv, hu3_kl] at ha3; cases ha3
            obtain ⟨x2, y2, hx2, hy2, hxy2⟩ := ev_add2_inv ha2
            subst hxy2
            exact ⟨K, _, hdr m0 T 0, rfl, hkl⟩
          · rintro u' _ ⟨rfl, _⟩ vs3 hvs3 cal3 v3 st3 ⟨hfd3, hm3, hgw3, hd3, hbe3⟩ _ hsh3
            obtain ⟨dv, rfl⟩ : ∃ dv, v3 = .val (.word dv) := by
              cases v3 with
              | val wl => cases wl with | word dv => exact ⟨dv, rfl⟩
              | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh3
              | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh3
            obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs3
            obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
            obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
            rw [evs_nil] at hr3; cases hr3
            rw [ev_lv, hu3_K] at ha1; cases ha1
            rw [ev_lv, hu3_kl] at ha3; cases ha3
            obtain ⟨x2, y2, hx2, hy2, hxy2⟩ := ev_add2_inv ha2
            subst hxy2
            have hfd_post := hfd3 K (x2 + y2) (hdr m0 T 0) rfl (by omega) dv rfl
            have hdv_le : dv.toNat ≤ (KB m0 T).toNat := by
              have hkb_eq : (KB m0 T).toNat = 8 * (hdr m0 T 0).toNat := by
                unfold KB
                rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := 8) (by decide),
                  Nat.mod_eq_of_lt (by omega)]
                omega
              rw [hkb_eq]
              rcases hfd_post with ⟨hlt, _⟩ | ⟨heq, _⟩ <;> omega
            have hm3' : st3.memory = m0 := hm3.trans hm2'
            have hhd3' : st3.memaddrs = s0.memaddrs := hd3.1.trans hhd2'
            have hbe3' : st3.be = s0.be := hbe3.trans hbe2'
            have hhp3' : st3.globals.lookup hpN = some (.val (.word P0)) := (hgw3 hpN).trans hhp2'
            set u4 := setVarHOLFinite (nm "d") (.val (.word dv)) { st3 with locals := u3.locals }
            have hu4_T : u4.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu3_T
            have hu4_K : u4.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu3_K
            have hu4_V : u4.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu3_V
            have hu4_d : u4.locals.lookup (nm "d") = some (.val (.word dv)) := lk_set_self _ _ _
            refine Inv.costP_dec fun s4 _ hs4 vnds hvnds _ => ?_
            subst hs4
            have hvnds_e : vnds = .val (.word (hdr m0 T 40)) := by
              obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvnds
              rw [ev_add2 (by rw [ev_lv]; exact hu4_T) (ev_cw _ 40)] at hw; cases hw
              change ValueHOL.val (st3.memory _) = _; rw [hm3', mem_word m0]; rfl
            subst hvnds_e
            refine Inv.costP_dec fun s5 _ hs5 vp hvp _ => ?_
            subst hs5
            refine Inv.costP_dec fun s6 _ hs6 vn hvn _ => ?_
            subst hs6
            have hu6_T : (setVarHOLFinite (nm "p") vp (setVarHOLFinite (nm "nodes") (.val (.word (hdr m0 T 40))) u4)).locals.lookup (nm "t") =
                some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_T)
            have hvn_e : vn = .val (.word (hdr m0 T 56)) := by
              obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvn
              rw [ev_add2 (by rw [ev_lv]; exact hu6_T) (ev_cw _ 56)] at hw; cases hw
              change ValueHOL.val (st3.memory _) = _; rw [hm3', mem_word m0]; rfl
            subst hvn_e
            let Iw : State σ → Prop := fun s =>
              s.memory = m0 ∧ s.memaddrs = s0.memaddrs ∧ s.be = s0.be ∧
              s.globals.lookup hpN = some (.val (.word P0)) ∧
              s.locals.lookup (nm "t") = some (.val (.word T)) ∧
              s.locals.lookup (nm "key") = some (.val (.word K)) ∧
              s.locals.lookup (nm "value") = some (.val (.word V)) ∧
              s.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) ∧
              s.locals.lookup (nm "d") = some (.val (.word dv)) ∧
              ∃ n : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word n)) ∧ (n = 0 ∨ L n)
            let μw : State σ → Nat := fun s =>
              match s.locals.lookup (nm "n") with
              | some (.val (.word n)) => (KB m0 T).toNat - (KIND m0 T n).toNat
              | _ => 0
            have hmw_sb : ∀ s : State σ, (evaluateHOLFiniteState s setLoopBody).2.memory = s.memory := fun s =>
              mw_preserved (S := []) (fun _ hc => by simp at hc) setLoopBody s (by decide_cbv) rfl
            have hgw_sb : ∀ s : State σ, (evaluateHOLFiniteState s setLoopBody).2.globals.lookup hpN = s.globals.lookup hpN := fun s =>
              gw_preserved (S := []) (g := hpN) (fun _ hc => by simp at hc) setLoopBody s (by decide_cbv) rfl
            have hkt_sb : Keeps σ (nm "t") setLoopBody := keepsB_sound _ _ (by decide_cbv)
            have hkk_sb : Keeps σ (nm "key") setLoopBody := keepsB_sound _ _ (by decide_cbv)
            have hkv_sb : Keeps σ (nm "value") setLoopBody := keepsB_sound _ _ (by decide_cbv)
            have hIw_step : ∀ s, Iw s → CondTrue s setLoopCond →
                ((evaluateHOLFiniteState s setLoopBody).1 = none ∨ (evaluateHOLFiniteState s setLoopBody).1 = some .continue) →
                Iw (evaluateHOLFiniteState s setLoopBody).2 ∧ μw (evaluateHOLFiniteState s setLoopBody).2 < μw s := by
              intro s ⟨hm, hdm, hbm, hhp, hTt, hKt, hVt, hnds, hd', n, hn, hLn⟩ hc hr
              have hn0 : n ≠ 0 := by
                obtain ⟨w, hw, hw0⟩ := hc
                obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true' hw hw0
                rw [ev_lv, hn] at hx; cases hx; rw [ev_cw] at hy; cases hy
                intro h; subst h; simp [wordCmpHOL] at hxy
              have hL : L n := hLn.resolve_left hn0
              obtain ⟨hm', hnds', hd'', hlt_d, hch⟩ := setLoopBody_step hm hnds hd' hn hr
              have hne_kb : KIND m0 T n ≠ KB m0 T := fun heq => by rw [heq] at hlt_d; omega
              have hint := hshape.internal n hL hne_kb
              have hkle_n := hshape.kind_le n hL
              have hexit : LoopExit (evaluateHOLFiniteState s setLoopBody).1 := by
                rcases hr with h | h <;> simp [LoopExit, h]
              have hd_pr : (evaluateHOLFiniteState s setLoopBody).2.memaddrs = s0.memaddrs :=
                (memaddrs_preserved s setLoopBody).trans hdm
              have hb_pr : (evaluateHOLFiniteState s setLoopBody).2.be = s0.be :=
                (be_preserved s setLoopBody).trans hbm
              rcases hch with hl' | hr'
              · have hkle_l := hshape.kind_le _ hint.1
                have hlt_l := hint.2.2.2.2.2.1
                exact ⟨⟨hm', hd_pr, hb_pr, (hgw_sb s).trans hhp, (hkt_sb s hexit).trans hTt,
                  (hkk_sb s hexit).trans hKt, (hkv_sb s hexit).trans hVt, hnds', hd'', LEFT m0 T n, hl', Or.inr hint.1⟩,
                  by simp only [μw, hn, hl']; omega⟩
              · have hkle_r := hshape.kind_le _ hint.2.1
                have hlt_r := hint.2.2.2.2.2.2
                exact ⟨⟨hm', hd_pr, hb_pr, (hgw_sb s).trans hhp, (hkt_sb s hexit).trans hTt,
                  (hkk_sb s hexit).trans hKt, (hkv_sb s hexit).trans hVt, hnds', hd'', RIGHT m0 T n, hr', Or.inr hint.2.1⟩,
                  by simp only [μw, hn, hr']; omega⟩
            refine Inv.CostP.pre (P := Iw) ?_ (fun t _ ht => by
              subst ht
              refine ⟨hm3', hhd3', hbe3', hhp3',
                (lk_set_ne _ _ (by decide)).trans hu6_T,
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_K)),
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_V)),
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_d)),
                hdr m0 T 56, lk_set_self _ _ _, ?_⟩
              by_cases hr0 : hdr m0 T 56 = 0
              · exact Or.inl hr0
              · exact Or.inr (hshape.root_live hr0).1)
            refine Inv.costP_seq (R := fun t =>
                t.memory = m0 ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
                t.globals.lookup hpN = some (.val (.word P0)) ∧
                t.locals.lookup (nm "t") = some (.val (.word T)) ∧
                t.locals.lookup (nm "key") = some (.val (.word K)) ∧
                t.locals.lookup (nm "value") = some (.val (.word V))) ?_ ?_ ?_
            · unfold bFindFast
              refine Inv.costP_while (I := Iw) μw 480 (fun _ h => h) (fun _ => rfl)
                (Inv.costP_of_cost setLoopBody_cost) ?_ ?_ ?_
              · intro s _ ⟨hI, hc⟩ _ hr; exact (hIw_step s hI hc hr).1
              · intro s _ ⟨_, _, _, _, _, _, _, _, _, n, hn, _⟩ _; simp only [μw, hn]; have := hKB_le; omega
              · intro k s _ ⟨hI, hc, hk⟩ _ hr; have := (hIw_step s hI hc hr).2; omega
            · refine hoare_while (I := Iw) (fun _ h => h) ?_
                (fun s _ hI _ _ => ⟨hI.1, hI.2.1, hI.2.2.1, hI.2.2.2.1, hI.2.2.2.2.1, hI.2.2.2.2.2.1, hI.2.2.2.2.2.2.1⟩)
              intro s _ ⟨hI, hc⟩ _
              refine ⟨fun h => (hIw_step s hI hc (Or.inl h)).1, fun h => (hIw_step s hI hc (Or.inr h)).1,
                fun h _ => ?_, fun _ h hn => by rw [h] at hn; cases hn⟩
              have hI' : Iw s := hI
              refine ⟨(hmw_sb s).trans hI'.1, (memaddrs_preserved s setLoopBody).trans hI'.2.1,
                (be_preserved s setLoopBody).trans hI'.2.2.1, (hgw_sb s).trans hI'.2.2.2.1,
                ?_, ?_, ?_⟩
              · -- `t`, `key`, `value` are never assigned in `setLoopBody` (even on `.break`!)
                have hkt := keepsB_sound (σ := σ) (nm "t") setLoopBody (by decide_cbv)
                exact (hkt s (by rw [h]; simp [LoopExit])).trans hI'.2.2.2.2.1
              · have hkk := keepsB_sound (σ := σ) (nm "key") setLoopBody (by decide_cbv)
                exact (hkk s (by rw [h]; simp [LoopExit])).trans hI'.2.2.2.2.2.1
              · have hkv := keepsB_sound (σ := σ) (nm "value") setLoopBody (by decide_cbv)
                exact (hkv s (by rw [h]; simp [LoopExit])).trans hI'.2.2.2.2.2.2.1
            · -- `setSplice`: `nl := htab_new_leaf(t, key, value); ni := htab_new_internal(t, d); nodes := t[40]; setStores`
              unfold setSplice
              refine Band.costP_decCall (htab_new_leaf_cost_fast (σ := σ)) ?_ funSpec_new_leaf_grow ?_
              · intro s _ ⟨hm, hdm, hbm, hhp, hTt, hKt, hVt⟩ vs4 hvs4 cal4
                rw [evs_cons (by rw [ev_lv]; exact hTt) (evs_cons (by rw [ev_lv]; exact hKt)
                  (evs_cons (by rw [ev_lv]; exact hVt) evs_nil))] at hvs4; cases hvs4
                exact ⟨T, K, V, P0, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite s cal4) T hm hdm hbm hwf,
                  by change (hdr s.memory T 0).toNat ≤ _; rw [hm]; exact hkl,
                  hhp, hP0lo, hP0hi, hP08,
                  fun a ha => hdisj a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha),
                  fun a ha => hltScr a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha)⟩
              · intro s _ ⟨hm, hdm, hbm, hhp, hTt, hKt, hVt⟩ vs4 hvs4 cal4 v4 st4 hRet4 _ _
                rw [evs_cons (by rw [ev_lv]; exact hTt) (evs_cons (by rw [ev_lv]; exact hKt)
                  (evs_cons (by rw [ev_lv]; exact hVt) evs_nil))] at hvs4; cases hvs4
                have hnl_pre : NewLeafPre [.val (.word T), .val (.word K), .val (.word V)]
                    (callEntryStateHOLFinite s cal4) :=
                  ⟨T, K, V, P0, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite s cal4) T hm hdm hbm hwf,
                    by change (hdr s.memory T 0).toNat ≤ _; rw [hm]; exact hkl,
                    hhp, hP0lo, hP0hi, hP08,
                    fun a ha => hdisj a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha),
                    fun a ha => hltScr a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha)⟩
                obtain ⟨T'', hT'', hGrow4⟩ := hRet4 hnl_pre v4 rfl
                simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hT''
                subst hT''
                set u5 := setVarHOLFinite (nm "nl") v4 { st4 with locals := s.locals }
                have hu5_T : u5.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hTt
                refine Band.costP_decCall (htab_new_internal_cost_fast (σ := σ)) ?_ (funSpec_true _)
                  (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (Bp := 0) (Bq := 0) (cost_assign _ _ _) setStores_cost))
                rintro u' _ rfl vs5 hvs5 _
                obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs5
                obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
                rw [evs_nil] at hr2; cases hr2
                rw [ev_lv, hu5_T] at ha1; cases ha1
                obtain ⟨T3, P3, hT3', hGrowRest⟩ := hGrow4
                simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hT3'
                subst hT3'
                exact ⟨T, P3, rfl, hGrowRest⟩

/-! ## 7. Bridges from `G` (`HtabHooks`) to `FindPre` and `NewLeafPre` -/

theorem htKL_le_60 : ∀ t ∈ hdrTys, htKL t ≤ 60 := by decide

theorem findPre_of_G {Hk : Hooks σ} (hT : HtabEntries.HtabHooks Hk) {Γ : Gam} {s : State σ}
    {o : Obj} {T K : BitVec 64} (hG : G guestC Hk Γ s) (ho : o ∈ Γ) (hob : o.base = T)
    (hko : Hooks.hkOf o.ty = .tab) :
    FindPre [.val (.word T), .val (.word K)] s := by
  obtain ⟨-, -, -, -, -, -, -, hW⟩ := id hG
  have htw := hT.get Γ s o hko (hW o ho)
  have hwf : TableWF s T := hob ▸ htw.2.2.1
  have hkl_eq : hdr s.memory T 0 = BitVec.ofNat 64 (htKL o.ty) := hob ▸ htw.2.2.2.2.2
  have hty_mem : o.ty ∈ hdrTys := Hooks.hkOf_tab hko
  have hkl60 : (hdr s.memory T 0).toNat ≤ 60 := by
    rw [hkl_eq, BitVec.toNat_ofNat]
    have := htKL_le_60 o.ty hty_mem
    rw [Nat.mod_eq_of_lt (by omega)]; exact this
  exact ⟨T, K, rfl, hwf, hkl60⟩

theorem newLeafPre_of_G {Hk : Hooks σ} (hT : HtabEntries.HtabHooks Hk) {Γ : Gam} {s : State σ}
    {o : Obj} {T K V : BitVec 64} (hG : G guestC Hk Γ s) (ho : o ∈ Γ) (hob : o.base = T)
    (hko : Hooks.hkOf o.ty = .tab) :
    NewLeafPre [.val (.word T), .val (.word K), .val (.word V)] s := by
  obtain ⟨p, hp, hord, hL, -, -, -, hW⟩ := id hG
  have htw := hT.get Γ s o hko (hW o ho)
  have hwf : TableWF s T := hob ▸ htw.2.2.1
  have hkl_eq : hdr s.memory T 0 = BitVec.ofNat 64 (htKL o.ty) := hob ▸ htw.2.2.2.2.2
  have hty_mem : o.ty ∈ hdrTys := Hooks.hkOf_tab hko
  have hkl60 : (hdr s.memory T 0).toNat ≤ 60 := by
    rw [hkl_eq, BitVec.toNat_ofNat]
    have := htKL_le_60 o.ty hty_mem
    rw [Nat.mod_eq_of_lt (by omega)]; exact this
  have hP0_g : s.globals.lookup hpN = some (.val (.word (BitVec.ofNat 64 p.hp))) := by
    unfold ptrsOf at hp
    cases hgh : gword s gHeap with
    | none => simp [hgh] at hp
    | some wh =>
        cases hgf : gword s gFrame with
        | none => simp [hgh, hgf] at hp
        | some wf =>
            cases hgs : gword s gScratch with
            | none => simp [hgh, hgf, hgs] at hp
            | some ws =>
                simp [hgh, hgf, hgs] at hp
                have hwp : wh.toNat = p.hp := by rw [← hp]
                have heq : wh = BitVec.ofNat 64 p.hp := BitVec.eq_of_toNat_eq (by
                  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := wh.isLt; omega)]; exact hwp)
                rw [← heq]
                exact AllocImpl.lookup_of_gword hgh
  have hp_lt : p.hp < 2 ^ 64 := by
    have : MemSafe.heapEnd < 2 ^ 32 := by decide
    have := hord.2.1; omega
  have hP0_tn : (BitVec.ofNat 64 p.hp).toNat = p.hp := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hp_lt]
  have hdisj : ∀ a, TableRegion s.memory T a → ¬ ((BitVec.ofNat 64 p.hp).toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd) := by
    intro a ha hfree
    rw [hP0_tn] at hfree
    let a0 : BitVec 64 := BitVec.ofNat 64 (a.toNat / 8 * 8)
    have ha0_tn : a0.toNat = a.toNat / 8 * 8 := by
      simp only [a0, BitVec.toNat_ofNat]
      have := a.isLt; exact Nat.mod_eq_of_lt (by omega)
    have ha0_8 : a0.toNat % 8 = 0 := by rw [ha0_tn]; omega
    have ha0_reg : TableRegion s.memory o.base a0 := by
      rw [hob]
      exact tableRegion_blk hwf.1 ha (by rw [ha0_tn]; omega)
    obtain ⟨x, hx, _, hlo, hhi⟩ := htw.2.2.2.1 a0 ha0_reg ha0_8
    have hx8 := (hL.1 x hx).1
    have hxsz8 := (hL.1 x hx).2.1
    unfold Obj.lo at hlo hx8; unfold Obj.hi at hhi
    have ha_in : InObj Γ a.toNat := ⟨x, hx, by unfold Obj.lo; omega, by unfold Obj.hi; omega⟩
    exact HtabEntries.alloc_not_free hord hfree.1 hfree.2 (HtabEntries.alloc_of_in hord hL ha_in)
  have hltScr : ∀ a, TableRegion s.memory T a → a.toNat < scratchEnd := by
    intro a ha
    let a0 : BitVec 64 := BitVec.ofNat 64 (a.toNat / 8 * 8)
    have ha0_tn : a0.toNat = a.toNat / 8 * 8 := by
      simp only [a0, BitVec.toNat_ofNat]
      have := a.isLt; exact Nat.mod_eq_of_lt (by omega)
    have ha0_8 : a0.toNat % 8 = 0 := by rw [ha0_tn]; omega
    have ha0_reg : TableRegion s.memory o.base a0 := by
      rw [hob]
      exact tableRegion_blk hwf.1 ha (by rw [ha0_tn]; omega)
    obtain ⟨x, hx, _, hlo, hhi⟩ := htw.2.2.2.1 a0 ha0_reg ha0_8
    have hx8 := (hL.1 x hx).1
    have hxsz8 := (hL.1 x hx).2.1
    have hlive := (hL.1 x hx).2.2.2.2
    unfold Obj.lo at hlo hx8; unfold Obj.hi at hhi
    rcases hord with ⟨h1, h2, h3, h4, h5, -⟩
    cases hreg : (guestC.ty x.ty).region <;> rw [hreg] at hlive <;>
      simp only [Region.Live, Obj.lo, Obj.hi, MemSafe.heapBase, MemSafe.heapEnd, MemSafe.scratchEnd] at hlive h1 h2 h3 h4 h5 ⊢ <;>
      omega
  exact ⟨T, K, V, BitVec.ofNat 64 p.hp, rfl, hwf, hkl60, hP0_g,
    by rw [hP0_tn]; exact hord.1, by rw [hP0_tn]; exact hord.2.1, by rw [hP0_tn]; exact hord.2.2.2.2.2.1, hdisj, hltScr⟩

#eval ("bSkMakeFast", bSkMakeFast)
#eval ("bFdFast", bFdFast)
#eval ("bFindFast", bFindFast)
#eval ("bGetFast", bGetFast)
#eval ("bDelFast", bDelFast)
#eval ("bGrowFast", bGrowFast)
#eval ("bSetFast", bSetFast)

#print axioms sk_make_cost_fast
#print axioms first_diff_cost_fast
#print axioms find_leaf_cost_fast
#print axioms htab_get_cost_fast
#print axioms htab_del_cost_fast
#print axioms htab_grow_cost_fast
#print axioms htab_set_cost_fast
#print axioms findPre_of_G
#print axioms newLeafPre_of_G

end InitECandidate.Solver.Htab

