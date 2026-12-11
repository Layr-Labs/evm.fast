import InitECandidate.Solver.MemSafe.Struct.Cost
import InitECandidate.Solver.MemSafe.Rec.Count
import InitECandidate.Solver.Divm.D64Spec
import InitECandidate.Solver.Spec.U256

/-!
# Arithmetic specs for `taylor_exponential` (Part 1)

Pure functional specifications for:
- `u256_from_word(w) = [w, 0, 0, 0]`
- `u256_mul([a,0,0,0], [b,0,0,0]) = [lo, hi, 0, 0]` (exact 128-bit product via `pure_mul64x64`)
- `u256_mul_full([a0,a1,a2,a3], [b,0,0,0]) = [r0..r7]` with `wn [r0..r3] + wn [r4..r7] * 2^256 = wn [a0..a3] * b`
- `div64by32(hi, lo, d)` with `hi < d < 2^32, lo < 2^32`: exact `q * d + r = hi * 2^32 + lo, q < 2^32, r < d`
- `digits_to_u256(p)`: exact limb reconstruction from 8 memory cells
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.BlobArith
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Struct
open InitECandidate.Solver.MemSafe.Rec (pow_mod_step)

variable {σ : Type} {X : Ctx 64}

/-! ## 1. `u256_from_word` -/

def ufwBody : ProgHOL 64 :=
  .return (.rstruct [lv (nm "w"), cw 0, cw 0, cw 0])

theorem code_u256_from_word :
    guestCode (nm "u256_from_word") = some ([(nm "w", .one)], ufwBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_u256_from_word =
      (nm "u256_from_word", [(nm "w", .one)], ufwBody, shK 4) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 39) (by decide)) ⟨_, rfl⟩ h

theorem pure_u256_from_word (hC : X.code.lookup = guestCode) :
    PureR σ X (nm "u256_from_word") (fun vs _ v => ∀ w : BitVec 64,
      vs = [.val (.word w)] → v = wv [w, 0, 0, 0]) := by
  refine pureR_of fun vs body callee rs hl s0 _ hloc => ?_
  rw [hC] at hl
  obtain ⟨rfl, -, W, rfl, hW, hlw⟩ := lookupCode_one code_u256_from_word hl
  obtain ⟨w, rfl⟩ := val_of_shapeEq_one hW
  unfold ufwBody
  refine hoareG_return fun u _ hu v hv => ?_
  subst hu
  have hlw' : u.locals.lookup (nm "w") = some (.val (.word w)) := by rw [hloc]; exact hlw
  rw [ev_rstruct (evs_cons (ev_lw' hlw') (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil))))] at hv
  cases hv
  refine ⟨rfl, rfl, _, rfl, fun w' h => ?_⟩
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at h
  subst h; rfl

/-! ## 2. `u256_mul` on 1-word operands -/

def uMulBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_u256_mul).2.2.1

def uMulFast : ProgHOL 64 :=
  .ite (.cmp .equal (.op .or [.rfield 1 (lv (nm "a")), .rfield 2 (lv (nm "a")), .rfield 3 (lv (nm "a")),
      .rfield 1 (lv (nm "b")), .rfield 2 (lv (nm "b")), .rfield 3 (lv (nm "b"))]) (cw 0))
    (.decCall (nm "p") (shK 2) (nm "mul64x64") [.rfield 0 (lv (nm "a")), .rfield 0 (lv (nm "b"))]
      (.return (.rstruct [.rfield 0 (lv (nm "p")), .rfield 1 (lv (nm "p")), cw 0, cw 0])))
    .skip

def uMulSlow : ProgHOL 64 := match uMulBody with | .seq _ b => b | p => p

theorem uMulBody_eq : uMulBody = .seq uMulFast uMulSlow := by
  unfold uMulBody uMulFast uMulSlow
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_u256_mul :
    guestCode (nm "u256_mul") = some ([(nm "a", shK 4), (nm "b", shK 4)], uMulBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_u256_mul =
      (nm "u256_mul", [(nm "a", shK 4), (nm "b", shK 4)], uMulBody, shK 4) := by
    unfold uMulBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 60) (by decide)) ⟨_, rfl⟩ h

/-! ## 2. Clean `FunSpec` for `u256_mul` on 1-word operands -/

