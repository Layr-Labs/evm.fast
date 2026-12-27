import InitECandidate.Solver.MemSafe.Ptx.PtVal
import InitECandidate.Solver.MemSafe.Ptx.PtD13
import InitECandidate.Solver.Spec.FootprintGuest
import InitECandidate.Solver.Spec.Fq12.MwFq
import InitECandidate.Solver.Spec.Inv.HtabCode
import InitECandidate.Solver.Spec.Inv.HtabSet
import InitECandidate.Solver.Spec.Inv.HtabFind

/-!
# Authorization-list bound from `validate_transaction` (`M6/ValTxAuth.lean`)

Proves that whenever `validate_transaction(tx, sender)` returns normally on a set-code
transaction (`tx[0] = 4`) whose `data_n < 2^32`, `al_n < 2^31`, `nsS < 2^30`, `auths_n < 2^28`,
no 64-bit arithmetic in `calculate_intrinsic_cost` wraps, so
`12000 + 7816 * auths_n ≤ regular ≤ 16777216`, hence **`auths_n ≤ 2144`**!

Also proves `tx_is_setcode(tx) ≠ 0 → rd s.memory (tx + 0) = 4`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.ValTxAuth
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

/-! ## Helpers -/

private theorem nsS_mono (m : Mem) (P : BitVec 64) : ∀ a b, a ≤ b → nsS m P a ≤ nsS m P b
  | a, 0, h => by
      have ha : a = 0 := by omega
      rw [ha]
  | a, b + 1, h => by
      by_cases hab : a ≤ b
      · exact (nsS_mono m P a b hab).trans (by simp only [nsS]; omega)
      · have ha : a = b + 1 := by omega
        rw [ha]

private theorem ev_add5_eq {s : State σ} {e1 e2 e3 e4 e5 : ExpHOL 64} {w1 w2 w3 w4 w5 : BitVec 64}
    (h1 : ev s e1 = some (.val (.word w1))) (h2 : ev s e2 = some (.val (.word w2)))
    (h3 : ev s e3 = some (.val (.word w3))) (h4 : ev s e4 = some (.val (.word w4)))
    (h5 : ev s e5 = some (.val (.word w5))) :
    ev s (.op .add [e1, e2, e3, e4, e5]) = some (.val (.word (w1 + w2 + w3 + w4 + w5))) := by
  have hevs : evs s [e1, e2, e3, e4, e5] =
      some [.val (.word w1), .val (.word w2), .val (.word w3), .val (.word w4), .val (.word w5)] :=
    evs_cons h1 (evs_cons h2 (evs_cons h3 (evs_cons h4 (evs_cons h5 evs_nil))))
  simp only [ev, evalHOLExact, hevs]
  change (wordOpHOL .add [w1, w2, w3, w4, w5]).map
    (fun w => ValueHOL.val (HolWordLab.word w)) = _
  simp only [wordOpHOL, wordOp, List.foldr, Option.map_some, Option.some.injEq,
    ValueHOL.val.injEq, HolWordLab.word.injEq]
  bv_omega

private theorem ev_add3_eq {s : State σ} {e1 e2 e3 : ExpHOL 64} {w1 w2 w3 : BitVec 64}
    (h1 : ev s e1 = some (.val (.word w1))) (h2 : ev s e2 = some (.val (.word w2)))
    (h3 : ev s e3 = some (.val (.word w3))) :
    ev s (.op .add [e1, e2, e3]) = some (.val (.word (w1 + w2 + w3))) := by
  have hevs : evs s [e1, e2, e3] = some [.val (.word w1), .val (.word w2), .val (.word w3)] :=
    evs_cons h1 (evs_cons h2 (evs_cons h3 evs_nil))
  simp only [ev, evalHOLExact, hevs]
  change (wordOpHOL .add [w1, w2, w3]).map
    (fun w => ValueHOL.val (HolWordLab.word w)) = _
  simp only [wordOpHOL, wordOp, List.foldr, Option.map_some, Option.some.injEq,
    ValueHOL.val.injEq, HolWordLab.word.injEq]
  bv_omega

private theorem ev_mul2_eq {s : State σ} {e1 e2 : ExpHOL 64} {w1 w2 : BitVec 64}
    (h1 : ev s e1 = some (.val (.word w1))) (h2 : ev s e2 = some (.val (.word w2))) :
    ev s (.panop .mul [e1, e2]) = some (.val (.word (w1 * w2))) := by
  have hevs : evs s [e1, e2] = some [.val (.word w1), .val (.word w2)] :=
    evs_cons h1 (evs_cons h2 evs_nil)
  simp only [ev, evalHOLExact, hevs]
  rfl

private theorem ev_load_word {s : State σ} {a : ExpHOL 64} {addr : BitVec 64} {v : ValueHOL 64}
    (ha : ev s a = some (.val (.word addr))) (hv : ev s (.load .one a) = some v) :
    v = .val (.word (rd s.memory addr)) := by
  obtain ⟨addr', ha', -, rfl⟩ := Spec.ev_load_one hv
  rw [ha] at ha'
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha'
  subst ha'
  rfl

private theorem lower_true_lt {s : State σ} {e1 e2 : ExpHOL 64} {w1 w2 : BitVec 64}
    (h1 : ev s e1 = some (.val (.word w1))) (h2 : ev s e2 = some (.val (.word w2)))
    (hc : CondTrue s (.cmp .lower e1 e2)) : w1.toNat < w2.toNat := by
  obtain ⟨w, hw, hne⟩ := hc
  obtain ⟨a, b, ha, hb, hcmp⟩ := cmp_true hw hne
  rw [h1] at ha; rw [h2] at hb
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha hb
  subst ha hb
  simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def] using hcmp

/-- Clean seq combinator when the first command only exits normally (`ro = none`). -/
private theorem hseq_norm {P P1 : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {a b : ProgHOL 64}
    (ha : Hoare σ guestCtx P a (fun ro t => ro = none ∧ P1 t))
    (hb : Hoare σ guestCtx P1 b Q) :
    Hoare σ guestCtx P (.seq a b) Q :=
  Spec.hoare_seq ha (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre hb (fun _ _ h => h.2))

/-! ## 1. `tx_is_setcode` value spec -/

private def isscBody : ProgHOL 64 :=
  .seq
    (.ite (.cmp .equal (.load .one (.op .add [lv (nm "tx"), cw 0])) (cw 4))
      (.return (cw 1)) .skip)
    (.return (cw 0))

private theorem code_issc :
    guestCode (nm "tx_is_setcode") = some ([(nm "tx", .one)], isscBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_is_setcode =
      (nm "tx_is_setcode", [(nm "tx", .one)], isscBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 866) (by decide)) ⟨_, rfl⟩ h

theorem tx_is_setcode_val :
    FunSpec σ guestCtx (nm "tx_is_setcode")
      (fun vs s r _ => ∀ tx v, vs = [.val (.word tx)] → r = .returned (.val (.word v)) →
        v ≠ 0 → rd s.memory (tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4) := by
  intro vs body callee rs hl s hs hloc r hr tx v hvs hret hne
  subst hvs hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, hvs1, -, hA⟩ := lookupCode_one code_issc hl
  simp only [List.cons.injEq, and_true] at hvs1
  subst hvs1
  have htx : s.locals.lookup (nm "tx") = some (.val (.word tx)) := by rw [hloc]; exact hA
  let Q : Option (PanSemResultExact 64) → State σ → Prop := fun ro _ =>
    ro = some (.returned (.val (.word v))) → rd s.memory (tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4
  have hH : Hoare σ guestCtx (fun t => t = s) isscBody Q := by
    unfold isscBody
    refine Spec.hoare_seq (R := fun ro t => (ro = none ∧ t = s) ∨
        (ro = some (.returned (.val (.word (BitVec.ofNat 64 1)))) ∧
          rd s.memory (tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4)) ?_ ?_ ?_
    · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, ht⟩)
      · refine hoare_return fun t _ ⟨ht, hc⟩ rv hrv => ?_
        subst ht
        rw [ev_cw] at hrv; cases hrv
        obtain ⟨w, hw, hwn⟩ := hc
        obtain ⟨a, b, ha, hb, hcmp⟩ := cmp_true hw hwn
        have htx' : ev t (.op .add [lv (nm "tx"), cw 0]) = some (.val (.word (tx + BitVec.ofNat 64 0))) :=
          ev_add2 (ev_lv_eq htx) (ev_cw t 0)
        have hld := ev_load_word htx' ha
        rw [ev_cw] at hb
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hld hb
        subst hld hb
        exact Or.inr ⟨rfl, by simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] using hcmp⟩
    · intro ro t _ hr _ h hro
      rcases h with ⟨h0, _⟩ | ⟨_, h4⟩
      · exact absurd h0 hr
      · exact h4
    · refine hoare_pre (hoare_return fun t _ ht rv hrv hro => ?_)
        (fun t _ h => h.elim And.right (fun ⟨h1, _⟩ => by cases h1))
      rw [ev_cw] at hrv
      cases hrv
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hro
      exact absurd hro.symm hne
  exact hH s hs rfl (by rw [hr]; trivial) hr

/-! ## 2. `count_tokens_in_data` value spec -/

private def ctdLoopBody : ProgHOL 64 :=
  .seq
    (.ite (.cmp .equal (.loadByte (.op .add [lv (nm "p"), lv (nm "i")])) (cw 0))
      (.assign .local (nm "zeros") (.op .add [lv (nm "zeros"), cw 1])) .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

private def ctdBody : ProgHOL 64 :=
  .dec (nm "zeros") .one (cw 0)
    (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) ctdLoopBody)
        (.return (.op .add [lv (nm "zeros"), .panop .mul [.op .sub [lv (nm "n"), lv (nm "zeros")], cw 4]]))))

