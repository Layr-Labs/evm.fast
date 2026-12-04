import InitECandidate.Solver.Divm.Tight11
import InitECandidate.Solver.Divm.DDV

/-!
# `u256_divmod` with the normalised-divisor bound on `divmnu`

`Divm/BoundedDD5.lean` with `T11.bdm_costP6` (`divmnu ≤ 812`), whose precondition — a divisor digit count
`1 ≤ n` with a nonzero top digit below `2^32` — is established in `digits_divmod` from the digits that
`u256_to_digits` stores (`DDV.u2d_val`), `digits_len`'s nonzero result (`DDV.dl_nz`), and `b ≠ 0` from
`u256_divmod`'s early exit.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.T6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Divm InitECandidate.Solver.Divm.VTop InitECandidate.Solver.Divm.DDV
open InitECandidate.Solver.Spec.Inv (rd Mem)

variable {σ : Type}

def PreD (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ MM N V : BitVec 64, vs[3]? = some (.val (.word MM)) ∧ vs[5]? = some (.val (.word N)) ∧
    vs[4]? = some (.val (.word V)) ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 8 ∧ 1 ≤ N.toNat ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0

theorem bdm_callee : Inv.CalleeCostP σ guestCtx (nm "divmnu") PreD T11.bdmExact6 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_dm hl
  refine Inv.CostP.pre T11.bdm_costP6 ?_
  rintro s _ ⟨hloc, MM, N, V, h3, h5, h4, hle, h8, h1, hX⟩
  have hl5 : 5 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩⟩⟩⟩ <;> simp_all
  have e3 := (hall 3 (by simp [dmParams]) (by omega)).1
  have e4 := (hall 4 (by simp [dmParams]) (by omega)).1
  have e5 := (hall 5 (by simp [dmParams]) hl5).1
  rw [List.getElem?_eq_getElem (by omega)] at h3 h4
  rw [List.getElem?_eq_getElem hl5] at h5
  simp only [Option.some.injEq] at h3 h4 h5
  refine ⟨⟨MM, N, ?_, ?_, hle, h8⟩, V, N, ?_, ?_, h1, hX⟩
  · rw [hloc]; rw [← h3]; exact e3
  · rw [hloc]; rw [← h5]; exact e5
  · rw [hloc]; rw [← h4]; exact e4
  · rw [hloc]; rw [← h5]; exact e5

#print axioms bdm_callee


section DD2
open InitECandidate.Solver.MemSafe.Helpers (ddTail ddZero)
open InitECandidate.Solver.Divm.T5 (QC QD QCi QDi qc_keep qd_keep ddz_cost leafG CD TC Le8 le8_set)

/-- Before `divmnu(q, r, u, mm, v, n)`. -/
def QE (N V X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ MM : BitVec 64, t.locals.lookup (nm "n") = some (.val (.word N)) ∧
    t.locals.lookup (nm "mm") = some (.val (.word MM)) ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 8 ∧
    t.locals.lookup (nm "v") = some (.val (.word V)) ∧
    rd t.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) = X

theorem l_tail (N V X : BitVec 64) (h1 : 1 ≤ N.toNat) (hX : X.toNat % 2 ^ 32 ≠ 0) :
    Inv.CostP σ guestCtx (QE N V X) (.seq CD TC) ((1 + T11.bdmExact6 + 0) + 1) := by
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (leafG (by decide_cbv)))
  refine Inv.costP_callD bdm_callee ?_
  rintro s _ ⟨MM, hn, hmm, hle, h8, hv, hx⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, -, h1'⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, h2⟩ := evs_cons_inv h1'
  obtain ⟨a3, r3, rfl, -, h3⟩ := evs_cons_inv h2
  obtain ⟨a4, r4, rfl, h4, h4'⟩ := evs_cons_inv h3
  obtain ⟨a5, r5, rfl, h5, h5'⟩ := evs_cons_inv h4'
  obtain ⟨a6, r6, rfl, h6, h6'⟩ := evs_cons_inv h5'
  rw [ev_lv, hmm] at h4; rw [ev_lv, hv] at h5; rw [ev_lv, hn] at h6
  cases h4; cases h5; cases h6
  exact ⟨MM, N, V, rfl, rfl, rfl, hle, h8, h1, by
    show (rd s.memory _).toNat % 2 ^ 32 ≠ 0
    rw [hx]; exact hX⟩

