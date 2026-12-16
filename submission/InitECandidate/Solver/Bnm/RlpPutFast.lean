import InitECandidate.Solver.Bnm.RlpSmall
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.MemSafe.Rec.PutU
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Divm.IncLoop

/-!
# Fast bounds and small-return specs for `rlp_encode_word`, `u256_to_be_min`, and `rlp_put_u256`

* `rlp_encode_word`: unconditional cost `≤ 20` (was `3.44 × 10^10`), returns `w ≤ 9`.
* `u256_to_be_min`: unconditional cost `≤ 72` (was `6.87 × 10^10`), returns `n ≤ 32`.
* `rlp_put_u256`: unconditional cost `≤ 16,490` (was `2.41 × 10^11`), returns `w ≤ 41`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm.RlpPutFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.MemSafe.Rec

variable {σ : Type}

/-! ## Batched `Walk.hFind23` lookups -/

private def rpH23Pairs : List (MlS × Nat) :=
  [(nm "u256_byte_length", 5),
   (nm "u256_limb", 0),
   (nm "heap_mark", 0),
   (nm "alloc", 2),
   (nm "heap_release", 0)]

private theorem rpH23_all :
    rpH23Pairs.all (fun p => Walk.hFind23 p.1 == some p.2) = true := by decide_cbv

private theorem rpH23_cost {f : MlS} {B : Nat} (h : (f, B) ∈ rpH23Pairs) :
    CalleeCost σ guestCtx f B :=
  Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp rpH23_all (f, B) h))

private theorem u256_byte_length_cost : CalleeCost σ guestCtx (nm "u256_byte_length") 5 :=
  rpH23_cost (by decide)
private theorem u256_limb_cost : CalleeCost σ guestCtx (nm "u256_limb") 0 :=
  rpH23_cost (by decide)
private theorem cHeapMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
  rpH23_cost (by decide)
private theorem cAlloc2 : CalleeCost σ guestCtx (nm "alloc") 2 :=
  rpH23_cost (by decide)
private theorem cHeapRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
  rpH23_cost (by decide)

/-! ## Tiny Hoare helpers -/

private theorem hoare_storeByte_none {P : PanSemStateFiniteExact 64 σ → Prop} {a v : ExpHOL 64}
    (hP : ∀ s t, P s → t.locals = s.locals → P t) :
    Hoare σ guestCtx P (.storeByte a v) (fun r t => r = none ∧ P t) := by
  intro s _ hp
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.storeByte a v)]
  dsimp only
  split
  · split
    · split
      · intro _; exact ⟨rfl, hP s _ hp rfl⟩
      · intro htr; exact absurd htr (by simp)
    · intro htr; exact absurd htr (by simp)
  · intro htr; exact absurd htr (by simp)

private theorem hoare_ret_of {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : ValueHOL 64 → Prop} {e : ExpHOL 64}
    (h : ∀ s, P s → ∀ v, ev s e = some v → Q v) :
    Hoare σ guestCtx P (.return e) (fun r _ => ∀ v, r = some (.returned v) → Q v) :=
  hoare_return fun s _ hp v hv v' hv' => by cases hv'; exact h s hp v hv

private theorem hoare_ret_guard {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : ValueHOL 64 → Prop} {c : ExpHOL 64} {br k : ProgHOL 64}
    (hbr : Hoare σ guestCtx (fun s => P s ∧ CondTrue s c) br
      (fun r _ => r ≠ none ∧ ∀ v, r = some (.returned v) → Q v))
    (hk : Hoare σ guestCtx P k (fun r _ => ∀ v, r = some (.returned v) → Q v)) :
    Hoare σ guestCtx P (.seq (.ite c br .skip) k)
      (fun r _ => ∀ v, r = some (.returned v) → Q v) := by
  refine Spec.hoare_seq (R := fun r t => (r = none ∧ P t) ∨
      (r ≠ none ∧ ∀ v, r = some (.returned v) → Q v)) ?_
    (fun _ _ _ hr _ h => (h.resolve_left fun h1 => hr h1.1).2)
    (hoare_pre hk fun _ _ h => (h.resolve_right fun h1 => h1.1 rfl).2)
  exact Spec.hoare_ite
    (hoare_post hbr fun _ _ _ _ h => Or.inr h)
    (hoare_skip fun _ _ h => Or.inl ⟨rfl, h.1⟩)

