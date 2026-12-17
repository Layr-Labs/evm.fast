import InitECandidate.Solver.Divm.BnBFast
import InitECandidate.Solver.Divm.VTop
import InitECandidate.Solver.Divm.Again2

/-!
# Fast `bn_divmnu` under `1 ≤ n ≤ m ≤ 512`, `v[n-1] % 2^32 ≠ 0`, and disjoint `un` / `vn`

Combines:
1. `Divm.VTop` generalized from `m ≤ 8` to `m ≤ 512` (using `un + 8*m < vn` and `vn + 8*n < 2^64`),
   showing `vtop = vn[n-1] ∈ [2^31, 2^32)` after the normalization prefix;
2. `Divm.Again2` (`agμV ≤ 3`), bounding Knuth D's `while again == 1` correction loop by `4` passes
   instead of `2^32 + 1`;
3. `BoundedCountdown` / `while_lt_n` on `dmc2`, `dmc6`, and `dmc9` (`≤ 512` / `≤ 513` passes instead
   of `2^35 + 9`).

This drops `bn_divmnu` from `2.34 × 10^12` to `566,356` ticks (`4.13 × 10^6×` smaller!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.BnFastV
open Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Compiler.Encoders.Asm
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Divm
open InitECandidate.Solver.Divm.VTop (M32 norm_val add_ne_add toNat_sub1 ev_var ev_normVal cond_lower_zero_false)
open InitECandidate.Solver.Spec.Inv (rd Mem upd rd_upd store_word)

variable {σ : Type}

/-! ## 1. Address disjointness and normalized top digit `GV` for `n ≤ m ≤ 512` -/

abbrev vTopAddr (VN N : BitVec 64) : BitVec 64 :=
  VN + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8

private theorem toNat_mul8_512 {X : BitVec 64} (h : X.toNat ≤ 512) :
    (X * BitVec.ofNat 64 8).toNat = 8 * X.toNat := by
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat]
  rw [Nat.mod_eq_of_lt (by omega : 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  ring

private theorem toNat_vTopAddr {VN N : BitVec 64} (hN1 : 1 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hB : VN.toNat + 8 * N.toNat < 2 ^ 64) :
    (vTopAddr VN N).toNat = VN.toNat + 8 * (N.toNat - 1) := by
  unfold vTopAddr
  rw [BitVec.toNat_add, toNat_mul8_512 (by rw [toNat_sub1 hN1]; omega), toNat_sub1 hN1]
  rw [Nat.mod_eq_of_lt (by omega)]

private theorem ne_vTopAddr_vn {VN N I : BitVec 64} (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hI : I.toNat < N.toNat - 1) :
    vTopAddr VN N ≠ VN + I * BitVec.ofNat 64 8 := by
  unfold vTopAddr
  refine add_ne_add ?_
  rw [toNat_mul8_512 (by rw [toNat_sub1 (by omega)]; omega), toNat_sub1 (by omega),
      toNat_mul8_512 (by omega)]
  omega

private theorem ne_vTopAddr_vn0 {VN N : BitVec 64} (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512) :
    vTopAddr VN N ≠ VN := by
  have h := ne_vTopAddr_vn (VN := VN) (N := N) (I := 0#64) hN2 hN5 (by simp; omega)
  simpa using h

private theorem ne_vTopAddr_un {UN VN M N X : BitVec 64} (hN1 : 1 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hM5 : M.toNat ≤ 512) (hX : X.toNat ≤ M.toNat)
    (hDisj : UN.toNat + 8 * M.toNat < VN.toNat) (hB : VN.toNat + 8 * N.toNat < 2 ^ 64) :
    vTopAddr VN N ≠ UN + X * BitVec.ofNat 64 8 := by
  intro heq
  have h1 := congrArg BitVec.toNat heq
  rw [toNat_vTopAddr hN1 hN5 hB, BitVec.toNat_add, toNat_mul8_512 (by omega),
      Nat.mod_eq_of_lt (by omega)] at h1
  omega

private theorem ne_vTopAddr_un0 {UN VN M N : BitVec 64} (hN1 : 1 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hM5 : M.toNat ≤ 512) (hDisj : UN.toNat + 8 * M.toNat < VN.toNat)
    (hB : VN.toNat + 8 * N.toNat < 2 ^ 64) :
    vTopAddr VN N ≠ UN := by
  have h := ne_vTopAddr_un (UN := UN) (VN := VN) (M := M) (N := N) (X := 0#64)
    hN1 hN5 hM5 (by simp) hDisj hB
  simpa using h

/-- Normalized top divisor digit at `vn + (n - 1) * 8`. -/
def GV (VN N : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  2 ^ 31 ≤ (rd t.memory (vTopAddr VN N)).toNat ∧ (rd t.memory (vTopAddr VN N)).toNat < 2 ^ 32

/-- Entry precondition on `bn_divmnu` arguments. -/
def PreBnV (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (M V N UN VN : BitVec 64),
    vs[3]? = some (.val (.word M)) ∧ vs[4]? = some (.val (.word V)) ∧
    vs[5]? = some (.val (.word N)) ∧ vs[6]? = some (.val (.word UN)) ∧
    vs[7]? = some (.val (.word VN)) ∧
    1 ≤ N.toNat ∧ N.toNat ≤ M.toNat ∧ M.toNat ≤ 512 ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 ∧
    UN.toNat + 8 * M.toNat < VN.toNat ∧ VN.toNat + 8 * N.toNat < 2 ^ 64

/-- Entry state invariant of `bn_divmnu`. -/
def EntV (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (M V N UN VN : BitVec 64),
    s.locals.lookup (nm "m") = some (.val (.word M)) ∧
    s.locals.lookup (nm "v") = some (.val (.word V)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧
    s.locals.lookup (nm "un") = some (.val (.word UN)) ∧
    s.locals.lookup (nm "vn") = some (.val (.word VN)) ∧
    1 ≤ N.toNat ∧ N.toNat ≤ M.toNat ∧ M.toNat ≤ 512 ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 ∧
    UN.toNat + 8 * M.toNat < VN.toNat ∧ VN.toNat + 8 * N.toNat < 2 ^ 64

private theorem entV_smallB {s : PanSemStateFiniteExact 64 σ} (h : EntV s) : SmallB s := by
  obtain ⟨M, -, N, -, -, hm, -, hn, -, -, -, hNM, hM5, -, -, -⟩ := h
  exact ⟨M, N, hm, hn, hNM, hM5⟩

private theorem entV_set {s : PanSemStateFiniteExact 64 σ} {x : MlS} {v : ValueHOL 64}
    (hx : x ∉ [nm "m", nm "v", nm "n", nm "un", nm "vn"]) (h : EntV s) :
    EntV (setVarHOLFinite x v s) := by
  simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hx
  obtain ⟨h1, h2, h3, h4, h5⟩ := hx
  obtain ⟨M, V, N, UN, VN, hm, hv, hn, hun, hvn, rest⟩ := h
  exact ⟨M, V, N, UN, VN,
    by rw [TxAl.lk_setVar_ne h1]; exact hm,
    by rw [TxAl.lk_setVar_ne h2]; exact hv,
    by rw [TxAl.lk_setVar_ne h3]; exact hn,
    by rw [TxAl.lk_setVar_ne h4]; exact hun,
    by rw [TxAl.lk_setVar_ne h5]; exact hvn, rest⟩

/-- Fixed locals during normalization prefix. -/
private def LKV (V N M UN VN S : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "n") = some (.val (.word N)) ∧
  t.locals.lookup (nm "m") = some (.val (.word M)) ∧
  t.locals.lookup (nm "v") = some (.val (.word V)) ∧
  t.locals.lookup (nm "un") = some (.val (.word UN)) ∧
  t.locals.lookup (nm "vn") = some (.val (.word VN)) ∧
  t.locals.lookup (nm "s") = some (.val (.word S))

private theorem lkv_set {V N M UN VN S : BitVec 64} {x : MlS} {v : ValueHOL 64}
    {t : PanSemStateFiniteExact 64 σ}
    (hx : x ∉ [nm "n", nm "m", nm "v", nm "un", nm "vn", nm "s"]) (h : LKV V N M UN VN S t) :
    LKV V N M UN VN S (setVarHOLFinite x v t) := by
  simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hx
  obtain ⟨n1, n2, n3, n4, n5, n6⟩ := hx
  obtain ⟨h1, h2, h3, h4, h5, h6⟩ := h
  exact ⟨by rw [TxAl.lk_setVar_ne n1]; exact h1,
    by rw [TxAl.lk_setVar_ne n2]; exact h2,
    by rw [TxAl.lk_setVar_ne n3]; exact h3,
    by rw [TxAl.lk_setVar_ne n4]; exact h4,
    by rw [TxAl.lk_setVar_ne n5]; exact h5,
    by rw [TxAl.lk_setVar_ne n6]; exact h6⟩

private theorem lkv_mem {V N M UN VN S : BitVec 64} {t : PanSemStateFiniteExact 64 σ} {m : Mem}
    (h : LKV V N M UN VN S t) : LKV V N M UN VN S { t with memory := m } := h

/-! ## 2. Prefix Hoare lemmas (`dmc0`, `dmc2`, `dmc3`, `dmc4`, `dmc6`, `dmc7`) -/

private theorem dmc0_hoare :
    Hoare σ guestCtx EntV dmc0 (fun r t => r = none →
      ∃ (M V N UN VN : BitVec 64),
        t.locals.lookup (nm "m") = some (.val (.word M)) ∧
        t.locals.lookup (nm "v") = some (.val (.word V)) ∧
        t.locals.lookup (nm "n") = some (.val (.word N)) ∧
        t.locals.lookup (nm "un") = some (.val (.word UN)) ∧
        t.locals.lookup (nm "vn") = some (.val (.word VN)) ∧
        2 ≤ N.toNat ∧ N.toNat ≤ M.toNat ∧ M.toNat ≤ 512 ∧
        (rd t.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 ∧
        UN.toNat + 8 * M.toNat < VN.toNat ∧ VN.toNat + 8 * N.toNat < 2 ^ 64) := by
  unfold dmc0
  refine hoare_ite ?_ ?_
  · -- `then` branch always terminates with `.return 0`, so `r = none` is impossible
    refine hoare_dec fun _ _ _ _ _ _ => hoare_dec fun _ _ _ _ _ _ => ?_
    refine hoare_seq (R := fun _ _ => True) (hoare_assign fun _ _ _ _ _ _ => trivial)
      (fun _ _ _ hr _ _ h => absurd h hr) ?_
    refine hoare_seq (R := fun _ _ => True)
      (hoare_while (I := fun _ => True) (fun _ _ => trivial)
        (fun _ _ _ _ => ⟨fun _ => trivial, fun _ => trivial, fun _ => trivial, fun _ _ => trivial⟩)
        (fun _ _ _ _ => trivial))
      (fun _ _ _ hr _ _ h => absurd h hr) ?_
    refine hoare_seq (R := fun _ _ => True) (hoare_store fun _ _ _ _ _ _ _ _ _ => trivial)
      (fun _ _ _ hr _ _ h => absurd h hr) ?_
    exact hoare_return fun _ _ _ _ _ h => nomatch h
  · refine hoare_skip fun s _ ⟨⟨M, V, N, UN, VN, hm, hv, hn, hun, hvn, hN1, hNM, hM5, hnz, hDisj, hB⟩, hc⟩ _ => ?_
    have hne1 : N ≠ 1#64 := by
      intro h1; subst h1
      rw [ev_cmp (ev_var hn) (ev_cw s 1)] at hc
      have : wordCmpHOL .equal (BitVec.ofNat 64 1) (BitVec.ofNat 64 1) = true := by decide
      rw [this] at hc
      simp at hc
    have hN2 : 2 ≤ N.toNat := by
      by_contra hlt
      have : N.toNat = 1 := by omega
      exact hne1 (BitVec.eq_of_toNat_eq (by simpa using this))
    exact ⟨M, V, N, UN, VN, hm, hv, hn, hun, hvn, hN2, hNM, hM5, hnz, hDisj, hB⟩

private def I2V (V N M UN VN S X0 : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  LKV V N M UN VN S t ∧ ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    I.toNat ≤ N.toNat - 1 ∧
    (I.toNat = N.toNat - 1 → rd t.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) = X0) ∧
    (I.toNat < N.toNat - 1 → GV VN N t)

private theorem dmc2_bodyV (V N M UN VN S X0 : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hS : S.toNat < 32) (hX0 : 2 ^ 31 ≤ X0.toNat * 2 ^ S.toNat % 2 ^ 32) :
    Hoare σ guestCtx (fun s => I2V V N M UN VN S X0 s ∧ CondTrue s (.cmp .lower (cw 0) (.var .local (nm "i"))))
      (match dmc2 with | .while _ b => b | p => p) (fun r t => r = none ∧ I2V V N M UN VN S X0 t) := by
  refine hoare_seq (R := fun r t => r = none ∧ LKV V N M UN VN S t ∧ ∃ I : BitVec 64,
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧ 1 ≤ I.toNat ∧ I.toNat ≤ N.toNat - 1 ∧ GV VN N t)
    ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_store fun s _ ⟨⟨hL, I, hI, hle, hEq, hG⟩, hc⟩ w v mem ha hv hst => ?_
    obtain ⟨I', hI', hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") s hc
    rw [hI] at hI'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hI'
    subst hI'
    have h1 : 1 ≤ I.toNat := by
      rcases Nat.eq_zero_or_pos I.toNat with h | h
      · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h)) hne
      · exact h
    obtain ⟨hn, hm, hvv, hun, hvn, hs⟩ := hL
    rw [ev_add2 (ev_var hvn) (ev_mul2 (ev_var hI) (ev_cw _ 8))] at ha
    cases ha
    obtain ⟨b, rfl⟩ := ev_normVal (ev_add2 (ev_var hvv) (ev_mul2 (ev_var hI) (ev_cw _ 8))) hs hS hv
    rw [store_word hst]
    refine ⟨rfl, lkv_mem ⟨hn, hm, hvv, hun, hvn, hs⟩, I, hI, h1, hle, ?_⟩
    unfold GV; simp only
    by_cases hIN : I.toNat = N.toNat - 1
    · have hIe : I = N - BitVec.ofNat 64 1 := BitVec.eq_of_toNat_eq (by rw [toNat_sub1 (by omega)]; exact hIN)
      have hx := hEq hIN
      subst hIe
      rw [rd_upd, if_pos rfl, hx]
      exact norm_val b hX0
    · rw [rd_upd, if_neg (ne_vTopAddr_vn hN2 hN5 (by omega))]
      exact hG (by omega)
  · refine hoare_assign fun s _ ⟨_, hL, I, hI, h1, hle, hG⟩ v hv _ => ⟨rfl, lkv_set (by decide) hL, ?_⟩
    rw [ev_sub2 (ev_var hI) (ev_cw _ 1)] at hv
    cases hv
    refine ⟨I - BitVec.ofNat 64 1, lk_set_self _ _ _, ?_, fun h => absurd h ?_, fun _ => hG⟩
    · rw [toNat_sub1 h1]; omega
    · rw [toNat_sub1 h1]; omega

private theorem dmc2_hoareV (V N M UN VN S X0 : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hS : S.toNat < 32) (hX0 : 2 ^ 31 ≤ X0.toNat * 2 ^ S.toNat % 2 ^ 32) :
    Hoare σ guestCtx (I2V V N M UN VN S X0) dmc2 (fun r t => r = none → LKV V N M UN VN S t ∧ GV VN N t) := by
  unfold dmc2
  refine hoare_while (fun _ h => h) (hoare_conseq (dmc2_bodyV V N M UN VN S X0 hN2 hN5 hS hX0) (fun _ _ h => h)
      (fun r t _ _ ⟨hr, hI⟩ => ⟨fun _ => hI, fun h => (by rw [hr] at h; cases h), fun h => (by rw [hr] at h; cases h),
        fun _ h => (by rw [hr] at h; cases h)⟩)) ?_
  intro s _ ⟨hL, I, hI, _, _, hG⟩ hc _
  have := cond_lower_zero_false hI hc
  exact ⟨hL, hG (by omega)⟩

private theorem store_keepGV {VN N : BitVec 64} {P : PanSemStateFiniteExact 64 σ → Prop} {a e : ExpHOL 64}
    (hP : ∀ s, P s → GV VN N s)
    (haddr : ∀ s, P s → ∀ w, ev s a = some (.val (.word w)) → vTopAddr VN N ≠ w)
    (hval : ∀ s, P s → ∀ v, ev s e = some v → ∃ x, v = .val (.word x))
    (hPr : ∀ s (m : Mem), P s → P { s with memory := m } → True)
    (hKeep : ∀ s (m : Mem), P s → GV VN N { s with memory := m } → P { s with memory := m }) :
    Hoare σ guestCtx P (.store a e) (fun r t => r = none → P t) := by
  refine hoare_store fun s _ hp w v mem ha hv hst _ => ?_
  obtain ⟨x, rfl⟩ := hval s hp v hv
  rw [store_word hst]
  have hG' : GV VN N { s with memory := upd s.memory w x } := by
    unfold GV; simp only
    rw [rd_upd, if_neg (haddr s hp w ha)]
    exact hP s hp
  exact hKeep s _ hp hG'

private theorem dmc3_hoareV (V N M UN VN S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512) :
    Hoare σ guestCtx (fun s => LKV V N M UN VN S s ∧ GV VN N s) dmc3
      (fun r t => r = none → LKV V N M UN VN S t ∧ GV VN N t) := by
  unfold dmc3
  refine store_keepGV (fun _ h => h.2) (fun s h w hw => ?_) (fun _ _ _ hv => ev_op_word hv)
    (fun _ _ _ _ => trivial) (fun _ _ h hG => ⟨h.1, hG⟩)
  rw [ev_var h.1.2.2.2.2.1] at hw; cases hw
  exact ne_vTopAddr_vn0 hN2 hN5

private theorem dmc4_hoareV (V N M UN VN S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hM5 : M.toNat ≤ 512) (hDisj : UN.toNat + 8 * M.toNat < VN.toNat) (hB : VN.toNat + 8 * N.toNat < 2 ^ 64) :
    Hoare σ guestCtx (fun s => LKV V N M UN VN S s ∧ GV VN N s) dmc4
      (fun r t => r = none → LKV V N M UN VN S t ∧ GV VN N t) := by
  unfold dmc4
  refine store_keepGV (fun _ h => h.2) (fun s h w hw => ?_) (fun _ _ _ hv => ?_)
    (fun _ _ _ _ => trivial) (fun _ _ h hG => ⟨h.1, hG⟩)
  · rw [ev_add2 (ev_var h.1.2.2.2.1) (ev_mul2 (ev_var h.1.2.1) (ev_cw _ 8))] at hw
    cases hw
    exact ne_vTopAddr_un (by omega) hN5 hM5 (le_refl _) hDisj hB
  · obtain ⟨_, _, _, _, z, _, rfl⟩ := Spec.Inv.ev_shift_inv hv
    exact ⟨z, rfl⟩

private def I6V (V N M UN VN S : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  LKV V N M UN VN S t ∧ GV VN N t ∧ ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    I.toNat ≤ M.toNat

private theorem dmc6_hoareV (V N M UN VN S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hM5 : M.toNat ≤ 512) (hDisj : UN.toNat + 8 * M.toNat < VN.toNat) (hB : VN.toNat + 8 * N.toNat < 2 ^ 64) :
    Hoare σ guestCtx (I6V V N M UN VN S) dmc6
      (fun r t => r = none → LKV V N M UN VN S t ∧ GV VN N t) := by
  unfold dmc6
  refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ _ => ⟨h.1, h.2.1⟩)
  refine hoare_seq (R := fun r t => r = none ∧ I6V V N M UN VN S t ∧ CondTrue t (.cmp .lower (cw 0) (.var .local (nm "i"))))
    ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_store fun s _ ⟨⟨hL, hG, I, hI, hIM⟩, hc⟩ w v mem ha hv hst => ?_
    obtain ⟨x, rfl⟩ := ev_op_word hv
    rw [ev_add2 (ev_var hL.2.2.2.1) (ev_mul2 (ev_var hI) (ev_cw _ 8))] at ha
    cases ha
    rw [store_word hst]
    refine ⟨rfl, ⟨hL, ?_, I, hI, hIM⟩, hc⟩
    unfold GV; simp only
    rw [rd_upd, if_neg (ne_vTopAddr_un (by omega) hN5 hM5 hIM hDisj hB)]
    exact hG
  · refine hoare_assign fun s _ ⟨_, ⟨hL, hG, I, hI, hIM⟩, hc⟩ v hv _ => ?_
    obtain ⟨I', hI', hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") s hc
    rw [hI] at hI'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hI'
    subst hI'
    have h1 : 1 ≤ I.toNat := by
      rcases Nat.eq_zero_or_pos I.toNat with h | h
      · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h)) hne
      · exact h
    rw [ev_sub2 (ev_var hI) (ev_cw _ 1)] at hv; cases hv
    have hI6 : I6V V N M UN VN S (setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s) :=
      ⟨lkv_set (by decide) hL, hG, _, lk_set_self _ _ _, by rw [toNat_sub1 h1]; omega⟩
    refine ⟨fun _ => hI6, ?_, ?_, ?_⟩ <;> simp

private theorem dmc7_hoareV (V N M UN VN S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN5 : N.toNat ≤ 512)
    (hM5 : M.toNat ≤ 512) (hDisj : UN.toNat + 8 * M.toNat < VN.toNat) (hB : VN.toNat + 8 * N.toNat < 2 ^ 64) :
    Hoare σ guestCtx (fun s => LKV V N M UN VN S s ∧ GV VN N s) dmc7
      (fun r t => r = none → LKV V N M UN VN S t ∧ GV VN N t) := by
  unfold dmc7
  refine store_keepGV (fun _ h => h.2) (fun s h w hw => ?_) (fun _ _ _ hv => ev_op_word hv)
    (fun _ _ _ _ => trivial) (fun _ _ h hG => ⟨h.1, hG⟩)
  rw [ev_var h.1.2.2.2.1] at hw; cases hw
  exact ne_vTopAddr_un0 (by omega) hN5 hM5 hDisj hB

private theorem dmc2_cost512 :
    Inv.CostP σ guestCtx (fun s => wordOf s (nm "i") ≤ 512) dmc2 512 := by
  unfold dmc2
  exact BoundedCountdown.loop_cost (cap := 512) (nonzero_lower_zero _)
    (stepsB_sound _ false _ (by decide_cbv))
    (Cost.mono (B' := 0) (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)) (by decide))

private theorem dmc6_cost512 :
    Inv.CostP σ guestCtx (fun s => wordOf s (nm "i") ≤ 512) dmc6 512 := by
  unfold dmc6
  exact BoundedCountdown.loop_cost (cap := 512) (nonzero_lower_zero _)
    (stepsB_sound _ false _ (by decide_cbv))
    (Cost.mono (B' := 0) (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)) (by decide))

/-! ## 3. Fast `dBody` under `HasN512 ∧ VT` (`dWhileAgain` ≤ 4 iterations) -/

private def HasN512 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512

private def HasNV (s : PanSemStateFiniteExact 64 σ) : Prop := HasN512 s ∧ VT s

private def dIteQhat : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .notLower (ExpHOL.var .local (nm "ujn")) (ExpHOL.var .local (nm "vtop")))
    (ProgHOL.seq (ProgHOL.assign .local (nm "qhat") ((cw 4294967295)))
      (ProgHOL.assign .local (nm "rhat") (ExpHOL.op .sub
        [ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "ujn")) ((cw 32)), ExpHOL.var .local (nm "ujn1")],
         ExpHOL.panop .mul [ExpHOL.var .local (nm "qhat"), ExpHOL.var .local (nm "vtop")]])))
    (ProgHOL.decCall (nm "qr") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one]) (nm "div64by32")
      [ExpHOL.var .local (nm "ujn"), ExpHOL.var .local (nm "ujn1"), ExpHOL.var .local (nm "vtop")]
      (ProgHOL.seq (ProgHOL.assign .local (nm "qhat") (ExpHOL.rfield 0 (ExpHOL.var .local (nm "qr"))))
        (ProgHOL.assign .local (nm "rhat") (ExpHOL.rfield 1 (ExpHOL.var .local (nm "qr"))))))

private def dAgainBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "again") ((cw 0)))
    (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "rhat")) ((cw 4294967296)))
      (ProgHOL.ite (ExpHOL.cmp .lower
          (ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "rhat")) ((cw 32)), ExpHOL.var .local (nm "ujn2")])
          (ExpHOL.panop .mul [ExpHOL.var .local (nm "qhat"), ExpHOL.var .local (nm "vsec")]))
        (ProgHOL.seq (ProgHOL.assign .local (nm "qhat") (ExpHOL.op .sub [ExpHOL.var .local (nm "qhat"), (cw 1)]))
          (ProgHOL.seq (ProgHOL.assign .local (nm "rhat") (ExpHOL.op .add [ExpHOL.var .local (nm "rhat"), ExpHOL.var .local (nm "vtop")]))
            (ProgHOL.assign .local (nm "again") ((cw 1)))))
        (ProgHOL.skip))
      (ProgHOL.skip))

