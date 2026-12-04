import InitECandidate.Solver.Divm.D64Spec
import InitECandidate.Solver.Spec.FootprintGuest

/-!
# `nlz32` normalises its argument

`nlz32(x)` returns `S < 32` with bit 31 of `x <<< S` set whenever the low 32 bits of `x` are nonzero
(`nlz_spec`); it writes no memory (`nlz_mem`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem testBit_hiMask (j i : Nat) (hj : j ≤ 32) :
    Nat.testBit (2 ^ 32 - 2 ^ j) i = decide (j ≤ i ∧ i < 32) := by
  have h : 2 ^ 32 - 2 ^ j = (2 ^ (32 - j) - 1) * 2 ^ j := by
    rw [Nat.sub_mul, one_mul, ← Nat.pow_add, Nat.sub_add_cancel hj]
  rw [h, ← Nat.shiftLeft_eq, Nat.testBit_shiftLeft, Nat.testBit_two_pow_sub_one]
  by_cases h1 : j ≤ i <;> simp [h1] <;> omega

theorem land_hiMask (n j : Nat) (hj : j ≤ 32) : n &&& (2 ^ 32 - 2 ^ j) = 0 ↔ n % 2 ^ 32 < 2 ^ j := by
  constructor
  · intro h
    apply Nat.lt_pow_two_of_testBit
    intro i hi
    rw [Nat.testBit_mod_two_pow]
    by_cases hi2 : i < 32
    · have := congrArg (fun x => Nat.testBit x i) h
      simp only [Nat.testBit_and, testBit_hiMask j i hj, Nat.zero_testBit] at this
      simp [hi2] at this ⊢
      cases hb : n.testBit i
      · rfl
      · exact absurd (this hb) (by omega)
    · simp [hi2]
  · intro h
    apply Nat.eq_of_testBit_eq
    intro i
    simp only [Nat.testBit_and, testBit_hiMask j i hj, Nat.zero_testBit]
    by_cases hc : j ≤ i ∧ i < 32
    · have := Nat.testBit_lt_two_pow (lt_of_lt_of_le h (Nat.pow_le_pow_right (by decide) hc.1))
      rw [Nat.testBit_mod_two_pow] at this
      simp [hc.2] at this
      simp [this]
    · simp [hc]

theorem bv_and_zero_iff (w : BitVec 64) (j : Nat) (hj : j ≤ 32) :
    w &&& BitVec.ofNat 64 (2 ^ 32 - 2 ^ j) = 0 ↔ w.toNat % 2 ^ 32 < 2 ^ j := by
  rw [← land_hiMask w.toNat j hj]
  have hc : (BitVec.ofNat 64 (2 ^ 32 - 2 ^ j)).toNat = 2 ^ 32 - 2 ^ j := by
    have : 2 ^ 32 - 2 ^ j ≤ 2 ^ 32 := Nat.sub_le _ _
    rw [BitVec.toNat_ofNat]; apply Nat.mod_eq_of_lt; omega
  constructor
  · intro h; have := congrArg BitVec.toNat h; rw [BitVec.toNat_and, hc] at this; simpa using this
  · intro h; apply BitVec.eq_of_toNat_eq; rw [BitVec.toNat_and, hc]; simpa using h

theorem ev_and2' {s : PanSemStateFiniteExact 64 σ} {a b : ExpHOL 64} {x y : BitVec 64}
    (ha : ev s a = some (.val (.word x))) (hb : ev s b = some (.val (.word y))) :
    ev s (.op .and [a, b]) = some (.val (.word (x &&& y))) := by
  rw [ev_op2 ha hb]
  have : wordOpHOL .and [x, y] = some (x &&& y) := by
    show wordOp .and [x, y] = _
    simp only [wordOp, List.foldr, AndOp.and, Complement.complement]
    congr 1
    have : y &&& 18446744073709551615#64 = y := by
      apply BitVec.eq_of_toNat_eq
      rw [BitVec.toNat_and]
      show y.toNat &&& (2 ^ 64 - 1) = y.toNat
      exact Nat.and_two_pow_sub_one_of_lt_two_pow y.isLt
    simp [this]
  rw [this]; rfl

def nStep (c k : Nat) : ProgHOL 64 :=
  .ite (.cmp .equal (.op .and [lv (nm "x"), cw c]) (cw 0))
    (.seq (.assign .local (nm "s") (.op .add [lv (nm "s"), cw k]))
      (.assign .local (nm "x") (.shift .lsl (lv (nm "x")) (cw k)))) .skip

def nLast : ProgHOL 64 :=
  .ite (.cmp .equal (.op .and [lv (nm "x"), cw 2147483648]) (cw 0))
    (.assign .local (nm "s") (.op .add [lv (nm "s"), cw 1])) .skip

def nlzBody : ProgHOL 64 :=
  .dec (nm "s") .one (cw 0) (.seq (nStep 4294901760 16) (.seq (nStep 4278190080 8)
    (.seq (nStep 4026531840 4) (.seq (nStep 3221225472 2) (.seq nLast (.return (lv (nm "s"))))))))

theorem code_nlz : guestCode (nm "nlz32") = some ([(nm "x", .one)], nlzBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_nlz32 = (nm "nlz32", [(nm "x", .one)], nlzBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 62) (by decide)) ⟨_, rfl⟩ h

/-- After the steps so far: `s = a ≤ amax`, the low 32 bits of `x` are those of `X·2^a`, and they are
at least `2^e`. -/
def NI (X : BitVec 64) (e amax : Nat) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (a : Nat) (xw sw : BitVec 64), t.locals.lookup (nm "x") = some (.val (.word xw)) ∧
    t.locals.lookup (nm "s") = some (.val (.word sw)) ∧ sw.toNat = a ∧ a ≤ amax ∧
    xw.toNat % 2 ^ 32 = X.toNat * 2 ^ a % 2 ^ 32 ∧ 2 ^ e ≤ X.toNat * 2 ^ a % 2 ^ 32

theorem cmp_eq_one {z : BitVec 64} {w : BitVec 64}
    (h : (if Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal z (BitVec.ofNat 64 0) then (1 : BitVec 64) else 0) = w) :
    (w ≠ 0 → z = 0) ∧ (w = 0 → z ≠ 0) := by
  by_cases hz : z = 0
  · subst hz
    have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal (0 : BitVec 64) (BitVec.ofNat 64 0) = true := by
      simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL]
    rw [this] at h; subst h
    exact ⟨fun _ => rfl, fun h => absurd h (by decide)⟩
  · have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal z (BitVec.ofNat 64 0) = false := by
      simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL]; exact hz
    rw [this] at h; subst h
    exact ⟨fun h => absurd rfl h, fun _ => hz⟩

