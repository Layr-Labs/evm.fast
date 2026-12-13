import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.AddrDec.Logs

/-!
# Tighter unconditional `keccak256` (short), `add_to_bloom` (short), and `logs_bloom`

For the short Keccak input, `Copy.Tiny.splitCopy` charges the byte loops for only
the bytes left by the word loops. The full byte path is priced separately.
The block tail uses the tighter price. The receipt path retains its previous price.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.AddrDec.LogsFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe
open InitECandidate.Solver.Keccak
open InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.AddrDec
open ReceiptSmallHash (ShortArg LengthIs length_set length_kept)

variable {σ : Type}

/-! ## Stride-divided constant-bound counter loop -/

private theorem cond_var_const' {s : PanSemStateFiniteExact 64 σ} {i : MlS} {c : BitVec 64}
    (h : CondTrue s (.cmp .less (.var .local i) (.const c))) :
    ∃ v : BitVec 64, s.locals.lookup i = some (.val (.word v)) ∧
      Compiler.Encoders.Asm.wordCmpHOL .less v c = true := by
  obtain ⟨w, hw, hne⟩ := h
  simp only [evalHOLFinite, evalHOLExact] at hw
  split at hw
  · rename_i l r hl hr
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hr
    subst hr
    refine ⟨l, hl, ?_⟩
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    cases hc : Compiler.Encoders.Asm.wordCmpHOL .less l c
    · rw [hc] at hw; simp at hw; exact absurd hw.symm hne
    · rfl
  · simp at hw

theorem costP_while_inc_constK_div {X : Ctx 64} {I : PanSemStateFiniteExact 64 σ → Prop}
    {i : MlS} {c : BitVec 64} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hc : c.toNat + k < 2 ^ 63)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : Inv.CostP σ X (fun s => I s ∧ CondTrue s (.cmp .less (.var .local i) (.const c))) body B)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .less (.var .local i) (.const c))) body
      (fun r t => r = none → I t))
    (hnc : NoCont σ body) (hs : Steps σ i (· + BitVec.ofNat 64 k) body) :
    Inv.CostP σ X (fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧
        w.toNat < c.toNat + k)
      (.while (.cmp .less (.var .local i) (.const c)) body)
      (((c.toNat + (k - 1)) / k + 1) * (B + 1)) := by
  have hkp : 0 < k := by omega
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup i with
    | some (.val (.word w)) => (c.toNat - w.toNat + (k - 1)) / k
    | _ => 0
  have key : ∀ s : PanSemStateFiniteExact 64 σ, CondTrue s (.cmp .less (.var .local i) (.const c)) →
      ∀ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) → w.toNat < c.toNat + k →
      w.toNat < c.toNat := by
    intro s hcond w hw hle
    obtain ⟨v, hv, hlt⟩ := cond_var_const' hcond
    rw [hw] at hv
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hv
    subst hv
    simp only [Compiler.Encoders.Asm.wordCmpHOL, Compiler.Encoders.Asm.holAsmSignedLess] at hlt
    have h1 : w.toNat < 2 ^ (64 - 1) := by show w.toNat < 2 ^ 63; omega
    have h2 : c.toNat < 2 ^ (64 - 1) := by show c.toNat < 2 ^ 63; omega
    simp only [h1, h2, if_true, decide_eq_true_eq] at hlt
    exact hlt
  have hsucc : ∀ w : BitVec 64, w.toNat < c.toNat → (w + BitVec.ofNat 64 k).toNat = w.toNat + k := by
    intro w hw
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := k) (by omega), Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while (I := fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧
        w.toNat < c.toNat + k) μ ((c.toNat + (k - 1)) / k)
    (fun s ⟨h, w, hw, hle⟩ => ⟨hclk s h, w, hw, hle⟩)
    (fun _ => rfl) (hbody.pre (fun s _ h => ⟨h.1.1, h.2⟩)) ?_ ?_ ?_
  · intro s hs0 hp ht hr
    rcases hr with h | h
    · refine ⟨hinv s hs0 ⟨hp.1.1, hp.2⟩ ht h, ?_⟩
      obtain ⟨w, hw, hle⟩ := hp.1.2
      have hlt := key s hp.2 w hw hle
      refine ⟨w + BitVec.ofNat 64 k, ?_, by rw [hsucc w hlt]; omega⟩
      exact hs s w hw (Or.inl h)
    · exact absurd h (hnc s)
  · intro s _ hp _
    simp only [μ]
    split
    · exact Nat.div_le_div_right (by omega)
    · exact Nat.zero_le _
  · intro k' s hs0 ⟨⟨_, w, hw, hle⟩, hcond, hk⟩ ht hexit
    have hlt := key s hcond w hw hle
    have hafter := hs s w hw (by rcases hexit with h | h; exact Or.inl h; exact Or.inr h)
    subst hk
    simp only [μ, hafter, hw, hsucc w hlt]
    by_cases hle2 : w.toNat + k ≤ c.toNat
    · have h1 : (c.toNat - (w.toNat + k) + (k - 1) + k) / k = (c.toNat - (w.toNat + k) + (k - 1)) / k + 1 :=
        Nat.add_div_right _ hkp
      have h2 : c.toNat - (w.toNat + k) + (k - 1) + k = c.toNat - w.toNat + (k - 1) := by omega
      rw [← h2, h1]; omega
    · have h1 : (c.toNat - (w.toNat + k) + (k - 1)) / k = 0 := by
        rw [show c.toNat - (w.toNat + k) = 0 by omega]
        exact Nat.div_eq_of_lt (by omega)
      have h2 : 1 ≤ (c.toNat - w.toNat + (k - 1)) / k := by
        rw [Nat.le_div_iff_mul_le hkp]; omega
      omega