private def dWhileAgain : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .equal (ExpHOL.var .local (nm "again")) ((cw 1))) dAgainBody

private def dSubBody : ProgHOL 64 :=
  ProgHOL.dec (nm "p") .one (ExpHOL.panop .mul [ExpHOL.var .local (nm "qhat"),
      ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "vn"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]])])
    (ProgHOL.dec (nm "t") .one (ExpHOL.op .sub [ExpHOL.op .sub [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]]),
      ExpHOL.var .local (nm "k")], ExpHOL.op .and [ExpHOL.var .local (nm "p"), (cw 4294967295)]])
      (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
          ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]])
          (ExpHOL.op .and [ExpHOL.var .local (nm "t"), (cw 4294967295)]))
        (ProgHOL.seq (ProgHOL.assign .local (nm "k") (ExpHOL.op .sub [ExpHOL.shift .lsr (ExpHOL.var .local (nm "p")) ((cw 32)),
            ExpHOL.shift .asr (ExpHOL.var .local (nm "t")) ((cw 32))]))
          (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))))

private def dAddBody : ProgHOL 64 :=
  ProgHOL.dec (nm "t2") .one (ExpHOL.op .add [
      ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]]),
      ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "vn"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]]),
      ExpHOL.var .local (nm "k")])
    (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]])
        (ExpHOL.op .and [ExpHOL.var .local (nm "t2"), (cw 4294967295)]))
      (ProgHOL.seq (ProgHOL.assign .local (nm "k") (ExpHOL.shift .lsr (ExpHOL.var .local (nm "t2")) ((cw 32))))
        (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))))