private theorem hoare_ret_storeByte_return {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : ValueHOL 64 → Prop} {a v e : ExpHOL 64}
    (hP : ∀ s t, P s → t.locals = s.locals → P t)
    (he : ∀ s, P s → ∀ w, ev s e = some w → Q w) :
    Hoare σ guestCtx P (.seq (.storeByte a v) (.return e))
      (fun r _ => r ≠ none ∧ ∀ w, r = some (.returned w) → Q w) := by
  refine Spec.hoare_seq (R := fun r t => r = none ∧ P t)
    (hoare_storeByte_none hP) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  exact hoare_return fun s _ hp w hw => ⟨by simp, fun w' hw' => by cases hw'; exact he s hp.2 w hw⟩

private theorem hoare_while_none_keep {x : MlS} {v : ValueHOL 64} {c : ExpHOL 64} {bd : ProgHOL 64}
    (hbd : Hoare σ guestCtx (fun s => s.locals.lookup x = some v) bd
      (fun r t => r = none ∧ t.locals.lookup x = some v)) :
    Hoare σ guestCtx (fun s => s.locals.lookup x = some v) (.while c bd)
      (fun r t => r = none ∧ t.locals.lookup x = some v) := by
  refine Spec.hoare_while (I := fun s => s.locals.lookup x = some v) (fun _ h => h) ?_
    (fun _ _ hx _ => ⟨rfl, hx⟩)
  refine hoare_post (hoare_pre hbd fun _ _ h => h.1) ?_
  rintro _ _ _ _ ⟨hr, ht⟩
  subst hr
  exact ⟨fun _ => ht, (fun h => by cases h), (fun h => by cases h), (fun _ h => by cases h)⟩

/-! ## 1. `rlp_encode_word`: cost ≤ 20, return ≤ 9 -/

def rewBody : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (lv (nm "w")) (cw 0))
      (.seq (.storeByte (lv (nm "dst")) (cw 128)) (.return (cw 1))) .skip)
    (.seq (.ite (.cmp .lower (lv (nm "w")) (cw 128))
        (.seq (.storeByte (lv (nm "dst")) (lv (nm "w"))) (.return (cw 1))) .skip)
      (.decCall (nm "ll") .one (nm "rlp_be_len") [lv (nm "w")]
        (.seq (.storeByte (lv (nm "dst")) (.op .add [cw 128, lv (nm "ll")]))
          (.seq (callD (nm "rlp_put_be") [.op .add [lv (nm "dst"), cw 1], lv (nm "w"), lv (nm "ll")])
            (.return (.op .add [cw 1, lv (nm "ll")]))))))

theorem code_rew : guestCode (nm "rlp_encode_word") =
    some ([(nm "dst", .one), (nm "w", .one)], rewBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_encode_word =
      (nm "rlp_encode_word", [(nm "dst", .one), (nm "w", .one)], rewBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 123) (by decide)) ⟨_, rfl⟩ h