theorem loopInitK_div_cost {X : Ctx 64} {i : MlS} {c : BitVec 64} {k : Nat} {body tail : ProgHOL 64} {B Bt : Nat}
    (hk1 : 1 ≤ k) (hc : c.toNat + k < 2 ^ 63)
    (hb : Cost σ X body B) (hnc : NoCont σ body) (hs : Steps σ i (· + BitVec.ofNat 64 k) body)
    (ht : Cost σ X tail Bt) :
    Cost σ X (.dec i .one (cw 0) (.seq (.while (.cmp .less (.var .local i) (.const c)) body) tail))
      (((c.toNat + (k - 1)) / k + 1) * (B + 1) + Bt) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)
  refine (costP_while_inc_constK_div (I := fun _ => True) hk1 hc (fun _ h => h)
    (Inv.costP_of_cost hb) (fun _ _ _ _ _ => trivial) hnc hs).pre ?_
  rintro t _ rfl
  exact ⟨trivial, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp; omega⟩

/-! ## Tighter `keccak_f1600` (`25`), `keccak_absorb_block` (`44`), short `keccak256` and `add_to_bloom` -/

abbrev kfPTiny : Nat := ((24 + (1 - 1)) / 1 + 1) * (0 + 1) + 0

theorem kf_cost_tiny : Cost σ guestCtx Keccak.kfBody kfPTiny := by
  refine cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (?_)))))))))))))))))))))))))
  show Cost σ guestCtx kfR _
  rw [e_kfR]
  exact loopInitK_div_cost (k := 1) (by decide) (by decide) (leafH (p := Keccak.kfW) (by decide_cbv))
    (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) (leafH (p := kfT) (by decide_cbv))

theorem kf_callee_tiny : CalleeCost σ guestCtx (nm "keccak_f1600") kfPTiny := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_kf] at h
  have : actual = Keccak.kfBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact kf_cost_tiny

abbrev kaLoopTiny : Nat := ((136 + (8 - 1)) / 8 + 1) * (0 + 1)
abbrev kaPTiny : Nat := max kaLoopTiny kaLoopTiny + ((1 + kfPTiny + 0) + 0)

private theorem ka_e_body : kaBody = .dec (nm "i") .one (cw 0)
    (.seq (.ite kaC (.while (.cmp .less (.var .local (nm "i")) (.const (BitVec.ofNat 64 136))) kaW1)
      (.while (.cmp .less (.var .local (nm "i")) (.const (BitVec.ofNat 64 136))) kaW2))
      (.seq (.call (some (none, none)) (nm "keccak_f1600") [.var .local (nm "stp")]) (.return (cw 0)))) := rfl