private def dIteAdd : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .less (ExpHOL.var .local (nm "tt")) ((cw 0)))
    (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "q"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]])
        (ExpHOL.op .sub [ExpHOL.var .local (nm "qhat"), (cw 1)]))
      (ProgHOL.seq (ProgHOL.assign .local (nm "k") ((cw 0)))
        (ProgHOL.seq (ProgHOL.assign .local (nm "i") ((cw 0)))
          (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "n"))) dAddBody)
            (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
                ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 8)]])
              (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "tt"), ExpHOL.var .local (nm "k")], (cw 4294967295)]))))))
    (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "q"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]])
        (ExpHOL.var .local (nm "qhat")))
      (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
          ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 8)]])
        (ExpHOL.var .local (nm "tt"))))

private theorem dRest_eq : dRest =
    .dec (nm "ujn1") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .sub [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 1)], (cw 8)]]))
      (.dec (nm "ujn2") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
          ExpHOL.panop .mul [ExpHOL.op .sub [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 2)], (cw 8)]]))
        (.dec (nm "qhat") .one (cw 0)
          (.dec (nm "rhat") .one (cw 0)
            (.seq dIteQhat
              (.dec (nm "again") .one (cw 1)
                (.seq dWhileAgain
                  (.dec (nm "k") .one (cw 0)
                    (.seq (.assign .local (nm "i") (cw 0))
                      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) dSubBody)
                        (.dec (nm "tt") .one (.op .sub [lv (nm "ujn"), lv (nm "k")]) dIteAdd)))))))))) := rfl