private theorem code_ctd :
    guestCode (nm "count_tokens_in_data") = some ([(nm "p", .one), (nm "n", .one)], ctdBody, .one) := by
  have hm := List.getElem_mem (l := Guest.Software.guestAst) (n := 344) (by decide)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

theorem ctd_val :
    FunSpec σ guestCtx (nm "count_tokens_in_data")
      (fun vs s r st => ∀ p n v, vs = [.val (.word p), .val (.word n)] → r = .returned v →
        n.toNat < 2 ^ 32 → st.memory = s.memory ∧ ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 4 * n.toNat) := by
  intro vs body callee rs hl s hs hloc r hr p n v hvs hret hn
  subst hvs hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hvs1, -, -, hA, hB⟩ := lookupCode_two code_ctd (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs1
  obtain ⟨rfl, rfl⟩ := hvs1
  have hn0 : s.locals.lookup (nm "n") = some (.val (.word n)) := by rw [hloc]; exact hB
  let I (t : State σ) : Prop :=
    t.memory = s.memory ∧ t.locals.lookup (nm "n") = some (.val (.word n)) ∧
    ∃ z i : BitVec 64, t.locals.lookup (nm "zeros") = some (.val (.word z)) ∧
      t.locals.lookup (nm "i") = some (.val (.word i)) ∧ z.toNat ≤ i.toNat ∧ i.toNat ≤ n.toNat
  let Q (ro : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
    ro = some (.returned v) → t.memory = s.memory ∧ ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 4 * n.toNat
  have hStep : Hoare σ guestCtx (fun t => I t ∧ CondTrue t (.cmp .lower (lv (nm "i")) (lv (nm "n"))))
      ctdLoopBody (fun ro t => ro = none ∧ I t) := by
    unfold ctdLoopBody
    let I1 (t : State σ) : Prop :=
      t.memory = s.memory ∧ t.locals.lookup (nm "n") = some (.val (.word n)) ∧
      ∃ z i : BitVec 64, t.locals.lookup (nm "zeros") = some (.val (.word z)) ∧
        t.locals.lookup (nm "i") = some (.val (.word i)) ∧ z.toNat ≤ i.toNat + 1 ∧ i.toNat < n.toNat
    refine hseq_norm (P1 := I1) ?_ ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_assign fun t _ ⟨⟨⟨hm, hln, z, i, hz, hi, hzi, hin⟩, hc⟩, _⟩ val hval _ => ?_
        have hlt := lower_true_lt (ev_lv_eq hi) (ev_lv_eq hln) hc
        rw [ev_add2 (ev_lv_eq hz) (ev_cw t 1)] at hval
        cases hval
        refine ⟨rfl, hm, by rw [lk_set_ne _ _ (by decide)]; exact hln, z + BitVec.ofNat 64 1, i,
          lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hi, ?_, hlt⟩
        rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
        omega
      · refine hoare_skip fun t _ ⟨⟨⟨hm, hln, z, i, hz, hi, hzi, hin⟩, hc⟩, _⟩ => ?_
        have hlt := lower_true_lt (ev_lv_eq hi) (ev_lv_eq hln) hc
        exact ⟨rfl, hm, hln, z, i, hz, hi, by omega, hlt⟩
    · refine hoare_assign fun t _ ⟨hm, hln, z, i, hz, hi, hzi, hlt⟩ val hval _ => ?_
      rw [ev_add2 (ev_lv_eq hi) (ev_cw t 1)] at hval
      cases hval
      refine ⟨rfl, hm, by rw [lk_set_ne _ _ (by decide)]; exact hln, z, i + BitVec.ofNat 64 1,
        by rw [lk_set_ne _ _ (by decide)]; exact hz, lk_set_self _ _ _, ?_, ?_⟩
      · rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]; omega
      · rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]; omega
  have hWhile : Hoare σ guestCtx I (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) ctdLoopBody)
      (fun ro t => ro = none ∧ I t) := by
    refine hoare_while (I := I) (fun _ h => h) ?_ (fun _ _ hI _ => ⟨rfl, hI⟩)
    exact hoare_post hStep fun ro t _ _ h => ⟨fun _ => h.2, fun hc => (by rw [hc] at h; cases h.1),
      fun hb => (by rw [hb] at h; cases h.1), fun rv hr => (by rw [hr] at h; cases h.1)⟩
  have hH : Hoare σ guestCtx (fun t => t = s) ctdBody Q := by
    unfold ctdBody
    refine hoare_dec fun t0 _ ht0 v0 hv0 _ => ?_
    subst ht0
    rw [ev_cw] at hv0; cases hv0
    refine hoare_dec fun t1 _ ht1 v1 hv1 _ => ?_
    subst ht1
    rw [ev_cw] at hv1; cases hv1
    have hI0 : I (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "zeros") (.val (.word (BitVec.ofNat 64 0))) t0)) := by
      refine ⟨rfl, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn0,
        BitVec.ofNat 64 0, BitVec.ofNat 64 0, by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        lk_set_self _ _ _, le_rfl, Nat.zero_le _⟩
    refine hseq_norm (hoare_pre hWhile (fun t _ ht => by subst ht; exact hI0)) ?_
    refine hoare_return fun t _ ⟨hm, hln, z, i, hz, hi, hzi, hin⟩ rv hrv hro => ?_
    have hsub : ev t (.op .sub [lv (nm "n"), lv (nm "zeros")]) = some (.val (.word (n - z))) :=
      ev_sub2 (ev_lv_eq hln) (ev_lv_eq hz)
    have hmul : ev t (.panop .mul [.op .sub [lv (nm "n"), lv (nm "zeros")], cw 4]) =
        some (.val (.word ((n - z) * BitVec.ofNat 64 4))) :=
      ev_mul2_eq hsub (ev_cw t 4)
    have hadd : ev t (.op .add [lv (nm "zeros"), .panop .mul [.op .sub [lv (nm "n"), lv (nm "zeros")], cw 4]]) =
        some (.val (.word (z + (n - z) * BitVec.ofNat 64 4))) :=
      ev_add2 (ev_lv_eq hz) hmul
    rw [hadd] at hrv; cases hrv
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hro
    refine ⟨hm, z + (n - z) * BitVec.ofNat 64 4, hro.symm, ?_⟩
    have hsubN : (n - z).toNat = n.toNat - z.toNat := by
      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; omega)]
    have hmulN : ((n - z) * BitVec.ofNat 64 4).toNat = (n.toNat - z.toNat) * 4 := by
      rw [BitVec.toNat_mul, hsubN, show (BitVec.ofNat 64 4).toNat = 4 from rfl,
        Nat.mod_eq_of_lt (by omega)]
    rw [BitVec.toNat_add, hmulN, Nat.mod_eq_of_lt (by omega)]
    omega
  exact hH s hs rfl (by rw [hr]; trivial) hr

/-! ## 3. `calculate_intrinsic_cost` value spec (split into modular Hoare lemmas) -/

private def cicAlBody : ProgHOL 64 :=
  .dec (nm "ns") .one (.load .one (.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 24], cw 16]))
    (.seq
      (.assign .local (nm "access_list_cost")
        (.op .add [lv (nm "access_list_cost"), .op .sub [cw 3000, cw 100],
          .panop .mul [lv (nm "ns"), .op .sub [cw 2100, cw 100]]]))
      (.seq
        (.assign .local (nm "tokens_in_access_list")
          (.op .add [lv (nm "tokens_in_access_list"), cw 80, .panop .mul [lv (nm "ns"), cw 128]]))
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))))

private def cicAlLoop : ProgHOL 64 :=
  .while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) cicAlBody

private def cicAlIte : ProgHOL 64 :=
  .ite (.cmp .notEqual (.load .one (.op .add [lv (nm "tx"), cw 0])) (cw 0))
    (.dec (nm "recs") .one (.load .one (.op .add [lv (nm "tx"), cw 208]))
      (.dec (nm "n") .one (.load .one (.op .add [lv (nm "tx"), cw 216]))
        (.dec (nm "i") .one (cw 0) cicAlLoop)))
    .skip

private def cicAfterAl : ProgHOL 64 :=
  .seq
    (.assign .local (nm "access_list_cost")
      (.op .add [lv (nm "access_list_cost"), .panop .mul [lv (nm "tokens_in_access_list"), cw 16]]))
    (.dec (nm "auth_regular_gas") .one (cw 0)
      (.seq
        (.ite (.cmp .equal (.load .one (.op .add [lv (nm "tx"), cw 0])) (cw 4))
          (.assign .local (nm "auth_regular_gas")
            (.panop .mul [cw 7816, .load .one (.op .add [lv (nm "tx"), cw 280])]))
          .skip)
        (.dec (nm "floor_tokens_in_calldata") .one (.panop .mul [lv (nm "data_n"), cw 4])
          (.dec (nm "total_floor_tokens") .one (.op .add [lv (nm "floor_tokens_in_calldata"), lv (nm "tokens_in_access_list")])
            (.dec (nm "base_regular_gas") .one (.op .add [cw 12000, lv (nm "recipient_regular_gas")])
              (.dec (nm "regular") .one
                (.op .add [lv (nm "base_regular_gas"), lv (nm "init_code_gas"), lv (nm "data_cost"),
                  lv (nm "access_list_cost"), lv (nm "auth_regular_gas")])
                (.dec (nm "floor") .one
                  (.op .add [.panop .mul [lv (nm "total_floor_tokens"), cw 16], lv (nm "base_regular_gas")])
                  (.return (.rstruct [lv (nm "regular"), cw 0, lv (nm "floor")])))))))))