theorem rlp_encode_word_cost : CalleeCost σ guestCtx (nm "rlp_encode_word") 20 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_rew] at hc
  have hact : actual = rewBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  apply Inv.cost_of_costP_true
  unfold rewBody
  have hcp : Inv.CostP σ guestCtx (fun _ => True)
      (.seq (.ite (.cmp .equal (lv (nm "w")) (cw 0))
          (.seq (.storeByte (lv (nm "dst")) (cw 128)) (.return (cw 1))) .skip)
        (.seq (.ite (.cmp .lower (lv (nm "w")) (cw 128))
            (.seq (.storeByte (lv (nm "dst")) (lv (nm "w"))) (.return (cw 1))) .skip)
          (.decCall (nm "ll") .one (nm "rlp_be_len") [lv (nm "w")]
            (.seq (.storeByte (lv (nm "dst")) (.op .add [cw 128, lv (nm "ll")]))
              (.seq (callD (nm "rlp_put_be") [.op .add [lv (nm "dst"), cw 1], lv (nm "w"), lv (nm "ll")])
                (.return (.op .add [cw 1, lv (nm "ll")])))))))
      (max (0 + 0) 0 + (max (0 + 0) 0 + (1 + 9 + (0 + ((1 + 9 + 0) + 0))))) := by
    refine Inv.costP_seq (R := fun _ => True)
      (Inv.costP_of_cost (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip))
      (fun _ _ _ _ _ => trivial) ?_
    refine Inv.costP_seq (R := fun _ => True)
      (Inv.costP_of_cost (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip))
      (fun _ _ _ _ _ => trivial) ?_
    refine Spec.Mpt.costP_decCall RlpSmall.rlp_be_len_cost RlpSmall.rlp_be_len_spec ?_
    intro s _ _ vs1 _ _ v st hR _
    obtain ⟨ll, rfl, hle⟩ := hR v rfl
    refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "ll") = some (.val (.word ll)))
      (Inv.costP_of_cost (cost_storeByte _ _)) ?_ ?_
    · intro u _ hu _ hr
      have h1 := keepsB_sound (σ := σ) (nm "ll")
        (.storeByte (lv (nm "dst")) (.op .add [cw 128, lv (nm "ll")])) (by decide_cbv) u (Or.inl hr)
      rw [h1, hu]; exact lk_set_self _ _ _
    · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))
      refine Inv.costP_callD RlpSmall.rlp_put_be_small ?_
      intro t _ hll vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, h2⟩ := evs_cons_inv hvs2
      obtain ⟨_, r2, rfl, -, h3⟩ := evs_cons_inv h2
      obtain ⟨c, r3, rfl, hc3, h4⟩ := evs_cons_inv h3
      rw [evs_nil] at h4; cases h4
      rw [show ev t (lv (nm "ll")) = some (.val (.word ll)) from hll] at hc3
      cases hc3
      exact ⟨ll, rfl, hle⟩
  exact hcp.mono (by decide)

