import InitECandidate.Solver.Divm.Nlz
import InitECandidate.Solver.Divm.Chunks

/-!
# `divmnu`'s normalised top divisor digit

From `v[n-1] mod 2^32 ≠ 0` and `2 ≤ n ≤ m ≤ 8` on entry, the prefix of `divmnu` (`nlz32`, the
normalisation loops and stores) leaves `vn[n-1] ∈ [2^31, 2^32)`, which `var vtop = lds(vn + (n-1)*8)`
then reads.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Divm.VTop
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.Divm
open InitECandidate.Solver.Spec.Inv (rd Mem upd rd_upd store_word)

variable {σ : Type}

abbrev M32 : BitVec 64 := BitVec.ofNat 64 4294967295

theorem norm_val {X S : BitVec 64} (b : BitVec 64) (h : 2 ^ 31 ≤ X.toNat * 2 ^ S.toNat % 2 ^ 32) :
    2 ^ 31 ≤ (((X <<< S.toNat) ||| b) &&& M32).toNat ∧ (((X <<< S.toNat) ||| b) &&& M32).toNat < 2 ^ 32 := by
  rw [BitVec.toNat_and, BitVec.toNat_or, BitVec.toNat_shiftLeft, Nat.shiftLeft_eq,
    show M32.toNat = 2 ^ 32 - 1 from rfl, Nat.and_two_pow_sub_one_eq_mod, Nat.or_mod_two_pow,
    Nat.mod_mod_of_dvd _ (by decide : 2 ^ 32 ∣ 2 ^ 64)]
  refine ⟨le_trans h (Nat.left_le_or), ?_⟩
  exact Nat.or_lt_two_pow (Nat.mod_lt _ (by decide)) (Nat.mod_lt _ (by decide))

theorem add_ne_add {B X Y : BitVec 64} (h : X.toNat ≠ Y.toNat) : B + X ≠ B + Y := by
  intro e; apply h
  rw [BitVec.add_comm B X, BitVec.add_comm B Y] at e
  have := congrArg (fun z => z - B) e
  simp only [BitVec.add_sub_cancel] at this
  rw [this]

/-- `vn + (n-1)*8` with `vn = W + 144`. -/
abbrev vA (W N : BitVec 64) : BitVec 64 := W + BitVec.ofNat 64 144 + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8

theorem toNat_mul8 {X : BitVec 64} (h : X.toNat ≤ 8) : (X * BitVec.ofNat 64 8).toNat = 8 * X.toNat := by
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat]; rw [Nat.mod_eq_of_lt (by omega : 8 < 2 ^ 64)]
  rw [Nat.mod_eq_of_lt (by omega)]; ring

theorem toNat_sub1 {N : BitVec 64} (h : 1 ≤ N.toNat) : (N - BitVec.ofNat 64 1).toNat = N.toNat - 1 := by
  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using h)]; simp

theorem vA_eq (W N : BitVec 64) : vA W N = W + (BitVec.ofNat 64 144 + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) :=
  BitVec.add_assoc _ _ _