private def cicToIte : ProgHOL 64 :=
  .ite (.cmp .equal (lv (nm "to")) (cw 0))
    (.seq
      (.assign .local (nm "recipient_regular_gas") (cw 12000))
      (.assign .local (nm "init_code_gas")
        (.panop .mul [cw 2, .shift .lsr (.op .add [lv (nm "data_n"), cw 31]) (cw 5)])))
    (.decCall (nm "is_self_transfer") .one (nm "memeq") [lv (nm "to"), lv (nm "sender"), cw 20]
      (.ite (.cmp .equal (lv (nm "is_self_transfer")) (cw 0))
        (.seq
          (.assign .local (nm "recipient_regular_gas") (cw 3000))
          (.ite (.cmp .equal (lv (nm "value_zero")) (cw 0))
            (.assign .local (nm "recipient_regular_gas") (.op .add [lv (nm "recipient_regular_gas"), cw 6000]))
            .skip))
        .skip))

private def cicBody : ProgHOL 64 :=
  .dec (nm "data") .one (.load .one (.op .add [lv (nm "tx"), cw 192]))
    (.dec (nm "data_n") .one (.load .one (.op .add [lv (nm "tx"), cw 200]))
      (.decCall (nm "tokens_in_calldata") .one (nm "count_tokens_in_data") [lv (nm "data"), lv (nm "data_n")]
        (.dec (nm "data_cost") .one (.panop .mul [lv (nm "tokens_in_calldata"), cw 4])
          (.dec (nm "to") .one (.load .one (.op .add [lv (nm "tx"), cw 152]))
            (.decCall (nm "value_zero") .one (nm "u256_is_zero")
              [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "tx"), cw 160])]
              (.dec (nm "recipient_regular_gas") .one (cw 0)
                (.dec (nm "init_code_gas") .one (cw 0)
                  (.seq cicToIte
                    (.dec (nm "access_list_cost") .one (cw 0)
                      (.dec (nm "tokens_in_access_list") .one (cw 0)
                        (.seq cicAlIte cicAfterAl)))))))))))