theorem funSpec_u256_mul1 (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "u256_mul") (fun vs s r t => ∀ a b : BitVec 64,
      vs = [wv [a, 0, 0, 0], wv [b, 0, 0, 0]] → Good (some r) →
      t.memory = s.memory ∧ t.globals = s.globals ∧
      r = .returned (wv [BitVec.ofNat 64 (a.toNat * b.toNat), BitVec.ofNat 64 (a.toNat * b.toNat / 2 ^ 64), 0, 0])) := by
  intro vs body callee rs hl s0 hs0 hloc r hr a b hvs hg
  subst hvs
  rw [hC] at hl
  obtain ⟨rfl, -, Av, Bv, heqv, hA, hB, hla, hlb⟩ := lookupCode_two code_u256_mul (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv
  obtain ⟨rfl, rfl⟩ := heqv
  have ha : s0.locals.lookup (nm "a") = some (wv [a, 0, 0, 0]) := by rw [hloc]; exact hla
  have hb : s0.locals.lookup (nm "b") = some (wv [b, 0, 0, 0]) := by rw [hloc]; exact hlb
  have hG : HoareG σ X (fun u => u = s0) uMulBody
      (fun r' t => t.memory = s0.memory ∧ t.globals = s0.globals ∧
        r' = some (.returned (wv [BitVec.ofNat 64 (a.toNat * b.toNat), BitVec.ofNat 64 (a.toNat * b.toNat / 2 ^ 64), 0, 0]))) := by
    rw [uMulBody_eq]
    refine hoareG_seq (R := fun r' t => r' ≠ none ∧ t.memory = s0.memory ∧ t.globals = s0.globals ∧
        r' = some (.returned (wv [BitVec.ofNat 64 (a.toNat * b.toNat), BitVec.ofNat 64 (a.toNat * b.toNat / 2 ^ 64), 0, 0]))) ?_
      (fun r' t _ _ _ h => h.2) (hoareG_false fun _ _ h => h.1 rfl)
    unfold uMulFast
    refine hoareG_ite ?_ (hoareG_false fun u _ ⟨hu, hc⟩ => ?_)
    · refine hoareG_decCallP (pure_mul64x64 hC) (fun _ _ _ h => h)
        fun s _ ⟨hs, _⟩ avs havs _ vp hvp _ => ?_
      subst hs
      rw [evs_cons (ev_wv_word ha (i := 0) (by simp)) (evs_cons (ev_wv_word hb (i := 0) (by simp)) evs_nil)] at havs
      cases havs
      have hvp' := hvp a b rfl; subst hvp'
      refine hoareG_return fun u _ ⟨hm, hg', hl'⟩ rv hrv => ?_
      have hp : u.locals.lookup (nm "p") = some (wv [BitVec.ofNat 64 (a.toNat * b.toNat),
          BitVec.ofNat 64 (a.toNat * b.toNat / 2 ^ 64)]) := by
        rw [hl']; exact lk_upd_self _ _ _
      rw [ev_rstruct (evs_cons (ev_wv_word hp (i := 0) (by simp))
        (evs_cons (ev_wv_word hp (i := 1) (by simp))
          (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil))))] at hrv
      cases hrv
      exact ⟨by simp, hm, hg', rfl⟩
    · have hu' : u = s0 := hu; subst u
      have hor : ev s0 (.op .or [.rfield 1 (lv (nm "a")), .rfield 2 (lv (nm "a")), .rfield 3 (lv (nm "a")),
          .rfield 1 (lv (nm "b")), .rfield 2 (lv (nm "b")), .rfield 3 (lv (nm "b"))]) =
          some (.val (.word 0)) := by
        have h1 := ev_wv_word ha (i := 1) (by simp)
        have h2 := ev_wv_word ha (i := 2) (by simp)
        have h3 := ev_wv_word ha (i := 3) (by simp)
        have h4 := ev_wv_word hb (i := 1) (by simp)
        have h5 := ev_wv_word hb (i := 2) (by simp)
        have h6 := ev_wv_word hb (i := 3) (by simp)
        have hevs : evs s0 [.rfield 1 (lv (nm "a")), .rfield 2 (lv (nm "a")), .rfield 3 (lv (nm "a")),
            .rfield 1 (lv (nm "b")), .rfield 2 (lv (nm "b")), .rfield 3 (lv (nm "b"))] =
            some [.val (.word 0), .val (.word 0), .val (.word 0), .val (.word 0), .val (.word 0), .val (.word 0)] :=
          evs_cons h1 (evs_cons h2 (evs_cons h3 (evs_cons h4 (evs_cons h5 (evs_cons h6 evs_nil)))))
        simp only [ev, evs] at hevs ⊢
        rw [evalHOLExact, hevs]
        rfl
      rw [ev_cmp hor (ev_cw _ 0)] at hc
      simp [wordCmpHOL] at hc
  have hres := hG s0 hs0 rfl (by rw [hr]; exact hg)
  rw [hr] at hres
  exact ⟨hres.1, hres.2.1, Option.some.inj hres.2.2⟩

/-! ## 4. `div64by32` exact arithmetic spec (`hi < d < 2^32`, `lo < 2^32`) -/

def D64N (HI LO D Q R I : Nat) : Prop :=
  R < D ∧ Q % 2 ^ I = 0 ∧ Q < 2 ^ 32 ∧
  Q * D + R * 2 ^ I + LO % 2 ^ I = HI * 2 ^ 32 + LO

theorem d64N_start {HI LO D : Nat} (hHI : HI < D) (hLO : LO < 2 ^ 32) :
    D64N HI LO D 0 HI 32 := by
  refine ⟨hHI, by simp, by decide, ?_⟩
  simp only [Nat.zero_mul, Nat.zero_add, Nat.mod_eq_of_lt hLO]

theorem d64N_taken {HI LO D Q R j : Nat} (h : D64N HI LO D Q R (j + 1)) (hj : j < 32)
    {r2 : Nat} (hr2 : r2 = 2 * R + (LO / 2 ^ j) % 2) (hge : D ≤ r2) :
    D64N HI LO D (Q + 2 ^ j) (r2 - D) j := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  have hbit : (LO / 2 ^ j) % 2 < 2 := Nat.mod_lt _ (by omega)
  have hpow : 2 ^ j < 2 ^ 32 := Nat.pow_lt_pow_right (by decide) hj
  have hq32 : Q + 2 ^ j < 2 ^ 32 := by
    have hd : 2 ^ (j + 1) ∣ Q := Nat.dvd_of_mod_eq_zero h2
    obtain ⟨k, rfl⟩ := hd
    have hp : 2 ^ (j + 1) = 2 * 2 ^ j := by rw [Nat.pow_succ]; omega
    have hdiv : 2 ^ (j + 1) ∣ 2 ^ 32 := Nat.pow_dvd_pow 2 (by omega)
    obtain ⟨m, hm⟩ := hdiv
    have hkm : k < m := by
      by_contra hge'; push_neg at hge'
      have := Nat.mul_le_mul_left (2 ^ (j + 1)) hge'
      omega
    have : 2 ^ (j + 1) * k + 2 ^ j < 2 ^ (j + 1) * (k + 1) := by rw [Nat.mul_add, Nat.mul_one, hp]; omega
    have : 2 ^ (j + 1) * (k + 1) ≤ 2 ^ (j + 1) * m := Nat.mul_le_mul_left _ (by omega)
    omega
  refine ⟨by omega, ?_, hq32, ?_⟩
  · have hd : 2 ^ j ∣ Q := Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) (Nat.dvd_of_mod_eq_zero h2)
    exact Nat.mod_eq_zero_of_dvd (Nat.dvd_add hd (Nat.dvd_refl _))
  · rw [pow_mod_step] at h4
    obtain ⟨d, hd⟩ : ∃ d, r2 = D + d := ⟨r2 - D, by omega⟩
    have e : r2 - D = d := by omega
    rw [e]
    have hp : 2 ^ (j + 1) = 2 * 2 ^ j := by rw [Nat.pow_succ]; omega
    rw [hp] at h4
    have hmul : (D + d) * 2 ^ j = (2 * R + (LO / 2 ^ j) % 2) * 2 ^ j := by rw [← hd, hr2]
    generalize 2 ^ j = P at *
    generalize (LO / P) % 2 = b at *
    generalize LO % P = m at *
    have e1 : R * (2 * P) = 2 * (R * P) := by rw [Nat.mul_left_comm]
    have e2 : P * b = b * P := Nat.mul_comm _ _
    have e3 : (Q + P) * D = Q * D + D * P := by rw [Nat.add_mul, Nat.mul_comm P D]
    have e4 : (D + d) * P = D * P + d * P := Nat.add_mul _ _ _
    have e5 : (2 * R + b) * P = 2 * (R * P) + b * P := by rw [Nat.add_mul, Nat.mul_assoc]
    rw [e1, e2] at h4; rw [e4, e5] at hmul; rw [e3]; omega

theorem d64N_skip {HI LO D Q R j : Nat} (h : D64N HI LO D Q R (j + 1))
    {r2 : Nat} (hr2 : r2 = 2 * R + (LO / 2 ^ j) % 2) (hlt : r2 < D) :
    D64N HI LO D Q r2 j := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  refine ⟨hlt, ?_, h3, ?_⟩
  · exact Nat.mod_eq_zero_of_dvd (Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) (Nat.dvd_of_mod_eq_zero h2))
  · rw [pow_mod_step] at h4
    have hp : 2 ^ (j + 1) = 2 * 2 ^ j := by rw [Nat.pow_succ]; omega
    rw [hp] at h4
    have hmul : r2 * 2 ^ j = (2 * R + (LO / 2 ^ j) % 2) * 2 ^ j := by rw [hr2]
    generalize 2 ^ j = P at *
    generalize (LO / P) % 2 = b at *
    generalize LO % P = m at *
    have e1 : R * (2 * P) = 2 * (R * P) := by rw [Nat.mul_left_comm]
    have e2 : P * b = b * P := Nat.mul_comm _ _
    have e5 : (2 * R + b) * P = 2 * (R * P) + b * P := by rw [Nat.add_mul, Nat.mul_assoc]
    rw [e1, e2] at h4; rw [e5] at hmul; omega

def D64I (s0 : State σ) (HI LO D : BitVec 64) (s : State σ) : Prop :=
  s.memory = s0.memory ∧ s.globals = s0.globals ∧
  s.locals.lookup (nm "lo") = some (.val (.word LO)) ∧
  s.locals.lookup (nm "d") = some (.val (.word D)) ∧
  ∃ Q R I : BitVec 64,
    s.locals.lookup (nm "q") = some (.val (.word Q)) ∧
    s.locals.lookup (nm "r") = some (.val (.word R)) ∧
    s.locals.lookup (nm "i") = some (.val (.word I)) ∧
    I.toNat ≤ 32 ∧ D64N HI.toNat LO.toNat D.toNat Q.toNat R.toNat I.toNat

theorem d64_body_exact {s0 : State σ} {HI LO D : BitVec 64} (hD : D.toNat < 2 ^ 32) :
    Hoare σ X (fun s => D64I s0 HI LO D s ∧ CondTrue s Divm.d64C) Divm.d64LB
      (fun r t => r = none ∧ D64I s0 HI LO D t) := by
  rw [Divm.eLB]
  refine hoare_seq (R := fun r t => r = none ∧ t.memory = s0.memory ∧ t.globals = s0.globals ∧
      t.locals.lookup (nm "lo") = some (.val (.word LO)) ∧
      t.locals.lookup (nm "d") = some (.val (.word D)) ∧
      ∃ Q R I : BitVec 64, t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
        t.locals.lookup (nm "r") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        I.toNat < 32 ∧ D64N HI.toNat LO.toNat D.toNat Q.toNat R.toNat (I.toNat + 1)) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨⟨hm, hg, hlo, hd, Q, R, I, hq, hr, hi, hI32, hN⟩, hc⟩ v hv _ => ?_
    obtain ⟨w, hw, hne⟩ := nonzero_less_zero (σ := σ) (width := 64) (nm "i") s hc
    rw [hi] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw; subst hw
    have hIpos : 1 ≤ I.toNat := by
      rcases Nat.eq_zero_or_pos I.toNat with h | h
      · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h)) hne
      · exact h
    have hsubE : ev s (.op .sub [.var .local (nm "i"), cw 1]) = some (.val (.word (I - BitVec.ofNat 64 1))) :=
      ev_sub2 (ev_lw hi) (ev_cw _ 1)
    rw [hsubE] at hv; cases hv
    have hsub : (I - BitVec.ofNat 64 1).toNat = I.toNat - 1 := by
      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using hIpos)]; simp
    refine ⟨rfl, hm, hg, by rw [lk_set_ne _ _ (by decide)]; exact hlo,
      by rw [lk_set_ne _ _ (by decide)]; exact hd, Q, R, I - BitVec.ofNat 64 1,
      by rw [lk_set_ne _ _ (by decide)]; exact hq, by rw [lk_set_ne _ _ (by decide)]; exact hr,
      lk_set_self _ _ _, by omega, by rw [hsub, show I.toNat - 1 + 1 = I.toNat by omega]; exact hN⟩
  refine hoare_seq (R := fun r t => r = none ∧ t.memory = s0.memory ∧ t.globals = s0.globals ∧
      t.locals.lookup (nm "lo") = some (.val (.word LO)) ∧
      t.locals.lookup (nm "d") = some (.val (.word D)) ∧
      ∃ Q R R2 I : BitVec 64, t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
        t.locals.lookup (nm "r") = some (.val (.word R2)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        I.toNat < 32 ∧ R2.toNat = 2 * R.toNat + (LO.toNat / 2 ^ I.toNat) % 2 ∧
        D64N HI.toNat LO.toNat D.toNat Q.toNat R.toNat (I.toNat + 1)) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨_, hm, hg, hlo, hd, Q, R, I, hq, hr, hi, hI32, hN⟩ v hv _ => ?_
    have hsh1 : ev s (.shift .lsl (lv (nm "r")) (cw 1)) = some (.val (.word (R <<< 1))) := by
      rw [ev_shift (ev_lw hr) (ev_cw _ 1)]; simp [wordShiftHOL]
    have hsh2 : ev s (.shift .lsr (lv (nm "lo")) (lv (nm "i"))) = some (.val (.word (LO >>> I.toNat))) := by
      rw [ev_shift (ev_lw hlo) (ev_lw hi)]; simp [wordShiftHOL, show ¬(I.toNat ≠ 0 ∧ 64 ≤ I.toNat) by omega]
    have hand : ev s (.op .and [.shift .lsr (lv (nm "lo")) (lv (nm "i")), cw 1]) =
        some (.val (.word ((LO >>> I.toNat) &&& BitVec.ofNat 64 1))) := by
      rw [ev_op2 hsh2 (ev_cw _ 1)]; rfl
    have hor : ev s Divm.LBr = some (.val (.word ((R <<< 1) ||| ((LO >>> I.toNat) &&& BitVec.ofNat 64 1)))) := by
      show ev s (.op .or [.shift .lsl (lv (nm "r")) (cw 1), .op .and [.shift .lsr (lv (nm "lo")) (lv (nm "i")), cw 1]]) = _
      rw [ev_op2 hsh1 hand]; simp only [wordOpHOL, wordOp, Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq]
      change (R <<< 1) ||| (((LO >>> I.toNat) &&& BitVec.ofNat 64 1) ||| 0#64) = _
      rw [BitVec.or_zero]
    rw [hor] at hv; cases hv
    have hRlt : R.toNat < 2 ^ 32 := lt_trans hN.1 hD
    have hr2n : ((R <<< 1) ||| ((LO >>> I.toNat) &&& BitVec.ofNat 64 1)).toNat =
        2 * R.toNat + (LO.toNat / 2 ^ I.toNat) % 2 := by
      have h1 : (R <<< 1).toNat = 2 * R.toNat := by
        change (R <<< (1 : Nat)).toNat = 2 * R.toNat
        rw [BitVec.toNat_shiftLeft]; simp only [Nat.shiftLeft_eq, Nat.pow_one]
        rw [Nat.mod_eq_of_lt (by omega)]; ring
      have h2 : ((LO >>> I.toNat) &&& BitVec.ofNat 64 1).toNat = (LO.toNat / 2 ^ I.toNat) % 2 := by
        rw [BitVec.toNat_and, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow,
          show (BitVec.ofNat 64 1).toNat = 1 from rfl, Nat.and_one_is_mod]
      rw [BitVec.toNat_or, h1, h2]
      have hbit : (LO.toNat / 2 ^ I.toNat) % 2 < 2 := Nat.mod_lt _ (by omega)
      by_cases hb : (LO.toNat / 2 ^ I.toNat) % 2 = 0
      · rw [hb]; simp
      · have hb1 : (LO.toNat / 2 ^ I.toNat) % 2 = 1 := by omega
        rw [hb1]
        apply Nat.eq_of_testBit_eq
        intro k
        rw [Nat.testBit_or]
        cases k with
        | zero => simp [Nat.testBit_zero]
        | succ k =>
          simp only [Nat.testBit_succ, show (2 * R.toNat) / 2 = R.toNat by omega,
            show (2 * R.toNat + 1) / 2 = R.toNat by omega, show (1 : Nat) / 2 = 0 by decide,
            Nat.zero_testBit, Bool.or_false]
    refine ⟨rfl, hm, hg, by rw [lk_set_ne _ _ (by decide)]; exact hlo,
      by rw [lk_set_ne _ _ (by decide)]; exact hd, Q, R, _, I,
      by rw [lk_set_ne _ _ (by decide)]; exact hq, lk_set_self _ _ _,
      by rw [lk_set_ne _ _ (by decide)]; exact hi, hI32, hr2n, hN⟩
  rw [Divm.eTail]
  refine hoare_ite ?_ ?_
  · refine hoare_seq (R := fun r t => r = none ∧ t.memory = s0.memory ∧ t.globals = s0.globals ∧
        t.locals.lookup (nm "lo") = some (.val (.word LO)) ∧
        t.locals.lookup (nm "d") = some (.val (.word D)) ∧
        ∃ Q R R2 I : BitVec 64, t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
          t.locals.lookup (nm "r") = some (.val (.word (R2 - D))) ∧
          t.locals.lookup (nm "i") = some (.val (.word I)) ∧
          I.toNat < 32 ∧ D.toNat ≤ R2.toNat ∧ R2.toNat = 2 * R.toNat + (LO.toNat / 2 ^ I.toNat) % 2 ∧
          D64N HI.toNat LO.toNat D.toNat Q.toNat R.toNat (I.toNat + 1)) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s _ ⟨⟨_, hm, hg, hlo, hd, Q, R, R2, I, hq, hr2, hi, hI32, hr2n, hN⟩, hc⟩ v hv _ => ?_
      have hge : D.toNat ≤ R2.toNat := by
        obtain ⟨w, hw, hw0⟩ := hc
        have hw' : ev s (.cmp .notLower (lv (nm "r")) (lv (nm "d"))) = some (.val (.word w)) := hw
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw' hw0
        rw [ev_lw hr2] at hx; cases hx
        rw [ev_lw hd] at hy; cases hy
        simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def, not_lt] at hxy
        exact hxy
      have hsub : ev s Divm.LBr2 = some (.val (.word (R2 - D))) := ev_sub2 (ev_lw hr2) (ev_lw hd)
      rw [hsub] at hv; cases hv
      exact ⟨rfl, hm, hg, by rw [lk_set_ne _ _ (by decide)]; exact hlo,
        by rw [lk_set_ne _ _ (by decide)]; exact hd, Q, R, R2, I,
        by rw [lk_set_ne _ _ (by decide)]; exact hq, lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide)]; exact hi, hI32, hge, hr2n, hN⟩
    · refine hoare_assign fun s _ ⟨_, hm, hg, hlo, hd, Q, R, R2, I, hq, hr2, hi, hI32, hge, hr2n, hN⟩ v hv _ => ?_
      have hsh : ev s (.shift .lsl (cw 1) (lv (nm "i"))) = some (.val (.word (BitVec.ofNat 64 1 <<< I.toNat))) := by
        rw [ev_shift (ev_cw _ 1) (ev_lw hi)]; simp [wordShiftHOL, show ¬(I.toNat ≠ 0 ∧ 64 ≤ I.toNat) by omega]
      have horq : ev s (.op .or [.var .local (nm "q"), .shift .lsl (cw 1) (.var .local (nm "i"))]) =
          some (.val (.word (Q ||| (BitVec.ofNat 64 1 <<< I.toNat)))) := by
        show ev s (.op .or [lv (nm "q"), .shift .lsl (cw 1) (lv (nm "i"))]) = _
        rw [ev_op2 (ev_lw hq) hsh]; simp only [wordOpHOL, wordOp, Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq]
        change Q ||| ((BitVec.ofNat 64 1 <<< I.toNat) ||| 0#64) = _
        rw [BitVec.or_zero]
      rw [horq] at hv; cases hv
      have hsub : (R2 - D).toNat = R2.toNat - D.toNat := BitVec.toNat_sub_of_le (BitVec.le_def.mpr hge)
      have hqor : (Q ||| (BitVec.ofNat 64 1 <<< I.toNat)).toNat = Q.toNat + 2 ^ I.toNat :=
        MemSafe.Rec.word_q Q (by omega) hN.2.1
      refine ⟨rfl, hm, hg, by rw [lk_set_ne _ _ (by decide)]; exact hlo,
        by rw [lk_set_ne _ _ (by decide)]; exact hd, Q ||| (BitVec.ofNat 64 1 <<< I.toNat), R2 - D, I,
        lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hr2,
        by rw [lk_set_ne _ _ (by decide)]; exact hi, by omega, ?_⟩
      rw [hqor, hsub]
      exact d64N_taken hN hI32 hr2n hge
  · refine hoare_skip fun s _ ⟨⟨_, hm, hg, hlo, hd, Q, R, R2, I, hq, hr2, hi, hI32, hr2n, hN⟩, hc⟩ => ?_
    have hlt : R2.toNat < D.toNat := by
      have hc' : ev s (.cmp .notLower (lv (nm "r")) (lv (nm "d"))) = some (.val (.word 0)) := hc
      have := cmp_val_false hc' (ev_lw hr2) (ev_lw hd)
      simpa [wordCmpHOL, BitVec.lt_def] using this
    exact ⟨rfl, hm, hg, hlo, hd, Q, R2, I, hq, hr2, hi, by omega, d64N_skip hN hr2n hlt⟩

theorem hoare_dec_mg {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : ∀ r t m, Q r t → Q r { t with locals := m })
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    (h : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      Hoare σ X (fun t => t = setVarHOLFinite n v s) body Q) :
    Hoare σ X P (.dec n sh e body) Q :=
  hoare_dec fun s hs hp v hv hsh t ht hteq hgt =>
    hQ _ _ _ (h s hs hp v hv hsh t ht hteq hgt)

theorem funSpec_div64by32_exact (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "div64by32") (fun vs s r t => ∀ HI LO D : BitVec 64,
      vs = [.val (.word HI), .val (.word LO), .val (.word D)] →
      HI.toNat < D.toNat → D.toNat < 2 ^ 32 → LO.toNat < 2 ^ 32 →
      Tracked (some r) →
      t.memory = s.memory ∧ t.globals = s.globals ∧
      ∃ Q R : BitVec 64, r = .returned (wv [Q, R]) ∧
        Q.toNat < 2 ^ 32 ∧ R.toNat < D.toNat ∧
        Q.toNat * D.toNat + R.toNat = HI.toNat * 2 ^ 32 + LO.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr HI LO D hvs hHI hD hLO hg
  subst hvs
  rw [hC] at hl
  obtain ⟨rfl, _, _, _, _, heqv, _, _, _, hhi, hlo, hd⟩ := Spec.lookupCode_three Divm.code_d64 (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv
  obtain ⟨rfl, rfl, rfl⟩ := heqv
  have H : Hoare σ X (fun u => u = s0) Divm.d64Body (fun r' t =>
      t.memory = s0.memory ∧ t.globals = s0.globals ∧
      ∃ Q R : BitVec 64, r' = some (.returned (wv [Q, R])) ∧
        Q.toNat < 2 ^ 32 ∧ R.toNat < D.toNat ∧
        Q.toNat * D.toNat + R.toNat = HI.toNat * 2 ^ 32 + LO.toNat) := by
    rw [Divm.eBody]
    refine hoare_dec_mg (fun _ _ _ h => h) fun u0 _ hu0 vq hvq _ => ?_
    subst u0; rw [ev_cw] at hvq; cases hvq
    refine hoare_dec_mg (fun _ _ _ h => h) fun u1 _ hu1 vr hvr _ => ?_
    subst hu1
    have hhi1 : (setVarHOLFinite (nm "q") (.val (.word 0#64)) s0).locals.lookup (nm "hi") = some (.val (.word HI)) := by
      rw [lk_set_ne _ _ (by decide), hloc]; exact hhi
    change ev _ (lv (nm "hi")) = some vr at hvr
    rw [ev_lw hhi1] at hvr; cases hvr
    refine hoare_dec_mg (fun _ _ _ h => h) fun u2 _ hu2 vi hvi _ => ?_
    subst hu2; rw [ev_cw] at hvi; cases hvi
    refine hoare_seq (R := fun r' t => r' = none ∧ D64I s0 HI LO D t ∧
        ∃ Q R : BitVec 64, t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
          t.locals.lookup (nm "r") = some (.val (.word R)) ∧
          Q.toNat < 2 ^ 32 ∧ R.toNat < D.toNat ∧
          Q.toNat * D.toNat + R.toNat = HI.toNat * 2 ^ 32 + LO.toNat) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := D64I s0 HI LO D) ?_ fun t _ ht => by
        subst ht
        refine ⟨rfl, rfl, ?_, ?_, 0, HI, BitVec.ofNat 64 32, ?_, ?_, lk_set_self _ _ _, by decide, d64N_start hHI hLO⟩
        · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hlo
        · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hd
        · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
        · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
      refine hoare_while (fun _ h => h) (hoare_post (d64_body_exact hD) fun r' t _ _ ⟨hr', hI⟩ =>
          ⟨fun _ => hI, fun h => (by rw [hr'] at h; cases h), fun h => (by rw [hr'] at h; cases h),
            fun _ h => (by rw [hr'] at h; cases h)⟩) ?_
      intro t _ hI hc
      obtain ⟨hm, hg', hlo', hd', Q, R, I, hq, hr', hi, hI32, hN⟩ := hI
      have hI0 : I.toNat = 0 := by
        have hc' : ev t (.cmp .less (cw 0) (lv (nm "i"))) = some (.val (.word 0)) := hc
        have := MemSafe.Rec.signed_ge' (x := BitVec.ofNat 64 0) (y := I) (by decide) (by omega)
          (cmp_val_false hc' (ev_cw _ 0) (ev_lw hi))
        simpa using this
      refine ⟨rfl, ⟨hm, hg', hlo', hd', Q, R, I, hq, hr', hi, hI32, hN⟩, Q, R, hq, hr', hN.2.2.1, hN.1, ?_⟩
      rw [hI0] at hN; simpa [Nat.mod_one] using hN.2.2.2
    · refine hoare_return fun t _ ⟨_, ⟨hm, hg', _⟩, Q, R, hq, hr', hQ32, hRD, heq⟩ v hv => ?_
      change ev t (.rstruct [lv (nm "q"), lv (nm "r")]) = some v at hv
      rw [ev_rstruct (evs_cons (ev_lw hq) (evs_cons (ev_lw hr') evs_nil))] at hv; cases hv
      exact ⟨hm, hg', Q, R, rfl, hQ32, hRD, heq⟩
  have hres := H s0 hs0 rfl (by rw [hr]; exact hg)
  rw [hr] at hres
  obtain ⟨hm, hgl, Q, R, hret, hQ32, hRD, heq⟩ := hres
  exact ⟨hm, hgl, Q, R, Option.some.inj hret, hQ32, hRD, heq⟩

/-! ## 5. `digits_to_u256` exact reconstruction -/

def d2uBody : ProgHOL 64 :=
  .return (.rstruct [
    .op .or [.load .one (lv (nm "p")), .shift .lsl (.load .one (.op .add [lv (nm "p"), cw 8])) (cw 32)],
    .op .or [.load .one (.op .add [lv (nm "p"), cw 16]), .shift .lsl (.load .one (.op .add [lv (nm "p"), cw 24])) (cw 32)],
    .op .or [.load .one (.op .add [lv (nm "p"), cw 32]), .shift .lsl (.load .one (.op .add [lv (nm "p"), cw 40])) (cw 32)],
    .op .or [.load .one (.op .add [lv (nm "p"), cw 48]), .shift .lsl (.load .one (.op .add [lv (nm "p"), cw 56])) (cw 32)]])

theorem code_digits_to_u256 :
    guestCode (nm "digits_to_u256") = some ([(nm "p", .one)], d2uBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_digits_to_u256 =
      (nm "digits_to_u256", [(nm "p", .one)], d2uBody, shK 4) := by
    unfold d2uBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 65) (by decide)) ⟨_, rfl⟩ h

def limbOf (M : Mem) (p : BitVec 64) (j : Nat) : BitVec 64 :=
  rd M (p + BitVec.ofNat 64 (16 * j)) ||| (rd M (p + BitVec.ofNat 64 (16 * j + 8)) <<< 32)

theorem funSpec_digits_to_u256 (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "digits_to_u256") (fun vs s r t => ∀ p : BitVec 64,
      vs = [.val (.word p)] → Good (some r) →
      t.memory = s.memory ∧ t.globals = s.globals ∧
      r = .returned (wv [limbOf s.memory p 0, limbOf s.memory p 1, limbOf s.memory p 2, limbOf s.memory p 3])) := by
  intro vs body callee rs hl s0 hs0 hloc r hr p hvs hg
  subst hvs
  rw [hC] at hl
  obtain ⟨rfl, -, P, heqv, hP, hlp⟩ := lookupCode_one code_digits_to_u256 hl
  simp only [List.cons.injEq, and_true] at heqv; subst heqv
  have hp : s0.locals.lookup (nm "p") = some (.val (.word p)) := by rw [hloc]; exact hlp
  have hG : HoareG σ X (fun u => u = s0) d2uBody (fun r' t =>
      t.memory = s0.memory ∧ t.globals = s0.globals ∧
      r' = some (.returned (wv [limbOf s0.memory p 0, limbOf s0.memory p 1, limbOf s0.memory p 2, limbOf s0.memory p 3]))) := by
    unfold d2uBody
    refine hoareG_return fun u _ hu rv hrv => ?_
    have hu' : u = s0 := hu; subst u
    have evL : ∀ {e1 e2 : ExpHOL 64} {a1 a2 : BitVec 64} {v : ValueHOL 64},
        ev s0 e1 = some (.val (.word a1)) → ev s0 e2 = some (.val (.word a2)) →
        ev s0 (.op .or [.load .one e1, .shift .lsl (.load .one e2) (cw 32)]) = some v →
        v = .val (.word (rd s0.memory a1 ||| (rd s0.memory a2 <<< 32))) := by
      intro e1 e2 a1 a2 v h1 h2 hv
      obtain ⟨w, rfl⟩ := ev_op_word hv
      obtain ⟨w1, w2, hl1, hl2, hwop⟩ := Spec.Inv.ev_op2_inv hv
      obtain ⟨x1, hx1, -, hm1⟩ := ev_load_one hl1
      rw [h1] at hx1; cases hx1
      have hw1' : w1 = rd s0.memory a1 := by
        unfold rd; cases hma : s0.memory a1 with
        | word ww => rw [hma] at hm1; cases hm1; rfl
      obtain ⟨y1, y2, hy1, hy2, z, hz, hza⟩ := Spec.Inv.ev_shift_inv hl2
      obtain ⟨x2, hx2, -, hm2⟩ := ev_load_one hy1
      rw [h2] at hx2; cases hx2
      have hy1' : y1 = rd s0.memory a2 := by
        unfold rd; cases hma : s0.memory a2 with
        | word ww => rw [hma] at hm2; cases hm2; rfl
      rw [ev_cw] at hy2; cases hy2
      simp only [wordShiftHOL, BitVec.toNat_ofNat] at hz
      have h32 : (32 % 2 ^ 64 : Nat) = 32 := by decide
      rw [h32] at hz; simp only [show ¬(32 ≠ 0 ∧ 64 ≤ 32) by decide, if_false, Option.some.injEq] at hz
      subst hz
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hza
      subst hza
      rw [hv] at hwop
      simp only [wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil, Option.map_some, Option.some.injEq] at hwop
      rw [hwop, hw1', hy1']
      apply congrArg ValueHOL.val
      apply congrArg HolWordLab.word
      change rd s0.memory a1 ||| ((rd s0.memory a2 <<< 32) ||| 0#64) = _
      rw [BitVec.or_zero]
    obtain ⟨vs', rfl, hevs⟩ := ev_rstruct_inv hrv
    obtain ⟨v0, vs1, rfl, hv0, hevs1⟩ := evs_cons_inv hevs
    obtain ⟨v1, vs2, rfl, hv1, hevs2⟩ := evs_cons_inv hevs1
    obtain ⟨v2, vs3, rfl, hv2, hevs3⟩ := evs_cons_inv hevs2
    obtain ⟨v3, vs4, rfl, hv3, hevs4⟩ := evs_cons_inv hevs3
    rw [evs_nil] at hevs4; cases hevs4
    have h0 := evL (ev_lw hp) (ev_add2 (ev_lw hp) (ev_cw _ 8)) hv0
    have h1 := evL (ev_add2 (ev_lw hp) (ev_cw _ 16)) (ev_add2 (ev_lw hp) (ev_cw _ 24)) hv1
    have h2 := evL (ev_add2 (ev_lw hp) (ev_cw _ 32)) (ev_add2 (ev_lw hp) (ev_cw _ 40)) hv2
    have h3 := evL (ev_add2 (ev_lw hp) (ev_cw _ 48)) (ev_add2 (ev_lw hp) (ev_cw _ 56)) hv3
    subst h0; subst h1; subst h2; subst h3
    refine ⟨rfl, rfl, ?_⟩
    unfold wv limbOf
    simp only [List.map]
    rw [show p + BitVec.ofNat 64 (16 * 0) = p from BitVec.add_zero p]
  have hres := hG s0 hs0 rfl (by rw [hr]; exact hg)
  rw [hr] at hres
  exact ⟨hres.1, hres.2.1, Option.some.inj hres.2.2⟩

/-! ## 6. `u256_mul_full` on `(a, [b, 0, 0, 0])` -/

theorem hoareG_prim_exact {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {x : MlS} {op : Flapjack.PrimOp} {es : List (ExpHOL 64)}
    (h : ∀ s, InCtx s X → P s → ∀ vs v, evs s es = some vs → panPrimopHOLExact op vs = some v →
      Q none (setVarHOLFinite x v s)) :
    HoareG σ X P (.primitive x op es) Q := by
  intro s hs hp
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.primitive x op es)]
  dsimp only
  cases hev : evs s es with
  | none =>
    simp only [evs] at hev; rw [hev]; intro hg; exact absurd hg (by simp [Good])
  | some vs =>
    simp only [evs] at hev; rw [hev]
    dsimp only
    cases hpv : panPrimopHOLExact op vs with
    | none => intro hg; exact absurd hg (by simp [Good])
    | some v =>
      dsimp only
      split
      · intro _; exact h s hs hp vs v hev hpv
      · intro hg; exact absurd hg (by simp [Good])

def addStepP (p : MlS) (f : Nat) (k : ProgHOL 64) : ProgHOL 64 :=
  .seq (.primitive (nm "t") .addCarry [lv (nm "acc"), .rfield f (lv p), cw 0])
    (.seq (.assign .local (nm "acc") (.rfield 0 (lv (nm "t"))))
      (.seq (.assign .local (nm "hi") (.op .add [lv (nm "hi"), .rfield 1 (lv (nm "t"))])) k))

def addStepsP : List (MlS × Nat) → ProgHOL 64 → ProgHOL 64
  | [], k => k
  | (p, f) :: ps, k => addStepP p f (addStepsP ps k)

def mulCallsP : List (MlS × Nat × Nat) → ProgHOL 64 → ProgHOL 64
  | [], k => k
  | (p, ia, ib) :: ps, k =>
      .decCall p (shK 2) (nm "mul64x64") [.rfield ia (lv (nm "a")), .rfield ib (lv (nm "b"))]
        (mulCallsP ps k)

/-- Helper for one column of `u256_mul_full`: `acc := hi; hi := 0; addStepsP ps (.dec r .one acc k)`. -/
def colP (r : MlS) (ps : List (MlS × Nat)) (k : ProgHOL 64) : ProgHOL 64 :=
  .seq (.assign .local (nm "acc") (lv (nm "hi")))
    (.seq (.assign .local (nm "hi") (cw 0))
      (addStepsP ps (.dec r .one (lv (nm "acc")) k)))

def uMulFullTail : ProgHOL 64 :=
  .dec (nm "t") (shK 2) (.rstruct [cw 0, cw 0])
  (.dec (nm "acc") .one (cw 0)
  (.dec (nm "hi") .one (cw 0)
  (.dec (nm "r0") .one (.rfield 0 (lv (nm "p00")))
    (.seq (.assign .local (nm "acc") (.rfield 1 (lv (nm "p00"))))
      (addStepsP [(nm "p01", 0), (nm "p10", 0)]
      (.dec (nm "r1") .one (lv (nm "acc"))
        (colP (nm "r2") [(nm "p01", 1), (nm "p10", 1), (nm "p02", 0), (nm "p11", 0), (nm "p20", 0)]
        (colP (nm "r3") [(nm "p02", 1), (nm "p11", 1), (nm "p20", 1), (nm "p03", 0), (nm "p12", 0), (nm "p21", 0), (nm "p30", 0)]
        (colP (nm "r4") [(nm "p03", 1), (nm "p12", 1), (nm "p21", 1), (nm "p30", 1), (nm "p13", 0), (nm "p22", 0), (nm "p31", 0)]
        (colP (nm "r5") [(nm "p13", 1), (nm "p22", 1), (nm "p31", 1), (nm "p23", 0), (nm "p32", 0)]
        (colP (nm "r6") [(nm "p23", 1), (nm "p32", 1), (nm "p33", 0)]
          (.seq (.assign .local (nm "acc") (lv (nm "hi")))
          (.seq (.assign .local (nm "hi") (cw 0))
            (.dec (nm "r7") .one (.op .add [lv (nm "acc"), .rfield 1 (lv (nm "p33"))])
              (.return (.rstruct [lv (nm "r0"), lv (nm "r1"), lv (nm "r2"), lv (nm "r3"),
                lv (nm "r4"), lv (nm "r5"), lv (nm "r6"), lv (nm "r7")]))))))))))))))))

def uMulFullCalls : List (MlS × Nat × Nat) :=
  [(nm "p00", 0, 0), (nm "p01", 0, 1), (nm "p10", 1, 0), (nm "p02", 0, 2),
   (nm "p11", 1, 1), (nm "p20", 2, 0), (nm "p03", 0, 3), (nm "p12", 1, 2),
   (nm "p21", 2, 1), (nm "p30", 3, 0), (nm "p13", 1, 3), (nm "p22", 2, 2),
   (nm "p31", 3, 1), (nm "p23", 2, 3), (nm "p32", 3, 2), (nm "p33", 3, 3)]

def uMulFullBody : ProgHOL 64 := mulCallsP uMulFullCalls uMulFullTail

theorem code_u256_mul_full :
    guestCode (nm "u256_mul_full") = some ([(nm "a", shK 4), (nm "b", shK 4)], uMulFullBody, shK 8) := by
  have h : fnEntry Guest.Software.guestFn_u256_mul_full =
      (nm "u256_mul_full", [(nm "a", shK 4), (nm "b", shK 4)], uMulFullBody, shK 8) := by
    unfold uMulFullBody uMulFullCalls uMulFullTail colP mulCallsP addStepsP addStepP
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 61) (by decide)) ⟨_, rfl⟩ h

/-- Product word pair for `a * b`. -/
def mulPair (x y : BitVec 64) : ValueHOL 64 :=
  wv [BitVec.ofNat 64 (x.toNat * y.toNat), BitVec.ofNat 64 (x.toNat * y.toNat / 2 ^ 64)]

/-- Evaluate one `addStepP p f` step, updating `acc`, `hi`, `t` and preserving every other local. -/
theorem hoareG_addStepP {p : MlS} {f : Nat} {k : ProgHOL 64}
    {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hpne : p ≠ nm "t" ∧ p ≠ nm "acc" ∧ p ≠ nm "hi")
    (hk : ∀ (s : State σ) (A H w0 w1 : BitVec 64), P s →
      s.locals.lookup (nm "acc") = some (.val (.word A)) →
      s.locals.lookup (nm "hi") = some (.val (.word H)) →
      s.locals.lookup p = some (wv [w0, w1]) →
      let w := if f = 0 then w0 else w1
      let sc := wordAddCarryHOL A w 0
      HoareG σ X (fun u => u.memory = s.memory ∧ u.globals = s.globals ∧
        u.locals.lookup (nm "acc") = some (.val (.word sc.1)) ∧
        u.locals.lookup (nm "hi") = some (.val (.word (H + sc.2))) ∧
        ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s.locals.lookup n) k Q)
    (hP : ∀ s, P s → ∃ A H w0 w1 : BitVec 64,
      s.locals.lookup (nm "acc") = some (.val (.word A)) ∧
      s.locals.lookup (nm "hi") = some (.val (.word H)) ∧
      s.locals.lookup p = some (wv [w0, w1]))
    (hf : f = 0 ∨ f = 1) :
    HoareG σ X P (addStepP p f k) Q := by
  unfold addStepP
  refine hoareG_seq (R := fun r u => r = none ∧ ∃ (s : State σ) (A H w0 w1 : BitVec 64), P s ∧
      s.locals.lookup (nm "acc") = some (.val (.word A)) ∧
      s.locals.lookup (nm "hi") = some (.val (.word H)) ∧
      s.locals.lookup p = some (wv [w0, w1]) ∧
      let w := if f = 0 then w0 else w1
      let sc := wordAddCarryHOL A w 0
      u.memory = s.memory ∧ u.globals = s.globals ∧
      u.locals.lookup (nm "t") = some (wv [sc.1, sc.2]) ∧
      u.locals.lookup (nm "hi") = some (.val (.word H)) ∧
      ∀ n, n ≠ nm "t" → u.locals.lookup n = s.locals.lookup n) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoareG_prim_exact fun s _ hs vs v hvs hpv => ?_
    obtain ⟨A, H, w0, w1, hA, hH, hp⟩ := hP s hs
    have hpf : ev s (.rfield f (lv p)) = some (.val (.word (if f = 0 then w0 else w1))) := by
      rcases hf with rfl | rfl
      · simpa using ev_wv_word hp (i := 0) (by simp)
      · simpa using ev_wv_word hp (i := 1) (by simp)
    rw [evs_cons (ev_lw hA) (evs_cons hpf (evs_cons (ev_cw _ 0) evs_nil))] at hvs
    cases hvs
    simp only [panPrimopHOLExact, Option.some.injEq] at hpv
    subst hpv
    refine ⟨rfl, s, A, H, w0, w1, hs, hA, hH, hp, rfl, rfl, lk_set_self _ _ _,
      by rw [lk_set_ne _ _ (by decide)]; exact hH, fun n hn => lk_set_ne _ _ hn.symm⟩
  refine hoareG_seq (R := fun r u => r = none ∧ ∃ (s : State σ) (A H w0 w1 : BitVec 64), P s ∧
      s.locals.lookup (nm "acc") = some (.val (.word A)) ∧
      s.locals.lookup (nm "hi") = some (.val (.word H)) ∧
      s.locals.lookup p = some (wv [w0, w1]) ∧
      let w := if f = 0 then w0 else w1
      let sc := wordAddCarryHOL A w 0
      u.memory = s.memory ∧ u.globals = s.globals ∧
      u.locals.lookup (nm "t") = some (wv [sc.1, sc.2]) ∧
      u.locals.lookup (nm "acc") = some (.val (.word sc.1)) ∧
      u.locals.lookup (nm "hi") = some (.val (.word H)) ∧
      ∀ n, n ≠ nm "t" → n ≠ nm "acc" → u.locals.lookup n = s.locals.lookup n) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoareG_assign fun u _ ⟨_, s, A, H, w0, w1, hs, hA, hH, hp, hm, hg, ht, hHi, hoth⟩ v hv _ => ?_
    rw [ev_wv_word ht (i := 0) (by simp)] at hv; cases hv
    refine ⟨rfl, s, A, H, w0, w1, hs, hA, hH, hp, hm, hg,
      by rw [lk_set_ne _ _ (by decide)]; exact ht, lk_set_self _ _ _,
      by rw [lk_set_ne _ _ (by decide)]; exact hHi,
      fun n hnt hna => by rw [lk_set_ne _ _ hna.symm]; exact hoth n hnt⟩
  refine hoareG_seq (R := fun r u => r = none ∧ ∃ (s : State σ) (A H w0 w1 : BitVec 64), P s ∧
      s.locals.lookup (nm "acc") = some (.val (.word A)) ∧
      s.locals.lookup (nm "hi") = some (.val (.word H)) ∧
      s.locals.lookup p = some (wv [w0, w1]) ∧
      let w := if f = 0 then w0 else w1
      let sc := wordAddCarryHOL A w 0
      u.memory = s.memory ∧ u.globals = s.globals ∧
      u.locals.lookup (nm "acc") = some (.val (.word sc.1)) ∧
      u.locals.lookup (nm "hi") = some (.val (.word (H + sc.2))) ∧
      ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s.locals.lookup n) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoareG_assign fun u _ ⟨_, s, A, H, w0, w1, hs, hA, hH, hp, hm, hg, ht, hAcc, hHi, hoth⟩ v hv _ => ?_
    rw [ev_add2 (ev_lw hHi) (ev_wv_word ht (i := 1) (by simp))] at hv; cases hv
    refine ⟨rfl, s, A, H, w0, w1, hs, hA, hH, hp, hm, hg,
      by rw [lk_set_ne _ _ (by decide)]; exact hAcc, lk_set_self _ _ _,
      fun n hnt hna hnh => by rw [lk_set_ne _ _ hnh.symm]; exact hoth n hnt hna⟩
  · intro u hu ⟨_, s, A, H, w0, w1, hs, hA, hH, hp, hrest⟩
    exact hk s A H w0 w1 hs hA hH hp u hu hrest

/-- Column invariant for `addStepsP`: accumulates exact sum `acc + hi * 2^64`. -/
def colSum (env : MlS → BitVec 64 × BitVec 64) : List (MlS × Nat) → Nat
  | [] => 0
  | (p, f) :: ps => (if f = 0 then (env p).1 else (env p).2).toNat + colSum env ps

theorem hoareG_addStepsP {env : MlS → BitVec 64 × BitVec 64} {ps : List (MlS × Nat)}
    {k : ProgHOL 64} {s0 : State σ} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {A0 H0 : BitVec 64}
    (hH : H0.toNat + ps.length < 2 ^ 64)
    (hps : ∀ pf ∈ ps, pf.1 ≠ nm "t" ∧ pf.1 ≠ nm "acc" ∧ pf.1 ≠ nm "hi" ∧ (pf.2 = 0 ∨ pf.2 = 1))
    (hk : ∀ A H : BitVec 64,
      A.toNat + H.toNat * 2 ^ 64 = A0.toNat + H0.toNat * 2 ^ 64 + colSum env ps →
      H.toNat ≤ H0.toNat + ps.length →
      HoareG σ X (fun u => u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "acc") = some (.val (.word A)) ∧
        u.locals.lookup (nm "hi") = some (.val (.word H)) ∧
        ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s0.locals.lookup n) k Q) :
    HoareG σ X (fun u => u.memory = s0.memory ∧ u.globals = s0.globals ∧
      u.locals.lookup (nm "acc") = some (.val (.word A0)) ∧
      u.locals.lookup (nm "hi") = some (.val (.word H0)) ∧
      (∀ pf ∈ ps, u.locals.lookup pf.1 = some (wv [(env pf.1).1, (env pf.1).2])) ∧
      ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s0.locals.lookup n)
      (addStepsP ps k) Q := by
  induction ps generalizing A0 H0 with
  | nil =>
    refine hoareG_pre (hk A0 H0 (by simp [colSum]) (by simp)) fun u _ ⟨hm, hg, hA, hH', _, hoth⟩ =>
      ⟨hm, hg, hA, hH', hoth⟩
  | cons pf rest ih =>
    rcases pf with ⟨p, f⟩
    have hpf := hps (p, f) (by simp)
    have hrest : ∀ q ∈ rest, q.1 ≠ nm "t" ∧ q.1 ≠ nm "acc" ∧ q.1 ≠ nm "hi" ∧ (q.2 = 0 ∨ q.2 = 1) :=
      fun q hq => hps q (by simp [hq])
    dsimp only [addStepsP]
    refine hoareG_addStepP ⟨hpf.1, hpf.2.1, hpf.2.2.1⟩ (fun s A H w0 w1 hs hA hH' hp => ?_)
      (fun s ⟨_, _, hA, hH', hmem, _⟩ => ⟨A0, H0, (env p).1, (env p).2, hA, hH', hmem (p, f) (by simp)⟩)
      hpf.2.2.2
    obtain ⟨hm, hg, hA0, hH0, hmem, hoth⟩ := hs
    rw [hA0] at hA; cases hA
    rw [hH0] at hH'; cases hH'
    have hpe := hmem (p, f) (by simp)
    rw [hpe] at hp
    have hpair := wv_inj (Option.some.inj hp)
    simp only [List.cons.injEq, and_true] at hpair
    obtain ⟨rfl, rfl⟩ := hpair
    set w := if f = 0 then (env p).1 else (env p).2
    set sc := wordAddCarryHOL A0 w 0
    have hsc := addCarry_spec A0 w 0 (by decide)
    have hsc1 : sc.1.toNat + 2 ^ 64 * sc.2.toNat = A0.toNat + w.toNat := by
      have := hsc.1; rw [show (0 : BitVec 64).toNat = 0 from rfl, Nat.add_zero] at this; exact this
    have hsc2 : sc.2.toNat ≤ 1 := hsc.2
    have hlenC : ((p, f) :: rest).length = rest.length + 1 := rfl
    have hHadd : (H0 + sc.2).toNat = H0.toNat + sc.2.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by rw [hlenC] at hH; omega)]
    have hH'lt : (H0 + sc.2).toNat + rest.length < 2 ^ 64 := by rw [hlenC] at hH; omega
    refine hoareG_pre (ih hH'lt hrest (A0 := sc.1) (H0 := H0 + sc.2) fun A' H' hsum hle =>
        hk A' H' (by
          simp only [colSum]
          have hw_def : w = if f = 0 then (env p).1 else (env p).2 := rfl
          rw [← hw_def]
          have : sc.1.toNat + (H0 + sc.2).toNat * 2 ^ 64 =
              A0.toNat + H0.toNat * 2 ^ 64 + w.toNat := by
            rw [hHadd, Nat.add_mul]; linarith
          omega) (by rw [hlenC]; omega))
      fun u _ ⟨hmu, hgu, hAu, hHu, hothu⟩ =>
        ⟨hmu.trans hm, hgu.trans hg, hAu, hHu,
          fun q hq => by
            have hqp := hrest q hq
            rw [hothu q.1 hqp.1 hqp.2.1 hqp.2.2.1]; exact hmem q (by simp [hq]),
          fun n hnt hna hnh => (hothu n hnt hna hnh).trans (hoth n hnt hna hnh)⟩

/-- Helper for the 16 `mul64x64` `decCall`s in `u256_mul_full`, preserving `seen` bindings. -/
theorem hoareG_mulCallsP_aux (hC : X.code.lookup = guestCode)
    {as bs : List (BitVec 64)} (ha4 : as.length = 4) (hb4 : bs.length = 4)
    {seen cs : List (MlS × Nat × Nat)} {k : ProgHOL 64} {s0 : State σ}
    {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hcs : ∀ c ∈ cs, c.1 ≠ nm "a" ∧ c.1 ≠ nm "b" ∧ c.2.1 < 4 ∧ c.2.2 < 4)
    (hdisj : ∀ c ∈ cs, ∀ d ∈ seen, c.1 ≠ d.1)
    (hnd : (cs.map Prod.fst).Nodup)
    (hQ : ∀ r t m, Q r t → Q r { t with locals := m })
    (hk : HoareG σ X (fun u => u.memory = s0.memory ∧ u.globals = s0.globals ∧
        ∀ c ∈ seen ++ cs, u.locals.lookup c.1 = some (mulPair (as.getD c.2.1 0) (bs.getD c.2.2 0))) k Q) :
    HoareG σ X (fun u => u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "a") = some (wv as) ∧ u.locals.lookup (nm "b") = some (wv bs) ∧
        ∀ c ∈ seen, u.locals.lookup c.1 = some (mulPair (as.getD c.2.1 0) (bs.getD c.2.2 0)))
      (mulCallsP cs k) Q := by
  induction cs generalizing seen with
  | nil =>
    refine hoareG_pre hk fun u _ ⟨hm, hg, _, _, hseen⟩ => ⟨hm, hg, by simpa using hseen⟩
  | cons c rest ih =>
    rcases c with ⟨p, ia, ib⟩
    have hc := hcs (p, ia, ib) (by simp)
    have hrest : ∀ q ∈ rest, q.1 ≠ nm "a" ∧ q.1 ≠ nm "b" ∧ q.2.1 < 4 ∧ q.2.2 < 4 :=
      fun q hq => hcs q (by simp [hq])
    simp only [List.map_cons, List.nodup_cons, List.mem_map] at hnd
    obtain ⟨hpnin, hndrest⟩ := hnd
    dsimp only [mulCallsP]
    have hc1 : p ≠ nm "a" := hc.1
    have hc2 : p ≠ nm "b" := hc.2.1
    have hia4 : ia < 4 := hc.2.2.1
    have hib4 : ib < 4 := hc.2.2.2
    refine hoareG_decCallP (pure_mul64x64 hC) (fun r t _ h => hQ r t _ h)
      fun s _ ⟨hm, hg, hla, hlb, hseen⟩ avs havs _ vp hvp _ => ?_
    have hia : ev s (.rfield ia (lv (nm "a"))) = some (.val (.word (as.getD ia 0))) := by
      rw [getD_eq (by omega)]; exact ev_wv_word hla (i := ia) (by omega)
    have hib : ev s (.rfield ib (lv (nm "b"))) = some (.val (.word (bs.getD ib 0))) := by
      rw [getD_eq (by omega)]; exact ev_wv_word hlb (i := ib) (by omega)
    rw [evs_cons hia (evs_cons hib evs_nil)] at havs; cases havs
    have hvp' := hvp (as.getD ia 0) (bs.getD ib 0) rfl; subst hvp'
    have hdisj' : ∀ q ∈ rest, ∀ d ∈ (p, ia, ib) :: seen, q.1 ≠ d.1 := by
      intro q hq d hd
      rcases List.mem_cons.mp hd with rfl | hd
      · intro heq; exact hpnin ⟨q, hq, heq⟩
      · exact hdisj q (by simp [hq]) d hd
    have hk' : HoareG σ X (fun u => u.memory = s0.memory ∧ u.globals = s0.globals ∧
        ∀ c ∈ ((p, ia, ib) :: seen) ++ rest, u.locals.lookup c.1 = some (mulPair (as.getD c.2.1 0) (bs.getD c.2.2 0))) k Q := by
      refine hoareG_pre hk fun u _ ⟨hmu, hgu, hall⟩ => ⟨hmu, hgu, fun q hq => ?_⟩
      apply hall
      simp only [List.mem_append, List.mem_cons] at hq ⊢
      tauto
    refine hoareG_pre (ih (seen := (p, ia, ib) :: seen) hrest hdisj' hndrest hk')
      fun u _ ⟨hmu, hgu, hlu⟩ => ?_
    refine ⟨hmu.trans hm, hgu.trans hg, ?_, ?_, fun d hd => ?_⟩
    · rw [hlu, lk_upd_ne _ _ hc1]; exact hla
    · rw [hlu, lk_upd_ne _ _ hc2]; exact hlb
    · rcases List.mem_cons.mp hd with rfl | hd
      · rw [hlu]; exact lk_upd_self _ _ _
      · rw [hlu, lk_upd_ne _ _ (hdisj (p, ia, ib) (by simp) d hd)]; exact hseen d hd

theorem hoareG_colP {env : MlS → BitVec 64 × BitVec 64} {r : MlS} {ps : List (MlS × Nat)}
    {k : ProgHOL 64} {s0 : State σ} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {H0 : BitVec 64}
    (hrne : r ≠ nm "t" ∧ r ≠ nm "acc" ∧ r ≠ nm "hi")
    (hH : ps.length < 2 ^ 64)
    (hps : ∀ pf ∈ ps, pf.1 ≠ nm "t" ∧ pf.1 ≠ nm "acc" ∧ pf.1 ≠ nm "hi" ∧ (pf.2 = 0 ∨ pf.2 = 1))
  (hQ : ∀ r t m, Q r t → Q r { t with locals := m })
  (hk : ∀ R H : BitVec 64,
      R.toNat + H.toNat * 2 ^ 64 = H0.toNat + colSum env ps →
      H.toNat ≤ ps.length →
      HoareG σ X (fun u => u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "hi") = some (.val (.word H)) ∧
        u.locals.lookup r = some (.val (.word R)) ∧
        ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → n ≠ r → u.locals.lookup n = s0.locals.lookup n) k Q) :
    HoareG σ X (fun u => u.memory = s0.memory ∧ u.globals = s0.globals ∧
      u.locals.lookup (nm "hi") = some (.val (.word H0)) ∧
      (∀ pf ∈ ps, u.locals.lookup pf.1 = some (wv [(env pf.1).1, (env pf.1).2])) ∧
      ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s0.locals.lookup n)
      (colP r ps k) Q := by
  unfold colP
  refine hoareG_seq (R := fun res u => res = none ∧ u.memory = s0.memory ∧ u.globals = s0.globals ∧
      u.locals.lookup (nm "acc") = some (.val (.word H0)) ∧
      (∀ pf ∈ ps, u.locals.lookup pf.1 = some (wv [(env pf.1).1, (env pf.1).2])) ∧
      ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s0.locals.lookup n) ?_
    (fun _ _ _ hres _ h => absurd h.1 hres) ?_
  · refine hoareG_assign fun u _ ⟨hm, hg, hHi, hmem, hoth⟩ v hv _ => ?_
    rw [ev_lw hHi] at hv; cases hv
    refine ⟨rfl, hm, hg, lk_set_self _ _ _,
      fun q hq => by rw [lk_set_ne _ _ (hps q hq).2.1.symm]; exact hmem q hq,
      fun n hnt hna hnh => by rw [lk_set_ne _ _ hna.symm]; exact hoth n hnt hna hnh⟩
  refine hoareG_seq (R := fun res u => res = none ∧ u.memory = s0.memory ∧ u.globals = s0.globals ∧
      u.locals.lookup (nm "acc") = some (.val (.word H0)) ∧
      u.locals.lookup (nm "hi") = some (.val (.word 0)) ∧
      (∀ pf ∈ ps, u.locals.lookup pf.1 = some (wv [(env pf.1).1, (env pf.1).2])) ∧
      ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s0.locals.lookup n) ?_
    (fun _ _ _ hres _ h => absurd h.1 hres) ?_
  · refine hoareG_assign fun u _ ⟨_, hm, hg, hAcc, hmem, hoth⟩ v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine ⟨rfl, hm, hg, by rw [lk_set_ne _ _ (by decide)]; exact hAcc, lk_set_self _ _ _,
      fun q hq => by rw [lk_set_ne _ _ (hps q hq).2.2.1.symm]; exact hmem q hq,
      fun n hnt hna hnh => by rw [lk_set_ne _ _ hnh.symm]; exact hoth n hnt hna hnh⟩
  refine hoareG_pre (hoareG_addStepsP (env := env) (s0 := s0) (A0 := H0) (H0 := 0) (by simpa using hH) hps
      fun R H hsum hle => ?_)
    fun u _ ⟨_, hrest⟩ => hrest
  have h0n : (0 : BitVec 64).toNat = 0 := rfl
  rw [h0n, Nat.zero_mul, Nat.add_zero] at hsum; rw [h0n, Nat.zero_add] at hle
  refine hoareG_dec fun u _ ⟨hm, hg, hAcc, hHi, hoth⟩ v hv _ => ?_
  rw [ev_lw hAcc] at hv; cases hv
  intro w hw hweq hgw
  subst hweq
  exact hQ _ _ _ (hk R H hsum hle _ hw
    ⟨hm, hg, by rw [lk_set_ne _ _ hrne.2.2]; exact hHi, lk_set_self _ _ _,
      fun n hnt hna hnh hnr => by rw [lk_set_ne _ _ hnr.symm]; exact hoth n hnt hna hnh⟩ hgw)

def mulEnv1 (a0 a1 a2 a3 b0 : BitVec 64) (p : MlS) : BitVec 64 × BitVec 64 :=
  if p == nm "p00" then (BitVec.ofNat 64 (a0.toNat * b0.toNat), BitVec.ofNat 64 (a0.toNat * b0.toNat / 2 ^ 64))
  else if p == nm "p10" then (BitVec.ofNat 64 (a1.toNat * b0.toNat), BitVec.ofNat 64 (a1.toNat * b0.toNat / 2 ^ 64))
  else if p == nm "p20" then (BitVec.ofNat 64 (a2.toNat * b0.toNat), BitVec.ofNat 64 (a2.toNat * b0.toNat / 2 ^ 64))
  else if p == nm "p30" then (BitVec.ofNat 64 (a3.toNat * b0.toNat), BitVec.ofNat 64 (a3.toNat * b0.toNat / 2 ^ 64))
  else (0, 0)

theorem hoareG_dec_mg {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hQ : ∀ r t m, Q r t → Q r { t with locals := m })
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    (h : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      HoareG σ X (fun t => t = setVarHOLFinite n v s) body Q) :
    HoareG σ X P (.dec n sh e body) Q :=
  hoareG_dec fun s hs hp v hv hsh t ht hteq hgt =>
    hQ _ _ _ (h s hs hp v hv hsh t ht hteq hgt)

theorem mulPair_eq_mulEnv1 (a0 a1 a2 a3 b0 : BitVec 64) :
    ∀ c ∈ uMulFullCalls,
      mulPair (([a0, a1, a2, a3] : List (BitVec 64)).getD c.2.1 0)
              (([b0, 0, 0, 0] : List (BitVec 64)).getD c.2.2 0) =
      wv [(mulEnv1 a0 a1 a2 a3 b0 c.1).1, (mulEnv1 a0 a1 a2 a3 b0 c.1).2] := by
  intro c hc
  simp only [uMulFullCalls, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    (simp only [mulPair, mulEnv1, List.getD, List.getElem?_cons_zero, List.getElem?_cons_succ, Option.getD_some];
     repeat rw [if_neg (by decide)];
     try rw [if_pos (by decide)];
     try (simp only [show (0 : BitVec 64).toNat = 0 from rfl, Nat.mul_zero, Nat.zero_div]; rfl))

theorem mul64_split (x y : BitVec 64) :
    (BitVec.ofNat 64 (x.toNat * y.toNat)).toNat +
    (BitVec.ofNat 64 (x.toNat * y.toNat / 2 ^ 64)).toNat * 2 ^ 64 = x.toNat * y.toNat := by
  have hx := x.isLt; have hy := y.isLt
  have hlt : x.toNat * y.toNat / 2 ^ 64 < 2 ^ 64 := by
    rw [Nat.div_lt_iff_lt_mul (by decide)]
    exact Nat.mul_lt_mul'' hx hy
  simp only [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
  have := Nat.mod_add_div (x.toNat * y.toNat) (2 ^ 64)
  linarith

private theorem mul_full1_arith {B p00l p00h p10l p10h p20l p20h p30l p30h
    r1 h1 r2 h2 r3 h3 r4 h4 a0 a1 a2 a3 b0 : Nat}
    (hsum1 : r1 + h1 * B = p00h + p10l)
    (hsum2 : r2 + h2 * B = h1 + (p10h + p20l))
    (hsum3 : r3 + h3 * B = h2 + (p20h + p30l))
    (hsum4 : r4 + h4 * B = h3 + p30h)
    (he0 : p00l + p00h * B = a0 * b0)
    (he1 : p10l + p10h * B = a1 * b0)
    (he2 : p20l + p20h * B = a2 * b0)
    (he3 : p30l + p30h * B = a3 * b0) :
    p00l + B * (r1 + B * (r2 + B * r3)) + r4 * B ^ 4 + h4 * B ^ 5 =
      (a0 + B * (a1 + B * (a2 + B * a3))) * b0 := by
  calc p00l + B * (r1 + B * (r2 + B * r3)) + r4 * B ^ 4 + h4 * B ^ 5
      = p00l + r1 * B + r2 * B ^ 2 + r3 * B ^ 3 + (r4 + h4 * B) * B ^ 4 := by ring
    _ = p00l + r1 * B + r2 * B ^ 2 + (r3 + h3 * B) * B ^ 3 + p30h * B ^ 4 := by rw [hsum4]; ring
    _ = p00l + r1 * B + (r2 + h2 * B) * B ^ 2 + (p20h + p30l) * B ^ 3 + p30h * B ^ 4 := by rw [hsum3]; ring
    _ = p00l + (r1 + h1 * B) * B + (p10h + p20l) * B ^ 2 + (p20h + p30l) * B ^ 3 + p30h * B ^ 4 := by rw [hsum2]; ring
    _ = (p00l + p00h * B) + (p10l + p10h * B) * B + (p20l + p20h * B) * B ^ 2 + (p30l + p30h * B) * B ^ 3 := by rw [hsum1]; ring
    _ = a0 * b0 + (a1 * b0) * B + (a2 * b0) * B ^ 2 + (a3 * b0) * B ^ 3 := by rw [he0, he1, he2, he3]
    _ = (a0 + B * (a1 + B * (a2 + B * a3))) * b0 := by ring

theorem funSpec_u256_mul_full1 (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "u256_mul_full") (fun vs s r t => ∀ a0 a1 a2 a3 b0 : BitVec 64,
      vs = [wv [a0, a1, a2, a3], wv [b0, 0, 0, 0]] → Good (some r) →
      t.memory = s.memory ∧ t.globals = s.globals ∧
      ∃ r0 r1 r2 r3 r4 : BitVec 64,
        r = .returned (wv [r0, r1, r2, r3, r4, 0, 0, 0]) ∧
        wn [r0, r1, r2, r3] + r4.toNat * 2 ^ 256 = wn [a0, a1, a2, a3] * b0.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr a0 a1 a2 a3 b0 hvs hg
  subst hvs
  rw [hC] at hl
  obtain ⟨rfl, -, Av, Bv, heqv, hA, hB, hla, hlb⟩ := lookupCode_two code_u256_mul_full (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv
  obtain ⟨rfl, rfl⟩ := heqv
  have ha : s0.locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) := by rw [hloc]; exact hla
  have hb : s0.locals.lookup (nm "b") = some (wv [b0, 0, 0, 0]) := by rw [hloc]; exact hlb
  set env := mulEnv1 a0 a1 a2 a3 b0
  let Qfinal : Option (PanSemResultExact 64) → State σ → Prop := fun r' t =>
    t.memory = s0.memory ∧ t.globals = s0.globals ∧
    ∃ r0 r1 r2 r3 r4 : BitVec 64,
      r' = some (.returned (wv [r0, r1, r2, r3, r4, 0, 0, 0])) ∧
      wn [r0, r1, r2, r3] + r4.toNat * 2 ^ 256 = wn [a0, a1, a2, a3] * b0.toNat
  have hG : HoareG σ X (fun u => u = s0) uMulFullBody Qfinal := by
    unfold uMulFullBody
    refine hoareG_pre (hoareG_mulCallsP_aux (seen := []) (s0 := s0) hC
        (as := [a0, a1, a2, a3]) (bs := [b0, 0, 0, 0]) rfl rfl (by decide) (by simp) (by decide) (fun _ _ _ h => h) ?_)
      fun u _ hu => by subst hu; exact ⟨rfl, rfl, ha, hb, by simp⟩
    unfold uMulFullTail
    refine hoareG_dec_mg (fun _ _ _ h => h) fun u1 _ ⟨hm1, hg1, hps1⟩ vt hvt _ => ?_
    rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil))] at hvt; cases hvt
    refine hoareG_dec_mg (fun _ _ _ h => h) fun u2 _ hu2 va hva _ => ?_
    subst hu2; rw [ev_cw] at hva; cases hva
    refine hoareG_dec_mg (fun _ _ _ h => h) fun u3 _ hu3 vh hvh _ => ?_
    subst hu3; rw [ev_cw] at hvh; cases hvh
    have hpLk : ∀ (c : MlS × Nat × Nat), c ∈ uMulFullCalls →
        (setVarHOLFinite (nm "hi") (.val (.word 0#64)) (setVarHOLFinite (nm "acc") (.val (.word 0#64))
          (setVarHOLFinite (nm "t") (.rStruct [.val (.word 0#64), .val (.word 0#64)]) u1))).locals.lookup c.1 =
          some (wv [(env c.1).1, (env c.1).2]) := by
      intro c hc
      have hne : c.1 ≠ nm "t" ∧ c.1 ≠ nm "acc" ∧ c.1 ≠ nm "hi" := by
        revert c hc; decide
      rw [lk_set_ne _ _ hne.2.2.symm, lk_set_ne _ _ hne.2.1.symm, lk_set_ne _ _ hne.1.symm]
      rw [hps1 c (by simpa using hc)]
      exact congrArg some (mulPair_eq_mulEnv1 a0 a1 a2 a3 b0 c hc)
    refine hoareG_dec_mg (fun _ _ _ h => h) fun u4 _ hu4 vr0 hvr0 _ => ?_
    subst hu4
    have hp00 := hpLk (nm "p00", 0, 0) (by decide)
    dsimp only at hp00
    rw [ev_wv_word hp00 (i := 0) (by simp)] at hvr0; dsimp only [List.getElem_cons_zero] at hvr0; cases hvr0
    set s4 := setVarHOLFinite (nm "r0") (.val (.word (env (nm "p00")).1))
      (setVarHOLFinite (nm "hi") (.val (.word 0#64)) (setVarHOLFinite (nm "acc") (.val (.word 0#64))
        (setVarHOLFinite (nm "t") (.rStruct [.val (.word 0#64), .val (.word 0#64)]) u1)))
    have hpLk4 : ∀ (c : MlS × Nat × Nat), c ∈ uMulFullCalls →
        s4.locals.lookup c.1 = some (wv [(env c.1).1, (env c.1).2]) := by
      intro c hc
      have hne : c.1 ≠ nm "r0" := by revert c hc; decide
      rw [lk_set_ne _ _ hne.symm]; exact hpLk c hc
    have hr0_4 : s4.locals.lookup (nm "r0") = some (.val (.word (env (nm "p00")).1)) := lk_set_self _ _ _
    have hhi_4 : s4.locals.lookup (nm "hi") = some (.val (.word 0#64)) := by
      rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    -- Step 1: acc := p00.1; addSteps [(p01,0), (p10,0)]; dec r1 := acc
    refine hoareG_seq (R := fun res u => res = none ∧ u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "acc") = some (.val (.word (env (nm "p00")).2)) ∧
        u.locals.lookup (nm "hi") = some (.val (.word 0#64)) ∧
        (∀ pf ∈ ([(nm "p01", 0), (nm "p10", 0)] : List (MlS × Nat)),
          u.locals.lookup pf.1 = some (wv [(env pf.1).1, (env pf.1).2])) ∧
        ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → u.locals.lookup n = s4.locals.lookup n) ?_
      (fun _ _ _ hres _ h => absurd h.1 hres) ?_
    · refine hoareG_assign fun u _ hu v hv _ => ?_
      subst hu
      have hp00_4 := hpLk4 (nm "p00", 0, 0) (by decide)
      dsimp only at hp00_4
      rw [ev_wv_word hp00_4 (i := 1) (by simp)] at hv; dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hv; cases hv
      refine ⟨rfl, hm1, hg1, lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide)]; exact hhi_4,
        fun pf hpf => by
          simp only [List.mem_cons, List.not_mem_nil, or_false] at hpf
          rcases hpf with rfl | rfl
          · rw [lk_set_ne _ _ (by decide)]; exact hpLk4 (nm "p01", 0, 1) (by decide)
          · rw [lk_set_ne _ _ (by decide)]; exact hpLk4 (nm "p10", 1, 0) (by decide),
        fun n _ hna _ => lk_set_ne _ _ hna.symm⟩
    refine hoareG_pre (hoareG_addStepsP (env := env) (s0 := s4) (A0 := (env (nm "p00")).2) (H0 := 0#64)
        (by norm_num) (by decide) fun R1 H1 hsum1 hle1 => ?_)
      fun u _ ⟨_, hmu, hgu, hA, hH, hmem, hoth⟩ => ⟨hmu.trans hm1.symm, hgu.trans hg1.symm, hA, hH, hmem, hoth⟩
    simp only [show (0#64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero, Nat.zero_add] at hsum1 hle1
    refine hoareG_dec_mg (fun _ _ _ h => h) fun u5 _ ⟨hm5, hg5, hAcc5, hHi5, hoth5⟩ vr1 hvr1 _ => ?_
    rw [ev_lw hAcc5] at hvr1; cases hvr1
    set s5 := setVarHOLFinite (nm "r1") (.val (.word R1)) u5
    have hs5_m : s5.memory = s0.memory := hm5.trans hm1
    have hs5_g : s5.globals = s0.globals := hg5.trans hg1
    have hs5_lk : ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → n ≠ nm "r1" →
        s5.locals.lookup n = s4.locals.lookup n := fun n h1 h2 h3 h4 => by
      rw [lk_set_ne _ _ h4.symm]; exact hoth5 n h1 h2 h3
    -- Col 2..6 via hoareG_colP! (already in `colP` form!)
    -- Helper to look up any p_{i,j} from s5
    have hpLk5 : ∀ c ∈ uMulFullCalls, s5.locals.lookup c.1 = some (wv [(env c.1).1, (env c.1).2]) := by
      intro c hc
      have hne : c.1 ≠ nm "t" ∧ c.1 ≠ nm "acc" ∧ c.1 ≠ nm "hi" ∧ c.1 ≠ nm "r1" := by revert c hc; decide
      rw [hs5_lk c.1 hne.1 hne.2.1 hne.2.2.1 hne.2.2.2]; exact hpLk4 c hc
    -- Helper to discharge `hoareG_colP` from any state `u`
    have stepCol : ∀ {r : MlS} {ps : List (MlS × Nat)} {k : ProgHOL 64} {Q' : Option (PanSemResultExact 64) → State σ → Prop}
        {u : State σ} {H0 : BitVec 64}, InCtx u X →
        (∀ r' t m, Q' r' t → Q' r' { t with locals := m }) →
        (r ≠ nm "t" ∧ r ≠ nm "acc" ∧ r ≠ nm "hi") →
        ps.length < 2 ^ 64 →
        (∀ pf ∈ ps, pf.1 ≠ nm "t" ∧ pf.1 ≠ nm "acc" ∧ pf.1 ≠ nm "hi" ∧ (pf.2 = 0 ∨ pf.2 = 1)) →
        u.locals.lookup (nm "hi") = some (.val (.word H0)) →
        (∀ pf ∈ ps, u.locals.lookup pf.1 = some (wv [(env pf.1).1, (env pf.1).2])) →
        (∀ R H : BitVec 64,
          R.toNat + H.toNat * 2 ^ 64 = H0.toNat + colSum env ps →
          H.toNat ≤ ps.length →
          HoareG σ X (fun w => w.memory = u.memory ∧ w.globals = u.globals ∧
            w.locals.lookup (nm "hi") = some (.val (.word H)) ∧
            w.locals.lookup r = some (.val (.word R)) ∧
            ∀ n, n ≠ nm "t" → n ≠ nm "acc" → n ≠ nm "hi" → n ≠ r → w.locals.lookup n = u.locals.lookup n) k Q') →
        Good (evaluateHOLFiniteState u (colP r ps k)).1 → Q' (evaluateHOLFiniteState u (colP r ps k)).1 (evaluateHOLFiniteState u (colP r ps k)).2 :=
      fun {r ps k Q' u H0} hu hQ' hrne hlen hps hHi hmem hk =>
        hoareG_colP (env := env) (s0 := u) (H0 := H0) hrne hlen hps hQ' hk u hu ⟨rfl, rfl, hHi, hmem, fun _ _ _ _ => rfl⟩
    -- Col 2: r2
    intro u5' hu5' heq5; subst heq5
    have hhi5' : s5.locals.lookup (nm "hi") = some (.val (.word H1)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hHi5
    have hr0_5 : s5.locals.lookup (nm "r0") = some (.val (.word (env (nm "p00")).1)) := by
      rw [hs5_lk _ (by decide) (by decide) (by decide) (by decide)]; exact hr0_4
    have hr1_5 : s5.locals.lookup (nm "r1") = some (.val (.word R1)) := lk_set_self _ _ _
    refine stepCol (r := nm "r2") (ps := [(nm "p01", 1), (nm "p10", 1), (nm "p02", 0), (nm "p11", 0), (nm "p20", 0)])
      (Q' := Qfinal) hu5' (fun _ _ _ h => h) (by decide) (by simp) (by decide) hhi5' (fun pf hpf => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hpf
      rcases hpf with rfl | rfl | rfl | rfl | rfl
      · exact hpLk5 (nm "p01", 0, 1) (by decide)
      · exact hpLk5 (nm "p10", 1, 0) (by decide)
      · exact hpLk5 (nm "p02", 0, 2) (by decide)
      · exact hpLk5 (nm "p11", 1, 1) (by decide)
      · exact hpLk5 (nm "p20", 2, 0) (by decide)) fun R2 H2 hsum2 hle2 => ?_
    -- Col 3: r3
    intro u6 hu6 ⟨hm6, hg6, hHi6, hr2_6, hoth6⟩
    have hpLk6 : ∀ c ∈ uMulFullCalls, u6.locals.lookup c.1 = some (wv [(env c.1).1, (env c.1).2]) := by
      intro c hc; have hne : c.1 ≠ nm "t" ∧ c.1 ≠ nm "acc" ∧ c.1 ≠ nm "hi" ∧ c.1 ≠ nm "r2" := by revert c hc; decide
      rw [hoth6 c.1 hne.1 hne.2.1 hne.2.2.1 hne.2.2.2]; exact hpLk5 c hc
    refine stepCol (r := nm "r3") (ps := [(nm "p02", 1), (nm "p11", 1), (nm "p20", 1), (nm "p03", 0), (nm "p12", 0), (nm "p21", 0), (nm "p30", 0)])
      (Q' := Qfinal) hu6 (fun _ _ _ h => h) (by decide) (by simp) (by decide) hHi6 (fun pf hpf => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hpf
      rcases hpf with rfl | rfl | rfl | rfl | rfl | rfl | rfl
      · exact hpLk6 (nm "p02", 0, 2) (by decide)
      · exact hpLk6 (nm "p11", 1, 1) (by decide)
      · exact hpLk6 (nm "p20", 2, 0) (by decide)
      · exact hpLk6 (nm "p03", 0, 3) (by decide)
      · exact hpLk6 (nm "p12", 1, 2) (by decide)
      · exact hpLk6 (nm "p21", 2, 1) (by decide)
      · exact hpLk6 (nm "p30", 3, 0) (by decide)) fun R3 H3 hsum3 hle3 => ?_
    -- Col 4: r4
    intro u7 hu7 ⟨hm7, hg7, hHi7, hr3_7, hoth7⟩
    have hpLk7 : ∀ c ∈ uMulFullCalls, u7.locals.lookup c.1 = some (wv [(env c.1).1, (env c.1).2]) := by
      intro c hc; have hne : c.1 ≠ nm "t" ∧ c.1 ≠ nm "acc" ∧ c.1 ≠ nm "hi" ∧ c.1 ≠ nm "r3" := by revert c hc; decide
      rw [hoth7 c.1 hne.1 hne.2.1 hne.2.2.1 hne.2.2.2]; exact hpLk6 c hc
    refine stepCol (r := nm "r4") (ps := [(nm "p03", 1), (nm "p12", 1), (nm "p21", 1), (nm "p30", 1), (nm "p13", 0), (nm "p22", 0), (nm "p31", 0)])
      (Q' := Qfinal) hu7 (fun _ _ _ h => h) (by decide) (by simp) (by decide) hHi7 (fun pf hpf => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hpf
      rcases hpf with rfl | rfl | rfl | rfl | rfl | rfl | rfl
      · exact hpLk7 (nm "p03", 0, 3) (by decide)
      · exact hpLk7 (nm "p12", 1, 2) (by decide)
      · exact hpLk7 (nm "p21", 2, 1) (by decide)
      · exact hpLk7 (nm "p30", 3, 0) (by decide)
      · exact hpLk7 (nm "p13", 1, 3) (by decide)
      · exact hpLk7 (nm "p22", 2, 2) (by decide)
      · exact hpLk7 (nm "p31", 3, 1) (by decide)) fun R4 H4 hsum4 hle4 => ?_
    -- Col 5: r5
    intro u8 hu8 ⟨hm8, hg8, hHi8, hr4_8, hoth8⟩
    have hpLk8 : ∀ c ∈ uMulFullCalls, u8.locals.lookup c.1 = some (wv [(env c.1).1, (env c.1).2]) := by
      intro c hc; have hne : c.1 ≠ nm "t" ∧ c.1 ≠ nm "acc" ∧ c.1 ≠ nm "hi" ∧ c.1 ≠ nm "r4" := by revert c hc; decide
      rw [hoth8 c.1 hne.1 hne.2.1 hne.2.2.1 hne.2.2.2]; exact hpLk7 c hc
    refine stepCol (r := nm "r5") (ps := [(nm "p13", 1), (nm "p22", 1), (nm "p31", 1), (nm "p23", 0), (nm "p32", 0)])
      (Q' := Qfinal) hu8 (fun _ _ _ h => h) (by decide) (by simp) (by decide) hHi8 (fun pf hpf => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hpf
      rcases hpf with rfl | rfl | rfl | rfl | rfl
      · exact hpLk8 (nm "p13", 1, 3) (by decide)
      · exact hpLk8 (nm "p22", 2, 2) (by decide)
      · exact hpLk8 (nm "p31", 3, 1) (by decide)
      · exact hpLk8 (nm "p23", 2, 3) (by decide)
      · exact hpLk8 (nm "p32", 3, 2) (by decide)) fun R5 H5 hsum5 hle5 => ?_
    -- Col 6: r6
    intro u9 hu9 ⟨hm9, hg9, hHi9, hr5_9, hoth9⟩
    have hpLk9 : ∀ c ∈ uMulFullCalls, u9.locals.lookup c.1 = some (wv [(env c.1).1, (env c.1).2]) := by
      intro c hc; have hne : c.1 ≠ nm "t" ∧ c.1 ≠ nm "acc" ∧ c.1 ≠ nm "hi" ∧ c.1 ≠ nm "r5" := by revert c hc; decide
      rw [hoth9 c.1 hne.1 hne.2.1 hne.2.2.1 hne.2.2.2]; exact hpLk8 c hc
    refine stepCol (r := nm "r6") (ps := [(nm "p23", 1), (nm "p32", 1), (nm "p33", 0)])
      (Q' := Qfinal) hu9 (fun _ _ _ h => h) (by decide) (by simp) (by decide) hHi9 (fun pf hpf => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hpf
      rcases hpf with rfl | rfl | rfl
      · exact hpLk9 (nm "p23", 2, 3) (by decide)
      · exact hpLk9 (nm "p32", 3, 2) (by decide)
      · exact hpLk9 (nm "p33", 3, 3) (by decide)) fun R6 H6 hsum6 hle6 => ?_
    -- Tail: acc := hi; hi := 0; r7 := acc + p33.1; return [r0..r7]
    -- First compute all arithmetic facts from hsum1..hsum6!
    have hms0 := mul64_split a0 b0
    have hms1 := mul64_split a1 b0
    have hms2 := mul64_split a2 b0
    have hms3 := mul64_split a3 b0
    have hez : ∀ p : MlS, (p == nm "p00") = false → (p == nm "p10") = false →
        (p == nm "p20") = false → (p == nm "p30") = false → env p = (0, 0) := by
      intro p h0 h1 h2 h3; simp only [env, mulEnv1, h0, h1, h2, h3]; rfl
    have h01 := hez (nm "p01") (by decide) (by decide) (by decide) (by decide)
    have h02 := hez (nm "p02") (by decide) (by decide) (by decide) (by decide)
    have h03 := hez (nm "p03") (by decide) (by decide) (by decide) (by decide)
    have h11 := hez (nm "p11") (by decide) (by decide) (by decide) (by decide)
    have h12 := hez (nm "p12") (by decide) (by decide) (by decide) (by decide)
    have h13 := hez (nm "p13") (by decide) (by decide) (by decide) (by decide)
    have h21 := hez (nm "p21") (by decide) (by decide) (by decide) (by decide)
    have h22 := hez (nm "p22") (by decide) (by decide) (by decide) (by decide)
    have h23 := hez (nm "p23") (by decide) (by decide) (by decide) (by decide)
    have h31 := hez (nm "p31") (by decide) (by decide) (by decide) (by decide)
    have h32 := hez (nm "p32") (by decide) (by decide) (by decide) (by decide)
    have h33 := hez (nm "p33") (by decide) (by decide) (by decide) (by decide)
    have h0n' : (0 : BitVec 64).toNat = 0 := rfl
    have h10ne : (1 = 0) = False := by decide
    have hcs1 : colSum env [(nm "p01", 0), (nm "p10", 0)] = (env (nm "p10")).1.toNat := by
      simp only [colSum, h01, h10ne, ite_true, ite_false, h0n', Nat.zero_add, Nat.add_zero]
    have hcs2 : colSum env [(nm "p01", 1), (nm "p10", 1), (nm "p02", 0), (nm "p11", 0), (nm "p20", 0)] =
        (env (nm "p10")).2.toNat + (env (nm "p20")).1.toNat := by
      simp only [colSum, h01, h02, h11, h10ne, ite_true, ite_false, h0n', Nat.zero_add, Nat.add_zero]
    have hcs3 : colSum env [(nm "p02", 1), (nm "p11", 1), (nm "p20", 1), (nm "p03", 0), (nm "p12", 0), (nm "p21", 0), (nm "p30", 0)] =
        (env (nm "p20")).2.toNat + (env (nm "p30")).1.toNat := by
      simp only [colSum, h02, h11, h03, h12, h21, h10ne, ite_true, ite_false, h0n', Nat.zero_add, Nat.add_zero]
    have hcs4 : colSum env [(nm "p03", 1), (nm "p12", 1), (nm "p21", 1), (nm "p30", 1), (nm "p13", 0), (nm "p22", 0), (nm "p31", 0)] =
        (env (nm "p30")).2.toNat := by
      simp only [colSum, h03, h12, h21, h13, h22, h31, h10ne, ite_true, ite_false, h0n', Nat.zero_add, Nat.add_zero]
    have hcs5 : colSum env [(nm "p13", 1), (nm "p22", 1), (nm "p31", 1), (nm "p23", 0), (nm "p32", 0)] = 0 := by
      simp only [colSum, h13, h22, h31, h23, h32, h10ne, ite_true, ite_false, h0n', Nat.zero_add, Nat.add_zero]
    have hcs6 : colSum env [(nm "p23", 1), (nm "p32", 1), (nm "p33", 0)] = 0 := by
      simp only [colSum, h23, h32, h33, h10ne, ite_true, ite_false, h0n', Nat.zero_add, Nat.add_zero]
    rw [hcs1] at hsum1; rw [hcs2] at hsum2; rw [hcs3] at hsum3
    rw [hcs4] at hsum4; rw [hcs5] at hsum5; rw [hcs6] at hsum6
    have he0 : (env (nm "p00")).1.toNat + (env (nm "p00")).2.toNat * 2 ^ 64 = a0.toNat * b0.toNat := by
      have hp00 : env (nm "p00") = (BitVec.ofNat 64 (a0.toNat * b0.toNat), BitVec.ofNat 64 (a0.toNat * b0.toNat / 2 ^ 64)) := by
        simp only [env, mulEnv1]; rw [if_pos (by decide)]
      rw [hp00]; exact hms0
    have he1 : (env (nm "p10")).1.toNat + (env (nm "p10")).2.toNat * 2 ^ 64 = a1.toNat * b0.toNat := by
      have hp10 : env (nm "p10") = (BitVec.ofNat 64 (a1.toNat * b0.toNat), BitVec.ofNat 64 (a1.toNat * b0.toNat / 2 ^ 64)) := by
        simp only [env, mulEnv1]; rw [if_neg (by decide), if_pos (by decide)]
      rw [hp10]; exact hms1
    have he2 : (env (nm "p20")).1.toNat + (env (nm "p20")).2.toNat * 2 ^ 64 = a2.toNat * b0.toNat := by
      have hp20 : env (nm "p20") = (BitVec.ofNat 64 (a2.toNat * b0.toNat), BitVec.ofNat 64 (a2.toNat * b0.toNat / 2 ^ 64)) := by
        simp only [env, mulEnv1]; rw [if_neg (by decide), if_neg (by decide), if_pos (by decide)]
      rw [hp20]; exact hms2
    have he3 : (env (nm "p30")).1.toNat + (env (nm "p30")).2.toNat * 2 ^ 64 = a3.toNat * b0.toNat := by
      have hp30 : env (nm "p30") = (BitVec.ofNat 64 (a3.toNat * b0.toNat), BitVec.ofNat 64 (a3.toNat * b0.toNat / 2 ^ 64)) := by
        simp only [env, mulEnv1]; rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_pos (by decide)]
      rw [hp30]; exact hms3
    have htot : wn [(env (nm "p00")).1, R1, R2, R3] + R4.toNat * 2 ^ 256 + H4.toNat * 2 ^ 320 =
        wn [a0, a1, a2, a3] * b0.toNat := by
      simp only [wn_four, wn4]
      rw [show (2 ^ 256 : Nat) = (2 ^ 64) ^ 4 by rw [← Nat.pow_mul],
          show (2 ^ 320 : Nat) = (2 ^ 64) ^ 5 by rw [← Nat.pow_mul]]
      exact mul_full1_arith hsum1 hsum2 hsum3 hsum4 he0 he1 he2 he3
    have hH4n : H4.toNat = 0 := by
      have hlt_a : wn [a0, a1, a2, a3] < 2 ^ 256 := by
        simp only [wn_four, wn4]; have := a0.isLt; have := a1.isLt; have := a2.isLt; have := a3.isLt; omega
      have hlt_b : b0.toNat < 2 ^ 64 := b0.isLt
      have hmul_lt : wn [a0, a1, a2, a3] * b0.toNat < 2 ^ 320 := by
        calc wn [a0, a1, a2, a3] * b0.toNat < 2 ^ 256 * 2 ^ 64 := Nat.mul_lt_mul'' hlt_a hlt_b
        _ = 2 ^ 320 := by rw [← Nat.pow_add]
      by_contra hne
      have h1 : 1 ≤ H4.toNat := Nat.one_le_iff_ne_zero.mpr hne
      have h2 : 2 ^ 320 ≤ H4.toNat * 2 ^ 320 := Nat.le_mul_of_pos_left _ h1
      have h3 : H4.toNat * 2 ^ 320 ≤ wn [a0, a1, a2, a3] * b0.toNat := by rw [← htot]; exact Nat.le_add_left _ _
      exact absurd (Nat.le_trans h2 h3) (Nat.not_le_of_gt hmul_lt)
    have hH4_zero : H4 = 0 := BitVec.eq_of_toNat_eq (by simpa using hH4n)
    have hR5_zero : R5 = 0 := by
      rw [hH4_zero] at hsum5; simp only [h0n', Nat.add_zero] at hsum5
      exact BitVec.eq_of_toNat_eq (by omega)
    have hH5_zero : H5 = 0 := by
      rw [hH4_zero] at hsum5; simp only [h0n', Nat.add_zero] at hsum5
      exact BitVec.eq_of_toNat_eq (by omega)
    have hR6_zero : R6 = 0 := by
      rw [hH5_zero] at hsum6; simp only [h0n', Nat.add_zero] at hsum6
      exact BitVec.eq_of_toNat_eq (by omega)
    have hH6_zero : H6 = 0 := by
      rw [hH5_zero] at hsum6; simp only [h0n', Nat.add_zero] at hsum6
      exact BitVec.eq_of_toNat_eq (by omega)
    have htot2 : wn [(env (nm "p00")).1, R1, R2, R3] + R4.toNat * 2 ^ 256 =
        wn [a0, a1, a2, a3] * b0.toNat := by
      have h0 : H4.toNat * 2 ^ 320 = 0 := by rw [hH4n, Nat.zero_mul]
      exact (Nat.add_zero _).symm.trans (h0 ▸ htot)
    -- Step through the final 3 instructions + return
    refine hoareG_seq (R := fun res u => res = none ∧ u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "acc") = some (.val (.word 0)) ∧
        u.locals.lookup (nm "p33") = some (wv [0, 0]) ∧
        u.locals.lookup (nm "r0") = some (.val (.word (env (nm "p00")).1)) ∧
        u.locals.lookup (nm "r1") = some (.val (.word R1)) ∧
        u.locals.lookup (nm "r2") = some (.val (.word R2)) ∧
        u.locals.lookup (nm "r3") = some (.val (.word R3)) ∧
        u.locals.lookup (nm "r4") = some (.val (.word R4)) ∧
        u.locals.lookup (nm "r5") = some (.val (.word 0)) ∧
        u.locals.lookup (nm "r6") = some (.val (.word 0))) ?_
      (fun _ _ _ hres _ h => absurd h.1 hres) ?_
    · refine hoareG_assign fun u10 _ ⟨hm10, hg10, hHi10, hr6_10, hoth10⟩ v hv _ => ?_
      rw [hH6_zero] at hHi10; rw [hR6_zero] at hr6_10
      rw [ev_lw hHi10] at hv; cases hv
      have hp33_10 : u10.locals.lookup (nm "p33") = some (wv [0, 0]) := by
        rw [hoth10 _ (by decide) (by decide) (by decide) (by decide)]
        have hp33' := hpLk9 (nm "p33", 3, 3) (by decide)
        dsimp only at hp33'
        rw [h33] at hp33'; exact hp33'
      refine ⟨rfl, hm10.trans (hm9.trans (hm8.trans (hm7.trans (hm6.trans hs5_m)))),
        hg10.trans (hg9.trans (hg8.trans (hg7.trans (hg6.trans hs5_g)))),
        lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide)]; exact hp33_10,
        by rw [lk_set_ne _ _ (by decide), hoth10 _ (by decide) (by decide) (by decide) (by decide),
               hoth9 _ (by decide) (by decide) (by decide) (by decide),
               hoth8 _ (by decide) (by decide) (by decide) (by decide),
               hoth7 _ (by decide) (by decide) (by decide) (by decide),
               hoth6 _ (by decide) (by decide) (by decide) (by decide)]; exact hr0_5,
        by rw [lk_set_ne _ _ (by decide), hoth10 _ (by decide) (by decide) (by decide) (by decide),
               hoth9 _ (by decide) (by decide) (by decide) (by decide),
               hoth8 _ (by decide) (by decide) (by decide) (by decide),
               hoth7 _ (by decide) (by decide) (by decide) (by decide),
               hoth6 _ (by decide) (by decide) (by decide) (by decide)]; exact hr1_5,
        by rw [lk_set_ne _ _ (by decide), hoth10 _ (by decide) (by decide) (by decide) (by decide),
               hoth9 _ (by decide) (by decide) (by decide) (by decide),
               hoth8 _ (by decide) (by decide) (by decide) (by decide),
               hoth7 _ (by decide) (by decide) (by decide) (by decide)]; exact hr2_6,
        by rw [lk_set_ne _ _ (by decide), hoth10 _ (by decide) (by decide) (by decide) (by decide),
               hoth9 _ (by decide) (by decide) (by decide) (by decide),
               hoth8 _ (by decide) (by decide) (by decide) (by decide)]; exact hr3_7,
        by rw [lk_set_ne _ _ (by decide), hoth10 _ (by decide) (by decide) (by decide) (by decide),
               hoth9 _ (by decide) (by decide) (by decide) (by decide)]; exact hr4_8,
        by rw [hR5_zero] at hr5_9; rw [lk_set_ne _ _ (by decide), hoth10 _ (by decide) (by decide) (by decide) (by decide)]; exact hr5_9,
        by rw [lk_set_ne _ _ (by decide)]; exact hr6_10⟩
    refine hoareG_seq (R := fun res u => res = none ∧ u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "acc") = some (.val (.word 0)) ∧
        u.locals.lookup (nm "p33") = some (wv [0, 0]) ∧
        u.locals.lookup (nm "r0") = some (.val (.word (env (nm "p00")).1)) ∧
        u.locals.lookup (nm "r1") = some (.val (.word R1)) ∧
        u.locals.lookup (nm "r2") = some (.val (.word R2)) ∧
        u.locals.lookup (nm "r3") = some (.val (.word R3)) ∧
        u.locals.lookup (nm "r4") = some (.val (.word R4)) ∧
        u.locals.lookup (nm "r5") = some (.val (.word 0)) ∧
        u.locals.lookup (nm "r6") = some (.val (.word 0))) ?_
      (fun _ _ _ hres _ h => absurd h.1 hres) ?_
    · refine hoareG_assign fun u _ ⟨_, hm, hg, hAcc, hp33, hr0, hr1, hr2, hr3, hr4, hr5, hr6⟩ v hv _ => ?_
      rw [ev_cw] at hv; cases hv
      exact ⟨rfl, hm, hg,
        by rw [lk_set_ne _ _ (by decide)]; exact hAcc,
        by rw [lk_set_ne _ _ (by decide)]; exact hp33,
        by rw [lk_set_ne _ _ (by decide)]; exact hr0,
        by rw [lk_set_ne _ _ (by decide)]; exact hr1,
        by rw [lk_set_ne _ _ (by decide)]; exact hr2,
        by rw [lk_set_ne _ _ (by decide)]; exact hr3,
        by rw [lk_set_ne _ _ (by decide)]; exact hr4,
        by rw [lk_set_ne _ _ (by decide)]; exact hr5,
        by rw [lk_set_ne _ _ (by decide)]; exact hr6⟩
    refine hoareG_dec_mg (fun _ _ _ h => h) fun u _ ⟨_, hm, hg, hAcc, hp33, hr0, hr1, hr2, hr3, hr4, hr5, hr6⟩ v7 hv7 _ => ?_
    rw [ev_add2 (ev_lw hAcc) (ev_wv_word hp33 (i := 1) (by simp))] at hv7
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hv7; cases hv7
    refine hoareG_return fun w _ hw rv hrv => ?_
    subst hw
    have hr7 : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r7") = some (.val (.word 0)) := by
      simpa using lk_set_self u (nm "r7") (.val (.word (0 + 0)))
    have hr0' : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r0") = some (.val (.word (env (nm "p00")).1)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hr0
    have hr1' : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r1") = some (.val (.word R1)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hr1
    have hr2' : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r2") = some (.val (.word R2)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hr2
    have hr3' : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r3") = some (.val (.word R3)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hr3
    have hr4' : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r4") = some (.val (.word R4)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hr4
    have hr5' : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r5") = some (.val (.word 0)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hr5
    have hr6' : (setVarHOLFinite (nm "r7") (.val (.word (0 + 0))) u).locals.lookup (nm "r6") = some (.val (.word 0)) := by
      rw [lk_set_ne _ _ (by decide)]; exact hr6
    rw [ev_rstruct (evs_cons (ev_lw hr0') (evs_cons (ev_lw hr1') (evs_cons (ev_lw hr2')
      (evs_cons (ev_lw hr3') (evs_cons (ev_lw hr4') (evs_cons (ev_lw hr5')
      (evs_cons (ev_lw hr6') (evs_cons (ev_lw hr7) evs_nil))))))))] at hrv
    cases hrv
    exact ⟨hm, hg, (env (nm "p00")).1, R1, R2, R3, R4, rfl, htot2⟩
  have hres := hG s0 hs0 rfl (by rw [hr]; exact hg)
  rw [hr] at hres
  obtain ⟨hm, hgl, r0, r1, r2, r3, r4, hret, heq⟩ := hres
  exact ⟨hm, hgl, r0, r1, r2, r3, r4, Option.some.inj hret, heq⟩

end InitECandidate.Solver.Divm.BlobArith