private theorem dIteQhat_cost : Cost σ guestCtx dIteQhat 33 := by
  unfold dIteQhat
  refine (cost_ite (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
    (cost_decCall Div64Bound.callee (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono (by omega)

private theorem dAgainBody_stepV (s0 : PanSemStateFiniteExact 64 σ) (hJ : HasNV s0)
    (hc : CondTrue s0 (.cmp .equal (.var .local (nm "again")) (cw 1))) :
    Hoare σ guestCtx (fun t => t = s0) dAgainBody (fun r t => r = none ∧ HasNV t ∧ agμV t < agμV s0) := by
  obtain ⟨v, hv, hv1⟩ := cond_var_const hc
  have hv1' : v = 1 := by
    simp only [wordCmpHOL, beq_iff_eq] at hv1
    simpa using hv1
  subst hv1'
  obtain ⟨⟨N, hN, hN5⟩, ⟨V, hV, hV1, hV2⟩⟩ := hJ
  have hμ0 : agμV s0 = rf (rv s0) := by unfold agμV; rw [aw_of hv]; simp
  have hpos := rf_pos (rv s0)
  unfold dAgainBody
  refine hoare_seq (R := fun r t => r = none ∧ HasNV t ∧
      t.locals.lookup (nm "again") = some (.val (.word 0)) ∧
      t.locals.lookup (nm "rhat") = s0.locals.lookup (nm "rhat") ∧
      t.locals.lookup (nm "vtop") = some (.val (.word V))) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ hs v' hv' _ => ?_
    subst hs; rw [ev_cw] at hv'; cases hv'
    exact ⟨rfl, ⟨⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hN, hN5⟩,
      vt_set (by decide) ⟨V, hV, hV1, hV2⟩⟩, lk_set_self _ _ _,
      by rw [TxAl.lk_setVar_ne (by decide)],
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hV⟩
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨_, hj, ha, _⟩, _⟩ => ⟨rfl, hj, by rw [agμV_zero ha]; omega⟩)
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨⟨_, hj, ha, _⟩, _⟩, _⟩ => ⟨rfl, hj, by rw [agμV_zero ha]; omega⟩)
  refine hoare_seq (R := fun r t => r = none ∧ HasNV t ∧
      ∃ Rh : BitVec 64, t.locals.lookup (nm "rhat") = some (.val (.word Rh)) ∧ Rh.toNat < 2 ^ 32 ∧
        rv s0 = Rh.toNat ∧ t.locals.lookup (nm "vtop") = some (.val (.word V))) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨⟨⟨_, ⟨⟨N', hN', hN5'⟩, hvt'⟩, _, hrh, hvt⟩, hc1⟩, _⟩ _ _ _ => ?_
    obtain ⟨Rh, hRh, hRh1⟩ := cond_var_const hc1
    have hRhl : Rh.toNat < 2 ^ 32 := by
      simp only [wordCmpHOL] at hRh1
      have := BitVec.lt_def.mp (by simpa using hRh1)
      simpa using this
    exact ⟨rfl, ⟨⟨N', by rw [TxAl.lk_setVar_ne (by decide)]; exact hN', hN5'⟩, vt_set (by decide) hvt'⟩,
      Rh, by rw [TxAl.lk_setVar_ne (by decide)]; exact hRh, hRhl,
      by rw [hrh] at hRh; exact rv_of hRh,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hvt⟩
  refine hoare_seq (R := fun r t => r = none ∧ HasNV t ∧
      ∃ Rh : BitVec 64, t.locals.lookup (nm "rhat") = some (.val (.word (Rh + V))) ∧ Rh.toNat < 2 ^ 32 ∧
        rv s0 = Rh.toNat) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨_, ⟨⟨N', hN', hN5'⟩, hvt'⟩, Rh, hRh, hRhl, hrv, hvt⟩ v' hv' _ => ?_
    rw [ev_add2 (show ev s (.var .local (nm "rhat")) = some (.val (.word Rh)) from hRh)
      (show ev s (.var .local (nm "vtop")) = some (.val (.word V)) from hvt)] at hv'
    cases hv'
    exact ⟨rfl, ⟨⟨N', by rw [TxAl.lk_setVar_ne (by decide)]; exact hN', hN5'⟩, vt_set (by decide) hvt'⟩,
      Rh, lk_set_self _ _ _, hRhl, hrv⟩
  · refine hoare_assign fun s _ ⟨_, ⟨⟨N', hN', hN5'⟩, hvt'⟩, Rh, hRh, hRhl, hrv⟩ v' hv' _ => ?_
    rw [ev_cw] at hv'; cases hv'
    refine ⟨rfl, ⟨⟨N', by rw [TxAl.lk_setVar_ne (by decide)]; exact hN', hN5'⟩, vt_set (by decide) hvt'⟩, ?_⟩
    have hμ1 : agμV (setVarHOLFinite (nm "again") (.val (.word (BitVec.ofNat 64 1))) s) = rf (Rh + V).toNat := by
      unfold agμV
      rw [aw_of (lk_set_self _ _ _), rv_of (by rw [TxAl.lk_setVar_ne (by decide)]; exact hRh)]
      simp
    rw [hμ1, hμ0, hrv]
    have hsum : (Rh + V).toNat = Rh.toNat + V.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    rw [hsum]
    unfold rf
    split <;> split <;> (try split) <;> (try split) <;> omega

private theorem dWhileAgain_costV :
    Inv.CostP σ guestCtx HasNV dWhileAgain ((3 + 1) * (0 + 1)) := by
  unfold dWhileAgain
  refine Inv.costP_while agμV 3 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dAgainBody) (B := 0) (by decide_cbv)))
    ?_ ?_ ?_
  · intro s hs ⟨hJ, hc⟩ ht _
    exact (dAgainBody_stepV s hJ hc s hs rfl ht).2.1
  · intro s _ _ _
    unfold agμV; split
    · exact rf_le _
    · omega
  · intro k s hs ⟨hJ, hc, hk⟩ ht _
    have := (dAgainBody_stepV s hJ hc s hs rfl ht).2.2
    omega