theorem mod_shift (x k : Nat) (hk : k < 64) :
    ((BitVec.ofNat 64 x) <<< k).toNat % 2 ^ 32 = x % 2 ^ 32 * 2 ^ k % 2 ^ 32 := by
  rw [BitVec.toNat_shiftLeft, Nat.shiftLeft_eq, BitVec.toNat_ofNat,
    Nat.mod_mod_of_dvd _ (by decide : 2 ^ 32 ∣ 2 ^ 64), Nat.mul_mod, Nat.mod_mod_of_dvd _ (by decide : 2 ^ 32 ∣ 2 ^ 64)]
  conv => rhs; rw [Nat.mul_mod]
  simp

theorem mul_mod_shift (y a k : Nat) : y * 2 ^ a % 2 ^ 32 * 2 ^ k % 2 ^ 32 = y * 2 ^ (a + k) % 2 ^ 32 := by
  rw [Nat.pow_add, ← Nat.mul_assoc, Nat.mul_mod (y * 2 ^ a) (2 ^ k), Nat.mul_mod (y * 2 ^ a % 2 ^ 32) (2 ^ k),
    Nat.mod_mod]

theorem nStep_hoare (X : BitVec 64) (k amax : Nat) (hk : 1 ≤ k ∧ 2 * k ≤ 32) (ham : amax + k ≤ 31) :
    Hoare σ guestCtx (NI X (32 - 2 * k) amax) (nStep (2 ^ 32 - 2 ^ (32 - k)) k)
      (fun r t => r = none ∧ NI X (32 - k) (amax + k) t) := by
  unfold nStep
  refine hoare_ite ?_ ?_
  · refine hoare_seq (R := fun r t => r = none ∧ ∃ (a : Nat) (xw sw : BitVec 64),
        t.locals.lookup (nm "x") = some (.val (.word xw)) ∧
        t.locals.lookup (nm "s") = some (.val (.word sw)) ∧ sw.toNat = a + k ∧ a ≤ amax ∧
        xw.toNat % 2 ^ 32 = X.toNat * 2 ^ a % 2 ^ 32 ∧ 2 ^ (32 - 2 * k) ≤ X.toNat * 2 ^ a % 2 ^ 32 ∧
        X.toNat * 2 ^ a % 2 ^ 32 < 2 ^ (32 - k)) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s _ ⟨⟨a, xw, sw, hx, hs, hsa, ha, hxm, he⟩, w, hw, hw0⟩ v hv _ => ?_
      rw [ev_cmp (ev_and2' (ev_lw hx) (ev_cw _ _)) (ev_cw _ _)] at hw
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      have hz := (cmp_eq_one hw).1 hw0
      rw [bv_and_zero_iff xw (32 - k) (by omega), hxm] at hz
      rw [ev_add2 (ev_lw hs) (ev_cw _ _)] at hv
      cases hv
      refine ⟨rfl, a, xw, sw + BitVec.ofNat 64 k, ?_, lk_set_self _ _ _, ?_, ha, hxm, he, hz⟩
      · rw [TxAl.lk_setVar_ne (by decide)]; exact hx
      · rw [BitVec.toNat_add, hsa, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : k < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega)]
    · refine hoare_assign fun s _ ⟨_, a, xw, sw, hx, hs, hsa, ha, hxm, he, hlt⟩ v hv _ => ⟨rfl, ?_⟩
      rw [ev_shift (ev_lw hx) (ev_cw _ _)] at hv
      have hkN : (BitVec.ofNat 64 k).toNat = k := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
      rw [hkN] at hv
      simp only [wordShiftHOL, show ¬(k ≠ 0 ∧ 64 ≤ k) by omega, if_false, Option.map_some,
        Option.some.injEq] at hv
      subst hv
      refine ⟨a + k, xw <<< k, sw, lk_set_self _ _ _, ?_, hsa, by omega, ?_, ?_⟩
      · rw [TxAl.lk_setVar_ne (by decide)]; exact hs
      · have := mod_shift xw.toNat k (by omega)
        rw [BitVec.ofNat_toNat, BitVec.setWidth_eq] at this
        rw [this, hxm, mul_mod_shift]
      · have hlt' : X.toNat * 2 ^ a % 2 ^ 32 * 2 ^ k < 2 ^ 32 := by
          calc X.toNat * 2 ^ a % 2 ^ 32 * 2 ^ k < 2 ^ (32 - k) * 2 ^ k :=
                Nat.mul_lt_mul_of_pos_right hlt (Nat.two_pow_pos k)
            _ = 2 ^ 32 := by rw [← Nat.pow_add, Nat.sub_add_cancel (by omega)]
        have hmod : X.toNat * 2 ^ (a + k) % 2 ^ 32 = X.toNat * 2 ^ a % 2 ^ 32 * 2 ^ k := by
          rw [← mul_mod_shift, Nat.mod_eq_of_lt hlt']
        rw [hmod]
        calc 2 ^ (32 - k) = 2 ^ (32 - 2 * k) * 2 ^ k := by rw [← Nat.pow_add]; congr 1; omega
          _ ≤ X.toNat * 2 ^ a % 2 ^ 32 * 2 ^ k := Nat.mul_le_mul_right _ he
  · refine hoare_skip fun s _ ⟨⟨a, xw, sw, hx, hs, hsa, ha, hxm, he⟩, hw⟩ => ⟨rfl, a, xw, sw, hx, hs, hsa, by omega, hxm, ?_⟩
    rw [ev_cmp (ev_and2' (ev_lw hx) (ev_cw _ _)) (ev_cw _ _)] at hw
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    have hz := (cmp_eq_one hw).2 rfl
    rw [Ne, bv_and_zero_iff xw (32 - k) (by omega), hxm] at hz
    omega

def NF (X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ sw : BitVec 64, t.locals.lookup (nm "s") = some (.val (.word sw)) ∧ sw.toNat < 32 ∧
    2 ^ 31 ≤ X.toNat * 2 ^ sw.toNat % 2 ^ 32

theorem nLast_hoare (X : BitVec 64) :
    Hoare σ guestCtx (NI X 30 30) nLast (fun r t => r = none ∧ NF X t) := by
  unfold nLast
  refine hoare_ite ?_ ?_
  · refine hoare_assign fun s _ ⟨⟨a, xw, sw, hx, hs, hsa, ha, hxm, he⟩, w, hw, hw0⟩ v hv _ => ⟨rfl, ?_⟩
    rw [ev_cmp (ev_and2' (ev_lw hx) (ev_cw _ _)) (ev_cw _ _)] at hw
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    have hz := (cmp_eq_one hw).1 hw0
    rw [show (2147483648 : Nat) = 2 ^ 32 - 2 ^ 31 by norm_num, bv_and_zero_iff xw 31 (by omega), hxm] at hz
    rw [ev_add2 (ev_lw hs) (ev_cw _ _)] at hv
    cases hv
    have h1 : (sw + BitVec.ofNat 64 1).toNat = a + 1 := by
      rw [BitVec.toNat_add, hsa, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
    refine ⟨sw + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega, ?_⟩
    rw [h1, ← mul_mod_shift, Nat.mod_eq_of_lt (by omega)]; omega
  · refine hoare_skip fun s _ ⟨⟨a, xw, sw, hx, hs, hsa, ha, hxm, he⟩, hw⟩ => ⟨rfl, sw, hs, by omega, ?_⟩
    rw [ev_cmp (ev_and2' (ev_lw hx) (ev_cw _ _)) (ev_cw _ _)] at hw
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    have hz := (cmp_eq_one hw).2 rfl
    rw [Ne, show (2147483648 : Nat) = 2 ^ 32 - 2 ^ 31 by norm_num, bv_and_zero_iff xw 31 (by omega), hxm] at hz
    rw [hsa]; omega

theorem body_nlz (X : BitVec 64) :
    Hoare σ guestCtx (fun t => t.locals.lookup (nm "x") = some (.val (.word X)) ∧ X.toNat % 2 ^ 32 ≠ 0) nlzBody
      (fun r _ => ∀ v, r = some (.returned v) → ∃ S : BitVec 64, v = .val (.word S) ∧ S.toNat < 32 ∧
        2 ^ 31 ≤ X.toNat * 2 ^ S.toNat % 2 ^ 32) := by
  unfold nlzBody
  refine hoare_dec fun s0 _ ⟨hx, hX⟩ v0 hv0 _ => ?_
  rw [ev_cw] at hv0; cases hv0
  refine hoare_seq (R := fun r t => r = none ∧ NI X 16 16 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_conseq (nStep_hoare (σ := σ) X 16 0 (by omega) (by omega)) ?_ (fun _ _ _ _ h => h)
    rintro t _ rfl
    refine ⟨0, X, BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, rfl, le_refl _, by simp, ?_⟩
    · rw [TxAl.lk_setVar_ne (by decide)]; exact hx
    · have : 0 < X.toNat % 2 ^ 32 := Nat.pos_of_ne_zero hX
      simpa [Nat.one_le_iff_ne_zero, Nat.pos_iff_ne_zero] using this
  refine hoare_seq (R := fun r t => r = none ∧ NI X 24 24 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · exact hoare_conseq (nStep_hoare (σ := σ) X 8 16 (by omega) (by omega)) (fun _ _ h => h.2) (fun _ _ _ _ h => h)
  refine hoare_seq (R := fun r t => r = none ∧ NI X 28 28 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · exact hoare_conseq (nStep_hoare (σ := σ) X 4 24 (by omega) (by omega)) (fun _ _ h => h.2) (fun _ _ _ _ h => h)
  refine hoare_seq (R := fun r t => r = none ∧ NI X 30 30 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · exact hoare_conseq (nStep_hoare (σ := σ) X 2 28 (by omega) (by omega)) (fun _ _ h => h.2) (fun _ _ _ _ h => h)
  refine hoare_seq (R := fun r t => r = none ∧ NF X t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · exact hoare_pre (nLast_hoare X) (fun _ _ h => h.2)
  refine hoare_return fun t _ ⟨_, sw, hs, h1, h2⟩ v hv => ?_
  intro v' hv'
  simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'
  subst hv'
  rw [ev_lw hs] at hv; cases hv
  exact ⟨sw, rfl, h1, h2⟩

theorem nlz_val : FunSpec σ guestCtx (nm "nlz32") (fun vs _ r _ => ∀ v, r = .returned v →
    ∀ X : BitVec 64, vs = [.val (.word X)] → X.toNat % 2 ^ 32 ≠ 0 →
      ∃ S : BitVec 64, v = .val (.word S) ∧ S.toNat < 32 ∧ 2 ^ 31 ≤ X.toNat * 2 ^ S.toNat % 2 ^ 32) := by
  intro vs body callee rs hl s hs hloc r hr v hv X hvs hX
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one code_nlz hl
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  subst hv
  exact body_nlz X s hs ⟨by rw [hloc]; exact hA, hX⟩ (by rw [hr]; trivial) _ hr

def nlzFns : EntryList := [fnEntry Guest.Software.guestFn_nlz32]

theorem nlzFns_valid : ∀ e ∈ nlzFns, guestCode e.1 = some e.2 := by
  intro e he
  simp only [nlzFns, List.mem_cons, List.not_mem_nil, or_false] at he
  subst he
  exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 62) (by decide)) ⟨_, rfl⟩

set_option maxHeartbeats 0 in
theorem nlzFns_mw : nlzFns.all (fun e => mwFreeB (nlzFns.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

theorem nlz_memb : (nlzFns.map Prod.fst).contains (nm "nlz32") = true := by decide_cbv

theorem nlz_mem : FunSpec σ guestCtx (nm "nlz32") (fun _ s _ t => t.memory = s.memory) :=
  funSpec_mw (by rw [guestCtx_code]; exact closed_of_entries (chk := mwFreeB) nlzFns_valid nlzFns_mw) nlz_memb

end InitECandidate.Solver.Divm