theorem ne_off {W a b : BitVec 64} {c d : Nat}
    (h : (BitVec.ofNat 64 c + a).toNat ≠ (BitVec.ofNat 64 d + b).toNat) :
    W + BitVec.ofNat 64 c + a ≠ W + BitVec.ofNat 64 d + b := by
  rw [BitVec.add_assoc, BitVec.add_assoc]; exact add_ne_add h

theorem toNat_off {c : Nat} {a : BitVec 64} (hc : c + a.toNat < 2 ^ 64) :
    (BitVec.ofNat 64 c + a).toNat = c + a.toNat := by
  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : c < 2 ^ 64), Nat.mod_eq_of_lt hc]

theorem toNat_mul8b {X : BitVec 64} (h : X.toNat < 2 ^ 60) : (X * BitVec.ofNat 64 8).toNat = 8 * X.toNat := by
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  ring

theorem a_ne_ws {W N I : BitVec 64} {d K : Nat} (hN1 : 1 ≤ N.toNat) (hN8 : N.toNat ≤ 8) (hI : I.toNat < K)
    (hdK : d + 8 * K ≤ 560) :
    W + BitVec.ofNat 64 560 + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8 ≠
      W + BitVec.ofNat 64 d + I * BitVec.ofNat 64 8 := by
  have hK : K ≤ 70 := by omega
  refine ne_off ?_
  rw [toNat_off (by rw [toNat_mul8 (by rw [toNat_sub1 hN1]; omega), toNat_sub1 hN1]; omega),
    toNat_off (by rw [toNat_mul8b (by omega)]; omega), toNat_mul8 (by rw [toNat_sub1 hN1]; omega),
    toNat_mul8b (by omega), toNat_sub1 hN1]
  omega


theorem qd_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h1 : x ≠ nm "n") (h2 : x ≠ nm "mm")
    (h : QD s) : QD (setVarHOLFinite x v s) := by
  obtain ⟨N, MM, hn, hmm, hle, h8⟩ := h
  exact ⟨N, MM, by rw [TxAl.lk_setVar_ne h1]; exact hn, by rw [TxAl.lk_setVar_ne h2]; exact hmm, hle, h8⟩

abbrev tailPrice : Nat := ((BitVec.ofNat 64 16).toNat + 1) * (0 + 1) + (1 + (0 + (((BitVec.ofNat 64 8).toNat + 1) * (0 + 1) +
  ((1 + T11.bdmExact6 + 0) + 1))))

abbrev vAddr (W N : BitVec 64) : BitVec 64 := W + BitVec.ofNat 64 560 + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8

/-- The `ddTail` frame: the workspace pointers and the top divisor digit. -/
def PT (W N X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QCi t ∧ t.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N)) ∧ rd t.memory (vAddr W N) = X

def Pl1 (W N : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QC t ∧ t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N))

def Pl2 (W N : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QD t ∧ t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N))