private theorem dWhileAgain_hoareV :
    Hoare σ guestCtx HasNV dWhileAgain (fun r t => r = none → HasN512 t) := by
  unfold dWhileAgain
  refine hoare_while (I := HasNV) (fun _ h => h) ?_ (fun _ _ h _ _ => h.1)
  intro s hs ⟨hJ, hc⟩ ht
  obtain ⟨h0, hJ', -⟩ := dAgainBody_stepV s hJ hc s hs rfl ht
  exact ⟨fun _ => hJ', (fun h => by rw [h0] at h; cases h),
    (fun h => by rw [h0] at h; cases h), (fun _ h => by rw [h0] at h; cases h)⟩

private theorem while_lt_bound_costP {idx lim : MlS} {body : ProgHOL 64}
    (hb : Cost σ guestCtx body 0)
    (hsteps : Steps σ idx (· + 1) body)
    (hkeeps : Keeps σ lim body) :
    Inv.CostP σ guestCtx
      (fun s => ∃ L I0 : BitVec 64,
        s.locals.lookup lim = some (.val (.word L)) ∧ L.toNat ≤ 512 ∧
        s.locals.lookup idx = some (.val (.word I0)) ∧ I0.toNat ≤ 512)
      (.while (.cmp .lower (lv idx) (lv lim)) body) ((512 + 1) * (0 + 1)) := by
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    ∃ L I0 : BitVec 64, s.locals.lookup lim = some (.val (.word L)) ∧ L.toNat ≤ 512 ∧
      s.locals.lookup idx = some (.val (.word I0)) ∧ I0.toNat ≤ 512
  let mu : PanSemStateFiniteExact 64 σ → Nat := fun s => 512 - wordOf s idx
  have hstep : ∀ s, InCtx s guestCtx →
      I s → (∃ w, ev s (.cmp .lower (lv idx) (lv lim)) = some (.val (.word w)) ∧ w ≠ 0) →
      (evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue →
      I (evaluateHOLFiniteState s body).2 ∧ mu (evaluateHOLFiniteState s body).2 < mu s := by
    intro s _ ⟨L, I0, hl, hL, hi, hI0⟩ ⟨w, hw, hne⟩ htr
    obtain ⟨a, b, ha, hb', hab⟩ := ev_cmp_inv hw
    have hi' : ev s (lv idx) = some (.val (.word I0)) := hi
    have hl' : ev s (lv lim) = some (.val (.word L)) := hl
    rw [hi'] at ha; cases ha; rw [hl'] at hb'; cases hb'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
    have hlt : I0.toNat < L.toNat := by
      by_contra hge
      have : wordCmpHOL .lower I0 L = false := by simp [wordCmpHOL, BitVec.lt_def]; omega
      rw [this] at hab; exact hne hab
    have hi1 : (evaluateHOLFiniteState s body).2.locals.lookup idx = some (.val (.word (I0 + 1))) :=
      hsteps s I0 hi htr
    have hl1 : (evaluateHOLFiniteState s body).2.locals.lookup lim = some (.val (.word L)) :=
      (hkeeps s (by rcases htr with h | h <;> simp [LoopExit, h])).trans hl
    have hIp1 : (I0 + 1).toNat = I0.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    refine ⟨⟨L, I0 + 1, hl1, hL, hi1, by omega⟩, ?_⟩
    simp only [mu, wordOf, hi, hi1, hIp1]; omega
  exact Inv.costP_while (I := I) mu 512 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hb)
    (fun s hs ⟨hI, hc⟩ _ hr => (hstep s hs hI hc hr).1)
    (fun _ _ _ _ => Nat.sub_le _ _)
    (fun k s hs ⟨hI, hc, hmu⟩ _ hr => by rw [← hmu]; exact (hstep s hs hI hc hr).2)

private theorem dSubBody_cost : Cost σ guestCtx dSubBody 0 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

private theorem dAddBody_cost : Cost σ guestCtx dAddBody 0 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

abbrev dPriceV : Nat :=
  0 + (33 + ((3 + 1) * (0 + 1) + (0 + ((512 + 1) * (0 + 1) +
    max (0 + (0 + (0 + ((512 + 1) * (0 + 1) + 0)))) (0 + 0)))))