theorem ka_cost_tiny : Cost σ guestCtx kaBody kaPTiny := by
  apply Inv.cost_of_costP_true
  rw [ka_e_body]
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  have hw1 : Inv.CostP σ guestCtx (fun t => ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat < 136 + 8)
      (.while (.cmp .less (.var .local (nm "i")) (.const (BitVec.ofNat 64 136))) kaW1) kaLoopTiny :=
    (costP_while_inc_constK_div (I := fun _ => True) (k := 8) (by decide) (by decide) (fun _ h => h)
      (Inv.costP_of_cost (leafH (p := kaW1) (by decide_cbv))) (fun _ _ _ _ _ => trivial)
      (noContB_sound _ (by decide_cbv)) st_w1).pre (fun _ _ h => ⟨trivial, h⟩)
  have hw2 : Inv.CostP σ guestCtx (fun t => ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat < 136 + 8)
      (.while (.cmp .less (.var .local (nm "i")) (.const (BitVec.ofNat 64 136))) kaW2) kaLoopTiny :=
    (costP_while_inc_constK_div (I := fun _ => True) (k := 8) (by decide) (by decide) (fun _ h => h)
      (Inv.costP_of_cost (leafH (p := kaW2) (by decide_cbv))) (fun _ _ _ _ _ => trivial)
      (noContB_sound _ (by decide_cbv)) st_w2).pre (fun _ _ h => ⟨trivial, h⟩)
  have hkf : Cost σ guestCtx (.seq (.call (some (none, none)) (nm "keccak_f1600") [.var .local (nm "stp")]) (.return (cw 0)))
      ((1 + kfPTiny + 0) + 0) :=
    cost_seq (cost_call kf_callee_tiny (by intro _ _ _ _ h; cases h)) (cost_return _)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hkf)
  refine (Inv.costP_ite (hw1.pre fun _ _ h => h.1) (hw2.pre fun _ _ h => h.1)).pre ?_
  rintro t _ rfl
  exact ⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩

theorem ka_callee_tiny : CalleeCost σ guestCtx (nm "keccak_absorb_block") kaPTiny := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_ka] at h
  have : actual = kaBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact ka_cost_tiny

private theorem call_memzero_split (a : ExpHOL 64) (k : Nat) (hk : k ≤ 4096) :
    Cost σ guestCtx (callD (nm "memzero") [a, cw k]) (1 + splitCopy k + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (memzero_split (X := guestCtx) hk guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, rfl, _, h1⟩ := evs_two_inv' hvs
  rw [ev_cw] at h1; cases h1
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]⟩

private theorem call_memcpy_split (a b : ExpHOL 64) (k : Nat) (hk : k ≤ 4096) :
    Cost σ guestCtx (callD (nm "memcpy") [a, b, cw k]) (1 + splitCopy k + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (memcpy_split (X := guestCtx) hk guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := evs_three_inv' hvs
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]⟩

abbrev smallOutTiny : Nat := max 0 (1 + splitCopy 32 + 0)
abbrev smallTailTiny : Nat :=
  (1 + splitCopy 136 + 0) + ((1 + splitCopy 32 + 0) + (0 + (0 + ((1 + kaPTiny + 0) + (smallOutTiny + 0)))))
abbrev smallPTiny : Nat := (1 + splitCopy 200 + 0) + (0 + smallTailTiny)
abbrev abTailTiny : Nat := ((6 + (2 - 1)) / 2 + 1) * (abLP + 1) + abRP
abbrev bloomPSplit : Nat := 1 + 0 + (1 + 2 + ((1 + smallPTiny + 0) + abTailTiny))

private theorem kOutIte_tiny : Cost σ guestCtx kOutIte smallOutTiny := by
  unfold kOutIte smallOutTiny
  refine cost_ite ?_ (call_memcpy_split _ _ 32 (by decide))
  exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_store _ _)))