theorem vA_off {N : BitVec 64} (h1 : 2 ≤ N.toNat) (h8 : N.toNat ≤ 8) :
    (BitVec.ofNat 64 144 + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat = 144 + 8 * (N.toNat - 1) := by
  rw [BitVec.toNat_add, toNat_mul8 (by rw [toNat_sub1 (by omega)]; omega), toNat_sub1 (by omega)]
  simp only [BitVec.toNat_ofNat]; omega

/-- A store to `W + X` with `X ≠ 144 + 8(N-1)` misses `vA W N`. -/
theorem ne_vA {W N X : BitVec 64} (h1 : 2 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat ≠ 144 + 8 * (N.toNat - 1)) :
    vA W N ≠ W + X := by
  rw [vA_eq]; exact add_ne_add (by rw [vA_off h1 h8]; omega)

/-- The normalised top digit. -/
def G (W N : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  2 ^ 31 ≤ (rd t.memory (vA W N)).toNat ∧ (rd t.memory (vA W N)).toNat < 2 ^ 32

/-- The fixed locals of the prefix. -/
def LK (W V N M S : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "n") = some (.val (.word N)) ∧ t.locals.lookup (nm "m") = some (.val (.word M)) ∧
  t.locals.lookup (nm "v") = some (.val (.word V)) ∧
  t.locals.lookup (nm "un") = some (.val (.word (W + BitVec.ofNat 64 0))) ∧
  t.locals.lookup (nm "vn") = some (.val (.word (W + BitVec.ofNat 64 144))) ∧
  t.locals.lookup (nm "s") = some (.val (.word S))

theorem lk_set {W V N M S : BitVec 64} {x : MlS} {v : ValueHOL 64} {t : PanSemStateFiniteExact 64 σ}
    (hx : x ∉ [nm "n", nm "m", nm "v", nm "un", nm "vn", nm "s"]) (h : LK W V N M S t) :
    LK W V N M S (setVarHOLFinite x v t) := by
  simp only [List.mem_cons, List.not_mem_nil, or_false, not_or] at hx
  obtain ⟨h1, h2, h3, h4, h5, h6⟩ := h
  obtain ⟨n1, n2, n3, n4, n5, n6⟩ := hx
  exact ⟨by rw [TxAl.lk_setVar_ne n1]; exact h1, by rw [TxAl.lk_setVar_ne n2]; exact h2,
    by rw [TxAl.lk_setVar_ne n3]; exact h3, by rw [TxAl.lk_setVar_ne n4]; exact h4,
    by rw [TxAl.lk_setVar_ne n5]; exact h5, by rw [TxAl.lk_setVar_ne n6]; exact h6⟩

theorem lk_mem {W V N M S : BitVec 64} {t : PanSemStateFiniteExact 64 σ} {m : Mem} (h : LK W V N M S t) :
    LK W V N M S { t with memory := m } := h

theorem ev_var {s : PanSemStateFiniteExact 64 σ} {x : MlS} {w : BitVec 64}
    (h : s.locals.lookup x = some (.val (.word w))) : ev s (.var .local x) = some (.val (.word w)) := h

theorem mem_word' (m : Mem) (a : BitVec 64) : m a = .word (rd m a) := by
  unfold rd; split; rename_i w h; exact h

theorem ev_ld' {s : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64} {w : BitVec 64} {v : ValueHOL 64}
    (ha : ev s a = some (.val (.word w))) (h : ev s (.load .one a) = some v) :
    v = .val (.word (rd s.memory w)) := by
  obtain ⟨w', hw', -, rfl⟩ := ev_load_one h
  rw [ha] at hw'
  cases hw'
  rw [mem_word' s.memory w]

theorem or_fold (x y : BitVec 64) : wordOpHOL .or [x, y] = some (x ||| (y ||| 0#64)) := rfl

theorem ev_or2_inv {s : PanSemStateFiniteExact 64 σ} {a b : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.op .or [a, b]) = some v) :
    ∃ x y, ev s a = some (.val (.word x)) ∧ ev s b = some (.val (.word y)) ∧
      v = .val (.word (x ||| (y ||| 0#64))) := by
  obtain ⟨x, y, ha, hb, he⟩ := Spec.Inv.ev_op2_inv h
  refine ⟨x, y, ha, hb, ?_⟩
  rw [he, or_fold] at h
  simp only [Option.map_some, Option.some.injEq] at h
  exact h.symm

/-- The value stored by the normalisation loops: `((ld(p) << s) | rest) & M32`. -/
theorem ev_normVal {s : PanSemStateFiniteExact 64 σ} {pa rest : ExpHOL 64} {P S : BitVec 64} {v : ValueHOL 64}
    (hp : ev s pa = some (.val (.word P))) (hs : s.locals.lookup (nm "s") = some (.val (.word S)))
    (hS : S.toNat < 32)
    (h : ev s (.op .and [.op .or [.shift .lsl (.load .one pa) (.var .local (nm "s")), rest], cw 4294967295]) = some v) :
    ∃ b : BitVec 64, v = .val (.word (((rd s.memory P <<< S.toNat) ||| b) &&& M32)) := by
  obtain ⟨x, y, hx, hy, rfl⟩ := Spec.Inv.ev_and2_inv h
  rw [ev_cw] at hy; cases hy
  obtain ⟨a, b, ha, hb, hab⟩ := ev_or2_inv hx
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
  subst hab
  obtain ⟨x1, y1, h1, h2, z, hz, hza⟩ := Spec.Inv.ev_shift_inv ha
  have := ev_ld' hp (h1 ▸ rfl : ev s (.load .one pa) = some (.val (.word x1)))
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at this
  subst this
  have h2' : ev s (.var .local (nm "s")) = some (.val (.word S)) := hs
  rw [h2'] at h2; cases h2
  simp only [wordShiftHOL, show ¬(S.toNat ≠ 0 ∧ 64 ≤ S.toNat) by omega, if_false, Option.some.injEq] at hz
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hza
  subst hza; subst hz
  exact ⟨_, rfl⟩


/-! ## The `vn` loop -/

def I2 (W V N M S X0 : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  LK W V N M S t ∧ ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    I.toNat ≤ N.toNat - 1 ∧
    (I.toNat = N.toNat - 1 → rd t.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) = X0) ∧
    (I.toNat < N.toNat - 1 → G W N t)

theorem cond_lower_zero_false {s : PanSemStateFiniteExact 64 σ} {I : BitVec 64}
    (hI : s.locals.lookup (nm "i") = some (.val (.word I)))
    (hc : ev s (.cmp .lower (cw 0) (.var .local (nm "i"))) = some (.val (.word 0))) : I.toNat = 0 := by
  rw [ev_cmp (ev_cw _ _) (ev_var hI)] at hc
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hc
  by_contra h0
  have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower (BitVec.ofNat 64 0) I = true := by
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def, decide_eq_true_eq]; simp; omega
  rw [this] at hc; exact absurd hc (by decide)

theorem dmc2_body (W V N M S X0 : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8) (hS : S.toNat < 32)
    (hX0 : 2 ^ 31 ≤ X0.toNat * 2 ^ S.toNat % 2 ^ 32) :
    Hoare σ guestCtx (fun s => I2 W V N M S X0 s ∧ CondTrue s (.cmp .lower (cw 0) (.var .local (nm "i"))))
      (match dmc2 with | .while _ b => b | p => p) (fun r t => r = none ∧ I2 W V N M S X0 t) := by
  refine hoare_seq (R := fun r t => r = none ∧ LK W V N M S t ∧ ∃ I : BitVec 64,
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧ 1 ≤ I.toNat ∧ I.toNat ≤ N.toNat - 1 ∧ G W N t)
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
    refine ⟨rfl, lk_mem ⟨hn, hm, hvv, hun, hvn, hs⟩, I, hI, h1, hle, ?_⟩
    unfold G
    simp only
    by_cases hIN : I.toNat = N.toNat - 1
    · have hIe : I = N - BitVec.ofNat 64 1 := BitVec.eq_of_toNat_eq (by rw [toNat_sub1 (by omega)]; exact hIN)
      have hx := hEq hIN
      subst hIe
      rw [rd_upd, if_pos rfl, hx]
      exact norm_val b hX0
    · have hne' : vA W N ≠ W + BitVec.ofNat 64 144 + I * BitVec.ofNat 64 8 := by
        rw [BitVec.add_assoc]
        refine ne_vA hN2 hN8 ?_
        rw [BitVec.toNat_add, toNat_mul8 (by omega)]; simp only [BitVec.toNat_ofNat]; omega
      rw [rd_upd, if_neg hne']
      exact hG (by omega)
  · refine hoare_assign fun s _ ⟨_, hL, I, hI, h1, hle, hG⟩ v hv _ => ⟨rfl, lk_set (by decide) hL, ?_⟩
    rw [ev_sub2 (ev_var hI) (ev_cw _ 1)] at hv
    cases hv
    refine ⟨I - BitVec.ofNat 64 1, lk_set_self _ _ _, ?_, fun h => absurd h ?_, fun _ => hG⟩
    · rw [toNat_sub1 h1]; omega
    · rw [toNat_sub1 h1]; omega

theorem dmc2_hoare (W V N M S X0 : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8) (hS : S.toNat < 32)
    (hX0 : 2 ^ 31 ≤ X0.toNat * 2 ^ S.toNat % 2 ^ 32) :
    Hoare σ guestCtx (I2 W V N M S X0) dmc2 (fun r t => r = none → LK W V N M S t ∧ G W N t) := by
  unfold dmc2
  refine hoare_while (fun s h => h) (hoare_conseq (dmc2_body W V N M S X0 hN2 hN8 hS hX0) (fun s _ h => h)
      (fun r t _ _ ⟨hr, hI⟩ => ⟨fun _ => hI, fun h => (by rw [hr] at h; cases h), fun h => (by rw [hr] at h; cases h),
        fun v h => (by rw [hr] at h; cases h)⟩)) ?_
  intro s _ ⟨hL, I, hI, hle, _, hG⟩ hc _
  have := cond_lower_zero_false hI hc
  exact ⟨hL, hG (by omega)⟩


/-! ## Stores that miss `vA` -/

theorem store_keepG {W N : BitVec 64} {P Pr : PanSemStateFiniteExact 64 σ → Prop} {a e : ExpHOL 64}
    (hP : ∀ s, P s → G W N s)
    (haddr : ∀ s, P s → ∀ w, ev s a = some (.val (.word w)) → vA W N ≠ w)
    (hval : ∀ s, P s → ∀ v, ev s e = some v → ∃ x, v = .val (.word x))
    (hPr : ∀ s (m : Mem), P s → Pr { s with memory := m }) :
    Hoare σ guestCtx P (.store a e) (fun r t => r = none → Pr t ∧ G W N t) := by
  refine hoare_store fun s _ hp w v mem ha hv hst _ => ?_
  obtain ⟨x, rfl⟩ := hval s hp v hv
  rw [store_word hst]
  refine ⟨hPr s _ hp, ?_⟩
  have hne := haddr s hp w ha
  unfold G; simp only
  rw [rd_upd, if_neg hne]
  exact hP s hp

theorem un_off {W X : BitVec 64} (hX : X.toNat ≤ 8) :
    W + BitVec.ofNat 64 0 + X * BitVec.ofNat 64 8 = W + (X * BitVec.ofNat 64 8) := by
  rw [BitVec.add_zero]

/-- `un + x*8` with `x ≤ 8` misses `vA`. -/
theorem ne_un {W N X : BitVec 64} (h1 : 2 ≤ N.toNat) (h8 : N.toNat ≤ 8) (hX : X.toNat ≤ 8) :
    vA W N ≠ W + BitVec.ofNat 64 0 + X * BitVec.ofNat 64 8 := by
  rw [un_off hX]; exact ne_vA h1 h8 (by rw [toNat_mul8 hX]; omega)

theorem dmc3_hoare (W V N M S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8)
    {Pr : PanSemStateFiniteExact 64 σ → Prop} (hPr : ∀ s (m : Mem), Pr s → Pr { s with memory := m }) :
    Hoare σ guestCtx (fun s => Pr s ∧ LK W V N M S s ∧ G W N s) dmc3
      (fun r t => r = none → (Pr t ∧ LK W V N M S t) ∧ G W N t) := by
  unfold dmc3
  refine store_keepG (fun s h => h.2.2) (fun s h w hw => ?_) (fun s _ v hv => ev_op_word hv)
    (fun s m h => ⟨hPr s m h.1, h.2.1⟩)
  rw [ev_var h.2.1.2.2.2.2.1] at hw
  cases hw
  have := ne_vA (W := W) hN2 hN8 (X := BitVec.ofNat 64 144) (by simp only [BitVec.toNat_ofNat]; omega)
  exact this

theorem dmc4_hoare (W V N M S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8) (hM8 : M.toNat ≤ 8)
    {Pr : PanSemStateFiniteExact 64 σ → Prop} (hPr : ∀ s (m : Mem), Pr s → Pr { s with memory := m }) :
    Hoare σ guestCtx (fun s => Pr s ∧ LK W V N M S s ∧ G W N s) dmc4
      (fun r t => r = none → (Pr t ∧ LK W V N M S t) ∧ G W N t) := by
  unfold dmc4
  refine store_keepG (fun s h => h.2.2) (fun s h w hw => ?_) (fun s _ v hv => ?_)
    (fun s m h => ⟨hPr s m h.1, h.2.1⟩)
  · rw [ev_add2 (ev_var h.2.1.2.2.2.1) (ev_mul2 (ev_var h.2.1.2.1) (ev_cw _ 8))] at hw
    cases hw
    exact ne_un hN2 hN8 hM8
  · obtain ⟨_, _, _, _, z, _, rfl⟩ := Spec.Inv.ev_shift_inv hv
    exact ⟨z, rfl⟩

theorem dmc7_hoare (W V N M S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8)
    {Pr : PanSemStateFiniteExact 64 σ → Prop} (hPr : ∀ s (m : Mem), Pr s → Pr { s with memory := m }) :
    Hoare σ guestCtx (fun s => Pr s ∧ LK W V N M S s ∧ G W N s) dmc7
      (fun r t => r = none → (Pr t ∧ LK W V N M S t) ∧ G W N t) := by
  unfold dmc7
  refine store_keepG (fun s h => h.2.2) (fun s h w hw => ?_) (fun s _ v hv => ev_op_word hv)
    (fun s m h => ⟨hPr s m h.1, h.2.1⟩)
  rw [ev_var h.2.1.2.2.2.1] at hw
  cases hw
  have := ne_un (W := W) (X := BitVec.ofNat 64 0) hN2 hN8 (by decide)
  rw [show BitVec.ofNat 64 0 * BitVec.ofNat 64 8 = BitVec.ofNat 64 0 from rfl, BitVec.add_zero] at this
  exact this

/-! ## The `un` loop -/

def I6 (W V N M S : BitVec 64) (Pr : PanSemStateFiniteExact 64 σ → Prop) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  (Pr t ∧ LK W V N M S t) ∧ G W N t ∧ ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ 8

theorem dmc6_hoare (W V N M S : BitVec 64) (hN2 : 2 ≤ N.toNat) (hN8 : N.toNat ≤ 8)
    {Pr : PanSemStateFiniteExact 64 σ → Prop} (hPr : ∀ s (m : Mem), Pr s → Pr { s with memory := m })
    (hPi : ∀ s v, Pr s → Pr (setVarHOLFinite (nm "i") v s))
    (hPc : ∀ s, Pr s → Pr (decClockHOLFinite s)) :
    Hoare σ guestCtx (I6 W V N M S Pr) dmc6 (fun r t => r = none → (Pr t ∧ LK W V N M S t) ∧ G W N t) := by
  unfold dmc6
  refine hoare_while (fun s h => ⟨⟨hPc s h.1.1, h.1.2⟩, h.2⟩) ?_ (fun s _ h _ _ => ⟨h.1, h.2.1⟩)
  refine hoare_seq (R := fun r t => r = none ∧ I6 W V N M S Pr t ∧ CondTrue t (.cmp .lower (cw 0) (.var .local (nm "i"))))
    ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_store fun s _ ⟨⟨⟨hp, hL⟩, hG, I, hI, hI8⟩, hc⟩ w v mem ha hv hst => ?_
    obtain ⟨x, rfl⟩ := ev_op_word hv
    rw [ev_add2 (ev_var hL.2.2.2.1) (ev_mul2 (ev_var hI) (ev_cw _ 8))] at ha
    cases ha
    rw [store_word hst]
    refine ⟨rfl, ⟨⟨hPr s _ hp, hL⟩, ?_, I, hI, hI8⟩, hc⟩
    unfold G; simp only
    rw [rd_upd, if_neg (ne_un hN2 hN8 hI8)]
    exact hG
  · refine hoare_assign fun s _ ⟨_, ⟨⟨hp, hL⟩, hG, I, hI, hI8⟩, hc⟩ v hv _ => ?_
    obtain ⟨I', hI', hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") s hc
    rw [hI] at hI'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hI'
    subst hI'
    have h1 : 1 ≤ I.toNat := by
      rcases Nat.eq_zero_or_pos I.toNat with h | h
      · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h)) hne
      · exact h
    rw [ev_sub2 (ev_var hI) (ev_cw _ 1)] at hv
    cases hv
    have hI6 : I6 W V N M S Pr (setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s) :=
      ⟨⟨hPi s _ hp, lk_set (by decide) hL⟩, hG, _, lk_set_self _ _ _, by rw [toNat_sub1 h1]; omega⟩
    refine ⟨fun _ => hI6, ?_, ?_, ?_⟩ <;> simp

end InitECandidate.Solver.Divm.VTop