theorem dBody_costP_V : Inv.CostP σ guestCtx HasNV dBody dPriceV := by
  have hdecNV : ∀ {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {B : Nat},
      x ≠ nm "n" → x ≠ nm "vtop" → Inv.CostP σ guestCtx HasNV q B → Inv.CostP σ guestCtx HasNV (.dec x sh e q) B := by
    intro x sh e q B h1 h2 hq
    refine Inv.costP_dec fun s _ ⟨⟨N, hn, hN⟩, hvt⟩ _ _ _ => Inv.CostP.pre hq fun t _ ht => ?_
    subst ht; exact ⟨⟨N, by rw [TxAl.lk_setVar_ne h1]; exact hn, hN⟩, vt_set h2 hvt⟩
  have hdecN : ∀ {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {B : Nat},
      x ≠ nm "n" → Inv.CostP σ guestCtx HasN512 q B → Inv.CostP σ guestCtx HasN512 (.dec x sh e q) B := by
    intro x sh e q B hne hq
    refine Inv.costP_dec fun s _ ⟨N, hn, hN⟩ _ _ _ => Inv.CostP.pre hq fun t _ ht => ?_
    subst ht; exact ⟨N, by rw [TxAl.lk_setVar_ne hne]; exact hn, hN⟩
  unfold dBody dPriceV
  refine Inv.costP_seq (Ba := 0) (R := HasNV) (Inv.costP_of_cost (cost_assign _ _ _))
    (hoare_assign fun s _ ⟨⟨N, hn, hN⟩, hvt⟩ _ _ _ => fun _ =>
      ⟨⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN⟩, vt_set (by decide) hvt⟩) ?_
  refine hdecNV (by decide) (by decide) ?_
  rw [dRest_eq]
  refine hdecNV (by decide) (by decide) (hdecNV (by decide) (by decide)
    (hdecNV (by decide) (by decide) (hdecNV (by decide) (by decide) ?_)))
  refine Inv.costP_seq (R := HasNV) (Inv.costP_of_cost dIteQhat_cost) ?_ ?_
  · intro s _ ⟨⟨N, hn, hN⟩, hvt⟩ _ hr
    exact ⟨⟨N, (keepsB_sound (σ := σ) (nm "n") dIteQhat (by decide_cbv) s (Or.inl hr)).trans hn, hN⟩,
      vt_keeps (by decide_cbv) hvt (Or.inl hr)⟩
  refine hdecNV (by decide) (by decide) ?_
  refine Inv.costP_seq (R := HasN512) dWhileAgain_costV dWhileAgain_hoareV ?_
  refine hdecN (by decide) ?_
  refine Inv.costP_seq (R := fun s => ∃ N I0 : BitVec 64,
      s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
      s.locals.lookup (nm "i") = some (.val (.word I0)) ∧ I0.toNat ≤ 512)
    (Inv.costP_of_cost (cost_assign _ _ _))
    (hoare_assign fun s _ ⟨N, hn, hN⟩ v hv _ => fun _ => by
      rw [ev_cw] at hv; cases hv
      exact ⟨N, 0, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN, lk_set_self _ _ _, by decide⟩) ?_
  refine Inv.costP_seq (R := HasN512)
    (while_lt_bound_costP (idx := nm "i") (lim := nm "n") dSubBody_cost
      (by have h := stepsB_sound (σ := σ) (nm "i") true dSubBody (by decide_cbv); simpa [stepFun] using h)
      (keepsB_sound (σ := σ) (nm "n") dSubBody (by decide_cbv))) ?_ ?_
  · intro s _ ⟨N, _, hn, hN, _, _⟩ _ hr
    exact ⟨N, (keepsB_sound (σ := σ) (nm "n") _ (by decide_cbv) s (Or.inl hr)).trans hn, hN⟩
  · refine hdecN (by decide) ?_
    unfold dIteAdd
    refine Inv.costP_ite ?_ (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_store _ _)))
    refine Inv.CostP.pre (P := HasN512) ?_ (fun _ _ h => h.1)
    refine Inv.costP_seq (R := HasN512) (Inv.costP_of_cost (cost_store _ _))
      (hoare_store fun _ _ ⟨N, hn, hN⟩ _ _ _ _ _ _ _ => ⟨N, hn, hN⟩) ?_
    refine Inv.costP_seq (R := HasN512) (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun s _ ⟨N, hn, hN⟩ _ _ _ => fun _ => ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN⟩) ?_
    refine Inv.costP_seq (R := fun s => ∃ N I0 : BitVec 64,
        s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
        s.locals.lookup (nm "i") = some (.val (.word I0)) ∧ I0.toNat ≤ 512)
      (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun s _ ⟨N, hn, hN⟩ v hv _ => fun _ => by
        rw [ev_cw] at hv; cases hv
        exact ⟨N, 0, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN, lk_set_self _ _ _, by decide⟩) ?_
    refine Inv.costP_seq (R := fun _ => True)
      (while_lt_bound_costP (idx := nm "i") (lim := nm "n") dAddBody_cost
        (by have h := stepsB_sound (σ := σ) (nm "i") true dAddBody (by decide_cbv); simpa [stepFun] using h)
        (keepsB_sound (σ := σ) (nm "n") dAddBody (by decide_cbv)))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_store _ _))

/-! ## 4. Fast `dmc9` under `1 ≤ n ≤ m ≤ 512` -/

abbrev dmc9PV : Nat := 0 + ((512 + 1) * (0 + 1) + (0 + ((512 + 1) * (0 + 1) + 0)))

private def dmc9JBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "q"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]]) ((cw 0)))
    (ProgHOL.assign .local (nm "j") (ExpHOL.op .add [ExpHOL.var .local (nm "j"), (cw 1)]))

private def dmc9IBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "r"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]])
    (ExpHOL.op .or [ExpHOL.shift .lsr (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]])) (ExpHOL.var .local (nm "s")),
      ExpHOL.op .and [ExpHOL.shift .lsl (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"), ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)], (cw 8)]])) (ExpHOL.op .sub [(cw 32), ExpHOL.var .local (nm "s")]), (cw 4294967295)]]))
    (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))

private theorem dmc9_costP_V :
    Inv.CostP σ guestCtx (fun s => ∃ M N : BitVec 64,
      s.locals.lookup (nm "m") = some (.val (.word M)) ∧
      s.locals.lookup (nm "n") = some (.val (.word N)) ∧
      1 ≤ N.toNat ∧ N.toNat ≤ M.toNat ∧ M.toNat ≤ 512) dmc9 dmc9PV := by
  unfold dmc9 dmc9PV
  refine Inv.costP_seq (R := fun s => HasN512 s ∧ ∃ M J0 : BitVec 64,
      s.locals.lookup (nm "m") = some (.val (.word M)) ∧ M.toNat ≤ 512 ∧
      s.locals.lookup (nm "j") = some (.val (.word J0)) ∧ J0.toNat ≤ 512)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun s _ ⟨M, N, hm, hn, hN1, hNM, hM5⟩ v hv _ => fun _ => ?_
    rw [ev_add2 (ev_sub2 (ev_var hm) (ev_var hn)) (ev_cw s 1)] at hv; cases hv
    have hmn : (M - N).toNat = M.toNat - N.toNat :=
      BitVec.toNat_sub_of_le (BitVec.le_def.mpr hNM)
    have hj : (M - N + BitVec.ofNat 64 1).toNat = M.toNat - N.toNat + 1 := by
      rw [BitVec.toNat_add, hmn, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    exact ⟨⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, by omega⟩,
      M, M - N + BitVec.ofNat 64 1, by rw [TxAl.lk_setVar_ne (by decide)]; exact hm, hM5,
      lk_set_self _ _ _, by omega⟩
  refine Inv.costP_seq (R := HasN512)
    (Inv.CostP.pre
      (while_lt_bound_costP (idx := nm "j") (lim := nm "m") (body := dmc9JBody)
        (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv))
        (by have h := stepsB_sound (σ := σ) (nm "j") true dmc9JBody (by decide_cbv); simpa [stepFun] using h)
        (keepsB_sound (σ := σ) (nm "m") dmc9JBody (by decide_cbv)))
      (fun _ _ h => h.2)) ?_ ?_
  · intro s _ ⟨⟨N, hn, hN⟩, _⟩ _ hr
    exact ⟨N, (keepsB_sound (σ := σ) (nm "n") _ (by decide_cbv) s (Or.inl hr)).trans hn, hN⟩
  refine Inv.costP_seq (R := fun s => ∃ N I0 : BitVec 64,
      s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
      s.locals.lookup (nm "i") = some (.val (.word I0)) ∧ I0.toNat ≤ 512)
    (Inv.costP_of_cost (cost_assign _ _ _))
    (hoare_assign fun s _ ⟨N, hn, hN⟩ v hv _ => fun _ => by
      rw [ev_cw] at hv; cases hv
      exact ⟨N, 0, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN, lk_set_self _ _ _, by decide⟩) ?_
  refine Inv.costP_seq (R := fun _ => True)
    (while_lt_bound_costP (idx := nm "i") (lim := nm "n") (body := dmc9IBody)
      (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv))
      (by have h := stepsB_sound (σ := σ) (nm "i") true dmc9IBody (by decide_cbv); simpa [stepFun] using h)
      (keepsB_sound (σ := σ) (nm "n") dmc9IBody (by decide_cbv)))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))