theorem rlp_encode_word_spec :
    FunSpec σ guestCtx (nm "rlp_encode_word")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 9) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_rew (by decide) hl
  intro s hs _ r hr v hrv
  subst hrv
  have hbody : Hoare σ guestCtx (fun _ => True) rewBody
      (fun r _ => ∀ v, r = some (.returned v) → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 9) := by
    unfold rewBody
    refine hoare_ret_guard
      (hoare_pre (hoare_ret_storeByte_return (P := fun _ => True) (fun _ _ _ _ => trivial) fun u _ w hw => by
        rw [ev_cw] at hw; cases hw; exact ⟨1, rfl, by decide⟩) fun _ _ _ => trivial) ?_
    refine hoare_ret_guard
      (hoare_pre (hoare_ret_storeByte_return (P := fun _ => True) (fun _ _ _ _ => trivial) fun u _ w hw => by
        rw [ev_cw] at hw; cases hw; exact ⟨1, rfl, by decide⟩) fun _ _ _ => trivial) ?_
    refine hoare_decCallS RlpSmall.rlp_be_len_spec fun t _ _ _ _ _ v _ hR _ _ => ?_
    obtain ⟨ll, rfl, hle⟩ := hR v rfl
    refine Spec.hoare_seq
      (R := fun r u => r = none ∧ u.locals.lookup (nm "ll") = some (.val (.word ll)))
      (hoare_pre (hoare_storeByte_none (fun _ _ hp hl => by rw [hl]; exact hp))
        fun u _ hu => by rw [hu]; exact lk_set_self _ _ _)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine Spec.hoare_seq
      (R := fun r u => r = none ∧ u.locals.lookup (nm "ll") = some (.val (.word ll)))
      (hoare_callD (funSpec_true _) fun u _ hu _ _ _ _ _ _ _ => ⟨rfl, hu.2⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_ret_of fun u hu w hw => ?_
    rw [ev_add2 (ev_cw u 1) (show ev u (lv (nm "ll")) = _ from hu.2)] at hw
    cases hw
    refine ⟨BitVec.ofNat 64 1 + ll, rfl, ?_⟩
    rw [BitVec.toNat_add_of_lt (by simp only [BitVec.toNat_ofNat]; omega)]
    simp only [BitVec.toNat_ofNat]; omega
  exact hbody s hs trivial (by rw [hr]; trivial) v hr

/-! ## 2. `rlp_write_header` return ≤ 9, `rlp_encode_bytes` return ≤ 41 for `n ≤ 32` -/

theorem rlp_write_header_spec :
    FunSpec σ guestCtx (nm "rlp_write_header")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ h : BitVec 64, v = .val (.word h) ∧ h.toNat ≤ 9) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, -, rfl, -, -, -, -, -, -⟩ :=
    lookupCode_three RlpSmall.code_wh (by decide) (by decide) (by decide) hl
  intro s hs _ r hr v hrv
  subst hrv
  have hbody : Hoare σ guestCtx (fun _ => True) RlpSmall.whBody
      (fun r _ => ∀ v, r = some (.returned v) → ∃ h : BitVec 64, v = .val (.word h) ∧ h.toNat ≤ 9) := by
    unfold RlpSmall.whBody
    refine hoare_ret_guard
      (hoare_pre (hoare_ret_storeByte_return (P := fun _ => True) (fun _ _ _ _ => trivial) fun u _ w hw => by
        rw [ev_cw] at hw; cases hw; exact ⟨1, rfl, by decide⟩) fun _ _ _ => trivial) ?_
    refine hoare_decCallS RlpSmall.rlp_be_len_spec fun t _ _ _ _ _ v _ hR _ _ => ?_
    obtain ⟨ll, rfl, hle⟩ := hR v rfl
    refine Spec.hoare_seq
      (R := fun r u => r = none ∧ u.locals.lookup (nm "ll") = some (.val (.word ll)))
      (hoare_pre (hoare_storeByte_none (fun _ _ hp hl => by rw [hl]; exact hp))
        fun u _ hu => by rw [hu]; exact lk_set_self _ _ _)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine Spec.hoare_seq
      (R := fun r u => r = none ∧ u.locals.lookup (nm "ll") = some (.val (.word ll)))
      (hoare_callD (funSpec_true _) fun u _ hu _ _ _ _ _ _ _ => ⟨rfl, hu.2⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_ret_of fun u hu w hw => ?_
    rw [ev_add2 (ev_cw u 1) (show ev u (.var .local (nm "ll")) = _ from hu.2)] at hw
    cases hw
    refine ⟨BitVec.ofNat 64 1 + ll, rfl, ?_⟩
    rw [BitVec.toNat_add_of_lt (by simp only [BitVec.toNat_ofNat]; omega)]
    simp only [BitVec.toNat_ofNat]; omega
  exact hbody s hs trivial (by rw [hr]; trivial) v hr

theorem rlp_encode_bytes_spec_small :
    FunSpec σ guestCtx (nm "rlp_encode_bytes")
      (fun vs _ r _ => ∀ v, r = .returned v →
        ∀ N : BitVec 64, vs[2]? = some (.val (.word N)) → N.toNat ≤ 32 →
        ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 41) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  intro s hs hloc r hr v hrv N hN hN32
  subst hrv
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn0 : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hbody : Hoare σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N))) rebBody
      (fun r _ => ∀ v, r = some (.returned v) → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 41) := by
    unfold rebBody
    refine Spec.hoare_seq
      (R := fun r t => (r = none ∧ t.locals.lookup (nm "n") = some (.val (.word N))) ∨
        (r ≠ none ∧ ∀ v, r = some (.returned v) → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 41))
      ?_ (fun _ _ _ hr _ h => (h.resolve_left fun h1 => hr h1.1).2) ?_
    · refine Spec.hoare_ite ?_ (hoare_skip fun t _ ht => Or.inl ⟨rfl, ht.1⟩)
      refine hoare_dec fun t _ ⟨htn, _⟩ v0 _ _ => ?_
      refine Spec.hoare_ite ?_
        (hoare_skip fun u _ ⟨hu, _⟩ => Or.inl ⟨rfl, by
          show (u.locals.resVarEq (nm "b", t.locals.lookup (nm "b"))).lookup (nm "n") = _
          rw [lookup_resVarEq_ne _ _ (by decide), hu, lk_set_ne _ _ (by decide)]; exact htn⟩)
      exact hoare_post
        (hoare_pre (hoare_ret_storeByte_return (P := fun _ => True) (fun _ _ _ _ => trivial) fun u _ w hw => by
          rw [ev_cw] at hw; cases hw; exact ⟨1, rfl, by decide⟩) fun _ _ _ => trivial)
        fun _ _ _ _ h => Or.inr h
    · refine hoare_decCallS rlp_write_header_spec fun t _ ht _ _ _ v1 _ hR _ _ => ?_
      have hnt : t.locals.lookup (nm "n") = some (.val (.word N)) :=
        (ht.resolve_right fun h1 => h1.1 rfl).2
      obtain ⟨h, rfl, hh9⟩ := hR v1 rfl
      refine Spec.hoare_seq
        (R := fun r u => r = none ∧ u.locals.lookup (nm "h") = some (.val (.word h)) ∧
          u.locals.lookup (nm "n") = some (.val (.word N))) ?_
        (fun _ _ _ hr _ h1 => absurd h1.1 hr) ?_
      · refine hoare_callD (funSpec_true _) fun u _ hu _ _ _ _ _ _ _ => ?_
        subst hu
        exact ⟨rfl, lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hnt⟩
      · refine hoare_ret_of fun u ⟨_, huh, hun⟩ w hw => ?_
        rw [ev_add2 (show ev u (.var .local (nm "h")) = _ from huh)
          (show ev u (.var .local (nm "n")) = _ from hun)] at hw
        cases hw
        refine ⟨h + N, rfl, ?_⟩
        rw [BitVec.toNat_add_of_lt (by omega)]
        omega
  exact hbody s hs hn0 (by rw [hr]; trivial) v hr