theorem l_ddtail (W N X : BitVec 64) (h1 : 1 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat % 2 ^ 32 ≠ 0) :
    Inv.CostP σ guestCtx (PT W N X) ddTail tailPrice := by
  unfold ddTail
  refine Inv.costP_seq (R := ZF "q" (W + BitVec.ofNat 64 216) (vAddr W N) X (Pl1 W N))
    (Inv.CostP.pre (ddz_cost (I := QC) (fun s h => h) (qc_keep (by decide_cbv) (by decide_cbv)) (by decide_cbv)
      (by decide_cbv) (by decide_cbv)) (fun _ _ h => h.1))
    (hoare_conseq (ddZero_frame (by decide) (fun I hI => a_ne_ws (K := 16) h1 h8 (by simpa using hI) (by norm_num))
        (fun s v h => ⟨⟨le8_set (by decide) h.1.1, le8_set (by decide) h.1.2⟩,
          by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.1, by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.2.1,
          by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.2.2⟩)
        (fun s m h => h) (fun s h => h))
      (fun s _ h => ⟨⟨h.1.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1⟩, h.2.1, h.2.2.2.2.2⟩) (fun r t _ _ q => q)) ?_
  refine Inv.costP_seq (R := fun t => (Pl2 W N t ∧ t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352)))) ∧
      rd t.memory (vAddr W N) = X) (Inv.costP_of_cost (leafG (by decide_cbv))) ?_ ?_
  · refine hoare_ite ?_ ?_
    · exact hoare_tailCall (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ h => by cases h
    · refine hoare_skip fun s _ ⟨⟨⟨⟨⟨N', hn', hN'⟩, ⟨MM, hmm, hMM⟩⟩, hr, hv, hn⟩, _, hx⟩, hc⟩ _ =>
        ⟨⟨⟨⟨N', MM, hn', hmm, ?_, hMM⟩, hv, hn⟩, hr⟩, hx⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hc
      rw [ev_lv, hmm] at hx; rw [ev_lv, hn'] at hy
      cases hx; cases hy
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
      by_contra hlt
      have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower MM N' = true := by
        simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def, decide_eq_true_eq]; omega
      rw [this] at hxy
      simp at hxy
  refine Inv.costP_seq (R := fun t => QDi t ∧ ZF "r" (W + BitVec.ofNat 64 352) (vAddr W N) X (Pl2 W N) t)
    (Inv.costP_of_cost (leafG (p := .assign .local (nm "i") (cw 0)) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun s _ ⟨⟨⟨⟨N', MM, hn, hmm, hle, h8'⟩, hv, hnn⟩, hr⟩, hx⟩ v hv' _ => fun _ => ?_
    rw [ev_cw] at hv'; cases hv'
    refine ⟨⟨⟨N', MM, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, by rw [TxAl.lk_setVar_ne (by decide)]; exact hmm,
      hle, h8'⟩, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩,
      ⟨⟨N', MM, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, by rw [TxAl.lk_setVar_ne (by decide)]; exact hmm,
      hle, h8'⟩, by rw [TxAl.lk_setVar_ne (by decide)]; exact hv, by rw [TxAl.lk_setVar_ne (by decide)]; exact hnn⟩,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hr, hx⟩
  refine Inv.costP_seq (R := ZF "r" (W + BitVec.ofNat 64 352) (vAddr W N) X (Pl2 W N))
    (Inv.CostP.pre (ddz_cost (I := QD) (fun s h => h) (qd_keep (by decide_cbv) (by decide_cbv)) (by decide_cbv)
      (by decide_cbv) (by decide_cbv)) (fun _ _ h => h.1))
    (hoare_conseq (ddZero_frame (by decide) (fun I hI => a_ne_ws (K := 8) h1 h8 (by simpa using hI) (by norm_num))
        (fun s v h => ⟨qd_set (by decide) (by decide) h.1,
          by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.1, by rw [TxAl.lk_setVar_ne (by decide)]; exact h.2.2⟩)
        (fun s m h => h) (fun s h => h))
      (fun s _ h => h.2) (fun r t _ _ q => q)) ?_
  refine Inv.CostP.pre (l_tail N (W + BitVec.ofNat 64 560) X h1 hX) ?_
  rintro t _ ⟨⟨⟨N', MM, hn, hmm, hle, h8'⟩, hv, hnn⟩, _, hx⟩
  rw [hn] at hnn; cases hnn
  exact ⟨MM, hn, hmm, hle, h8', hv, hx⟩

end DD2

section DD3
open InitECandidate.Solver.MemSafe.Helpers (ddTail ddZero ddBody digit digit_ne_zero mask32 ZeroFrom DLR DLRet dl_off
  funSpec_digits_len code_digits_divmod)
open InitECandidate.Solver.Divm.T5 (QC QD QCi QDi QA QB QU Wd Le8 le8_set wd_set wd_keep le8_keep dl_ret leafG)

def PB (W N X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QB t ∧ t.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    t.locals.lookup (nm "n") = some (.val (.word N)) ∧ rd t.memory (vAddr W N) = X

theorem l_mm (W N X : BitVec 64) (h1 : 1 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat % 2 ^ 32 ≠ 0) :
    Inv.CostP σ guestCtx (PB W N X)
      (.decCall (nm "mm") .one (nm "digits_len") [lv (nm "u"), lv (nm "m")] (.dec (nm "i") .one (cw 0) ddTail))
      (1 + (8 * (dlIt + 1) + 0) + tailPrice) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := DLPre 8) (dl_callee 8) ?_ (funSpec_digits_len guestCtx_code) ?_
  · rintro s _ ⟨⟨_, ⟨M, hm, hM⟩, _⟩, _⟩ vs hvs callee
    obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, h2⟩ := evs_cons_inv h1
    rw [ev_lv, hm] at hb
    cases hb
    exact ⟨M, rfl, hM⟩
  rintro s _ ⟨⟨⟨U, hu⟩, ⟨M, hm, hM⟩, hn8⟩, hq, hr, hv, hn, hx⟩ vs hvs callee v st hR _ _
  obtain ⟨w, rfl, hw⟩ := dl_ret hvs (by rw [ev_lv]; exact hu) (by rw [ev_lv]; exact hm) hR
  have hmem : st.memory = s.memory := (hR ⟨by simp, by simp⟩).2.1
  refine Inv.costP_dec fun t _ ht val hval _ => Inv.CostP.pre (l_ddtail W N X h1 h8 hX) ?_
  rintro t' _ rfl
  subst ht
  rw [ev_cw] at hval; cases hval
  have k : ∀ x, x ≠ nm "mm" → x ≠ nm "i" → ∀ y,
      s.locals.lookup x = y → (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
        (setVarHOLFinite (nm "mm") (.val (.word w)) { st with locals := s.locals })).locals.lookup x = y := by
    intro x h1 h2 y hy
    rw [TxAl.lk_setVar_ne (Ne.symm h2), TxAl.lk_setVar_ne (Ne.symm h1)]; exact hy
  obtain ⟨N', hn', hN'⟩ := hn8
  refine ⟨⟨⟨⟨N', k _ (by decide) (by decide) _ hn', hN'⟩, ⟨w, ?_, by omega⟩⟩, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩,
    k _ (by decide) (by decide) _ hq, k _ (by decide) (by decide) _ hr, k _ (by decide) (by decide) _ hv,
    k _ (by decide) (by decide) _ hn, ?_⟩
  · rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
  · show rd st.memory _ = X
    rw [hmem]; exact hx


theorem digit_lt (as : List (BitVec 64)) (k : Nat) : (digit as k).toNat < 2 ^ 32 := by
  unfold digit
  split
  · rw [BitVec.toNat_and, show mask32.toNat = 2 ^ 32 - 1 from rfl, Nat.and_two_pow_sub_one_eq_mod]
    exact Nat.mod_lt _ (by decide)
  · rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
    have := (as.getD (k / 2) 0).isLt
    exact Nat.div_lt_of_lt_mul (by simpa using this)

def PA (W : BitVec 64) (as : List (BitVec 64)) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  QA t ∧ t.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    t.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    t.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    ∀ k, k < 8 → rd t.memory (W + BitVec.ofNat 64 560 + BitVec.ofNat 64 (8 * k)) = digit as k

theorem l_n (W : BitVec 64) (as : List (BitVec 64)) (hlen : as.length = 4) (hnz : ∃ j, ∃ h : j < as.length, as[j] ≠ 0) :
    Inv.CostP σ guestCtx (PA W as)
      (.decCall (nm "n") .one (nm "digits_len") [lv (nm "v"), cw 8]
        (.decCall (nm "mm") .one (nm "digits_len") [lv (nm "u"), lv (nm "m")] (.dec (nm "i") .one (cw 0) ddTail)))
      (1 + (8 * (dlIt + 1) + 0) + (1 + (8 * (dlIt + 1) + 0) + tailPrice)) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := DLPre 8) (dl_callee 8) ?_
    ((funSpec_digits_len guestCtx_code).and dl_nz) ?_
  · rintro s _ _ vs hvs callee
    obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, h2⟩ := evs_cons_inv h1
    rw [ev_cw] at hb
    cases hb
    exact ⟨_, rfl, by decide⟩
  rintro s _ ⟨⟨hu, _, hm⟩, hq, hr, hv, hdg⟩ vs hvs callee v st ⟨hR1, hR2⟩ _ _
  obtain ⟨va, vb, rfl, ha, hb⟩ := Spec.Inv.evs_two_inv hvs
  rw [ev_lv, hv] at ha; cases ha
  rw [ev_cw] at hb; cases hb
  have hd := hR1 ⟨by simp, by simp⟩
  have hmem : st.memory = s.memory := hd.2.1
  obtain ⟨N, rfl, hN8', hz⟩ := hd.2.2 v rfl _ _ rfl
  have hnz' := hR2 _ rfl _ _ rfl N rfl
  have hN8 : N.toNat ≤ 8 := by simpa using hN8'
  have h1 : 1 ≤ N.toNat := by
    by_contra h0
    have hZ := hz (by omega)
    obtain ⟨j, hj, hne⟩ := hnz
    have hj4 : j < 4 := hlen ▸ hj
    rcases digit_ne_zero hj hne with h | h
    · apply h; rw [← hdg (2 * j) (by omega)]; exact hZ (2 * j) (by omega) (by simp; omega)
    · apply h; rw [← hdg (2 * j + 1) (by omega)]; exact hZ (2 * j + 1) (by omega) (by simp; omega)
  have hXd := hdg (N.toNat - 1) (by omega)
  have hX : (rd s.memory (W + BitVec.ofNat 64 560 + BitVec.ofNat 64 (8 * (N.toNat - 1)))).toNat % 2 ^ 32 ≠ 0 := by
    rw [hXd, Nat.mod_eq_of_lt (digit_lt _ _)]
    intro h0
    apply hnz' h1
    show rd s.memory _ = 0
    rw [hXd]; exact BitVec.eq_of_toNat_eq (by simpa using h0)
  refine Inv.CostP.pre (l_mm W N _ h1 hN8 hX) ?_
  rintro t _ rfl
  have k : ∀ x, x ≠ nm "n" → ∀ y, s.locals.lookup x = y →
      (setVarHOLFinite (nm "n") (.val (.word N)) { st with locals := s.locals }).locals.lookup x = y := by
    intro x h1 y hy
    rw [TxAl.lk_setVar_ne (Ne.symm h1)]; exact hy
  refine ⟨⟨wd_set (by decide) hu, le8_set (by decide) hm, ⟨N, lk_set_self _ _ _, hN8⟩⟩,
    k _ (by decide) _ hq, k _ (by decide) _ hr, k _ (by decide) _ hv, lk_set_self _ _ _, ?_⟩
  show rd st.memory _ = _
  rw [hmem, vAddr, dl_off h1]


abbrev ddPrice : Nat := 1 + (1 + (8 * (dlIt + 1) + 0) + (1 + (8 * (dlIt + 1) + 0) + tailPrice))

theorem l_dd (as : List (BitVec 64)) (hlen : as.length = 4) (hnz : ∃ j, ∃ h : j < as.length, as[j] ≠ 0) :
    Inv.CostP σ guestCtx (fun t => QU t ∧ t.locals.lookup (nm "d") = some (wv as)) ddBody ddPrice := by
  unfold ddBody
  refine Inv.costP_dec fun s0 _ h0 vq hvq _ => ?_
  obtain ⟨W, y, hW, hy, rfl⟩ := Spec.Inv.ev_add2_inv hvq
  rw [ev_cw] at hy; cases hy
  refine Inv.costP_dec fun s1 _ h1 vr hvr _ => ?_
  subst h1
  obtain ⟨W1, y, hW1, hy, rfl⟩ := Spec.Inv.ev_add2_inv hvr
  rw [ev_cw] at hy; cases hy
  have e1 : W = W1 := by
    have : ev s0 (.var .global (nm "u256_ws")) = some (.val (.word W1)) := hW1
    rw [hW] at this; cases this; rfl
  subst e1
  refine Inv.costP_dec fun s2 _ h2 vv hvv _ => ?_
  subst h2
  obtain ⟨W2, y, hW2, hy, rfl⟩ := Spec.Inv.ev_add2_inv hvv
  rw [ev_cw] at hy; cases hy
  have e2 : W = W2 := by
    have : ev s0 (.var .global (nm "u256_ws")) = some (.val (.word W2)) := hW2
    rw [hW] at this; cases this; rfl
  subst e2
  obtain ⟨⟨U, hu⟩, hm⟩ := h0.1
  have hd := h0.2
  refine Inv.costP_seq (R := PA W as)
    (Inv.costP_of_cost (leafG (p := .call (some (none, none)) (nm "u256_to_digits") [lv (nm "v"), lv (nm "d")]) (by decide_cbv)))
    ?_ (l_n W as hlen hnz)
  refine hoare_callD u2d_val fun s3 _ hs3 vs hvs callee v st hR _ => fun _ => ?_
  subst hs3
  obtain ⟨va, vb, rfl, ha, hb⟩ := Spec.Inv.evs_two_inv hvs
  rw [ev_lv, lk_set_self] at ha; cases ha
  rw [ev_lv, TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide), hd] at hb
  cases hb
  have hdg := hR v rfl _ as rfl hlen
  have k : ∀ x, x ≠ nm "v" → x ≠ nm "r" → x ≠ nm "q" → ∀ y, s0.locals.lookup x = y →
      ({ st with locals := (setVarHOLFinite (nm "v") (.val (.word (W + BitVec.ofNat 64 560)))
        (setVarHOLFinite (nm "r") (.val (.word (W + BitVec.ofNat 64 352)))
          (setVarHOLFinite (nm "q") (.val (.word (W + BitVec.ofNat 64 216))) s0))).locals } :
            PanSemStateFiniteExact 64 σ).locals.lookup x = y := by
    intro x h1 h2 h3 y hy
    show (setVarHOLFinite _ _ (setVarHOLFinite _ _ (setVarHOLFinite _ _ s0))).locals.lookup x = y
    rw [TxAl.lk_setVar_ne (Ne.symm h1), TxAl.lk_setVar_ne (Ne.symm h2), TxAl.lk_setVar_ne (Ne.symm h3)]; exact hy
  obtain ⟨M, hm', hM⟩ := hm
  refine ⟨⟨⟨U, k _ (by decide) (by decide) (by decide) _ hu⟩, ⟨_, lk_set_self _ _ _⟩,
    ⟨M, k _ (by decide) (by decide) (by decide) _ hm', hM⟩⟩, ?_, ?_, lk_set_self _ _ _, hdg⟩
  · show (setVarHOLFinite _ _ (setVarHOLFinite _ _ (setVarHOLFinite _ _ s0))).locals.lookup _ = _
    rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
  · show (setVarHOLFinite _ _ (setVarHOLFinite _ _ (setVarHOLFinite _ _ s0))).locals.lookup _ = _
    rw [TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _

def PreDD (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (U M : BitVec 64) (as : List (BitVec 64)), vs[0]? = some (.val (.word U)) ∧ vs[1]? = some (.val (.word M)) ∧
    vs[2]? = some (wv as) ∧ M.toNat ≤ 8 ∧ as.length = 4 ∧ ∃ j, ∃ h : j < as.length, as[j] ≠ 0

theorem dd_callee : Inv.CalleeCostP σ guestCtx (nm "digits_divmod") PreDD ddPrice := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_digits_divmod hl
  rintro s hs ⟨hloc, U, M, as, h0, h1, h2, h8, hl4, hnz⟩
  have hl2 : 2 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩ <;> simp_all
  have e0 := (hall 0 (by simp) (by omega)).1
  have e1 := (hall 1 (by simp) (by omega)).1
  have e2 := (hall 2 (by simp) hl2).1
  rw [List.getElem?_eq_getElem (by omega)] at h0 h1
  rw [List.getElem?_eq_getElem hl2] at h2
  simp only [Option.some.injEq] at h0 h1 h2
  refine l_dd as hl4 hnz s hs ⟨⟨⟨U, ?_⟩, ⟨M, ?_, h8⟩⟩, ?_⟩
  · rw [hloc, ← h0]; exact e0
  · rw [hloc, ← h1]; exact e1
  · rw [hloc, ← h2]; exact e2

end DD3

end InitECandidate.Solver.Divm.T6