private theorem kTail_tiny {n : BitVec 64} (hsmall : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "rem") = some (.val (.word n))) kTail smallTailTiny := by
  unfold kTail smallTailTiny
  refine Inv.costP_seq (R := fun s => s.locals.lookup (nm "rem") = some (.val (.word n)))
    (Inv.costP_of_cost (call_memzero_split _ 136 (by decide)))
    (fun s _ hrem _ hr => by
      have hk := keepsB_sound (σ := σ) (nm "rem") (callD (nm "memzero") [gv (nm "keccak_pad"), cw 136]) (by rfl) s (Or.inl hr)
      rwa [hk]) ?_
  have hmc : Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "rem") = some (.val (.word n)))
      (callD (nm "memcpy") [gv (nm "keccak_pad"), .op .add [lv (nm "p"), lv (nm "i")], lv (nm "rem")])
      (1 + splitCopy 32 + 0) := by
    refine Inv.costP_callD (memcpy_split (X := guestCtx) (M := 32) (by decide) guestCtx_code) ?_
    intro s _ hrem vs hvs _
    obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := evs_three_inv' hvs
    rw [ev_lv' hrem] at h2; cases h2
    exact ⟨n, rfl, hsmall⟩
  have hrest : Cost σ guestCtx
      (.seq (.storeByte (.op .add [gv (nm "keccak_pad"), lv (nm "rem")]) (cw 1))
        (.seq (.storeByte (.op .add [gv (nm "keccak_pad"), cw 135])
            (.op .or [.loadByte (.op .add [gv (nm "keccak_pad"), cw 135]), cw 128]))
          (.seq (callD (nm "keccak_absorb_block") [lv (nm "stp"), gv (nm "keccak_pad")])
            (.seq kOutIte (.return (cw 0))))))
      (0 + (0 + ((1 + kaPTiny + 0) + (smallOutTiny + 0)))) :=
    cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _)
      (cost_seq (cost_call ka_callee_tiny (by intro _ _ _ _ h; cases h))
        (cost_seq kOutIte_tiny (cost_return _))))
  exact Inv.costP_seq (R := fun _ => True) hmc (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hrest)