/-! ## 3. `u256_byte_length` return ≤ 32, `u256_to_be_min` cost ≤ 72 & return ≤ 32 -/

theorem u256_byte_length_spec :
    FunSpec σ guestCtx (nm "u256_byte_length")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ n : BitVec 64, v = .val (.word n) ∧ n.toNat ≤ 32) := by
  have hB := footS_u256_byte_length (σ := σ) (X := guestCtx) guestCtx_code
  intro vs body callee rs hl s hs hloc r hr v hrv
  subst hrv
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨-, -, A, rfl, hsA, -⟩ := lookupCode_one InitECandidate.Solver.MemSafe.WaveHelpers.code_u256_byte_length hl'
  obtain ⟨a0, a1, a2, a3, rfl⟩ := wv4_of_shape hsA
  have hspec := hB [wv [a0, a1, a2, a3]] body callee rs hl s hs hloc (.returned v) hr ⟨by simp, by simp⟩ trivial
  have hv := hspec.2.2 v rfl a0 a1 a2 a3 rfl
  exact ⟨ubyF a0 a1 a2 a3, hv, ubyF_le a0 a1 a2 a3⟩

private def uminLoopBody : ProgHOL 64 :=
  .dec (nm "pos") .one (.op .sub [.op .sub [lv (nm "len"), cw 1], lv (nm "i")])
    (.decCall (nm "l") .one (nm "u256_limb") [lv (nm "a"), .shift .lsr (lv (nm "pos")) (cw 3)]
      (.seq (.storeByte (.op .add [lv (nm "out"), lv (nm "i")])
          (.op .and [.shift .lsr (lv (nm "l")) (.panop .mul [.op .and [lv (nm "pos"), cw 7], cw 8]), cw 255]))
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))

private def uminBody : ProgHOL 64 :=
  .decCall (nm "len") .one (nm "u256_byte_length") [lv (nm "a")]
    (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "len"))) uminLoopBody)
        (.return (lv (nm "len")))))