/-! ## 5. Full `bn_divmnu` under `PreBnV` -/

abbrev bnbExactV : Nat :=
  (max (0 + ((512 * (aPrice2 + 1)) + 0)) 0 +
    (1 + 0 + (0 + (512 +
      (0 + (0 + (0 + (512 +
        (0 + (0 + (((513 + 1) * (dPriceV + 1)) + dmc9PV)))))))))))

theorem bnb_costP_V : Inv.CostP σ guestCtx EntV bnBody bnbExactV := by
  unfold bnBody dmBody bnbExactV
  refine Inv.costP_dec fun s0 _ h0 _ _ _ => ?_
  refine Inv.CostP.pre (P := EntV) ?_ (fun t _ ht => by subst ht; exact entV_set (by decide) h0)
  refine Inv.costP_dec fun s1 _ h1 _ _ _ => ?_
  refine Inv.CostP.pre (P := EntV) ?_ (fun t _ ht => by subst ht; exact entV_set (by decide) h1)
  refine Inv.costP_seq (Inv.CostP.pre chunk0_costPB (fun _ _ h => entV_smallB h)) dmc0_hoare ?_
  refine Band.costP_decCall
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)))
    (fun _ _ _ _ _ _ => trivial) (nlz_val.and nlz_mem) ?_
  intro s2 _ h2 vs hvs _ vS stS ⟨hnlz, hmem⟩ _ _
  obtain ⟨M, V, N, UN, VN, hm, hv, hn, hun, hvn, hN2, hNM, hM5, hnz, hDisj, hB⟩ := h2
  have hN5 : N.toNat ≤ 512 := by omega
  obtain ⟨v0, r0, rfl, hv0, hr0⟩ := evs_cons_inv hvs
  rw [evs_nil] at hr0; cases hr0
  have ha : ev s2 (.op .add [.var .local (nm "v"),
      .panop .mul [.op .sub [.var .local (nm "n"), cw 1], cw 8]]) =
      some (.val (.word (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8))) :=
    ev_add2 (ev_var hv) (ev_mul2 (ev_sub2 (ev_var hn) (ev_cw s2 1)) (ev_cw s2 8))
  have hv0eq : v0 = .val (.word (rd s2.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8))) :=
    VTop.ev_ld' ha hv0
  subst hv0eq
  set X0 := rd s2.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)
  obtain ⟨S, rfl, hSlt, hX0⟩ := hnlz _ rfl X0 rfl hnz
  set s3 := setVarHOLFinite (nm "s") (.val (.word S)) { stS with locals := s2.locals }
  have hLK3 : LKV V N M UN VN S s3 :=
    ⟨by rw [TxAl.lk_setVar_ne (by decide)]; exact hn,
     by rw [TxAl.lk_setVar_ne (by decide)]; exact hm,
     by rw [TxAl.lk_setVar_ne (by decide)]; exact hv,
     by rw [TxAl.lk_setVar_ne (by decide)]; exact hun,
     by rw [TxAl.lk_setVar_ne (by decide)]; exact hvn,
     lk_set_self _ _ _⟩
  have hX3 : rd s3.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) = X0 := by
    show rd stS.memory _ = X0; rw [hmem]; rfl
  refine Inv.CostP.pre (P := fun t => t = s3) ?_ (fun _ _ ht => ht)
  -- dmc1: i = n - 1
  refine Inv.costP_seq (R := fun t => I2V V N M UN VN S X0 t ∧ wordOf t (nm "i") ≤ 512)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc1) (B := 0) (by decide_cbv))) ?_ ?_
  · refine (hoare_assign fun t _ ht v hv' _ => fun _ => ?_)
    subst ht
    rw [ev_sub2 (ev_var hLK3.1) (ev_cw _ 1)] at hv'; cases hv'
    have hNm1 : (N - BitVec.ofNat 64 1).toNat = N.toNat - 1 := toNat_sub1 (by omega)
    refine ⟨⟨lkv_set (by decide) hLK3, N - 1#64, lk_set_self _ _ _, by omega, fun _ => hX3, fun h => absurd h (by omega)⟩, ?_⟩
    simp only [wordOf, lk_set_self]; omega
  -- dmc2
  refine Inv.costP_seq (R := fun t => LKV V N M UN VN S t ∧ GV VN N t)
    (Inv.CostP.pre dmc2_cost512 (fun _ _ h => h.2))
    (hoare_pre (dmc2_hoareV V N M UN VN S X0 hN2 hN5 hSlt hX0) (fun _ _ h => h.1)) ?_
  -- dmc3
  refine Inv.costP_seq (R := fun t => LKV V N M UN VN S t ∧ GV VN N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)))
    (dmc3_hoareV V N M UN VN S hN2 hN5) ?_
  -- dmc4
  refine Inv.costP_seq (R := fun t => LKV V N M UN VN S t ∧ GV VN N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)))
    (dmc4_hoareV V N M UN VN S hN2 hN5 hM5 hDisj hB) ?_
  -- dmc5: i = m - 1
  refine Inv.costP_seq (R := fun t => I6V V N M UN VN S t ∧ wordOf t (nm "i") ≤ 512)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv))) ?_ ?_
  · refine (hoare_assign fun t _ ⟨hL, hG⟩ v hv' _ => fun _ => ?_)
    rw [ev_sub2 (ev_var hL.2.1) (ev_cw _ 1)] at hv'; cases hv'
    have hMm1 : (M - BitVec.ofNat 64 1).toNat = M.toNat - 1 := toNat_sub1 (by omega)
    refine ⟨⟨lkv_set (by decide) hL, hG, M - 1#64, lk_set_self _ _ _, by omega⟩, ?_⟩
    simp only [wordOf, lk_set_self]; omega
  -- dmc6
  refine Inv.costP_seq (R := fun t => LKV V N M UN VN S t ∧ GV VN N t)
    (Inv.CostP.pre dmc6_cost512 (fun _ _ h => h.2))
    (hoare_pre (dmc6_hoareV V N M UN VN S hN2 hN5 hM5 hDisj hB) (fun _ _ h => h.1)) ?_
  -- dmc7
  refine Inv.costP_seq (R := fun t => LKV V N M UN VN S t ∧ GV VN N t)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)))
    (dmc7_hoareV V N M UN VN S hN2 hN5 hM5 hDisj hB) ?_
  -- var vtop = lds 1 (vn + (n - 1) * 8)
  refine Inv.costP_dec fun s4 _ ⟨hL4, hG4⟩ vtop hvtop _ => ?_
  have ha4 : ev s4 (.op .add [.var .local (nm "vn"),
      .panop .mul [.op .sub [.var .local (nm "n"), cw 1], cw 8]]) =
      some (.val (.word (vTopAddr VN N))) :=
    ev_add2 (ev_var hL4.2.2.2.2.1) (ev_mul2 (ev_sub2 (ev_var hL4.1) (ev_cw s4 1)) (ev_cw s4 8))
  have hvtopEq : vtop = .val (.word (rd s4.memory (vTopAddr VN N))) := VTop.ev_ld' ha4 hvtop
  subst hvtopEq
  -- var vsec = ...
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "m") = some (.val (.word M)) ∧
      t.locals.lookup (nm "n") = some (.val (.word N)) ∧ VT t) ?_ ?_
  swap
  · intro t _ ht; subst ht
    exact ⟨by rw [TxAl.lk_setVar_ne (by decide)]; exact hL4.2.1,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hL4.1,
      rd s4.memory (vTopAddr VN N), lk_set_self _ _ _, hG4.1, hG4.2⟩
  refine Inv.costP_dec fun s5 _ ⟨hm5, hn5, hvt5⟩ _ _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "m") = some (.val (.word M)) ∧
      t.locals.lookup (nm "n") = some (.val (.word N)) ∧ VT t) ?_ ?_
  swap
  · intro t _ ht; subst ht
    exact ⟨by rw [TxAl.lk_setVar_ne (by decide)]; exact hm5,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hn5, vt_set (by decide) hvt5⟩
  -- dmc8: j = m - n + 1
  let LoopI : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup (nm "m") = some (.val (.word M)) ∧
    t.locals.lookup (nm "n") = some (.val (.word N)) ∧
    VT t ∧ wordOf t (nm "j") ≤ 513
  refine Inv.costP_seq (R := LoopI)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv))) ?_ ?_
  · refine (hoare_assign fun t _ ⟨hmt, hnt, hvtt⟩ v hv' _ => fun _ => ?_)
    obtain ⟨w, rfl, hw⟩ := e_mnB t ⟨M, N, hmt, hnt, hNM, hM5⟩ v hv'
    refine ⟨by rw [TxAl.lk_setVar_ne (by decide)]; exact hmt,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hnt,
      vt_set (by decide) hvtt, ?_⟩
    simpa [wordOf, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update] using hw
  -- while 0 <+ j { dBody }; dmc9
  have hstepJ : Steps σ (nm "j") (fun w => w - 1) dBody := by
    have h := stepsB_sound (σ := σ) (nm "j") false dBody steps_j
    simpa [stepFun] using h
  have hkeepM : Keeps σ (nm "m") dBody := keepsB_sound (σ := σ) (nm "m") dBody (by decide_cbv)
  have hkeepN : Keeps σ (nm "n") dBody := keepsB_sound (σ := σ) (nm "n") dBody keeps_n
  have hkeepV : keepsB (nm "vtop") dBody = true := by decide_cbv
  have hDstep : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      LoopI s → (∃ w, ev s dCond = some (.val (.word w)) ∧ w ≠ 0) →
      (evaluateHOLFiniteState s dBody).1 = none ∨ (evaluateHOLFiniteState s dBody).1 = some .continue →
      LoopI (evaluateHOLFiniteState s dBody).2 ∧
        wordOf (evaluateHOLFiniteState s dBody).2 (nm "j") < wordOf s (nm "j") := by
    intro s _ ⟨hms, hns, hvts, hjs⟩ ⟨w, hw, hne⟩ htr
    obtain ⟨J, hJ, hJpos⟩ := nonzero_lower_zero (nm "j") s ⟨w, hw, hne⟩
    have hJ1 := hstepJ s J hJ htr
    have hlex : LoopExit (evaluateHOLFiniteState s dBody).1 := by rcases htr with h | h <;> simp [LoopExit, h]
    have hJgt : 0 < J.toNat := by
      by_contra h0; exact hJpos (BitVec.eq_of_toNat_eq (by simp; omega))
    have hJm1 : (J - 1).toNat = J.toNat - 1 := by
      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
    have hjv : wordOf s (nm "j") = J.toNat := by simp [wordOf, hJ]
    have hjv1 : wordOf (evaluateHOLFiniteState s dBody).2 (nm "j") = J.toNat - 1 := by
      unfold wordOf; rw [hJ1]; exact hJm1
    exact ⟨⟨(hkeepM s hlex).trans hms, (hkeepN s hlex).trans hns,
      vt_keeps hkeepV hvts hlex, by omega⟩, by omega⟩
  refine Inv.costP_seq (R := fun t => ∃ M' N' : BitVec 64,
      t.locals.lookup (nm "m") = some (.val (.word M')) ∧
      t.locals.lookup (nm "n") = some (.val (.word N')) ∧
      1 ≤ N'.toNat ∧ N'.toNat ≤ M'.toNat ∧ M'.toNat ≤ 512)
    (Inv.costP_while (I := LoopI) (fun s => wordOf s (nm "j")) 513 (fun _ h => h) (fun _ => rfl)
      (Inv.CostP.pre dBody_costP_V (fun _ _ h => ⟨⟨N, h.1.2.1, hN5⟩, h.1.2.2.1⟩))
      (fun s hs ⟨hI, hc⟩ _ hr => (hDstep s hs hI hc hr).1)
      (fun _ _ hI _ => hI.2.2.2)
      (fun k s hs ⟨hI, hc, hmu⟩ _ hr => by rw [← hmu]; exact (hDstep s hs hI hc hr).2))
    ?_ dmc9_costP_V
  · intro s _ ⟨hms, hns, _, _⟩ _ hr
    exact ⟨M, N, (keepsB_sound (σ := σ) (nm "m") _ (by decide_cbv) s (Or.inl hr)).trans hms,
      (keepsB_sound (σ := σ) (nm "n") _ (by decide_cbv) s (Or.inl hr)).trans hns,
      by omega, hNM, hM5⟩

theorem bnb_callee_V : Inv.CalleeCostP σ guestCtx (nm "bn_divmnu") PreBnV bnbExactV := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_bn hl
  refine Inv.CostP.pre bnb_costP_V ?_
  rintro s _ ⟨hloc, M, V, N, UN, VN, hM, hV, hN, hUN, hVN, hN1, hNM, hM5, hnz, hDisj, hB⟩
  have h8 : vs.length = 8 := by rw [← hlen]; rfl
  have hm := (hbind 3 (by decide) (by omega)).1
  have hv := (hbind 4 (by decide) (by omega)).1
  have hn := (hbind 5 (by decide) (by omega)).1
  have hun := (hbind 6 (by decide) (by omega)).1
  have hvn := (hbind 7 (by decide) (by omega)).1
  rw [List.getElem?_eq_getElem (by omega)] at hM hV hN hUN hVN
  simp only [Option.some.injEq] at hM hV hN hUN hVN
  refine ⟨M, V, N, UN, VN, ?_, ?_, ?_, ?_, ?_, hN1, hNM, hM5, hnz, hDisj, hB⟩
  · rw [hloc, ← hM]; exact hm
  · rw [hloc, ← hV]; exact hv
  · rw [hloc, ← hN]; exact hn
  · rw [hloc, ← hUN]; exact hun
  · rw [hloc, ← hVN]; exact hvn

#eval ("dPriceV", dPriceV)
#eval ("bnbExactV", bnbExactV)
#print axioms bnb_callee_V

end InitECandidate.Solver.Divm.BnFastV