private theorem code_cic :
    guestCode (nm "calculate_intrinsic_cost") =
      some ([(nm "tx", .one), (nm "sender", .one)], cicBody, .comb [.one, .one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_calculate_intrinsic_cost =
      (nm "calculate_intrinsic_cost", [(nm "tx", .one), (nm "sender", .one)], cicBody, .comb [.one, .one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 345) (by decide)) ⟨_, rfl⟩ h

private theorem funSpec_u256_is_zero_mw :
    FunSpec σ guestCtx (nm "u256_is_zero") (fun _ s _ t => t.memory = s.memory) :=
  Spec.Fq12.funSpec_fq_mw guestCtx_code (by decide_cbv)

private def AfterTo (m0 : Mem) (tx data_n : BitVec 64) (t : State σ) : Prop :=
  t.memory = m0 ∧
  t.locals.lookup (nm "tx") = some (.val (.word tx)) ∧
  t.locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
  (∃ dc : BitVec 64, t.locals.lookup (nm "data_cost") = some (.val (.word dc)) ∧ dc.toNat < 2 ^ 36) ∧
  (∃ rrg : BitVec 64, t.locals.lookup (nm "recipient_regular_gas") = some (.val (.word rrg)) ∧ rrg.toNat ≤ 12000) ∧
  (∃ icg : BitVec 64, t.locals.lookup (nm "init_code_gas") = some (.val (.word icg)) ∧ icg.toNat < 2 ^ 29)

private def AfterAl (m0 : Mem) (tx data_n : BitVec 64) (t : State σ) : Prop :=
  AfterTo m0 tx data_n t ∧
  (∃ alc : BitVec 64, t.locals.lookup (nm "access_list_cost") = some (.val (.word alc)) ∧ alc.toNat < 2 ^ 44) ∧
  (∃ tial : BitVec 64, t.locals.lookup (nm "tokens_in_access_list") = some (.val (.word tial)) ∧ tial.toNat < 2 ^ 40)

private theorem afterTo_resVar {m0 : Mem} {tx data_n : BitVec 64} {t : State σ} {x : MlS}
    {ov : Option (ValueHOL 64)}
    (h1 : x ≠ nm "tx") (h2 : x ≠ nm "data_n") (h3 : x ≠ nm "data_cost")
    (h4 : x ≠ nm "recipient_regular_gas") (h5 : x ≠ nm "init_code_gas")
    (hAT : AfterTo m0 tx data_n t) :
    AfterTo m0 tx data_n { t with locals := t.locals.resVarEq (x, ov) } := by
  obtain ⟨hm, htx, hdnL, ⟨dc, hdc, hdcB⟩, ⟨rrg, hrrg, hrrgB⟩, ⟨icg, hicg, hicgB⟩⟩ := hAT
  exact ⟨hm, by rw [Spec.lookup_resVarEq_ne _ _ h1]; exact htx,
    by rw [Spec.lookup_resVarEq_ne _ _ h2]; exact hdnL,
    ⟨dc, by rw [Spec.lookup_resVarEq_ne _ _ h3]; exact hdc, hdcB⟩,
    ⟨rrg, by rw [Spec.lookup_resVarEq_ne _ _ h4]; exact hrrg, hrrgB⟩,
    ⟨icg, by rw [Spec.lookup_resVarEq_ne _ _ h5]; exact hicg, hicgB⟩⟩

private theorem afterAl_resVar {m0 : Mem} {tx data_n : BitVec 64} {t : State σ} {x : MlS}
    {ov : Option (ValueHOL 64)}
    (h1 : x ≠ nm "tx") (h2 : x ≠ nm "data_n") (h3 : x ≠ nm "data_cost")
    (h4 : x ≠ nm "recipient_regular_gas") (h5 : x ≠ nm "init_code_gas")
    (h6 : x ≠ nm "access_list_cost") (h7 : x ≠ nm "tokens_in_access_list")
    (hAl : AfterAl m0 tx data_n t) :
    AfterAl m0 tx data_n { t with locals := t.locals.resVarEq (x, ov) } := by
  obtain ⟨hAT, ⟨alc, halc, halcB⟩, ⟨tial, htial, htialB⟩⟩ := hAl
  exact ⟨afterTo_resVar h1 h2 h3 h4 h5 hAT,
    ⟨alc, by rw [Spec.lookup_resVarEq_ne _ _ h6]; exact halc, halcB⟩,
    ⟨tial, by rw [Spec.lookup_resVarEq_ne _ _ h7]; exact htial, htialB⟩⟩

private theorem afterTo_setVar {m0 : Mem} {tx data_n : BitVec 64} {t : State σ} {x : MlS} {val : ValueHOL 64}
    (h1 : nm "tx" ≠ x) (h2 : nm "data_n" ≠ x) (h3 : nm "data_cost" ≠ x)
    (h4 : nm "recipient_regular_gas" ≠ x) (h5 : nm "init_code_gas" ≠ x)
    (hAT : AfterTo m0 tx data_n t) :
    AfterTo m0 tx data_n (setVarHOLFinite x val t) := by
  obtain ⟨hm, htx, hdnL, ⟨dc, hdc, hdcB⟩, ⟨rrg, hrrg, hrrgB⟩, ⟨icg, hicg, hicgB⟩⟩ := hAT
  exact ⟨hm, by rw [lk_set_ne _ _ h1.symm]; exact htx,
    by rw [lk_set_ne _ _ h2.symm]; exact hdnL,
    ⟨dc, by rw [lk_set_ne _ _ h3.symm]; exact hdc, hdcB⟩,
    ⟨rrg, by rw [lk_set_ne _ _ h4.symm]; exact hrrg, hrrgB⟩,
    ⟨icg, by rw [lk_set_ne _ _ h5.symm]; exact hicg, hicgB⟩⟩

private theorem cicAfterAl_hoare {m0 : Mem} {tx data_n : BitVec 64}
    (hty : rd m0 (tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4)
    (hauth : (rd m0 (tx + BitVec.ofNat 64 280)).toNat < 2 ^ 28) :
    Hoare σ guestCtx (AfterAl m0 tx data_n) cicAfterAl
      (fun ro _ => ∀ v, ro = some (.returned v) →
        ∃ a b c : BitVec 64, v = wv [a, b, c] ∧ 12000 + 7816 * (rd m0 (tx + BitVec.ofNat 64 280)).toNat ≤ a.toNat) := by
  set auths_n := rd m0 (tx + BitVec.ofNat 64 280)
  unfold cicAfterAl
  refine hseq_norm (P1 := fun t => AfterTo m0 tx data_n t ∧
      (∃ alc : BitVec 64, t.locals.lookup (nm "access_list_cost") = some (.val (.word alc)) ∧ alc.toNat < 2 ^ 45) ∧
      (∃ tial : BitVec 64, t.locals.lookup (nm "tokens_in_access_list") = some (.val (.word tial)) ∧ tial.toNat < 2 ^ 40))
    ?_ ?_
  · refine hoare_assign fun t _ ⟨hAT, ⟨alc, halc, halcB⟩, ⟨tial, htial, htialB⟩⟩ val hval _ => ?_
    rw [ev_add2 (ev_lv_eq halc) (ev_mul2_eq (ev_lv_eq htial) (ev_cw t 16))] at hval; cases hval
    refine ⟨rfl, afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide) hAT,
      ⟨alc + tial * BitVec.ofNat 64 16, lk_set_self _ _ _, ?_⟩,
      ⟨tial, by rw [lk_set_ne _ _ (by decide)]; exact htial, htialB⟩⟩
    have hm16 : (tial * BitVec.ofNat 64 16).toNat = tial.toNat * 16 := by
      rw [BitVec.toNat_mul, show (BitVec.ofNat 64 16).toNat = 16 from rfl, Nat.mod_eq_of_lt (by omega)]
    rw [BitVec.toNat_add, hm16, Nat.mod_eq_of_lt (by omega)]; omega
  · refine hoare_dec fun t0 _ ⟨⟨hm, htx, hdnL, ⟨dc, hdc, hdcB⟩, ⟨rrg, hrrg, hrrgB⟩, ⟨icg, hicg, hicgB⟩⟩,
        ⟨alc, halc, halcB⟩, ⟨tial, htial, htialB⟩⟩ v0 hv0 _ => ?_
    rw [ev_cw] at hv0; cases hv0
    let AfterAuth (t : State σ) : Prop :=
      t.memory = m0 ∧
      t.locals.lookup (nm "tx") = some (.val (.word tx)) ∧
      t.locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
      t.locals.lookup (nm "data_cost") = some (.val (.word dc)) ∧
      t.locals.lookup (nm "recipient_regular_gas") = some (.val (.word rrg)) ∧
      t.locals.lookup (nm "init_code_gas") = some (.val (.word icg)) ∧
      t.locals.lookup (nm "access_list_cost") = some (.val (.word alc)) ∧
      t.locals.lookup (nm "tokens_in_access_list") = some (.val (.word tial)) ∧
      t.locals.lookup (nm "auth_regular_gas") = some (.val (.word (BitVec.ofNat 64 7816 * auths_n)))
    refine hseq_norm (P1 := AfterAuth) ?_ ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_assign fun t _ ⟨ht, _⟩ val hval _ => ?_
        subst ht
        have htx1 : (setVarHOLFinite (nm "auth_regular_gas") (.val (.word (BitVec.ofNat 64 0))) t0).locals.lookup (nm "tx") =
            some (.val (.word tx)) := by rw [lk_set_ne _ _ (by decide)]; exact htx
        obtain ⟨x, y, hx, hy, hveq⟩ := Spec.Inv.ev_mul2_inv hval
        rw [ev_cw] at hx; cases hx
        have hld := ev_load_word (ev_add2 (ev_lv_eq htx1) (ev_cw _ 280)) hy
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hld
        subst hld
        have hma : rd (setVarHOLFinite (nm "auth_regular_gas") (.val (.word (BitVec.ofNat 64 0))) t0).memory
            (tx + BitVec.ofNat 64 280) = auths_n := by show rd t0.memory _ = _; rw [hm]
        rw [hma] at hveq; subst hveq
        exact ⟨rfl, hm,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact htx,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hdnL,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hdc,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hrrg,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hicg,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact halc,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact htial,
          lk_set_self _ _ _⟩
      · refine hoare_skip fun t _ ⟨ht, hcf⟩ => ?_
        subst ht; exfalso
        have htx1 : (setVarHOLFinite (nm "auth_regular_gas") (.val (.word (BitVec.ofNat 64 0))) t0).locals.lookup (nm "tx") =
            some (.val (.word tx)) := by rw [lk_set_ne _ _ (by decide)]; exact htx
        obtain ⟨a, b, ha, hb, hcmp⟩ := cmp_false hcf
        have hld := ev_load_word (ev_add2 (ev_lv_eq htx1) (ev_cw _ 0)) ha
        rw [ev_cw] at hb
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hld hb
        subst hld hb
        have hty' : rd (setVarHOLFinite (nm "auth_regular_gas") (.val (.word (BitVec.ofNat 64 0))) t0).memory
            (tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 := by show rd t0.memory _ = _; rw [hm]; exact hty
        rw [hty'] at hcmp
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hcmp
    · refine hoare_dec fun t1 _ hA1 v1 hv1 _ => ?_
      refine hoare_dec fun t2 _ ht2 v2 hv2 _ => ?_
      subst ht2
      refine hoare_dec fun t3 _ ht3 v3 hv3 _ => ?_
      subst ht3
      have hrrg3 : ev (setVarHOLFinite (nm "total_floor_tokens") v2 (setVarHOLFinite (nm "floor_tokens_in_calldata") v1 t1))
          (.op .add [cw 12000, lv (nm "recipient_regular_gas")]) = some (.val (.word (BitVec.ofNat 64 12000 + rrg))) :=
        ev_add2 (ev_cw _ 12000) (ev_lv_eq (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hA1.2.2.2.2.1))
      rw [hrrg3] at hv3; cases hv3
      refine hoare_dec fun t4 _ ht4 v4 hv4 _ => ?_
      subst ht4
      have hreg := ev_add5_eq
        (ev_lv_eq (lk_set_self _ _ _))
        (ev_lv_eq (x := nm "init_code_gas") (s := setVarHOLFinite (nm "base_regular_gas") (.val (.word (BitVec.ofNat 64 12000 + rrg)))
          (setVarHOLFinite (nm "total_floor_tokens") v2 (setVarHOLFinite (nm "floor_tokens_in_calldata") v1 t1)))
          (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hA1.2.2.2.2.2.1))
        (ev_lv_eq (x := nm "data_cost") (s := setVarHOLFinite (nm "base_regular_gas") (.val (.word (BitVec.ofNat 64 12000 + rrg)))
          (setVarHOLFinite (nm "total_floor_tokens") v2 (setVarHOLFinite (nm "floor_tokens_in_calldata") v1 t1)))
          (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hA1.2.2.2.1))
        (ev_lv_eq (x := nm "access_list_cost") (s := setVarHOLFinite (nm "base_regular_gas") (.val (.word (BitVec.ofNat 64 12000 + rrg)))
          (setVarHOLFinite (nm "total_floor_tokens") v2 (setVarHOLFinite (nm "floor_tokens_in_calldata") v1 t1)))
          (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hA1.2.2.2.2.2.2.1))
        (ev_lv_eq (x := nm "auth_regular_gas") (s := setVarHOLFinite (nm "base_regular_gas") (.val (.word (BitVec.ofNat 64 12000 + rrg)))
          (setVarHOLFinite (nm "total_floor_tokens") v2 (setVarHOLFinite (nm "floor_tokens_in_calldata") v1 t1)))
          (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hA1.2.2.2.2.2.2.2.2))
      rw [hreg] at hv4; cases hv4
      refine hoare_dec fun t5 _ ht5 v5 hv5 _ => ?_
      subst ht5
      obtain ⟨flw, rfl⟩ : ∃ flw : BitVec 64, v5 = .val (.word flw) := by
        obtain ⟨x, y, _, _, h5⟩ := Spec.Inv.ev_add2_inv hv5
        exact ⟨x + y, h5⟩
      refine hoare_return fun t6 _ ht6 rv hrv v hro => ?_
      set regW : BitVec 64 := BitVec.ofNat 64 12000 + rrg + icg + dc + alc + BitVec.ofNat 64 7816 * auths_n
      have hregs : ev t6 (.rstruct [lv (nm "regular"), cw 0, lv (nm "floor")]) = some (wv [regW, BitVec.ofNat 64 0, flw]) := by
        have he1 : ev t6 (lv (nm "regular")) = some (.val (.word regW)) :=
          ev_lv_eq (by rw [ht6, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _)
        have he2 : ev t6 (cw 0) = some (.val (.word (BitVec.ofNat 64 0))) := ev_cw t6 0
        have he3 : ev t6 (lv (nm "floor")) = some (.val (.word flw)) :=
          ev_lv_eq (by rw [ht6]; exact lk_set_self _ _ _)
        simp only [ev, evalHOLExact, evs_cons he1 (evs_cons he2 (evs_cons he3 evs_nil)), wv, List.map, Option.map_some]
      rw [hregs] at hrv; cases hrv
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hro
      refine ⟨regW, BitVec.ofNat 64 0, flw, hro.symm, ?_⟩
      have hmAuth : (BitVec.ofNat 64 7816 * auths_n).toNat = 7816 * auths_n.toNat := by
        rw [BitVec.toNat_mul, show (BitVec.ofNat 64 7816).toNat = 7816 from rfl, Nat.mod_eq_of_lt (by omega)]
      have h1 : (BitVec.ofNat 64 12000 + rrg).toNat = 12000 + rrg.toNat := by
        rw [BitVec.toNat_add, show (BitVec.ofNat 64 12000).toNat = 12000 from rfl, Nat.mod_eq_of_lt (by omega)]
      have h2 : (BitVec.ofNat 64 12000 + rrg + icg).toNat = 12000 + rrg.toNat + icg.toNat := by
        rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
      have h3 : (BitVec.ofNat 64 12000 + rrg + icg + dc).toNat = 12000 + rrg.toNat + icg.toNat + dc.toNat := by
        rw [BitVec.toNat_add, h2, Nat.mod_eq_of_lt (by omega)]
      have h4 : (BitVec.ofNat 64 12000 + rrg + icg + dc + alc).toNat =
          12000 + rrg.toNat + icg.toNat + dc.toNat + alc.toNat := by
        rw [BitVec.toNat_add, h3, Nat.mod_eq_of_lt (by omega)]
      have h5 : regW.toNat = 12000 + rrg.toNat + icg.toNat + dc.toNat + alc.toNat + 7816 * auths_n.toNat := by
        show (BitVec.ofNat 64 12000 + rrg + icg + dc + alc + BitVec.ofNat 64 7816 * auths_n).toNat = _
        rw [BitVec.toNat_add, h4, hmAuth, Nat.mod_eq_of_lt (by omega)]
      omega

private theorem cicAlIte_hoare {m0 : Mem} {tx data_n : BitVec 64}
    (haln : (rd m0 (tx + BitVec.ofNat 64 216)).toNat < 2 ^ 31)
    (hnsS : nsS m0 (rd m0 (tx + BitVec.ofNat 64 208)) (rd m0 (tx + BitVec.ofNat 64 216)).toNat < 2 ^ 30) :
    Hoare σ guestCtx
      (fun t => AfterTo m0 tx data_n t ∧
        t.locals.lookup (nm "access_list_cost") = some (.val (.word (BitVec.ofNat 64 0))) ∧
        t.locals.lookup (nm "tokens_in_access_list") = some (.val (.word (BitVec.ofNat 64 0))))
      cicAlIte (fun ro t => ro = none ∧ AfterAl m0 tx data_n t) := by
  set recs := rd m0 (tx + BitVec.ofNat 64 208)
  set al_n := rd m0 (tx + BitVec.ofNat 64 216)
  unfold cicAlIte
  refine hoare_ite ?_ ?_
  · refine hoare_dec fun t0 _ ⟨⟨hAT, halc0, htial0⟩, _⟩ vR hvR _ => ?_
    have hR := ev_load_word (ev_add2 (ev_lv_eq hAT.2.1) (ev_cw t0 208)) hvR
    subst hR
    have hmR : rd t0.memory (tx + BitVec.ofNat 64 208) = recs := by rw [hAT.1]
    rw [hmR]
    refine hoare_dec fun t1 _ ht1 vN hvN _ => ?_
    subst ht1
    have htx1 : (setVarHOLFinite (nm "recs") (.val (.word recs)) t0).locals.lookup (nm "tx") =
        some (.val (.word tx)) := by rw [lk_set_ne _ _ (by decide)]; exact hAT.2.1
    have hN := ev_load_word (ev_add2 (ev_lv_eq htx1) (ev_cw _ 216)) hvN
    subst hN
    have hmN : rd (setVarHOLFinite (nm "recs") (.val (.word recs)) t0).memory (tx + BitVec.ofNat 64 216) = al_n := by
      show rd t0.memory _ = _; rw [hAT.1]
    rw [hmN]
    refine hoare_dec fun t2 _ ht2 vI hvI _ => ?_
    subst ht2
    rw [ev_cw] at hvI; cases hvI
    let LoopI (t : State σ) : Prop :=
      AfterTo m0 tx data_n t ∧
      t.locals.lookup (nm "recs") = some (.val (.word recs)) ∧
      t.locals.lookup (nm "n") = some (.val (.word al_n)) ∧
      ∃ i alc tial : BitVec 64,
        t.locals.lookup (nm "i") = some (.val (.word i)) ∧
        t.locals.lookup (nm "access_list_cost") = some (.val (.word alc)) ∧
        t.locals.lookup (nm "tokens_in_access_list") = some (.val (.word tial)) ∧
        i.toNat ≤ al_n.toNat ∧
        alc.toNat = 2900 * i.toNat + 2000 * nsS m0 recs i.toNat ∧
        tial.toNat = 80 * i.toNat + 128 * nsS m0 recs i.toNat
    have hLoop0 : LoopI (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "n") (.val (.word al_n))
          (setVarHOLFinite (nm "recs") (.val (.word recs)) t0))) :=
      ⟨afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide)
        (afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide)
          (afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide) hAT)),
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 0,
        lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact halc0,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact htial0,
        Nat.zero_le _, by simp [nsS], by simp [nsS]⟩
    have hAlStep : Hoare σ guestCtx (fun t => LoopI t ∧ CondTrue t (.cmp .lower (lv (nm "i")) (lv (nm "n"))))
        cicAlBody (fun ro t => ro = none ∧ LoopI t) := by
      unfold cicAlBody
      refine hoare_dec fun t _ ⟨⟨hATt, hRt, hNt, i, alc, tial, hIt, halct, htialt, hile, halcEq, htialEq⟩, hc⟩ vns hvns _ => ?_
      have hlt := lower_true_lt (ev_lv_eq hIt) (ev_lv_eq hNt) hc
      have haddr := ev_add3_eq (ev_lv_eq hRt) (ev_mul2_eq (ev_lv_eq hIt) (ev_cw t 24)) (ev_cw t 16)
      have hvns' := ev_load_word haddr hvns
      subst hvns'
      have haddrEq : recs + i * BitVec.ofNat 64 24 + BitVec.ofNat 64 16 =
          recs + BitVec.ofNat 64 (24 * i.toNat + 16) := by
        rw [BitVec.add_assoc]; congr 1
        have hi24 : (i * BitVec.ofNat 64 24).toNat = i.toNat * 24 := by
          rw [BitVec.toNat_mul, show (BitVec.ofNat 64 24).toNat = 24 from rfl, Nat.mod_eq_of_lt (by omega)]
        apply BitVec.eq_of_toNat_eq
        rw [BitVec.toNat_add, hi24, show (BitVec.ofNat 64 16).toNat = 16 from rfl, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
        omega
      set ns := rd t.memory (recs + i * BitVec.ofNat 64 24 + BitVec.ofNat 64 16)
      have hnsEq : ns.toNat = Hooks.accNs m0 recs i.toNat := by
        unfold Hooks.accNs; show (rd t.memory _).toNat = _; rw [hATt.1, haddrEq]
      have hnsNext : nsS m0 recs (i.toNat + 1) ≤ nsS m0 recs al_n.toNat :=
        nsS_mono m0 recs (i.toNat + 1) al_n.toNat (by omega)
      have hnsStep : nsS m0 recs (i.toNat + 1) = nsS m0 recs i.toNat + ns.toNat := by
        simp only [nsS, hnsEq]
      have hnsB : ns.toNat < 2 ^ 30 := by omega
      have hnsSB : nsS m0 recs i.toNat < 2 ^ 30 := by omega
      set alc' := alc + (BitVec.ofNat 64 3000 - BitVec.ofNat 64 100) + ns * (BitVec.ofNat 64 2100 - BitVec.ofNat 64 100)
      set tial' := tial + BitVec.ofNat 64 80 + ns * BitVec.ofNat 64 128
      refine hoare_post (Q := fun ro t => ro = none ∧ LoopI t) ?_ ?_
      · refine hseq_norm (P1 := fun t1 => t1 = setVarHOLFinite (nm "access_list_cost") (.val (.word alc'))
            (setVarHOLFinite (nm "ns") (.val (.word ns)) t)) ?_ ?_
        · refine hoare_assign fun u _ hu val hval _ => ?_
          subst hu
          have hl1 : (setVarHOLFinite (nm "ns") (.val (.word ns)) t).locals.lookup (nm "access_list_cost") =
              some (.val (.word alc)) := by rw [lk_set_ne _ _ (by decide)]; exact halct
          have he1 := ev_lv_eq hl1
          have he2 := ev_sub2 (ev_cw (setVarHOLFinite (nm "ns") (.val (.word ns)) t) 3000) (ev_cw _ 100)
          have he3 := ev_mul2_eq (ev_lv_eq (lk_set_self _ _ _)) (ev_sub2 (ev_cw (setVarHOLFinite (nm "ns") (.val (.word ns)) t) 2100) (ev_cw _ 100))
          rw [ev_add3_eq he1 he2 he3] at hval; cases hval
          exact ⟨rfl, rfl⟩
        · refine hseq_norm (P1 := fun t2 => t2 = setVarHOLFinite (nm "tokens_in_access_list") (.val (.word tial'))
              (setVarHOLFinite (nm "access_list_cost") (.val (.word alc'))
                (setVarHOLFinite (nm "ns") (.val (.word ns)) t))) ?_ ?_
          · refine hoare_assign fun u _ hu val hval _ => ?_
            subst hu
            have hl1 : (setVarHOLFinite (nm "access_list_cost") (.val (.word alc'))
                (setVarHOLFinite (nm "ns") (.val (.word ns)) t)).locals.lookup (nm "tokens_in_access_list") =
                some (.val (.word tial)) := by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact htialt
            have hlns : (setVarHOLFinite (nm "access_list_cost") (.val (.word alc'))
                (setVarHOLFinite (nm "ns") (.val (.word ns)) t)).locals.lookup (nm "ns") =
                some (.val (.word ns)) := by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
            have he1 := ev_lv_eq hl1
            have he2 := ev_cw (setVarHOLFinite (nm "access_list_cost") (.val (.word alc'))
              (setVarHOLFinite (nm "ns") (.val (.word ns)) t)) 80
            have he3 := ev_mul2_eq (ev_lv_eq hlns) (ev_cw _ 128)
            rw [ev_add3_eq he1 he2 he3] at hval; cases hval
            exact ⟨rfl, rfl⟩
          · refine hoare_assign fun u _ hu val hval _ => ?_
            subst hu
            have hlI : (setVarHOLFinite (nm "tokens_in_access_list") (.val (.word tial'))
                (setVarHOLFinite (nm "access_list_cost") (.val (.word alc'))
                  (setVarHOLFinite (nm "ns") (.val (.word ns)) t))).locals.lookup (nm "i") =
                some (.val (.word i)) := by
              rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hIt
            have heI := ev_add2 (ev_lv_eq hlI) (ev_cw _ 1)
            rw [heI] at hval; cases hval
            have hiSucc : (i + BitVec.ofNat 64 1).toNat = i.toNat + 1 := by
              rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
            have halc'Eq : alc'.toNat = 2900 * (i.toNat + 1) + 2000 * nsS m0 recs (i.toNat + 1) := by
              have h29 : (BitVec.ofNat 64 3000 - BitVec.ofNat 64 100).toNat = 2900 := by decide
              have h20 : (BitVec.ofNat 64 2100 - BitVec.ofNat 64 100).toNat = 2000 := by decide
              have hm20 : (ns * (BitVec.ofNat 64 2100 - BitVec.ofNat 64 100)).toNat = ns.toNat * 2000 := by
                rw [BitVec.toNat_mul, h20, Nat.mod_eq_of_lt (by omega)]
              have ha1 : (alc + (BitVec.ofNat 64 3000 - BitVec.ofNat 64 100)).toNat = alc.toNat + 2900 := by
                rw [BitVec.toNat_add, h29, Nat.mod_eq_of_lt (by omega)]
              show (alc + (BitVec.ofNat 64 3000 - BitVec.ofNat 64 100) + ns * (BitVec.ofNat 64 2100 - BitVec.ofNat 64 100)).toNat = _
              rw [BitVec.toNat_add, ha1, hm20, Nat.mod_eq_of_lt (by omega)]
              omega
            have htial'Eq : tial'.toNat = 80 * (i.toNat + 1) + 128 * nsS m0 recs (i.toNat + 1) := by
              have hm128 : (ns * BitVec.ofNat 64 128).toNat = ns.toNat * 128 := by
                rw [BitVec.toNat_mul, show (BitVec.ofNat 64 128).toNat = 128 from rfl, Nat.mod_eq_of_lt (by omega)]
              have ha1 : (tial + BitVec.ofNat 64 80).toNat = tial.toNat + 80 := by
                rw [BitVec.toNat_add, show (BitVec.ofNat 64 80).toNat = 80 from rfl, Nat.mod_eq_of_lt (by omega)]
              show (tial + BitVec.ofNat 64 80 + ns * BitVec.ofNat 64 128).toNat = _
              rw [BitVec.toNat_add, ha1, hm128, Nat.mod_eq_of_lt (by omega)]
              omega
            refine ⟨rfl,
              afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide)
                (afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide)
                  (afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide)
                    (afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide) hATt))),
              by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hRt,
              by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hNt,
              i + BitVec.ofNat 64 1, alc', tial',
              lk_set_self _ _ _,
              by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
              by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
              by rw [hiSucc]; omega, by rw [hiSucc]; exact halc'Eq, by rw [hiSucc]; exact htial'Eq⟩
      · intro ro u _ _ ⟨hro, hATu, hRu, hNu, i', alc'', tial'', hIu, halcu, htialu, hle', h1', h2'⟩
        refine ⟨hro,
          afterTo_resVar (by decide) (by decide) (by decide) (by decide) (by decide) hATu,
          by rw [Spec.lookup_resVarEq_ne _ _ (by decide)]; exact hRu,
          by rw [Spec.lookup_resVarEq_ne _ _ (by decide)]; exact hNu,
          i', alc'', tial'',
          by rw [Spec.lookup_resVarEq_ne _ _ (by decide)]; exact hIu,
          by rw [Spec.lookup_resVarEq_ne _ _ (by decide)]; exact halcu,
          by rw [Spec.lookup_resVarEq_ne _ _ (by decide)]; exact htialu,
          hle', h1', h2'⟩
    refine hoare_post (Q := fun ro t => ro = none ∧ AfterAl m0 tx data_n t)
      (hoare_pre (hoare_while (I := LoopI) (fun _ h => h) ?_ ?_) (fun t _ ht => by subst ht; exact hLoop0)) ?_
    · exact hoare_post hAlStep fun ro t _ _ h => ⟨fun _ => h.2, fun hc => (by rw [hc] at h; cases h.1),
        fun hb => (by rw [hb] at h; cases h.1), fun rv hr => (by rw [hr] at h; cases h.1)⟩
    · intro t _ ⟨hATt, _, _, i, alc, tial, _, halct, htialt, hile, halcEq, htialEq⟩ _
      have hnsI : nsS m0 recs i.toNat ≤ nsS m0 recs al_n.toNat :=
        nsS_mono m0 recs i.toNat al_n.toNat hile
      exact ⟨rfl, hATt, ⟨alc, halct, by omega⟩, ⟨tial, htialt, by omega⟩⟩
    · intro ro t _ _ ⟨hro, hAl⟩
      exact ⟨hro,
        afterAl_resVar (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          (afterAl_resVar (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
            (afterAl_resVar (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hAl))⟩
  · refine hoare_skip fun t _ ⟨⟨hAT, halc0, htial0⟩, _⟩ => ?_
    exact ⟨rfl, hAT, ⟨BitVec.ofNat 64 0, halc0, by decide⟩, ⟨BitVec.ofNat 64 0, htial0, by decide⟩⟩

private theorem cicToIte_hoare {m0 : Mem} {tx data_n : BitVec 64} (hdn : data_n.toNat < 2 ^ 32) :
    Hoare σ guestCtx (AfterTo m0 tx data_n) cicToIte (fun ro t => ro = none ∧ AfterTo m0 tx data_n t) := by
  unfold cicToIte
  refine hoare_ite ?_ ?_
  · refine hseq_norm (P1 := fun t => AfterTo m0 tx data_n t ∧
        t.locals.lookup (nm "recipient_regular_gas") = some (.val (.word (BitVec.ofNat 64 12000)))) ?_ ?_
    · refine hoare_assign fun t _ ⟨⟨hm, htx, hdnL, ⟨dc, hdc, hdcB⟩, _, ⟨icg, hicg, hicgB⟩⟩, _⟩ val hval _ => ?_
      rw [ev_cw] at hval; cases hval
      exact ⟨rfl, ⟨hm, by rw [lk_set_ne _ _ (by decide)]; exact htx,
        by rw [lk_set_ne _ _ (by decide)]; exact hdnL,
        ⟨dc, by rw [lk_set_ne _ _ (by decide)]; exact hdc, hdcB⟩,
        ⟨BitVec.ofNat 64 12000, lk_set_self _ _ _, by decide⟩,
        ⟨icg, by rw [lk_set_ne _ _ (by decide)]; exact hicg, hicgB⟩⟩, lk_set_self _ _ _⟩
    · refine hoare_assign fun t _ ⟨⟨hm, htx, hdnL, ⟨dc, hdc, hdcB⟩, ⟨rrg, hrrg, hrrgB⟩, _⟩, _⟩ val hval _ => ?_
      obtain ⟨c2, shw, hc2, hshw, hveq⟩ := Spec.Inv.ev_mul2_inv hval
      rw [ev_cw] at hc2; cases hc2
      obtain ⟨sumw, amtw, hsum, hamt, z, hz, hshz⟩ := Spec.Inv.ev_shift_inv hshw
      rw [ev_add2 (ev_lv_eq hdnL) (ev_cw t 31)] at hsum
      rw [ev_cw] at hamt
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hsum hamt hshz
      subst hsum hamt hshz hveq
      refine ⟨rfl, hm, by rw [lk_set_ne _ _ (by decide)]; exact htx,
        by rw [lk_set_ne _ _ (by decide)]; exact hdnL,
        ⟨dc, by rw [lk_set_ne _ _ (by decide)]; exact hdc, hdcB⟩,
        ⟨rrg, by rw [lk_set_ne _ _ (by decide)]; exact hrrg, hrrgB⟩,
        ⟨BitVec.ofNat 64 2 * shw, lk_set_self _ _ _, ?_⟩⟩
      have hsumN : (data_n + BitVec.ofNat 64 31).toNat = data_n.toNat + 31 := by
        rw [BitVec.toNat_add, show (BitVec.ofNat 64 31).toNat = 31 from rfl, Nat.mod_eq_of_lt (by omega)]
      have hshN : shw.toNat = (data_n.toNat + 31) / 32 := by
        have h5 : (BitVec.ofNat 64 5).toNat = 5 := rfl
        rw [h5] at hz
        simp only [wordShiftHOL, show ¬(5 ≠ 0 ∧ 64 ≤ 5) by decide, ↓reduceIte, Option.some.injEq] at hz
        rw [← hz, BitVec.toNat_ushiftRight, hsumN, Nat.shiftRight_eq_div_pow]
      rw [BitVec.toNat_mul, show (BitVec.ofNat 64 2).toNat = 2 from rfl, hshN, Nat.mod_eq_of_lt (by omega)]
      omega
  · refine hoare_decCallS (Spec.funSpec_memeq_mw guestCtx_code) fun t _ ⟨hAT, _⟩ _ _ _ v st hmem _ _ => ?_
    have hATst : AfterTo m0 tx data_n (setVarHOLFinite (nm "is_self_transfer") v { st with locals := t.locals }) :=
      afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide)
        ⟨hmem.trans hAT.1, hAT.2.1, hAT.2.2.1, hAT.2.2.2.1, hAT.2.2.2.2.1, hAT.2.2.2.2.2⟩
    refine hoare_post (Q := fun ro u => ro = none ∧ AfterTo m0 tx data_n u) ?_
      (fun ro u _ _ ⟨hro, hATu⟩ => ⟨hro, afterTo_resVar (by decide) (by decide) (by decide) (by decide) (by decide) hATu⟩)
    refine hoare_pre (P := AfterTo m0 tx data_n) ?_ (fun u _ hu => by subst hu; exact hATst)
    refine hoare_ite ?_ (hoare_skip fun u _ ⟨hATu, _⟩ => ⟨rfl, hATu⟩)
    refine hseq_norm (P1 := fun u => AfterTo m0 tx data_n u ∧
        u.locals.lookup (nm "recipient_regular_gas") = some (.val (.word (BitVec.ofNat 64 3000)))) ?_ ?_
    · refine hoare_assign fun u _ ⟨⟨hm', htx', hdn', hdc', _, hicg'⟩, _⟩ val hval _ => ?_
      rw [ev_cw] at hval; cases hval
      exact ⟨rfl, ⟨hm', by rw [lk_set_ne _ _ (by decide)]; exact htx',
        by rw [lk_set_ne _ _ (by decide)]; exact hdn',
        by obtain ⟨dc, hdc, hdcB⟩ := hdc'; exact ⟨dc, by rw [lk_set_ne _ _ (by decide)]; exact hdc, hdcB⟩,
        ⟨BitVec.ofNat 64 3000, lk_set_self _ _ _, by decide⟩,
        by obtain ⟨icg, hicg, hicgB⟩ := hicg'; exact ⟨icg, by rw [lk_set_ne _ _ (by decide)]; exact hicg, hicgB⟩⟩,
        lk_set_self _ _ _⟩
    · refine hoare_ite ?_ (hoare_skip fun u _ ⟨⟨hATu, _⟩, _⟩ => ⟨rfl, hATu⟩)
      refine hoare_assign fun u _ ⟨⟨⟨hm', htx', hdn', hdc', _, hicg'⟩, hrrg'⟩, _⟩ val hval _ => ?_
      rw [ev_add2 (ev_lv_eq hrrg') (ev_cw u 6000)] at hval; cases hval
      exact ⟨rfl, hm', by rw [lk_set_ne _ _ (by decide)]; exact htx',
        by rw [lk_set_ne _ _ (by decide)]; exact hdn',
        by obtain ⟨dc, hdc, hdcB⟩ := hdc'; exact ⟨dc, by rw [lk_set_ne _ _ (by decide)]; exact hdc, hdcB⟩,
        ⟨BitVec.ofNat 64 3000 + BitVec.ofNat 64 6000, lk_set_self _ _ _, by decide⟩,
        by obtain ⟨icg, hicg, hicgB⟩ := hicg'; exact ⟨icg, by rw [lk_set_ne _ _ (by decide)]; exact hicg, hicgB⟩⟩

theorem cic_val :
    FunSpec σ guestCtx (nm "calculate_intrinsic_cost")
      (fun vs s r _ => ∀ tx sender v, vs = [.val (.word tx), .val (.word sender)] → r = .returned v →
        rd s.memory (tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 →
        (rd s.memory (tx + BitVec.ofNat 64 200)).toNat < 2 ^ 32 →
        (rd s.memory (tx + BitVec.ofNat 64 216)).toNat < 2 ^ 31 →
        nsS s.memory (rd s.memory (tx + BitVec.ofNat 64 208)) (rd s.memory (tx + BitVec.ofNat 64 216)).toNat < 2 ^ 30 →
        (rd s.memory (tx + BitVec.ofNat 64 280)).toNat < 2 ^ 28 →
        ∃ a b c : BitVec 64, v = wv [a, b, c] ∧ 12000 + 7816 * (rd s.memory (tx + BitVec.ofNat 64 280)).toNat ≤ a.toNat) := by
  intro vs body callee rs hl s hs hloc r hr tx sender v hvs hret hty hdn haln hnsS hauth
  subst hvs hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hvs1, -, -, hA, hB⟩ := lookupCode_two code_cic (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs1
  obtain ⟨rfl, rfl⟩ := hvs1
  have htx0 : s.locals.lookup (nm "tx") = some (.val (.word tx)) := by rw [hloc]; exact hA
  set m0 := s.memory
  set data_n := rd m0 (tx + BitVec.ofNat 64 200)
  let Q (ro : Option (PanSemResultExact 64)) (_ : State σ) : Prop :=
    ∀ v', ro = some (.returned v') →
      ∃ a b c : BitVec 64, v' = wv [a, b, c] ∧ 12000 + 7816 * (rd m0 (tx + BitVec.ofNat 64 280)).toNat ≤ a.toNat
  have hH : Hoare σ guestCtx (fun t => t = s) cicBody Q := by
    unfold cicBody
    refine hoare_dec fun t0 _ ht0 vD hvD _ => ?_
    subst ht0
    have hD := ev_load_word (ev_add2 (ev_lv_eq htx0) (ev_cw t0 192)) hvD
    subst hD
    set data := rd t0.memory (tx + BitVec.ofNat 64 192)
    refine hoare_dec fun t1 _ ht1 vDn hvDn _ => ?_
    subst ht1
    have htx1 : (setVarHOLFinite (nm "data") (.val (.word data)) t0).locals.lookup (nm "tx") =
        some (.val (.word tx)) := by rw [lk_set_ne _ _ (by decide)]; exact htx0
    have hDn := ev_load_word (ev_add2 (ev_lv_eq htx1) (ev_cw _ 200)) hvDn
    subst hDn
    refine hoare_decCallS ctd_val fun t2 _ ht2 vsC hvsC _ vTok st hctd _ _ => ?_
    subst ht2
    have hevC : evs (setVarHOLFinite (nm "data_n") (.val (.word data_n)) (setVarHOLFinite (nm "data") (.val (.word data)) t0))
        [lv (nm "data"), lv (nm "data_n")] = some [.val (.word data), .val (.word data_n)] :=
      evs_cons (ev_lv_eq (by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _))
        (evs_cons (ev_lv_eq (lk_set_self _ _ _)) evs_nil)
    change evs (setVarHOLFinite (nm "data_n") (.val (.word data_n)) (setVarHOLFinite (nm "data") (.val (.word data)) t0)) _ = _ at hvsC
    rw [hevC] at hvsC; cases hvsC
    obtain ⟨hstM, tok, rfl, htokB⟩ := hctd data data_n vTok rfl rfl hdn
    -- Abstract intermediate state after `tokens_in_calldata` so Lean never unfolds deep `setVarHOLFinite` chains!
    have hS3 : st.memory = m0 ∧
        (setVarHOLFinite (nm "tokens_in_calldata") (.val (.word tok))
          { st with locals := (setVarHOLFinite (nm "data_n") (.val (.word data_n))
            (setVarHOLFinite (nm "data") (.val (.word data)) t0)).locals }).locals.lookup (nm "tx") = some (.val (.word tx)) ∧
        (setVarHOLFinite (nm "tokens_in_calldata") (.val (.word tok))
          { st with locals := (setVarHOLFinite (nm "data_n") (.val (.word data_n))
            (setVarHOLFinite (nm "data") (.val (.word data)) t0)).locals }).locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
        (setVarHOLFinite (nm "tokens_in_calldata") (.val (.word tok))
          { st with locals := (setVarHOLFinite (nm "data_n") (.val (.word data_n))
            (setVarHOLFinite (nm "data") (.val (.word data)) t0)).locals }).locals.lookup (nm "tokens_in_calldata") = some (.val (.word tok)) :=
      ⟨hstM,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact htx0,
        by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        lk_set_self _ _ _⟩
    refine hoare_pre (P := fun u => u.memory = m0 ∧ u.locals.lookup (nm "tx") = some (.val (.word tx)) ∧
        u.locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
        u.locals.lookup (nm "tokens_in_calldata") = some (.val (.word tok))) ?_ (fun u _ hu => by subst hu; exact hS3)
    refine hoare_dec fun t3 _ ⟨hm3, htx3, hdn3, htok3⟩ vDc hvDc _ => ?_
    rw [ev_mul2_eq (ev_lv_eq htok3) (ev_cw t3 4)] at hvDc; cases hvDc
    have hdcB : (tok * BitVec.ofNat 64 4).toNat < 2 ^ 36 := by
      rw [BitVec.toNat_mul, show (BitVec.ofNat 64 4).toNat = 4 from rfl, Nat.mod_eq_of_lt (by omega)]; omega
    refine hoare_pre (P := fun u => u.memory = m0 ∧ u.locals.lookup (nm "tx") = some (.val (.word tx)) ∧
        u.locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
        u.locals.lookup (nm "data_cost") = some (.val (.word (tok * BitVec.ofNat 64 4)))) ?_
      (fun u _ hu => by
        subst hu
        exact ⟨hm3, by rw [lk_set_ne _ _ (by decide)]; exact htx3,
          by rw [lk_set_ne _ _ (by decide)]; exact hdn3, lk_set_self _ _ _⟩)
    refine hoare_dec fun t4 _ ⟨hm4, htx4, hdn4, hdc4⟩ vTo _ _ => ?_
    refine hoare_pre (P := fun u => u.memory = m0 ∧ u.locals.lookup (nm "tx") = some (.val (.word tx)) ∧
        u.locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
        u.locals.lookup (nm "data_cost") = some (.val (.word (tok * BitVec.ofNat 64 4)))) ?_
      (fun u _ hu => by
        subst hu
        exact ⟨hm4, by rw [lk_set_ne _ _ (by decide)]; exact htx4,
          by rw [lk_set_ne _ _ (by decide)]; exact hdn4, by rw [lk_set_ne _ _ (by decide)]; exact hdc4⟩)
    refine hoare_decCallS funSpec_u256_is_zero_mw fun t5 _ ⟨hm5, htx5, hdn5, hdc5⟩ _ _ _ vUz st2 huzM _ _ => ?_
    refine hoare_pre (P := fun u => u.memory = m0 ∧ u.locals.lookup (nm "tx") = some (.val (.word tx)) ∧
        u.locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
        u.locals.lookup (nm "data_cost") = some (.val (.word (tok * BitVec.ofNat 64 4)))) ?_
      (fun u _ hu => by
        subst hu
        exact ⟨huzM.trans hm5, by rw [lk_set_ne _ _ (by decide)]; exact htx5,
          by rw [lk_set_ne _ _ (by decide)]; exact hdn5, by rw [lk_set_ne _ _ (by decide)]; exact hdc5⟩)
    refine hoare_dec fun t6 _ ⟨hm6, htx6, hdn6, hdc6⟩ vR0 hvR0 _ => ?_
    rw [ev_cw] at hvR0; cases hvR0
    refine hoare_pre (P := fun u => u.memory = m0 ∧ u.locals.lookup (nm "tx") = some (.val (.word tx)) ∧
        u.locals.lookup (nm "data_n") = some (.val (.word data_n)) ∧
        u.locals.lookup (nm "data_cost") = some (.val (.word (tok * BitVec.ofNat 64 4))) ∧
        u.locals.lookup (nm "recipient_regular_gas") = some (.val (.word (BitVec.ofNat 64 0)))) ?_
      (fun u _ hu => by
        subst hu
        exact ⟨hm6, by rw [lk_set_ne _ _ (by decide)]; exact htx6,
          by rw [lk_set_ne _ _ (by decide)]; exact hdn6, by rw [lk_set_ne _ _ (by decide)]; exact hdc6,
          lk_set_self _ _ _⟩)
    refine hoare_dec fun t7 _ ⟨hm7, htx7, hdn7, hdc7, hrrg7⟩ vI0 hvI0 _ => ?_
    rw [ev_cw] at hvI0; cases hvI0
    refine hoare_pre (P := AfterTo m0 tx data_n) ?_ (fun u _ hu => by
      subst hu
      exact ⟨hm7, by rw [lk_set_ne _ _ (by decide)]; exact htx7,
        by rw [lk_set_ne _ _ (by decide)]; exact hdn7,
        ⟨tok * BitVec.ofNat 64 4, by rw [lk_set_ne _ _ (by decide)]; exact hdc7, hdcB⟩,
        ⟨BitVec.ofNat 64 0, by rw [lk_set_ne _ _ (by decide)]; exact hrrg7, by decide⟩,
        ⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩⟩)
    refine hseq_norm (cicToIte_hoare hdn) ?_
    refine hoare_dec fun t8 _ hAT8 vA0 hvA0 _ => ?_
    rw [ev_cw] at hvA0; cases hvA0
    refine hoare_pre (P := fun u => AfterTo m0 tx data_n u ∧
        u.locals.lookup (nm "access_list_cost") = some (.val (.word (BitVec.ofNat 64 0)))) ?_
      (fun u _ hu => by
        subst hu
        exact ⟨afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide) hAT8, lk_set_self _ _ _⟩)
    refine hoare_dec fun t9 _ ⟨hAT9, halc9⟩ vT0 hvT0 _ => ?_
    rw [ev_cw] at hvT0; cases hvT0
    refine hoare_pre (P := fun u => AfterTo m0 tx data_n u ∧
        u.locals.lookup (nm "access_list_cost") = some (.val (.word (BitVec.ofNat 64 0))) ∧
        u.locals.lookup (nm "tokens_in_access_list") = some (.val (.word (BitVec.ofNat 64 0)))) ?_
      (fun u _ hu => by
        subst hu
        exact ⟨afterTo_setVar (by decide) (by decide) (by decide) (by decide) (by decide) hAT9,
          by rw [lk_set_ne _ _ (by decide)]; exact halc9, lk_set_self _ _ _⟩)
    exact hseq_norm (cicAlIte_hoare haln hnsS) (cicAfterAl_hoare hty hauth)
  exact hH s hs rfl (by rw [hr]; trivial) v hr

/-! ## 4. `validate_transaction` combined spec (`a ≤ 2^24` AND `auths_n ≤ 2144`) -/

def VtAuthProp (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∀ tx sender, vs = [.val (.word tx), .val (.word sender)] →
    rd s.memory (tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 →
    (rd s.memory (tx + BitVec.ofNat 64 200)).toNat < 2 ^ 32 →
    (rd s.memory (tx + BitVec.ofNat 64 216)).toNat < 2 ^ 31 →
    nsS s.memory (rd s.memory (tx + BitVec.ofNat 64 208)) (rd s.memory (tx + BitVec.ofNat 64 216)).toNat < 2 ^ 30 →
    (rd s.memory (tx + BitVec.ofNat 64 280)).toNat < 2 ^ 28 →
    (rd s.memory (tx + BitVec.ofNat 64 280)).toNat ≤ 2144

private def VtQExact (A B C : BitVec 64) (r : Option (PanSemResultExact 64)) (_ : State σ) : Prop :=
  ∀ v, r = some (.returned v) → v = wv [A, B, C] ∧ A.toNat ≤ 2 ^ 24

private theorem vt_chain_exact {A B C : BitVec 64} :
    Hoare σ guestCtx (Pk A B C True) vt0 (VtQExact A B C) := by
  have vt_retE : Hoare σ guestCtx (Pk A B C (A.toNat ≤ 2 ^ 24)) (.return (lv (nm "ic"))) (VtQExact A B C) := by
    refine hoare_return fun s _ hP v hv v' hv' => ?_
    have : ev s (lv (nm "ic")) = some (wv [A, B, C]) := by rw [ev_lv]; exact hP.1
    rw [this] at hv; cases hv; cases hv'; exact ⟨rfl, hP.2⟩
  have vt_gE : ∀ {bnd bnd' : Prop} {c : ExpHOL 64} {x : MlS} {e : ExpHOL 64} {k : ProgHOL 64},
      (∀ t : State σ, Pk A B C bnd t → ev t c = some (.val (.word 0)) → bnd') →
      Hoare σ guestCtx (Pk A B C bnd') k (VtQExact A B C) →
      Hoare σ guestCtx (Pk A B C bnd) (.seq (.ite c (.raise x e) .skip) k) (VtQExact A B C) :=
    fun hb hk => hoare_raiseGuard' (hoare_pre hk fun t _ ⟨hP, hc⟩ => ⟨hP.1, hb t hP hc⟩)
  have h16 : Hoare σ guestCtx (Pk A B C (A.toNat ≤ 2 ^ 24)) vt16 (VtQExact A B C) := by
    unfold vt16 vt18; exact vt_gE (fun _ hP _ => hP.2) vt_retE
  have h15 : Hoare σ guestCtx (Pk A B C (A.toNat ≤ 2 ^ 24)) vt15 (VtQExact A B C) := by
    unfold vt15 vt17; exact vt_gE (fun _ hP _ => hP.2) h16
  have h14 : Hoare σ guestCtx (Pk A B C (A.toNat ≤ 2 ^ 24)) vt14 (VtQExact A B C) := by
    unfold vt14
    refine hoare_decCallS (funSpec_true (nm "u256_fits_word")) fun s _ hP _ _ _ v _ _ _ _ => ?_
    refine hoare_post (hoare_pre h15 fun t _ ht => by subst ht; exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hP.1, hP.2⟩)
      fun _ _ _ _ hq => hq
  have h12 : Hoare σ guestCtx (Pk A B C (A.toNat ≤ 2 ^ 24)) vt12 (VtQExact A B C) := by
    unfold vt12
    refine hoare_dec fun s _ hP v _ _ => ?_
    refine hoare_post (hoare_pre h14 fun t _ ht => by subst ht; exact vt_set hP (by decide) v)
      fun _ _ _ _ hq => hq
  have h10 : Hoare σ guestCtx (Pk A B C (A.toNat ≤ 2 ^ 24)) vt10 (VtQExact A B C) := by
    unfold vt10 vt13; exact vt_gE (fun _ hP _ => hP.2) h12
  have h8 : Hoare σ guestCtx (Pk A B C True) vt8 (VtQExact A B C) := by
    unfold vt8 vt11
    exact vt_gE (bnd' := A.toNat ≤ 2 ^ 24) (fun t hP hc => vt_cmp_false_lower hc (vt_ev_ic hP.1 0 (by decide)) (by decide)) h10
  have h6 : Hoare σ guestCtx (Pk A B C True) vt6 (VtQExact A B C) := by
    unfold vt6 vt9 vt19
    exact hoare_seqP (Spec.hoare_ite (Spec.hoare_ite Spec.hoare_raise (Spec.hoare_skip fun _ _ h => ⟨rfl, h.1.1⟩))
      (Spec.hoare_skip fun _ _ h => ⟨rfl, h.1⟩)) h8
  have h4 : Hoare σ guestCtx (Pk A B C True) vt4 (VtQExact A B C) := by
    unfold vt4 vt7; exact vt_gE (fun _ hP _ => hP.2) h6
  have h2 : Hoare σ guestCtx (Pk A B C True) vt2 (VtQExact A B C) := by
    unfold vt2 vt5; exact vt_gE (fun _ hP _ => hP.2) h4
  have h1 : Hoare σ guestCtx (Pk A B C True) vt1 (VtQExact A B C) := by
    unfold vt1 vt3; exact vt_gE (fun _ hP _ => hP.2) h2
  unfold vt0
  refine hoare_dec fun s _ hP v _ _ => ?_
  refine hoare_post (hoare_pre h1 fun t _ ht => by subst ht; exact vt_set hP (by decide) v)
    fun _ _ _ _ hq => hq

theorem validate_val_auth :
    FunSpec σ guestCtx (nm "validate_transaction")
      (fun vs s r _ => ∀ v, r = .returned v →
        ∃ a b c : BitVec 64, v = wv [a, b, c] ∧ a.toNat ≤ 2 ^ 24 ∧ VtAuthProp vs s) := by
  intro vs body callee rs hl s hs hloc r hr v hv
  subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two vtCode (by decide) hl
  have hQ : Hoare σ guestCtx (fun t => t = s) vtBody
      (fun ro _ => ∀ v', ro = some (.returned v') →
        ∃ a b c : BitVec 64, v' = wv [a, b, c] ∧ a.toNat ≤ 2 ^ 24 ∧ VtAuthProp [A, B] s) := by
    unfold vtBody
    refine hoare_decCallS cic_val fun t _ ht vsC hvsC _ vCic st hcic _ hsh => ?_
    subst ht
    obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh
    obtain ⟨a, b, c, rfl⟩ : ∃ a b c, ws = [a, b, c] := by
      match ws, hlen with
      | [a, b, c], _ => exact ⟨a, b, c, rfl⟩
    refine hoare_post (hoare_pre (vt_chain_exact (A := a) (B := b) (C := c)) fun u _ hu => by
      subst hu; exact ⟨lk_set_self _ _ _, trivial⟩) fun ro u _ _ hvt v' hv' => ?_
    obtain ⟨hveq, haLe⟩ := hvt v' hv'
    refine ⟨a, b, c, hveq, haLe, fun tx sender hAB hty hdn haln hnsS hauth => ?_⟩
    simp only [List.cons.injEq, and_true] at hAB
    obtain ⟨rfl, rfl⟩ := hAB
    have hevC : evs t [lv (nm "tx"), lv (nm "sender")] = some [.val (.word tx), .val (.word sender)] :=
      evs_cons (ev_lv_eq (by rw [hloc]; exact hA)) (evs_cons (ev_lv_eq (by rw [hloc]; exact hB)) evs_nil)
    rw [hevC] at hvsC; cases hvsC
    obtain ⟨a0, b0, c0, hveq0, hge⟩ := hcic tx sender (wv [a, b, c]) rfl rfl hty hdn haln hnsS hauth
    have hinj := Ptx.wv_inj hveq0
    simp only [List.cons.injEq] at hinj
    rw [← hinj.1] at hge
    simp only [callEntryStateHOLFinite] at hge
    omega
  exact hQ s hs rfl (by rw [hr]; trivial) v (by rw [hr])

#print axioms tx_is_setcode_val
#print axioms ctd_val
#print axioms cic_val
#print axioms validate_val_auth

end InitECandidate.Solver.M6.ValTxAuth