private theorem code_umin : guestCode (nm "u256_to_be_min") =
    some ([(nm "a", sh4), (nm "out", .one)], uminBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_u256_to_be_min =
      (nm "u256_to_be_min", [(nm "a", sh4), (nm "out", .one)], uminBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 88) (by decide)) ⟨_, rfl⟩ h

private theorem uminLoopBody_cost : Cost σ guestCtx uminLoopBody 1 := by
  unfold uminLoopBody
  exact (cost_dec (cost_decCall u256_limb_cost
    (cost_seq (cost_storeByte _ _) (cost_assign _ _ _)))).mono (by decide)

theorem u256_to_be_min_cost : CalleeCost σ guestCtx (nm "u256_to_be_min") 72 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_umin] at hc
  have hact : actual = uminBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  apply Inv.cost_of_costP_true
  unfold uminBody
  have hcp : Inv.CostP σ guestCtx (fun _ => True)
      (.decCall (nm "len") .one (nm "u256_byte_length") [lv (nm "a")]
        (.dec (nm "i") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "len"))) uminLoopBody)
            (.return (lv (nm "len"))))))
      (1 + 5 + (33 * (1 + 1) + 0)) := by
    refine Spec.Mpt.costP_decCall u256_byte_length_cost u256_byte_length_spec ?_
    intro s _ _ _ _ _ v _ hR _
    obtain ⟨n, rfl, hn32⟩ := hR v rfl
    refine Inv.costP_dec fun t _ ht val hval _ => ?_
    subst ht; rw [ev_cw] at hval; cases hval
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine Inv.CostP.pre
      (Divm.costP_while_inc_lowerB (I := fun u => u.locals.lookup (nm "len") = some (.val (.word n)))
        (C := 32) (by decide) (fun _ h => h) (Inv.costP_of_cost uminLoopBody_cost)
        (fun u _ hu _ hr => (keepsB_sound (σ := σ) (nm "len") uminLoopBody (by decide_cbv) u (Or.inl hr)).trans hu.1)
        (noContB_sound _ (by decide_cbv))
        (stepsB_sound (nm "i") true uminLoopBody (by decide_cbv)) ?_) ?_
    · intro u hlen hc w hw
      obtain ⟨cw0, hcw0, hne0⟩ := hc
      obtain ⟨w1, w2, h1, h2, hcmp⟩ := cmp_true hcw0 hne0
      rw [show ev u (.var .local (nm "i")) = some (.val (.word w)) from hw] at h1
      rw [show ev u (lv (nm "len")) = some (.val (.word n)) from hlen] at h2
      cases h1; cases h2
      have hlt : w.toNat < n.toNat := by
        simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def, decide_eq_true_eq] at hcmp
        exact hcmp
      omega
    · rintro u _ rfl
      refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        0, lk_set_self _ _ _, by decide⟩
  exact hcp.mono (by omega)