theorem small_body_tiny {n : BitVec 64} (hsmall : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (LengthIs n) kBody smallPTiny := by
  unfold kBody smallPTiny
  refine Inv.costP_dec fun s _ hn v _ _ => ?_
  refine Inv.CostP.pre (P := LengthIs n) ?_ ?_
  · refine Inv.costP_seq (Ba := 1 + splitCopy 200 + 0) (Bb := 0 + smallTailTiny)
      (Inv.costP_of_cost (call_memzero_split _ 200 (by decide)))
      (length_kept (keepsB_sound _ _ (by rfl))) ?_
    refine Inv.costP_dec fun s _ hn v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    have hrem : Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite (nm "i") (.val (.word 0#64)) s)
        (.dec (nm "rem") .one (.op .sub [lv (nm "n"), lv (nm "i")]) kTail) smallTailTiny := by
      refine Inv.costP_dec fun t _ ht w hw _ => ?_
      subst ht
      have hn' : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (lv (nm "n")) = some (.val (.word n)) :=
        ev_lv' (length_set (by decide) hn _)
      have hi' : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (lv (nm "i")) = some (.val (.word 0#64)) :=
        ev_lv' (lk_set_self _ _ _)
      have hsub : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (.op .sub [lv (nm "n"), lv (nm "i")]) =
          some (.val (.word (n - 0#64))) := ev_sub2 hn' hi'
      rw [hsub] at hw; cases hw
      refine (kTail_tiny (n := n) hsmall).pre ?_
      intro u _ hu; subst hu
      simpa using lk_set_self (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) (nm "rem") (.val (.word (n - 0#64)))
    refine Inv.costP_seq (Ba := 0) (R := fun t => t = setVarHOLFinite (nm "i") (.val (.word 0#64)) s) ?_ ?_ hrem
    · intro t _ ht _
      subst t
      have hguard : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) kCond = some (.val (.word 0#64)) :=
        block_guard_false (length_set (by decide) hn _) (lk_set_self _ _ _) hsmall
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      simp only [ev] at hguard
      simp [hguard]
    · intro t _ ht _ _
      subst t
      have hguard : ev (setVarHOLFinite (nm "i") (.val (.word 0#64)) s) kCond = some (.val (.word 0#64)) :=
        block_guard_false (length_set (by decide) hn _) (lk_set_self _ _ _) hsmall
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      simp only [ev] at hguard
      simp [hguard]
  · intro t _ ht; subst t; exact length_set (by decide) hn _

theorem small_callee_tiny : Inv.CalleeCostP σ guestCtx (nm "keccak256") (fun vs _ => ShortArg 1 vs) smallPTiny := by
  intro vs body callee rs hlookup s hctx ⟨hloc, n, hn, hsmall⟩ hgood
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl, _, A, B, C, rfl, _, hshape, _, _, hb, _⟩ :=
    Inv.lookupCode_three_full code_keccak256 (by decide) (by decide) (by decide) hlookup
  obtain ⟨n', rfl⟩ := val_of_shapeEq_one hshape
  simp only [argW, InitECandidate.Solver.MemSafe.wordOf,
    List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hn
  subst n'
  exact small_body_tiny hsmall s hctx (by unfold LengthIs; rw [hloc]; exact hb) hgood

theorem bloom_callee_split : Inv.CalleeCostP σ guestCtx (nm "add_to_bloom") (fun vs _ => ShortArg 2 vs) bloomPSplit := by
  intro vs body callee rs hlookup s hctx ⟨hloc, n, hn, hsmall⟩ hgood
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl, _, A, B, C, rfl, _, _, hshape, _, _, hc⟩ :=
    Inv.lookupCode_three_full Aw.code_add_to_bloom (by decide) (by decide) (by decide) hlookup
  obtain ⟨n', rfl⟩ := val_of_shapeEq_one hshape
  simp only [argW, InitECandidate.Solver.MemSafe.wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero,
    Option.some.injEq] at hn
  subst n'
  have hbody : Inv.CostP σ guestCtx (LengthIs n) Aw.abBody bloomPSplit := by
    unfold Aw.abBody bloomPSplit
    refine bind_keeps_length (x := Aw.markN) (by decide)
      (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "heap_mark") (B := 0) (by rfl)) ?_
    refine bind_keeps_length (x := Helpers.hN) (by decide)
      (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "alloc") (B := 2) (by rfl)) ?_
    have hhash : Inv.CostP σ guestCtx (LengthIs n)
        (callD (nm "keccak256") [lv Aw.entryN, lv Helpers.nN, lv Helpers.hN]) (1 + smallPTiny + 0) := by
      refine Inv.costP_callD small_callee_tiny ?_
      intro s _ hn vs hvs callee
      obtain ⟨a, b, c, rfl, _, hb, _⟩ := evs_three_inv' hvs
      have he : ev s (lv Helpers.nN) = some (.val (.word n)) := ev_lv' hn
      rw [he] at hb; cases hb
      exact ⟨n, rfl, hsmall⟩
    have htail : Cost σ guestCtx
        (.dec Aw.idxN .one (cw 0) (.seq (.while (.cmp .less (lv Aw.idxN) (cw 6)) Aw.abLoop)
          (.seq (callD (nm "heap_release") [lv Aw.markN]) (.return (cw 0))))) abTailTiny :=
      loopInitK_div_cost (c := BitVec.ofNat 64 6) (k := 2) (by decide) (by decide)
        (cost_guest_costAK (p := Aw.abLoop) (by decide_cbv)) (noContB_sound _ (by decide_cbv)) ab_steps
        (cost_guest_costAK (by decide_cbv))
    exact Inv.costP_seq (R := fun _ => True) hhash (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost htail)
  exact hbody s hctx (by unfold LengthIs; rw [hloc]; exact hc) hgood

/-- Preserve the earlier price for callers with fixed downstream budgets. -/
abbrev bloomPTiny : Nat := 177

theorem bloom_callee_tiny : Inv.CalleeCostP σ guestCtx (nm "add_to_bloom")
    (fun vs _ => ShortArg 2 vs) bloomPTiny :=
  bloom_callee_split.mono (by decide)

private theorem call_memzero_tiny (a : ExpHOL 64) (k : Nat) (hk : k ≤ 4096) :
    Cost σ guestCtx (callD (nm "memzero") [a, cw k]) (1 + tinyCopy k + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (memzero_tiny (X := guestCtx) hk guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, rfl, _, h1⟩ := evs_two_inv' hvs
  rw [ev_cw] at h1; cases h1
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]⟩

/-! ## `logs_bloom` using `bloom_callee_tiny` and `memzero_tiny 256` -/

private def v (s : String) := lv (nm s)
private def readField (s : String) (i : Nat) : ExpHOL 64 := .load .one (.op .add [v s, cw i])
private def increment (s : String) : ProgHOL 64 := .assign .local (nm s) (.op .add [v s, cw 1])
private def invoke (s : String) (args : List (ExpHOL 64)) : ProgHOL 64 := .call (some (none, none)) (nm s) args

private def inner : ProgHOL 64 :=
  .seq (invoke "add_to_bloom" [v "out",
    .op .add [readField "log" 8, .panop .mul [v "j", cw 32]], cw 32]) (increment "j")
private def outerRest : ProgHOL 64 :=
  .seq (invoke "add_to_bloom" [v "out", readField "log" 0, cw 20])
    (.dec (nm "nt") .one (readField "log" 16)
      (.dec (nm "j") .one (cw 0)
        (.seq (.while (.cmp .less (v "j") (v "nt")) inner) (increment "i"))))
private def body : ProgHOL 64 :=
  .seq (invoke "memzero" [v "out", cw 256])
    (.dec (nm "n") .one (readField "logs" 8)
      (.dec (nm "p") .one (readField "logs" 0)
        (.dec (nm "i") .one (cw 0)
          (.seq (.while (.cmp .less (v "i") (v "n")) (ldBody (nm "log") (nm "p") (nm "i") 8 outerRest))
            (.return (cw 0))))))

private theorem installed_bloom : guestCode (nm "logs_bloom") =
    some ([(nm "logs", .one), (nm "out", .one)], body, .one) := by
  have hm : Guest.Software.guestFn_logs_bloom ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 832) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

private abbrev innerPriceTiny : Nat := (1 + bloomPTiny) + 0
private abbrev outerPriceTiny : Nat := (1 + bloomPTiny) + (2 ^ 63 * (innerPriceTiny + 1) + 0)
abbrev bloomPrice5 : Nat := (1 + tinyCopy 256 + 0) + (((2 ^ 35 + 8 + (8 - 1)) / 8 + 1) * (outerPriceTiny + 1) + 0)

private theorem invoke_short_tiny (entry : ExpHOL 64) (n : Nat) (hn : n ≤ 32) :
    Cost σ guestCtx (invoke "add_to_bloom" [v "out", entry, cw n]) (1 + bloomPTiny) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD bloom_callee_tiny ?_
  intro s _ _ vs he _
  obtain ⟨a, b, c, rfl, _, _, hc⟩ := evs_three_inv' he
  rw [ev_cw] at hc; cases hc
  refine ⟨BitVec.ofNat 64 n, rfl, ?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hn

theorem bloom_cost5 : CalleeCost σ guestCtx (nm "logs_bloom") bloomPrice5 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := AcceptedIvvhCalleeCore.lookupCode_some lookup
  rw [guestCtx_code, installed_bloom] at hc
  have hb : actual = body := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hb]
  have hz : Cost σ guestCtx (invoke "memzero" [v "out", cw 256]) (1 + tinyCopy 256 + 0) :=
    call_memzero_tiny _ 256 (by decide)
  have hi : Cost σ guestCtx inner innerPriceTiny :=
    cost_seq (invoke_short_tiny _ 32 (by decide)) (cost_assign _ _ _)
  have ho : Cost σ guestCtx (ldBody (nm "log") (nm "p") (nm "i") 8 outerRest) outerPriceTiny :=
    cost_dec (cost_seq (invoke_short_tiny _ 20 (by decide)) (cost_dec
      (AcceptedInitializedLoopCost.cost_initialized_seq hi (stepsB_sound _ true inner (by rfl))
        (cost_assign _ _ _))))
  exact cost_seq hz (cost_dec (cost_dec (cost_dec (cost_seq
    (cost_while_ldK (by decide) (by decide) ho (by rfl) (by rfl)) (cost_return _)))))

#eval ("bloomPTiny", bloomPTiny, "bloomPrice5", bloomPrice5)
#print axioms bloom_cost5

end InitECandidate.Solver.AddrDec.LogsFast