theorem u256_to_be_min_spec :
    FunSpec σ guestCtx (nm "u256_to_be_min")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ n : BitVec 64, v = .val (.word n) ∧ n.toNat ≤ 32) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_umin (by decide) hl
  intro s hs _ r hr v hrv
  subst hrv
  have hbody : Hoare σ guestCtx (fun _ => True) uminBody
      (fun r _ => ∀ v, r = some (.returned v) → ∃ n : BitVec 64, v = .val (.word n) ∧ n.toNat ≤ 32) := by
    unfold uminBody
    refine hoare_decCallS u256_byte_length_spec fun t _ _ _ _ _ v1 _ hR _ _ => ?_
    obtain ⟨n, rfl, hn32⟩ := hR v1 rfl
    refine hoare_dec fun u _ hu _ _ _ => ?_
    refine Spec.hoare_seq
      (R := fun r w => r = none ∧ w.locals.lookup (nm "len") = some (.val (.word n))) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_pre (hoare_while_none_keep (x := nm "len") (v := .val (.word n)) ?_)
        fun w _ hw => by rw [hw, hu, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
      unfold uminLoopBody
      refine hoare_dec fun w1 _ hw1 _ _ _ => ?_
      refine hoare_decCallS (funSpec_true _) fun w2 _ hw2 _ _ _ _ _ _ _ _ => ?_
      have hlen2 : w2.locals.lookup (nm "len") = some (.val (.word n)) := by
        rw [hw2, lk_set_ne _ _ (by decide)]; exact hw1
      refine Spec.hoare_seq
        (R := fun r w3 => r = none ∧ w3.locals.lookup (nm "len") = some (.val (.word n)))
        (hoare_pre (hoare_storeByte_none (fun _ _ hp hl => by rw [hl]; exact hp))
          fun w3 _ hw3 => by rw [hw3, lk_set_ne _ _ (by decide)]; exact hlen2)
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      refine hoare_assign fun w3 _ hw3 _ _ _ => ⟨rfl, ?_⟩
      show (((setVarHOLFinite (nm "i") _ w3).locals.resVarEq (nm "l", w2.locals.lookup (nm "l"))).resVarEq
        (nm "pos", w1.locals.lookup (nm "pos"))).lookup (nm "len") = _
      rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide),
        lk_set_ne _ _ (by decide)]
      exact hw3.2
    · refine hoare_ret_of fun w ⟨_, hlen⟩ wv hwv => ?_
      rw [show ev w (lv (nm "len")) = some (.val (.word n)) from hlen] at hwv
      cases hwv
      exact ⟨n, rfl, hn32⟩
  exact hbody s hs trivial (by rw [hr]; trivial) v hr

/-! ## 4. `rlp_put_u256`: cost ≤ 16,490, return ≤ 41 -/

theorem code_rlp_put_u256 : guestCode (nm "rlp_put_u256") =
    some ([(nm "dst", .one), (nm "v", sh4)], putUBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_put_u256 =
      (nm "rlp_put_u256", [(nm "dst", .one), (nm "v", sh4)], putUBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 228) (by decide)) ⟨_, rfl⟩ h

abbrev bRlpPutU256Fast : Nat := 16490

theorem rlp_put_u256_cost : CalleeCost σ guestCtx (nm "rlp_put_u256") bRlpPutU256Fast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_rlp_put_u256] at hc
  have hact : actual = putUBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  apply Inv.cost_of_costP_true
  unfold putUBody
  have hcp : Inv.CostP σ guestCtx (fun _ => True)
      (.decCall (nm "mark") .one (nm "heap_mark") []
        (.decCall (nm "tmp") .one (nm "alloc") [cw 32]
          (.decCall (nm "n") .one (nm "u256_to_be_min") [lv (nm "v"), lv (nm "tmp")]
            (.decCall (nm "w") .one (nm "rlp_encode_bytes") [lv (nm "dst"), lv (nm "tmp"), lv (nm "n")]
              (.seq (.call (some (none, none)) (nm "heap_release") [lv (nm "mark")])
                (.return (lv (nm "w"))))))))
      (1 + 0 + (1 + 2 + (1 + 72 + (1 + RlpSmall.rebSmallPrice + ((1 + 0 + 0) + 0))))) := by
    refine Spec.Mpt.costP_decCall cHeapMark (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
    refine Spec.Mpt.costP_decCall cAlloc2 (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
    refine Spec.Mpt.costP_decCall u256_to_be_min_cost u256_to_be_min_spec fun _ _ _ _ _ _ v _ hR _ => ?_
    obtain ⟨n, rfl, hn32⟩ := hR v rfl
    refine FourthConditionalCallCost.costP_decCall RlpSmall.rlp_encode_bytes_small_cost ?_
      (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
    · rintro u _ rfl vs' hvs' _
      obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
      obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
      obtain ⟨c, r3, rfl, hc3, h3⟩ := evs_cons_inv h2
      rw [evs_nil] at h3; cases h3
      rw [ev_lv, lk_set_self] at hc3; cases hc3
      exact ⟨n, rfl, by omega⟩
    · exact Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) cHeapRel (by intro _ _ _ _ h; cases h))
        (cost_return _))
  exact hcp.mono (by decide)

abbrev bRlpPutU256Tiny : Nat := 120

theorem rlp_put_u256_tiny_cost : CalleeCost σ guestCtx (nm "rlp_put_u256") bRlpPutU256Tiny := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_rlp_put_u256] at hc
  have hact : actual = putUBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  apply Inv.cost_of_costP_true
  unfold putUBody
  have hcp : Inv.CostP σ guestCtx (fun _ => True)
      (.decCall (nm "mark") .one (nm "heap_mark") []
        (.decCall (nm "tmp") .one (nm "alloc") [cw 32]
          (.decCall (nm "n") .one (nm "u256_to_be_min") [lv (nm "v"), lv (nm "tmp")]
            (.decCall (nm "w") .one (nm "rlp_encode_bytes") [lv (nm "dst"), lv (nm "tmp"), lv (nm "n")]
              (.seq (.call (some (none, none)) (nm "heap_release") [lv (nm "mark")])
                (.return (lv (nm "w"))))))))
      (1 + 0 + (1 + 2 + (1 + 72 + (1 + RlpSmall.rebTinyPrice + ((1 + 0 + 0) + 0))))) := by
    refine Spec.Mpt.costP_decCall cHeapMark (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
    refine Spec.Mpt.costP_decCall cAlloc2 (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => ?_
    refine Spec.Mpt.costP_decCall u256_to_be_min_cost u256_to_be_min_spec fun _ _ _ _ _ _ v _ hR _ => ?_
    obtain ⟨n, rfl, hn32⟩ := hR v rfl
    refine FourthConditionalCallCost.costP_decCall RlpSmall.rlp_encode_bytes_tiny_cost ?_
      (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
    · rintro u _ rfl vs' hvs' _
      obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
      obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
      obtain ⟨c, r3, rfl, hc3, h3⟩ := evs_cons_inv h2
      rw [evs_nil] at h3; cases h3
      rw [ev_lv, lk_set_self] at hc3; cases hc3
      exact ⟨n, rfl, by omega⟩
    · exact Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) cHeapRel (by intro _ _ _ _ h; cases h))
        (cost_return _))
  exact hcp.mono (by decide)

theorem rlp_put_u256_spec :
    FunSpec σ guestCtx (nm "rlp_put_u256")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 41) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_rlp_put_u256 (by decide) hl
  intro s hs _ r hr v hrv
  subst hrv
  have hbody : Hoare σ guestCtx (fun _ => True) putUBody
      (fun r _ => ∀ v, r = some (.returned v) → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 41) := by
    unfold putUBody
    refine hoare_decCallS (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
    refine hoare_decCallS (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
    refine hoare_decCallS u256_to_be_min_spec fun _ _ _ _ _ _ v1 _ hR _ _ => ?_
    obtain ⟨n, rfl, hn32⟩ := hR v1 rfl
    refine hoare_decCallS rlp_encode_bytes_spec_small fun t _ ht vs' hvs' _ v2 _ hR2 _ _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨c, r3, rfl, hc3, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    rw [ht, ev_lv, lk_set_self] at hc3; cases hc3
    obtain ⟨w, rfl, hw41⟩ := hR2 v2 rfl n rfl hn32
    refine Spec.hoare_seq
      (R := fun r u => r = none ∧ u.locals.lookup (nm "w") = some (.val (.word w)))
      (hoare_callD (funSpec_true _) fun u _ hu _ _ _ _ _ _ _ => by
        subst hu; exact ⟨rfl, lk_set_self _ _ _⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_ret_of fun u ⟨_, huw⟩ wv hwv => ?_
    rw [show ev u (lv (nm "w")) = some (.val (.word w)) from huw] at hwv
    cases hwv
    exact ⟨w, rfl, hw41⟩
  exact hbody s hs trivial (by rw [hr]; trivial) v hr

#print axioms rlp_encode_word_cost
#print axioms rlp_encode_word_spec
#print axioms u256_to_be_min_cost
#print axioms u256_to_be_min_spec
#print axioms rlp_put_u256_cost
#print axioms rlp_put_u256_spec

end InitECandidate.Solver.Bnm.RlpPutFast
