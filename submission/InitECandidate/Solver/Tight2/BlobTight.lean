import InitECandidate.Solver.Divm.BlobFast

/-!
# Tight bound for `taylor_exponential`, `calculate_blob_gas_price`, and `op_blobbasefee` (`Tight2/BlobTight.lean`)

Sharpens `Divm.BlobFast` from `2^41 + 9` iterations (`2.115 × 10^15` ticks) down to **`405` iterations**
(`389,610` ticks — a **5.4 billion×** drop on the loop and a **219,000×** drop on `op_blobbasefee`):

1. **Case 1 (`N ≥ 144 * D_BLOB`)**: exact small-divisor `u256_div` (`i ≤ 131`, `i * D_BLOB < 2^32`)
   gives `acc ≥ minAcc144 (i - 1)`, which overflows `2^256` at `i ≤ 131`.
2. **Case 2 (`N < 144 * D_BLOB`)**:
   - `i = 1..367`: exact `funSpec_u256_div_small` (`i * D_BLOB < 2^32`) keeps `acc ≤ maxAccAll i`,
     reaching `acc < 2^53` by `i = 367`.
   - `i = 368..382` (while `acc * N ≥ 2^64`): `funSpec_u256_div_m3_n2` proves that for `MM = 3, N' = 2`
     (`wn p < 2^96`, `2^32 ≤ d0 < 2^63`, `d1 = 0`), Knuth D's top quotient digit satisfies `q[1] ≤ u[2]`,
     so `wn q < wn p / 2^32 + 2^32`; after 15 steps `acc * N < 2^64`.
   - `i = 383..405` (once `acc * N < 2^64`): `funSpec_u256_div_u64_fast` (64-bit `udivmod` exact for
     `0 < B ≤ 2^63`) gives `acc' = (acc * N) / (i * D_BLOB)`, hitting `acc = 0` at `i ≤ 405`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Divm InitECandidate.Solver.Divm.DDV InitECandidate.Solver.Divm.VTop
open InitECandidate.Solver.Divm.BlobArith InitECandidate.Solver.Divm.BlobArith2 InitECandidate.Solver.Divm.BlobFast
open InitECandidate.Solver.MemSafe (funSpec_trap_with_abn)
open InitECandidate.Solver.MemSafe.Struct (pure_u256_is_zero isZeroF ev_wv_word)
open InitECandidate.Solver.Spec.Inv (rd Mem upd rd_upd store_word)
open InitECandidate.Solver.MemSafe.Helpers (digit u2dBody code_u256_to_digits dlBody code_digits_len
  dlAddr ev_dlAddr ddZero ddBody code_digits_divmod ddTail ixA)

variable {σ : Type}

private theorem ev_or2_inv {s : PanSemStateFiniteExact 64 σ} {a b : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.op .or [a, b]) = some v) :
    ∃ x y, ev s a = some (.val (.word x)) ∧ ev s b = some (.val (.word y)) ∧
      v = .val (.word (x ||| y)) := by
  obtain ⟨x, y, ha, hb, he⟩ := Spec.Inv.ev_op2_inv h
  refine ⟨x, y, ha, hb, ?_⟩
  rw [he] at h; change Option.map (fun word => ValueHOL.val (HolWordLab.word word)) (some (x ||| (y ||| 0#64))) = some v at h
  simp only [Option.map_some, Option.some.injEq, BitVec.or_zero] at h; exact h.symm

private theorem hoare_of_eq {X : Ctx 64} {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    (h : ∀ s, InCtx s X → P s → Hoare σ X (fun t => t = s) p Q) : Hoare σ X P p Q :=
  fun s hs hp hg => h s hs hp s hs rfl hg

/-! ## 1. `udivmod` exact for `0 < B ≤ 2^63` and `u256_div` 64-bit fast path -/

private theorem ud_body63 {X : Ctx 64} {A B : BitVec 64} (hB : B.toNat ≤ 2 ^ 63) :
    Hoare σ X (fun t => MemSafe.Rec.UdI A B t ∧ CondTrue t MemSafe.Rec.udmCond)
      MemSafe.Rec.udmLoop (fun r t => r = none ∧ MemSafe.Rec.UdI A B t) := by
  refine hoare_of_eq fun s hs ⟨⟨hA', hB', Q, R, I, hq, hr, hi, hI64, hN⟩, hc⟩ => ?_
  have hI0 : 0 < I.toNat := by
    have := MemSafe.Rec.signed_lt (x := BitVec.ofNat 64 0) (y := I) (by decide) (by omega)
      (MemSafe.Rec.cmp_true (ev_cw _ 0) (ev_lw hi) hc)
    simpa using this
  obtain ⟨j, hj⟩ : ∃ j, I.toNat = j + 1 := ⟨I.toNat - 1, by omega⟩
  have hIm : (I - BitVec.ofNat 64 1).toNat = j := by
    rw [BitVec.toNat_sub, BitVec.toNat_ofNat]; omega
  rw [hj] at hN
  have hRlt : R.toNat < 2 ^ 63 := by have := hN.1; omega
  unfold MemSafe.Rec.udmLoop
  refine hoare_seq (R := fun r t => r = none ∧ t = setVarHOLFinite (nm "i")
      (.val (.word (I - BitVec.ofNat 64 1))) s) ?_ (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s' _ hs' v hv _ => ?_
    subst hs'
    rw [ev_sub2 (ev_lw hi) (ev_cw _ 1)] at hv; cases hv
    exact ⟨rfl, rfl⟩
  refine hoare_pre (P := fun t => t = setVarHOLFinite (nm "i")
      (.val (.word (I - BitVec.ofNat 64 1))) s) ?_ (fun t _ h => h.2)
  set s1 := setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s with hs1
  have ha1 : s1.locals.lookup (nm "a") = some (.val (.word A)) := by
    rw [hs1, lk_set_ne _ _ (by decide)]; exact hA'
  have hb1 : s1.locals.lookup (nm "b") = some (.val (.word B)) := by
    rw [hs1, lk_set_ne _ _ (by decide)]; exact hB'
  have hq1 : s1.locals.lookup (nm "q") = some (.val (.word Q)) := by
    rw [hs1, lk_set_ne _ _ (by decide)]; exact hq
  have hr1 : s1.locals.lookup (nm "r") = some (.val (.word R)) := by
    rw [hs1, lk_set_ne _ _ (by decide)]; exact hr
  have hi1 : s1.locals.lookup (nm "i") = some (.val (.word (I - BitVec.ofNat 64 1))) := lk_set_self _ _ _
  have hj64 : j < 64 := by omega
  have hsh1 : ev s1 (.shift .lsl (lv (nm "r")) (cw 1)) = some (.val (.word (R <<< (1 : Nat)))) := by
    rw [ev_shift (ev_lw hr1) (ev_cw _ 1)]; simp [wordShiftHOL]
  have hsh2 : ev s1 (.shift .lsr (lv (nm "a")) (lv (nm "i"))) = some (.val (.word (A >>> j))) := by
    rw [ev_shift (ev_lw ha1) (ev_lw hi1), hIm]; simp only [wordShiftHOL]; rw [if_neg (by omega)]; rfl
  set R2 := (R <<< (1 : Nat)) ||| ((A >>> j) &&& BitVec.ofNat 64 1) with hR2
  have hr2n : R2.toNat = 2 * R.toNat + (A.toNat / 2 ^ j) % 2 := MemSafe.Rec.word_r2 R A hRlt
  refine hoare_seq (R := fun r t => r = none ∧ t = setVarHOLFinite (nm "r") (.val (.word R2)) s1) ?_
    (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s' _ hs' v hv _ => ?_
    subst hs'
    have hand : ev s1 (.op .and [.shift .lsr (lv (nm "a")) (lv (nm "i")), cw 1]) =
        some (.val (.word ((A >>> j) &&& BitVec.ofNat 64 1))) := ev_and2' hsh2 (ev_cw _ 1)
    have hor : ev s1 (.op .or [.shift .lsl (lv (nm "r")) (cw 1),
        .op .and [.shift .lsr (lv (nm "a")) (lv (nm "i")), cw 1]]) = some (.val (.word R2)) :=
      Spec.ev_or2 hsh1 hand
    rw [hor] at hv; cases hv
    exact ⟨rfl, rfl⟩
  refine hoare_pre (P := fun t => t = setVarHOLFinite (nm "r") (.val (.word R2)) s1) ?_ (fun t _ h => h.2)
  set s2 := setVarHOLFinite (nm "r") (.val (.word R2)) s1 with hs2
  have ha2 : s2.locals.lookup (nm "a") = some (.val (.word A)) := by
    rw [hs2, lk_set_ne _ _ (by decide)]; exact ha1
  have hb2 : s2.locals.lookup (nm "b") = some (.val (.word B)) := by
    rw [hs2, lk_set_ne _ _ (by decide)]; exact hb1
  have hq2 : s2.locals.lookup (nm "q") = some (.val (.word Q)) := by
    rw [hs2, lk_set_ne _ _ (by decide)]; exact hq1
  have hr2 : s2.locals.lookup (nm "r") = some (.val (.word R2)) := lk_set_self _ _ _
  have hi2 : s2.locals.lookup (nm "i") = some (.val (.word (I - BitVec.ofNat 64 1))) := by
    rw [hs2, lk_set_ne _ _ (by decide)]; exact hi1
  have hIj : (I - BitVec.ofNat 64 1).toNat ≤ 64 := by omega
  unfold MemSafe.Rec.udmIf
  refine hoare_ite ?_ ?_
  · refine hoare_of_eq fun s' _ ⟨hs', w, hw, hw0⟩ => ?_
    subst hs'
    have hge : B.toNat ≤ R2.toNat := by
      have := cmp_val_true hw hw0 (ev_lw hr2) (ev_lw hb2)
      simpa [wordCmpHOL, BitVec.lt_def] using this
    have hN' := MemSafe.Rec.udN_taken hN hr2n hge
    have hsub : (R2 - B).toNat = R2.toNat - B.toNat := by rw [BitVec.toNat_sub]; omega
    refine hoare_seq (R := fun r t => r = none ∧ t = setVarHOLFinite (nm "r")
        (.val (.word (R2 - B))) s2) ?_ (fun r t _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s' _ hs' v hv _ => ?_
      subst hs'; rw [ev_sub2 (ev_lw hr2) (ev_lw hb2)] at hv; cases hv; exact ⟨rfl, rfl⟩
    refine hoare_assign fun s' _ ⟨_, hs'⟩ v hv _ => ?_
    subst hs'
    have hsh3 : ev (setVarHOLFinite (nm "r") (.val (.word (R2 - B))) s2)
        (.shift .lsl (cw 1) (lv (nm "i"))) = some (.val (.word (BitVec.ofNat 64 1 <<< j))) := by
      rw [ev_shift (ev_cw _ 1) (ev_lw (x := nm "i") (w := I - BitVec.ofNat 64 1)
        (by rw [lk_set_ne _ _ (by decide)]; exact hi2)), hIm]
      simp only [wordShiftHOL]; rw [if_neg (by omega)]; rfl
    have hor3 := Spec.ev_or2 (a := lv (nm "q")) (ev_lw (x := nm "q") (w := Q)
      (s := setVarHOLFinite (nm "r") (.val (.word (R2 - B))) s2)
      (by rw [lk_set_ne _ _ (by decide)]; exact hq2)) hsh3
    rw [hor3] at hv; cases hv
    refine ⟨rfl, ?_, ?_, Q ||| (BitVec.ofNat 64 1 <<< j), R2 - B, I - BitVec.ofNat 64 1,
      lk_set_self _ _ _, ?_, ?_, hIj, ?_⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact ha2
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hb2
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hi2
    · rw [hIm, MemSafe.Rec.word_q Q hj64 hN.2.1, hsub]; exact hN'
  · refine hoare_skip fun s' _ ⟨hs', hc'⟩ => ?_
    subst hs'
    have hlt : R2.toNat < B.toNat := by
      have := cmp_val_false hc' (ev_lw hr2) (ev_lw hb2)
      simpa [wordCmpHOL, BitVec.lt_def] using this
    refine ⟨rfl, ha2, hb2, Q, R2, I - BitVec.ofNat 64 1, hq2, hr2, hi2, hIj, ?_⟩
    rw [hIm]; exact MemSafe.Rec.udN_skip hN hr2n hlt

private theorem ud_loop63 {X : Ctx 64} {A B : BitVec 64} (hB : B.toNat ≤ 2 ^ 63) :
    Hoare σ X (MemSafe.Rec.UdI A B) (.while MemSafe.Rec.udmCond MemSafe.Rec.udmLoop)
      (fun r t => r = none ∧ MemSafe.Rec.UdI A B t ∧
        ∃ Q R : BitVec 64, t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
          t.locals.lookup (nm "r") = some (.val (.word R)) ∧ Q.toNat * B.toNat + R.toNat = A.toNat) := by
  refine hoare_while (fun _ h => h) (hoare_post (ud_body63 hB)
    fun r t _ _ ⟨hr, hI⟩ => ⟨fun _ => hI, fun h => by subst hr; exact absurd h (by simp),
      fun h => by subst hr; exact absurd h (by simp),
      fun v h => by subst hr; exact absurd h (by simp)⟩) ?_
  intro t _ hI hc
  obtain ⟨h1, h2, Q, R, I, hq, hr, hi, hI64, hN⟩ := hI
  have hI0 : I.toNat = 0 := by
    have := MemSafe.Rec.signed_ge' (x := BitVec.ofNat 64 0) (y := I) (by decide) (by omega)
      (cmp_val_false hc (ev_cw _ 0) (ev_lw hi))
    simpa using this
  refine ⟨rfl, ⟨h1, h2, Q, R, I, hq, hr, hi, hI64, hN⟩, Q, R, hq, hr, ?_⟩
  rw [hI0] at hN; have := hN.2.2; simpa [Nat.mod_one] using this

/-- Exact quotient and remainder from `udivmod(A, B)` for ALL `0 < B ≤ 2^63`. -/
theorem funSpec_udivmod_u64 :
    FunSpec σ guestCtx (nm "udivmod") (fun vs _ r _ => ∀ v, r = .returned v → ∀ A B : BitVec 64,
      vs = [.val (.word A), .val (.word B)] → 0 < B.toNat → B.toNat ≤ 2 ^ 63 →
      ∃ Q R : BitVec 64, v = wv [Q, R] ∧ Q.toNat = A.toNat / B.toNat) := by
  refine funSpec_of_hoare (R := fun vs _ v _ => ∀ A B : BitVec 64,
      vs = [.val (.word A), .val (.word B)] → 0 < B.toNat → B.toNat ≤ 2 ^ 63 →
      ∃ Q R : BitVec 64, v = wv [Q, R] ∧ Q.toNat = A.toNat / B.toNat) ?_
  intro vs body callee rs hl s0 _ hloc
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two MemSafe.Rec.code_udivmod (by decide) hl
  obtain ⟨A, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨B, rfl⟩ := val_of_shapeEq_one hsB
  by_cases hN : 0 < B.toNat ∧ B.toNat ≤ 2 ^ 63
  swap
  · intro s _ _ _ v _ A' B' hvs h1 h2
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨-, rfl⟩ := hvs; exact absurd ⟨h1, h2⟩ hN
  obtain ⟨hB0, hB63⟩ := hN
  have hla : s0.locals.lookup (nm "a") = some (.val (.word A)) := by rw [hloc]; exact hlA
  have hlb : s0.locals.lookup (nm "b") = some (.val (.word B)) := by rw [hloc]; exact hlB
  have hpost : ∀ (Q R : BitVec 64), Q.toNat * B.toNat + R.toNat = A.toNat → R.toNat < B.toNat →
      ∀ A' B' : BitVec 64, [ValueHOL.val (.word A), ValueHOL.val (.word B)] = [.val (.word A'), .val (.word B')] →
        0 < B'.toNat → B'.toNat ≤ 2 ^ 63 →
        ∃ Q' R' : BitVec 64, wv [Q, R] = wv [Q', R'] ∧ Q'.toNat = A'.toNat / B'.toNat := by
    intro Q R hqr hlt A' B' hvs _ _
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    refine ⟨Q, R, rfl, ?_⟩
    rw [← hqr, Nat.mul_comm Q.toNat B.toNat, Nat.mul_add_div hB0, Nat.div_eq_of_lt hlt, Nat.add_zero]
  refine hoare_pre (P := fun s => s = s0) ?_ (fun s _ h => h)
  unfold MemSafe.Rec.udmBody
  refine hoare_seq (R := fun r t => r = none ∧ t = s0) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht, _⟩ => ⟨rfl, ht⟩)
    intro s' _ ⟨hs', w, hw, hw0⟩ _
    subst hs'; exfalso
    rw [ev_cmp (ev_lw hlb) (ev_cw _ 0)] at hw; cases hw
    by_cases hB : B = 0#64
    · subst hB; simp at hB0
    · simp [wordCmpHOL, hB] at hw0
  refine hoare_pre (P := fun t => t = s0) ?_ (fun _ _ h => h.2)
  refine hoare_seq (R := fun r t => (r = none → t = s0 ∧ B.toNat ≤ A.toNat) ∧
      ∀ v, r = some (.returned v) → ∀ A' B' : BitVec 64,
        [ValueHOL.val (.word A), ValueHOL.val (.word B)] = [.val (.word A'), .val (.word B')] →
        0 < B'.toNat → B'.toNat ≤ 2 ^ 63 →
        ∃ Q' R' : BitVec 64, v = wv [Q', R'] ∧ Q'.toNat = A'.toNat / B'.toNat) ?_
    (fun _ _ _ _ _ h => h.2) ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_return fun t _ ⟨ht, w, hw, hw0⟩ v hv => ⟨fun h => by simp at h, fun u hu => ?_⟩
      subst ht; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hu; subst hu
      rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_lw hla) evs_nil))] at hv; cases hv
      have hlt : A.toNat < B.toNat := by
        rw [ev_cmp (ev_lw hla) (ev_lw hlb)] at hw; cases hw
        simp only [wordCmpHOL] at hw0
        by_cases h : A < B
        · exact BitVec.lt_def.mp h
        · simp [h] at hw0
      exact hpost (BitVec.ofNat 64 0) A (by simp) hlt
    · refine hoare_skip fun t _ ⟨ht, hc⟩ => ⟨fun _ => ⟨ht, ?_⟩, fun _ hu => by simp at hu⟩
      subst ht; have := cmp_val_false hc (ev_lw hla) (ev_lw hlb); simpa [wordCmpHOL, BitVec.lt_def] using this
  refine hoare_pre (P := fun t => t = s0) ?_ (fun _ _ h => (h.1 rfl).1)
  refine hoare_dec_mg (fun _ _ _ h => h) fun s1 _ hs1 v hv _ => ?_
  subst s1; rw [ev_cw] at hv; cases hv
  refine hoare_dec_mg (fun _ _ _ h => h) fun s1 _ hs1 v hv _ => ?_
  subst s1; rw [ev_cw] at hv; cases hv
  refine hoare_dec_mg (fun _ _ _ h => h) fun s1 _ hs1 v hv _ => ?_
  subst s1; rw [ev_cw] at hv; cases hv
  refine hoare_seq (R := fun r t => r = none ∧ MemSafe.Rec.UdI A B t ∧
      ∃ Q R : BitVec 64, t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
        t.locals.lookup (nm "r") = some (.val (.word R)) ∧ Q.toNat * B.toNat + R.toNat = A.toNat) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_pre (ud_loop63 hB63) ?_
    intro t _ ht; subst ht
    refine ⟨?_, ?_, BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 64, ?_, ?_, ?_, by decide, ?_⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hla
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlb
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · exact lk_set_self _ _ _
    · simpa using MemSafe.Rec.udN_start hB0 A.isLt
  · refine hoare_return fun t _ ⟨_, hUd, Q, R, hq, hr, hN⟩ v hv u hu => ?_
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hu; subst hu
    rw [ev_rstruct (evs_cons (ev_lw hq) (evs_cons (ev_lw hr) evs_nil))] at hv; cases hv
    obtain ⟨_, _, Q', R', _, _, hr', _, _, hlt, _⟩ := hUd
    rw [hr] at hr'; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hr'; subst hr'
    exact hpost Q R hN hlt

/-- Exact 64-bit fast path of `u256_divmod([a0, 0, 0, 0], [d, 0, 0, 0])` for `0 < d ≤ 2^63`. -/
theorem funSpec_u256_divmod_u64_fast :
    FunSpec σ guestCtx (nm "u256_divmod") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ a0 d : BitVec 64,
        vs = [wv [a0, 0, 0, 0], wv [d, 0, 0, 0]] →
        0 < d.toNat → d.toNat ≤ 2 ^ 63 →
        ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
          v = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
          wn [q0, q1, q2, q3] = a0.toNat / d.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv a0 d hvs hdpos hd63
  subst hvs; subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, heqv, _, _, ha0, hb0⟩ := lookupCode_two code_u256_divmod (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl⟩ := heqv
  have ha : s0.locals.lookup (nm "a") = some (wv [a0, 0, 0, 0]) := by rw [hloc]; exact ha0
  have hb : s0.locals.lookup (nm "b") = some (wv [d, 0, 0, 0]) := by rw [hloc]; exact hb0
  let Post (r' : Option (PanSemResultExact 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
    ∀ v', r' = some (.returned v') →
      ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
        v' = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
        wn [q0, q1, q2, q3] = a0.toNat / d.toNat
  have hBody : udmBody =
      .seq (.ite (.cmp .equal (.op .or [.rfield 0 (lv (nm "b")), .rfield 1 (lv (nm "b")), .rfield 2 (lv (nm "b")), .rfield 3 (lv (nm "b"))]) (cw 0))
          (.return (.rstruct [cw 0, cw 0, cw 0, cw 0, cw 0, cw 0, cw 0, cw 0])) .skip)
        (.decCall (nm "lt") .one (nm "u256_lt") [lv (nm "a"), lv (nm "b")]
          (.seq (.ite (.cmp .equal (lv (nm "lt")) (cw 1))
              (.return (.rstruct [cw 0, cw 0, cw 0, cw 0, .rfield 0 (lv (nm "a")), .rfield 1 (lv (nm "a")), .rfield 2 (lv (nm "a")), .rfield 3 (lv (nm "a"))])) .skip)
            (.seq (.ite (.cmp .equal (.op .or [.rfield 1 (lv (nm "a")), .rfield 2 (lv (nm "a")), .rfield 3 (lv (nm "a")),
                    .rfield 1 (lv (nm "b")), .rfield 2 (lv (nm "b")), .rfield 3 (lv (nm "b"))]) (cw 0))
                (.decCall (nm "qr") (shK 2) (nm "udivmod") [.rfield 0 (lv (nm "a")), .rfield 0 (lv (nm "b"))]
                  (.return (.rstruct [.rfield 0 (lv (nm "qr")), cw 0, cw 0, cw 0, .rfield 1 (lv (nm "qr")), cw 0, cw 0, cw 0]))) .skip)
              (.dec (nm "u") .one (.op .add [.var .global (nm "u256_ws"), cw 424])
                (.seq (.call (some (none, none)) (nm "u256_to_digits") [lv (nm "u"), lv (nm "a")])
                  (.decCall (nm "r") (shK 4) (nm "digits_divmod") [lv (nm "u"), cw 8, lv (nm "b")]
                    (.decCall (nm "q") (shK 4) (nm "digits_to_u256") [.op .add [.var .global (nm "u256_ws"), cw 216]]
                      (.return (.rstruct [.rfield 0 (lv (nm "q")), .rfield 1 (lv (nm "q")), .rfield 2 (lv (nm "q")), .rfield 3 (lv (nm "q")),
                        .rfield 0 (lv (nm "r")), .rfield 1 (lv (nm "r")), .rfield 2 (lv (nm "r")), .rfield 3 (lv (nm "r"))]))))))))) := by
    unfold udmBody; conv => lhs; cbv
    conv => rhs; cbv
  have hfin : Hoare σ guestCtx (fun u => u = s0) udmBody Post := by
    rw [hBody]
    refine Spec.hoare_seq (R := fun r' u => r' = none ∧ u = s0) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite (fun u _ ⟨hu, hc⟩ _ => ?_) (hoare_skip fun u _ ⟨hu, _⟩ => ⟨rfl, hu⟩)
      subst hu; obtain ⟨w, hw, hw0⟩ := hc
      rw [ev_cmp (ev_or4_wv hb) (ev_cw _ 0)] at hw; cases hw
      simp only [BitVec.or_zero, wordCmpHOL, beq_iff_eq] at hw0
      split at hw0
      · rename_i heq; have hd0 : d = 0 := (or_eq_zero_iff.mp heq).1; subst hd0; simp at hdpos
      · exact absurd rfl hw0
    refine hoare_decCall_mg (R := fun vs' s' r' t' => ∀ v', r' = .returned v' →
        ∀ as bs, vs' = [wv as, wv bs] → as.length = 4 → bs.length = 4 →
          v' = .val (.word (if wn as < wn bs then 1 else 0)))
      (fun vs' body' callee' rs' hl' s' hs' hloc' r' hr' v' hv' as bs hvs' ha4 hb4 => by
        subst hv'
        obtain ⟨as', bs', _, _, heq, hret⟩ := funRet_u256_lt guestCtx_code vs' body' callee' rs' hl' s' hs' hloc' (by rw [hr']; trivial) v' hr'
        rw [hvs'] at heq; simp only [List.cons.injEq, and_true] at heq
        have eas := wv_inj heq.1; have ebs := wv_inj heq.2; subst eas; subst ebs; exact hret)
      (fun _ _ _ h => h)
      fun u _ ⟨_, hu⟩ avs havs callee vlt st hsp _ => ?_
    subst u
    rw [evs_cons (ev_lv_v ha) (evs_cons (ev_lv_v hb) evs_nil)] at havs; cases havs
    have hvlt := hsp vlt rfl [a0, 0, 0, 0] [d, 0, 0, 0] rfl rfl rfl; subst hvlt
    refine hoare_seq (R := fun r' u => (r' = none ∧
          u.locals.lookup (nm "a") = some (wv [a0, 0, 0, 0]) ∧
          u.locals.lookup (nm "b") = some (wv [d, 0, 0, 0])) ∨ (r' ≠ none ∧ Post r' u)) ?_
      (fun r' u _ hr' _ h => by rcases h with ⟨h0, _⟩ | ⟨_, hp⟩; exact absurd h0 hr'; exact hp) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_return fun u _ ⟨hu, hc⟩ rv hrv => Or.inr ⟨by simp, fun v' hv' => ?_⟩
        subst hu; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
        have hlt_lk : (setVarHOLFinite (nm "lt") (.val (.word (if wn [a0, 0, 0, 0] < wn [d, 0, 0, 0] then 1 else 0)))
            { st with locals := s0.locals }).locals.lookup (nm "lt") =
            some (.val (.word (if wn [a0, 0, 0, 0] < wn [d, 0, 0, 0] then 1 else 0))) := lk_set_self _ _ _
        obtain ⟨w, hw, hw0⟩ := hc
        rw [ev_cmp (ev_lv_v hlt_lk) (ev_cw _ 1)] at hw; cases hw
        have hlt : a0.toNat < d.toNat := by
          simp [wn_four, wn4, wordCmpHOL] at hw0; exact hw0
        have ha1 : (setVarHOLFinite (nm "lt") (.val (.word (if wn [a0, 0, 0, 0] < wn [d, 0, 0, 0] then 1 else 0)))
            { st with locals := s0.locals }).locals.lookup (nm "a") = some (wv [a0, 0, 0, 0]) := by
          rw [lk_set_ne _ _ (by decide)]; exact ha
        rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
          (evs_cons (ev_wv_word ha1 (i := 0) (by simp)) (evs_cons (ev_wv_word ha1 (i := 1) (by simp))
            (evs_cons (ev_wv_word ha1 (i := 2) (by simp)) (evs_cons (ev_wv_word ha1 (i := 3) (by simp)) evs_nil))))))))] at hrv
        cases hrv
        exact ⟨0, 0, 0, 0, a0, 0, 0, 0, rfl, by simp [wn_four, wn4, Nat.div_eq_of_lt hlt]⟩
      · refine hoare_skip fun u _ ⟨hu, _⟩ => Or.inl ⟨rfl, ?_, ?_⟩
        · rw [hu, lk_set_ne _ _ (by decide)]; exact ha
        · rw [hu, lk_set_ne _ _ (by decide)]; exact hb
    -- `if or6 == 0` is TRUE since `a1=a2=a3=b1=b2=b3=0`!
    refine hoare_seq (R := fun r' u => r' ≠ none ∧ Post r' u) ?_ (fun _ _ _ _ _ h => h.2)
      (fun u _ h => absurd rfl h.1)
    refine hoare_ite ?_ ?_
    · refine hoare_decCall_mg funSpec_udivmod_u64 (fun _ _ _ h => h) fun u _ ⟨hu, _⟩ avs havs callee vqr st1 hsp1 _ => ?_
      obtain ⟨_, ha1, hb1⟩ := hu.resolve_right (fun h => absurd rfl h.1)
      rw [evs_cons (ev_wv_word ha1 (i := 0) (by simp)) (evs_cons (ev_wv_word hb1 (i := 0) (by simp)) evs_nil)] at havs; cases havs
      obtain ⟨Q, R, rfl, hQ⟩ := hsp1 vqr rfl a0 d rfl hdpos hd63
      refine hoare_return fun w _ hw rv hrv => ⟨by simp, fun v' hv' => ?_⟩
      subst hw; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
      have hqr : (setVarHOLFinite (nm "qr") (wv [Q, R]) { st1 with locals := u.locals }).locals.lookup (nm "qr") =
          some (wv [Q, R]) := lk_set_self _ _ _
      rw [ev_rstruct (evs_cons (ev_wv_word hqr (i := 0) (by simp)) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
        (evs_cons (ev_cw _ 0) (evs_cons (ev_wv_word hqr (i := 1) (by simp)) (evs_cons (ev_cw _ 0)
          (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil))))))))] at hrv
      cases hrv
      exact ⟨Q, 0, 0, 0, R, 0, 0, 0, rfl, by simp [wn_four, wn4, hQ]⟩
    · refine hoare_skip fun u _ ⟨hu, hc⟩ => ?_
      exfalso
      obtain ⟨_, ha1, hb1⟩ := hu.resolve_right (fun h => absurd rfl h.1)
      have hf := cmp_val_false hc (ev_or6_wv ha1 hb1) (ev_cw _ 0)
      simp [wordCmpHOL] at hf
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

theorem funSpec_u256_div_u64_fast :
    FunSpec σ guestCtx (nm "u256_div") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ a0 d : BitVec 64,
        vs = [wv [a0, 0, 0, 0], wv [d, 0, 0, 0]] →
        0 < d.toNat → d.toNat ≤ 2 ^ 63 →
        ∃ q0 q1 q2 q3 : BitVec 64, v = wv [q0, q1, q2, q3] ∧
          wn [q0, q1, q2, q3] = a0.toNat / d.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv a0 d hvs hdpos hd63
  subst hvs; subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, heqv, _, _, ha0, hb0⟩ := lookupCode_two code_u256_div (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl⟩ := heqv
  have hBody : udivBody = .decCall (nm "qr") (shK 8) (nm "u256_divmod") [lv (nm "a"), lv (nm "b")]
      (.return (.rstruct [.rfield 0 (lv (nm "qr")), .rfield 1 (lv (nm "qr")), .rfield 2 (lv (nm "qr")), .rfield 3 (lv (nm "qr"))])) := by
    unfold udivBody; conv => lhs; cbv
    conv => rhs; cbv
  have hfin : Hoare σ guestCtx (fun u => u = s0) udivBody (fun r' _ => ∀ v', r' = some (.returned v') →
      ∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3] ∧
        wn [q0, q1, q2, q3] = a0.toNat / d.toNat) := by
    rw [hBody]
    refine hoare_decCall_mg funSpec_u256_divmod_u64_fast (fun _ _ _ h => h) fun u _ hu avs havs callee vqr st hsp _ => ?_
    subst u
    rw [evs_cons (ev_lv_v (by rw [hloc]; exact ha0)) (evs_cons (ev_lv_v (by rw [hloc]; exact hb0)) evs_nil)] at havs; cases havs
    obtain ⟨q0, q1, q2, q3, r0, r1, r2, r3, rfl, heq⟩ := hsp vqr rfl a0 d rfl hdpos hd63
    refine hoare_return fun w _ hw rv hrv => fun v' hv' => ?_
    subst hw
    have hqr : (setVarHOLFinite (nm "qr") (wv [q0, q1, q2, q3, r0, r1, r2, r3]) { st with locals := s0.locals }).locals.lookup (nm "qr") =
        some (wv [q0, q1, q2, q3, r0, r1, r2, r3]) := lk_set_self _ _ _
    rw [ev_rstruct (evs_cons (ev_wv_word hqr (i := 0) (by simp)) (evs_cons (ev_wv_word hqr (i := 1) (by simp))
      (evs_cons (ev_wv_word hqr (i := 2) (by simp)) (evs_cons (ev_wv_word hqr (i := 3) (by simp)) evs_nil))))] at hrv
    cases hrv
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
    exact ⟨q0, q1, q2, q3, rfl, heq⟩
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-! ## 2. Exact `div64by32` spec (`Q = (HI * 2^32 + LO) / D` when `HI < D < 2^32`, `LO < 2^32`) -/

private def D64N (HI LO D Q R i : Nat) : Prop :=
  R < D ∧ Q % 2 ^ i = 0 ∧ Q * D + R * 2 ^ i = (HI * 2 ^ 32 + LO) - (HI * 2 ^ 32 + LO) % 2 ^ i

private theorem d64N_start {HI LO D : Nat} (hHD : HI < D) (hLO : LO < 2 ^ 32) :
    D64N HI LO D 0 HI 32 := by
  refine ⟨hHD, by simp, ?_⟩
  have hmod : (HI * 2 ^ 32 + LO) % 2 ^ 32 = LO := by
    rw [Nat.mul_comm, Nat.mul_add_mod, Nat.mod_eq_of_lt hLO]
  rw [hmod]; omega

private theorem d64N_step {HI LO D Q R j : Nat} (h : D64N HI LO D Q R (j + 1)) (hLO : LO < 2 ^ 32) (hj : j < 32) :
    let R2 := 2 * R + (LO / 2 ^ j) % 2
    Q * D + R2 * 2 ^ j = (HI * 2 ^ 32 + LO) - (HI * 2 ^ 32 + LO) % 2 ^ j := by
  intro R2
  obtain ⟨_, _, heq⟩ := h
  have hbit : ((HI * 2 ^ 32 + LO) / 2 ^ j) % 2 = (LO / 2 ^ j) % 2 := by
    have hdvd : 2 ^ (j + 1) ∣ 2 ^ 32 := Nat.pow_dvd_pow 2 (by omega)
    have hpow : 2 ^ 32 = 2 ^ j * (2 * 2 ^ (31 - j)) := by
      rw [← Nat.mul_assoc, ← Nat.pow_succ, ← Nat.pow_add]; congr 1; omega
    have hdiv : (HI * 2 ^ 32 + LO) / 2 ^ j = HI * (2 * 2 ^ (31 - j)) + LO / 2 ^ j := by
      rw [hpow, show HI * (2 ^ j * (2 * 2 ^ (31 - j))) = (HI * (2 * 2 ^ (31 - j))) * 2 ^ j by ring]
      rw [Nat.mul_comm _ (2 ^ j), Nat.mul_add_div (Nat.pos_of_ne_zero (by positivity))]
    rw [hdiv, show HI * (2 * 2 ^ (31 - j)) = 2 * (HI * 2 ^ (31 - j)) by ring, Nat.mul_add_mod]
  have hmod : (HI * 2 ^ 32 + LO) % 2 ^ (j + 1) =
      ((HI * 2 ^ 32 + LO) / 2 ^ j) % 2 * 2 ^ j + (HI * 2 ^ 32 + LO) % 2 ^ j := by
    have h1 := Nat.div_add_mod (HI * 2 ^ 32 + LO) (2 ^ j)
    have h2 := Nat.div_add_mod ((HI * 2 ^ 32 + LO) / 2 ^ j) 2
    have h3 : (HI * 2 ^ 32 + LO) / 2 ^ (j + 1) = ((HI * 2 ^ 32 + LO) / 2 ^ j) / 2 := by
      rw [Nat.div_div_eq_div_mul, ← Nat.pow_succ]
    have h4 := Nat.div_add_mod (HI * 2 ^ 32 + LO) (2 ^ (j + 1))
    rw [h3] at h4
    have hpow2 : 2 ^ (j + 1) = 2 ^ j * 2 := Nat.pow_succ 2 j
    rw [hpow2] at h4 ⊢
    have h1' : 2 ^ j * (2 * ((HI * 2 ^ 32 + LO) / 2 ^ j / 2) + (HI * 2 ^ 32 + LO) / 2 ^ j % 2) +
        (HI * 2 ^ 32 + LO) % 2 ^ j = HI * 2 ^ 32 + LO := by rw [h2]; exact h1
    have hmul' : 2 ^ j * (2 * ((HI * 2 ^ 32 + LO) / 2 ^ j / 2) + (HI * 2 ^ 32 + LO) / 2 ^ j % 2) =
        2 ^ j * 2 * ((HI * 2 ^ 32 + LO) / 2 ^ j / 2) + (HI * 2 ^ 32 + LO) / 2 ^ j % 2 * 2 ^ j := by ring
    omega
  have hle1 : (HI * 2 ^ 32 + LO) % 2 ^ (j + 1) ≤ HI * 2 ^ 32 + LO := Nat.mod_le _ _
  have hle2 : (HI * 2 ^ 32 + LO) % 2 ^ j ≤ HI * 2 ^ 32 + LO := Nat.mod_le _ _
  have hp : 2 ^ (j + 1) = 2 ^ j * 2 := Nat.pow_succ 2 j
  rw [hmod] at heq
  rw [hp] at heq
  dsimp only [R2]
  rw [← hbit]
  have hmul : (2 * R + (HI * 2 ^ 32 + LO) / 2 ^ j % 2) * 2 ^ j =
      R * (2 ^ j * 2) + (HI * 2 ^ 32 + LO) / 2 ^ j % 2 * 2 ^ j := by ring
  omega

private def D64I (HI LO D : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "lo") = some (.val (.word LO)) ∧
  t.locals.lookup (nm "d") = some (.val (.word D)) ∧
  ∃ Q R I : BitVec 64,
    t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
    t.locals.lookup (nm "r") = some (.val (.word R)) ∧
    t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    Q.toNat < 2 ^ 32 ∧ I.toNat ≤ 32 ∧ D64N HI.toNat LO.toNat D.toNat Q.toNat R.toNat I.toNat

theorem funSpec_div64by32_exact :
    FunSpec σ guestCtx (nm "div64by32") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ HI LO D : BitVec 64, vs = [.val (.word HI), .val (.word LO), .val (.word D)] →
        HI.toNat < D.toNat → D.toNat < 2 ^ 32 → LO.toNat < 2 ^ 32 →
        ∃ Q R : BitVec 64, v = wv [Q, R] ∧ Q.toNat < 2 ^ 32 ∧
          Q.toNat = (HI.toNat * 2 ^ 32 + LO.toNat) / D.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv HI LO D hvs hHD hD32 hLO32
  subst hvs; subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, _, heqv, _, _, _, hhi0, hlo0, hd0⟩ :=
    Spec.lookupCode_three code_d64 (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl, rfl⟩ := heqv
  have hhi : s0.locals.lookup (nm "hi") = some (.val (.word HI)) := by rw [hloc]; exact hhi0
  have hlo : s0.locals.lookup (nm "lo") = some (.val (.word LO)) := by rw [hloc]; exact hlo0
  have hd : s0.locals.lookup (nm "d") = some (.val (.word D)) := by rw [hloc]; exact hd0
  have hlb : Hoare σ guestCtx (fun s => D64I HI LO D s ∧ CondTrue s d64C) d64LB
      (fun r' t => r' = none ∧ D64I HI LO D t) := by
    refine hoare_of_eq fun s _ ⟨⟨hlo', hd', Q, R, I, hq, hr', hi, hQ32, hI32, hN⟩, hc⟩ => ?_
    have hI0 : 0 < I.toNat := by
      obtain ⟨w, hw, hne⟩ := nonzero_less_zero (σ := σ) (width := 64) (nm "i") s hc
      rw [hi] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw; subst hw
      rcases Nat.eq_zero_or_pos I.toNat with h0 | h0
      · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
      · exact h0
    obtain ⟨j, hj⟩ : ∃ j, I.toNat = j + 1 := ⟨I.toNat - 1, by omega⟩
    have hIm : (I - BitVec.ofNat 64 1).toNat = j := by
      rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
    rw [hj] at hN
    have hRlt : R.toNat < 2 ^ 63 := by have := hN.1; omega
    rw [eLB]
    refine hoare_seq (R := fun r' t => r' = none ∧ t = setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun s' _ hs' v' hv' _ => ?_
      subst hs'; rw [ev_sub2 (ev_var_v hi) (ev_cw _ 1)] at hv'; cases hv'; exact ⟨rfl, rfl⟩
    set s1 := setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s
    have hlo1 : s1.locals.lookup (nm "lo") = some (.val (.word LO)) := by rw [lk_set_ne _ _ (by decide)]; exact hlo'
    have hd1 : s1.locals.lookup (nm "d") = some (.val (.word D)) := by rw [lk_set_ne _ _ (by decide)]; exact hd'
    have hq1 : s1.locals.lookup (nm "q") = some (.val (.word Q)) := by rw [lk_set_ne _ _ (by decide)]; exact hq
    have hr1 : s1.locals.lookup (nm "r") = some (.val (.word R)) := by rw [lk_set_ne _ _ (by decide)]; exact hr'
    have hi1 : s1.locals.lookup (nm "i") = some (.val (.word (I - BitVec.ofNat 64 1))) := lk_set_self _ _ _
    set R2 := (R <<< (1 : Nat)) ||| ((LO >>> j) &&& BitVec.ofNat 64 1)
    have hr2n : R2.toNat = 2 * R.toNat + (LO.toNat / 2 ^ j) % 2 := MemSafe.Rec.word_r2 R LO hRlt
    refine hoare_seq (R := fun r' t => r' = none ∧ t = setVarHOLFinite (nm "r") (.val (.word R2)) s1) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun s' _ ⟨_, hs'⟩ v' hv' _ => ?_
      subst hs'
      have hsh1 : ev s1 (.shift .lsl (.var .local (nm "r")) (cw 1)) = some (.val (.word (R <<< (1 : Nat)))) := by
        rw [ev_shift (ev_var_v hr1) (ev_cw _ 1)]; simp [wordShiftHOL]
      have hsh2 : ev s1 (.shift .lsr (.var .local (nm "lo")) (.var .local (nm "i"))) = some (.val (.word (LO >>> j))) := by
        rw [ev_shift (ev_var_v hlo1) (ev_var_v hi1), hIm]; simp only [wordShiftHOL]; rw [if_neg (by omega)]; rfl
      have hand := ev_and2' hsh2 (ev_cw _ 1)
      have hor := Spec.ev_or2 hsh1 hand
      change ev s1 (.op .or [.shift .lsl (.var .local (nm "r")) (cw 1),
          .op .and [.shift .lsr (.var .local (nm "lo")) (.var .local (nm "i")), cw 1]]) = some v' at hv'
      rw [hor] at hv'; cases hv'; exact ⟨rfl, rfl⟩
    set s2 := setVarHOLFinite (nm "r") (.val (.word R2)) s1
    have hlo2 : s2.locals.lookup (nm "lo") = some (.val (.word LO)) := by rw [lk_set_ne _ _ (by decide)]; exact hlo1
    have hd2 : s2.locals.lookup (nm "d") = some (.val (.word D)) := by rw [lk_set_ne _ _ (by decide)]; exact hd1
    have hq2 : s2.locals.lookup (nm "q") = some (.val (.word Q)) := by rw [lk_set_ne _ _ (by decide)]; exact hq1
    have hr2 : s2.locals.lookup (nm "r") = some (.val (.word R2)) := lk_set_self _ _ _
    have hi2 : s2.locals.lookup (nm "i") = some (.val (.word (I - BitVec.ofNat 64 1))) := by rw [lk_set_ne _ _ (by decide)]; exact hi1
    have hstep := d64N_step hN hLO32 (by omega)
    rw [eTail]
    refine hoare_ite ?_ ?_
    · refine hoare_of_eq fun s' _ ⟨⟨_, hs'⟩, w, hw, hw0⟩ => ?_
      subst hs'
      have hge : D.toNat ≤ R2.toNat := by
        have := cmp_val_true hw hw0 (ev_var_v hr2) (ev_var_v hd2)
        simpa [wordCmpHOL, BitVec.lt_def] using this
      have hsub : (R2 - D).toNat = R2.toNat - D.toNat := BitVec.toNat_sub_of_le (BitVec.le_def.mpr hge)
      refine hoare_seq (R := fun r' t => r' = none ∧ t = setVarHOLFinite (nm "r") (.val (.word (R2 - D))) s2) ?_
        (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_assign fun s' _ hs' v' hv' _ => ?_
        subst hs'
        change ev s2 (.op .sub [.var .local (nm "r"), .var .local (nm "d")]) = some v' at hv'
        rw [ev_sub2 (ev_var_v hr2) (ev_var_v hd2)] at hv'; cases hv'; exact ⟨rfl, rfl⟩
      refine hoare_assign fun s' _ ⟨_, hs'⟩ v' hv' _ => ?_
      subst hs'
      set s3 := setVarHOLFinite (nm "r") (.val (.word (R2 - D))) s2
      have hsh3 : ev s3 (.shift .lsl (cw 1) (.var .local (nm "i"))) = some (.val (.word (BitVec.ofNat 64 1 <<< j))) := by
        rw [ev_shift (ev_cw _ 1) (ev_var_v (by rw [lk_set_ne _ _ (by decide)]; exact hi2)), hIm]
        simp only [wordShiftHOL]; rw [if_neg (by omega)]; rfl
      have hor3 := Spec.ev_or2 (ev_var_v (x := nm "q") (by rw [lk_set_ne _ _ (by decide)]; exact hq2)) hsh3
      rw [hor3] at hv'; cases hv'
      have hQ' := MemSafe.Rec.word_q Q (by omega) hN.2.1
      have hQ'32 : (Q ||| (BitVec.ofNat 64 1 <<< j)).toNat < 2 ^ 32 := by
        have := or_shift_lt (Q := Q) (I := I - BitVec.ofNat 64 1) hQ32 (by omega)
        rwa [hIm] at this
      refine ⟨rfl, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlo2,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hd2,
        Q ||| (BitVec.ofNat 64 1 <<< j), R2 - D, I - BitVec.ofNat 64 1,
        lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hi2,
        hQ'32, by omega, ?_⟩
      rw [hIm, hQ', hsub]
      refine ⟨by have := hN.1; omega, ?_, ?_⟩
      · have hdvd : 2 ^ j ∣ Q.toNat := Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) (Nat.dvd_of_mod_eq_zero hN.2.1)
        obtain ⟨c, hc⟩ := hdvd; rw [hc, show 2 ^ j * c + 2 ^ j = (c + 1) * 2 ^ j by ring, Nat.mul_mod_left]
      · have h1 : (Q.toNat + 2 ^ j) * D.toNat + (R2.toNat - D.toNat) * 2 ^ j = Q.toNat * D.toNat + R2.toNat * 2 ^ j := by
          have : D.toNat * 2 ^ j ≤ R2.toNat * 2 ^ j := Nat.mul_le_mul_right _ hge
          rw [Nat.sub_mul]
          have hq_mul : (Q.toNat + 2 ^ j) * D.toNat = Q.toNat * D.toNat + D.toNat * 2 ^ j := by ring
          omega
        rw [h1, hr2n]; exact hstep
    · refine hoare_skip fun s' _ ⟨⟨_, hs'⟩, hc'⟩ => ?_
      subst hs'
      have hlt : R2.toNat < D.toNat := by
        have := cmp_val_false hc' (ev_var_v hr2) (ev_var_v hd2)
        simpa [wordCmpHOL, BitVec.lt_def] using this
      refine ⟨rfl, hlo2, hd2, Q, R2, I - BitVec.ofNat 64 1, hq2, hr2, hi2, hQ32, by omega, ?_⟩
      rw [hIm]
      refine ⟨hlt, ?_, ?_⟩
      · exact Nat.mod_eq_zero_of_dvd (Nat.dvd_trans (Nat.pow_dvd_pow 2 (by omega)) (Nat.dvd_of_mod_eq_zero hN.2.1))
      · rw [hr2n]; exact hstep
  have hfin : Hoare σ guestCtx (fun u => u = s0) d64Body (fun r' _ => ∀ v', r' = some (.returned v') →
      ∃ Q R : BitVec 64, v' = wv [Q, R] ∧ Q.toNat < 2 ^ 32 ∧
        Q.toNat = (HI.toNat * 2 ^ 32 + LO.toNat) / D.toNat) := by
    rw [eBody]
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vq hvq _ => ?_
    subst hu; rw [ev_cw] at hvq; cases hvq
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vr hvr _ => ?_
    subst hu; rw [ev_var_v (by rw [lk_set_ne _ _ (by decide)]; exact hhi)] at hvr; cases hvr
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vi hvi _ => ?_
    subst hu; rw [ev_cw] at hvi; cases hvi
    refine hoare_seq (R := fun r' t => r' = none ∧ ∃ Q R : BitVec 64,
        t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
        t.locals.lookup (nm "r") = some (.val (.word R)) ∧
        Q.toNat < 2 ^ 32 ∧ R.toNat < D.toNat ∧ Q.toNat * D.toNat + R.toNat = HI.toNat * 2 ^ 32 + LO.toNat) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := D64I HI LO D) ?_ fun u _ hu => by
        subst hu
        refine ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlo,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hd,
          0, HI, 32,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
          by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
          lk_set_self _ _ _, by decide, by decide, d64N_start hHD hLO32⟩
      refine hoare_while (fun _ h => h) (hoare_post hlb fun r' t _ _ ⟨hr', hI⟩ =>
        ⟨fun _ => hI, fun h => (by subst hr'; cases h), fun h => (by subst hr'; cases h), fun _ h => (by subst hr'; cases h)⟩) ?_
      intro t _ ⟨_, _, Q, R, I, hq, hr', hi, hQ32, hI32, hN⟩ hc
      have hI0 : I.toNat = 0 := by
        have := MemSafe.Rec.signed_ge' (x := BitVec.ofNat 64 0) (y := I) (by decide) (by omega)
          (cmp_val_false hc (ev_cw _ 0) (ev_var_v hi))
        simpa using this
      rw [hI0] at hN
      refine ⟨rfl, Q, R, hq, hr', hQ32, hN.1, ?_⟩
      have := hN.2.2; simpa [Nat.mod_one] using this
    · refine hoare_return fun t _ ⟨_, Q, R, hq, hr', hQ32, hRD, hqr⟩ rv hrv v' hv' => ?_
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
      rw [ev_rstruct (evs_cons (ev_var_v hq) (evs_cons (ev_var_v hr') evs_nil))] at hrv; cases hrv
      refine ⟨Q, R, rfl, hQ32, ?_⟩
      have hDpos : 0 < D.toNat := by omega
      rw [← hqr, Nat.mul_comm Q.toNat D.toNat, Nat.mul_add_div hDpos, Nat.div_eq_of_lt hRD, Nat.add_zero]
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-! ## 3. Knuth D top-digit bound for `MM = 3, N = 2`: `q[1] ≤ u[2]` (`wn q < wn a / 2^32 + 2^32`) -/

private theorem shift_pair_le {u2 u1 s : Nat} (hu2 : u2 < 2 ^ 32) (hu1 : u1 < 2 ^ 32) (hs : s < 32) :
    (u2 / 2 ^ (32 - s)) * 2 ^ 32 + (((u2 * 2 ^ s) ||| (u1 / 2 ^ (32 - s))) % 2 ^ 32) < (u2 + 1) * 2 ^ s := by
  have hlo_lt : u1 / 2 ^ (32 - s) < 2 ^ s := by
    rw [Nat.div_lt_iff_lt_mul (Nat.pos_of_ne_zero (by positivity))]
    calc u1 < 2 ^ 32 := hu1
      _ = 2 ^ s * 2 ^ (32 - s) := by rw [← Nat.pow_add]; congr 1; omega
  have hor : (u2 * 2 ^ s) ||| (u1 / 2 ^ (32 - s)) = u2 * 2 ^ s + u1 / 2 ^ (32 - s) := by
    rw [Nat.mul_comm u2 (2 ^ s)]
    exact (Nat.two_pow_add_eq_or_of_lt hlo_lt u2).symm
  rw [hor]
  have hq : u2 = (u2 / 2 ^ (32 - s)) * 2 ^ (32 - s) + u2 % 2 ^ (32 - s) := by
    have := Nat.div_add_mod u2 (2 ^ (32 - s)); linarith
  have hrm : (u2 % 2 ^ (32 - s)) * 2 ^ s + u1 / 2 ^ (32 - s) < 2 ^ 32 := by
    have hr1 : u2 % 2 ^ (32 - s) + 1 ≤ 2 ^ (32 - s) := Nat.mod_lt _ (Nat.pos_of_ne_zero (by positivity))
    have hmul : (u2 % 2 ^ (32 - s) + 1) * 2 ^ s ≤ 2 ^ (32 - s) * 2 ^ s := Nat.mul_le_mul_right _ hr1
    have hpow : 2 ^ (32 - s) * 2 ^ s = 2 ^ 32 := by rw [← Nat.pow_add]; congr 1; omega
    rw [Nat.add_mul, Nat.one_mul, hpow] at hmul
    omega
  have hmul_eq : u2 * 2 ^ s + u1 / 2 ^ (32 - s) =
      (u2 / 2 ^ (32 - s)) * 2 ^ 32 + ((u2 % 2 ^ (32 - s)) * 2 ^ s + u1 / 2 ^ (32 - s)) := by
    have hpow : 2 ^ (32 - s) * 2 ^ s = 2 ^ 32 := by rw [← Nat.pow_add]; congr 1; omega
    calc u2 * 2 ^ s + u1 / 2 ^ (32 - s)
        = ((u2 / 2 ^ (32 - s)) * 2 ^ (32 - s) + u2 % 2 ^ (32 - s)) * 2 ^ s + u1 / 2 ^ (32 - s) := by rw [← hq]
      _ = (u2 / 2 ^ (32 - s)) * (2 ^ (32 - s) * 2 ^ s) + ((u2 % 2 ^ (32 - s)) * 2 ^ s + u1 / 2 ^ (32 - s)) := by ring
      _ = _ := by rw [hpow]
  have hmod : (u2 * 2 ^ s + u1 / 2 ^ (32 - s)) % 2 ^ 32 = (u2 % 2 ^ (32 - s)) * 2 ^ s + u1 / 2 ^ (32 - s) := by
    rw [hmul_eq, Nat.mul_comm _ (2 ^ 32), Nat.mul_add_mod, Nat.mod_eq_of_lt hrm]
  rw [hmod, ← hmul_eq]
  rw [Nat.add_mul, Nat.one_mul]; omega

/-- `DB.AG` never increases `qhat` (`Q' ≤ Q`), while preserving memory, globals, and other locals. -/
private theorem ag_qhat_mono (s0 : PanSemStateFiniteExact 64 σ) (Q0 : BitVec 64)
    (hJ : JQ s0) (hQ0 : s0.locals.lookup (nm "qhat") = some (.val (.word Q0))) :
    Hoare σ guestCtx (fun t => t = s0) DB.AG (fun r t => r = none ∧
      ∃ Q : BitVec 64, t.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat ≤ Q0.toNat) := by
  let InvA (u : PanSemStateFiniteExact 64 σ) : Prop :=
    JQ u ∧ ∃ Q : BitVec 64, u.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat ≤ Q0.toNat
  have hstep : Hoare σ guestCtx (fun u => InvA u ∧ CondTrue u agC) agB (fun r t => r = none ∧ InvA t) := by
    refine hoare_of_eq fun u _ ⟨⟨hJu, Q, hQu, hQle⟩, hc⟩ => ?_
    rw [eagB]
    refine hoare_seq (R := fun r t => r = none ∧ JQ t ∧ t.locals.lookup (nm "qhat") = some (.val (.word Q))) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s _ hs _ _ _ => ?_
      subst hs; exact ⟨rfl, jq_set (by decide) (by decide) (by decide) hJu, by rw [TxAl.lk_setVar_ne (by decide)]; exact hQu⟩
    refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨_, hj, hq⟩, _⟩ => ⟨rfl, hj, Q, hq, hQle⟩)
    refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨⟨_, hj, hq⟩, _⟩, _⟩ => ⟨rfl, hj, Q, hq, hQle⟩)
    refine hoare_seq (R := fun r t => r = none ∧ JQ t ∧
        ∃ Q' : BitVec 64, t.locals.lookup (nm "qhat") = some (.val (.word Q')) ∧ Q'.toNat ≤ Q0.toNat) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s _ ⟨⟨⟨_, hj, hq⟩, _⟩, w, hw, hne⟩ v hv' _ => ?_
      rw [eagC2] at hw
      obtain ⟨_, _, -, hy, hxy⟩ := ev_cmp_inv hw
      obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
      have hqe : ev s (.var .local (nm "qhat")) = some (.val (.word Q)) := hq
      rw [hqe] at ha; cases ha
      have hQ1 : 1 ≤ Q.toNat := by
        rcases Nat.eq_zero_or_pos Q.toNat with h0 | h0
        · exfalso
          have hQ0' : Q = 0 := BitVec.eq_of_toNat_eq (by simpa using h0)
          subst hQ0'; simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab; simp at hab; subst hab
          exact hne (by simpa [wordCmpHOL] using hxy)
        · exact h0
      rw [ev_sub2 hqe (ev_cw s 1)] at hv'; cases hv'
      have hsub : (Q - BitVec.ofNat 64 1).toNat = Q.toNat - 1 := toNat_sub1 hQ1
      exact ⟨rfl, ⟨small2_set (by decide) (by decide) hj.1, Q - BitVec.ofNat 64 1, lk_set_self _ _ _, by have := hj.2; obtain ⟨Q', hQ', hlt⟩ := this; rw [hq] at hQ'; cases hQ'; omega⟩,
        Q - BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩
    refine hoare_seq (R := fun r t => r = none ∧ JQ t ∧
        ∃ Q' : BitVec 64, t.locals.lookup (nm "qhat") = some (.val (.word Q')) ∧ Q'.toNat ≤ Q0.toNat) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s _ ⟨_, hj, Q', hq', hle'⟩ _ _ _ =>
        ⟨rfl, jq_set (by decide) (by decide) (by decide) hj, Q', by rw [TxAl.lk_setVar_ne (by decide)]; exact hq', hle'⟩
    · refine hoare_assign fun s _ ⟨_, hj, Q', hq', hle'⟩ _ _ _ =>
        ⟨rfl, jq_set (by decide) (by decide) (by decide) hj, Q', by rw [TxAl.lk_setVar_ne (by decide)]; exact hq', hle'⟩
  rw [eAG]
  refine hoare_pre (P := InvA) ?_ (fun _ _ h => by subst h; exact ⟨hJ, Q0, hQ0, le_rfl⟩)
  exact hoare_while (fun _ h => h) (hoare_post hstep fun r t _ _ ⟨hr, hI⟩ =>
    ⟨fun _ => hI, fun h => (by subst hr; cases h), fun h => (by subst hr; cases h), fun _ h => (by subst hr; cases h)⟩)
    (fun _ _ ⟨_, hQ⟩ _ => ⟨rfl, hQ⟩)

/-- For `MM = 3, N = 2`, `divmnu` leaves `q[1] ≤ u[2]` (on top of `divmnu_big_spec`'s `q[0..1] < 2^32`, `q[2..7] = 0`). -/
theorem divmnu_m3_n2_q1 : FunSpec σ guestCtx (nm "divmnu") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (W : BitVec 64),
      vs = [.val (.word (W + BitVec.ofNat 64 216)), .val (.word (W + BitVec.ofNat 64 352)),
            .val (.word (W + BitVec.ofNat 64 424)), .val (.word 3),
            .val (.word (W + BitVec.ofNat 64 560)), .val (.word 2)] →
      s.globals.lookup (nm "u256_ws") = some (.val (.word W)) →
      (∀ j, j < 3 → (rd s.memory (W + BitVec.ofNat 64 (424 + 8 * j))).toNat < 2 ^ 32) →
      (rd s.memory (W + BitVec.ofNat 64 568)).toNat ≠ 0 →
      (rd s.memory (W + BitVec.ofNat 64 568)).toNat < 2 ^ 32 →
      (rd s.memory (W + BitVec.ofNat 64 560)).toNat < 2 ^ 32 →
      (∀ j, j < 8 → rd s.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) →
      (rd t.memory (W + BitVec.ofNat 64 224)) = BitVec.ofNat 64 (2 ^ 64 - 1) ∨
        (rd t.memory (W + BitVec.ofNat 64 224)).toNat ≤ (rd s.memory (W + BitVec.ofNat 64 440)).toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv W hvs hW0 hU32 hV1nz hV1lt hV0lt hQ0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := MemSafe.lookupCode_gen code_dm hl
  subst hvs; subst hv
  set U2 := rd s0.memory (W + BitVec.ofNat 64 440)
  set U1 := rd s0.memory (W + BitVec.ofNat 64 432)
  set V1 := rd s0.memory (W + BitVec.ofNat 64 568)
  set V0 := rd s0.memory (W + BitVec.ofNat 64 560)
  have hU2lt : U2.toNat < 2 ^ 32 := hU32 2 (by decide)
  have hU1lt : U1.toNat < 2 ^ 32 := hU32 1 (by decide)
  have hq0 : s0.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
    rw [hloc]; exact (hall 0 (by simp [dmParams]) (by simp)).1
  have hr0 : s0.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) := by
    rw [hloc]; exact (hall 1 (by simp [dmParams]) (by simp)).1
  have hu0 : s0.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
    rw [hloc]; exact (hall 2 (by simp [dmParams]) (by simp)).1
  have hm0 : s0.locals.lookup (nm "m") = some (.val (.word 3)) := by
    rw [hloc]; exact (hall 3 (by simp [dmParams]) (by simp)).1
  have hv0 : s0.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
    rw [hloc]; exact (hall 4 (by simp [dmParams]) (by simp)).1
  have hn0 : s0.locals.lookup (nm "n") = some (.val (.word 2)) := by
    rw [hloc]; exact (hall 5 (by simp [dmParams]) (by simp)).1
  let BaseL (u : PanSemStateFiniteExact 64 σ) : Prop :=
    u.globals = s0.globals ∧
    u.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    u.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    u.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
    u.locals.lookup (nm "m") = some (.val (.word 3)) ∧
    u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    u.locals.lookup (nm "n") = some (.val (.word 2)) ∧
    u.locals.lookup (nm "un") = some (.val (.word (W + BitVec.ofNat 64 0))) ∧
    u.locals.lookup (nm "vn") = some (.val (.word (W + BitVec.ofNat 64 144)))
  have hBase_set : ∀ {x : MlS} {val : ValueHOL 64} {u : PanSemStateFiniteExact 64 σ},
      x ≠ nm "q" → x ≠ nm "r" → x ≠ nm "u" → x ≠ nm "m" → x ≠ nm "v" → x ≠ nm "n" →
      x ≠ nm "un" → x ≠ nm "vn" → BaseL u → BaseL (setVarHOLFinite x val u) := by
    intro x val u h1 h2 h3 h4 h5 h6 h7 h8 ⟨hg, b1, b2, b3, b4, b5, b6, b7, b8⟩
    exact ⟨hg, by rw [lk_set_ne _ _ h1]; exact b1, by rw [lk_set_ne _ _ h2]; exact b2,
      by rw [lk_set_ne _ _ h3]; exact b3, by rw [lk_set_ne _ _ h4]; exact b4,
      by rw [lk_set_ne _ _ h5]; exact b5, by rw [lk_set_ne _ _ h6]; exact b6,
      by rw [lk_set_ne _ _ h7]; exact b7, by rw [lk_set_ne _ _ h8]; exact b8⟩
  have hBase_res : ∀ {x : MlS} {ov : Option (ValueHOL 64)} {u : PanSemStateFiniteExact 64 σ},
      x ≠ nm "q" → x ≠ nm "r" → x ≠ nm "u" → x ≠ nm "m" → x ≠ nm "v" → x ≠ nm "n" →
      x ≠ nm "un" → x ≠ nm "vn" → BaseL u → BaseL { u with locals := u.locals.resVarEq (x, ov) } := by
    intro x ov u h1 h2 h3 h4 h5 h6 h7 h8 ⟨hg, b1, b2, b3, b4, b5, b6, b7, b8⟩
    exact ⟨hg, by rw [lk_res_ne _ _ h1]; exact b1, by rw [lk_res_ne _ _ h2]; exact b2,
      by rw [lk_res_ne _ _ h3]; exact b3, by rw [lk_res_ne _ _ h4]; exact b4,
      by rw [lk_res_ne _ _ h5]; exact b5, by rw [lk_res_ne _ _ h6]; exact b6,
      by rw [lk_res_ne _ _ h7]; exact b7, by rw [lk_res_ne _ _ h8]; exact b8⟩
  have hBase_small2 : ∀ {u : PanSemStateFiniteExact 64 σ}, BaseL u → Small2 u :=
    fun ⟨_, _, _, _, b4, _, b6, _, _⟩ => ⟨3, 2, b4, b6, by decide, by decide⟩
  have hPure_mg : ∀ {fs : List MlS} {p : ProgHOL 64},
      (∀ f ∈ fs, ∀ vs' body' callee' rs', lookupCodeHOLFinite guestCtx.code.lookup f vs' = some (body', callee', rs') →
        ∀ s' : PanSemStateFiniteExact 64 σ, InCtx s' guestCtx → s'.locals = callee' → Good (evaluateHOLFiniteState s' body').1 →
          (evaluateHOLFiniteState s' body').2.globals = s'.globals ∧ (evaluateHOLFiniteState s' body').2.memory = s'.memory) →
      MemSafe.Helpers.pureR fs p = true →
      ∀ {s' : PanSemStateFiniteExact 64 σ}, InCtx s' guestCtx → Good (evaluateHOLFiniteState s' p).1 →
        (evaluateHOLFiniteState s' p).2.memory = s'.memory ∧ (evaluateHOLFiniteState s' p).2.globals = s'.globals := by
    intro fs p hfs hp s' hs' hg'
    have hro : ∀ f, fs.contains f = true → MemSafe.Helpers.ROSpec σ guestCtx f := by
      intro f hf vs' b' c' r' hl' t' ht' hloc' rv hrv hgv
      have hmem : f ∈ fs := List.contains_iff_mem.mp hf
      exact hfs f hmem vs' b' c' r' hl' t' ht' hloc' (by rw [hrv]; exact hgv)
    have h := MemSafe.Helpers.hoareG_pureR hro (Rf := fun _ => False) (s0 := s') p hp s' hs' ⟨rfl, fun _ _ => rfl⟩ hg'
    exact ⟨funext fun a => h.1.2 a id, h.1.1⟩
  have hRO_d64 : ∀ vs' body' callee' rs', lookupCodeHOLFinite guestCtx.code.lookup (nm "div64by32") vs' = some (body', callee', rs') →
      ∀ s' : PanSemStateFiniteExact 64 σ, InCtx s' guestCtx → s'.locals = callee' → Good (evaluateHOLFiniteState s' body').1 →
        (evaluateHOLFiniteState s' body').2.globals = s'.globals ∧ (evaluateHOLFiniteState s' body').2.memory = s'.memory := by
    intro vs' body' callee' rs' hl' s' hs' _ hg'
    have hpr : MemSafe.Helpers.pureR [] d64Body = true := by decide_cbv
    rw [guestCtx_code] at hl'
    obtain ⟨ps', hps'⟩ := lookupCode_some hl'
    rw [code_d64] at hps'
    have hb : body' = d64Body := (congrArg (fun e => e.2.1) (Option.some.inj hps')).symm
    subst hb
    have hmem := hPure_mg (fs := []) (fun _ h => by simp at h) hpr hs' hg'
    exact ⟨hmem.2, hmem.1⟩
  have hITE_pure : MemSafe.Helpers.pureR [nm "div64by32"] DB.ITE = true := by decide_cbv
  have hAG_pure : MemSafe.Helpers.pureR [] DB.AG = true := by decide_cbv
  let Q1OK (M : Mem) : Prop :=
    rd M (W + BitVec.ofNat 64 224) = BitVec.ofNat 64 (2 ^ 64 - 1) ∨
      (rd M (W + BitVec.ofNat 64 224)).toNat ≤ U2.toNat
  have hfin : Hoare σ guestCtx (fun u => u = s0) dmBody (fun r' t => ∀ v', r' = some (.returned v') →
      Q1OK t.memory) := by
    unfold dmBody
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vi hvi _ => ?_
    subst u; rw [ev_cw] at hvi; cases hvi
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vj hvj _ => ?_
    subst u; rw [ev_cw] at hvj; cases hvj
    -- `dmc0`: `n == 1` is FALSE since `n = 2`
    refine Spec.hoare_seq (R := fun r' u => r' = none ∧ u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
        u.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
        u.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
        u.locals.lookup (nm "m") = some (.val (.word 3)) ∧
        u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
        u.locals.lookup (nm "n") = some (.val (.word 2))) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite (fun u _ ⟨hu, hc⟩ _ => ?_) (hoare_skip fun u _ ⟨hu, _⟩ => ?_)
      · subst hu
        have hn' : (setVarHOLFinite (nm "j") (.val (.word 0#64)) (setVarHOLFinite (nm "i") (.val (.word 0#64)) s0)).locals.lookup (nm "n") = some (.val (.word 2)) := by
          rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn0
        obtain ⟨w, hw, hw0⟩ := hc; rw [ev_cmp (ev_var_v hn') (ev_cw _ 1)] at hw; cases hw; simp [wordCmpHOL] at hw0
      · subst hu
        exact ⟨rfl, rfl, rfl,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hq0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hr0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hm0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hv0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn0⟩
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ ⟨_, hm, hg, b1, b2, b3, b4, b5, b6⟩ vun hvun _ => ?_
    have hgw : ev u (.var .global (nm "u256_ws")) = some (.val (.word W)) := by
      simp only [ev, evalHOLExact, hg]; exact hW0
    rw [ev_add2 hgw (ev_cw _ 0)] at hvun; cases hvun
    refine hoare_dec_mg (fun _ _ _ h => h) fun u1 _ hu1 vvn hvvn _ => ?_
    subst hu1
    have hgw1 : ev (setVarHOLFinite (nm "un") (.val (.word (W + BitVec.ofNat 64 0))) u) (.var .global (nm "u256_ws")) =
        some (.val (.word W)) := by simp only [ev, evalHOLExact, setVarHOLFinite]; rw [hg]; exact hW0
    rw [ev_add2 hgw1 (ev_cw _ 144)] at hvvn; cases hvvn
    -- `decCall s := nlz32(v[1])` → `S < 32` and `2^31 ≤ V1 * 2^S % 2^32`, memory/globals preserved!
    have hnlz_glob : FunSpec σ guestCtx (nm "nlz32") (fun _ s' r' t' => Good (some r') → t'.globals = s'.globals) := by
      intro vs' body' callee' rs' hl' s' hs' hloc' r' hr' hg'
      have hpr : MemSafe.Helpers.pureR [] nlzBody = true := by decide_cbv
      rw [guestCtx_code] at hl'
      obtain ⟨ps', hps'⟩ := lookupCode_some hl'
      rw [code_nlz] at hps'
      have hb : body' = nlzBody := (congrArg (fun e => e.2.1) (Option.some.inj hps')).symm
      subst hb
      exact (hPure_mg (fs := []) (fun _ h => by simp at h) hpr hs' (by rw [hr']; exact hg')).2
    refine hoare_decCall_mg (nlz_val.and (nlz_mem.and hnlz_glob))
      (fun _ _ _ h => h)
      fun u2 _ hu2 avs havs callee vs' st' ⟨hnlz, hmem_n, hglob_n⟩ _ => ?_
    subst hu2
    have hv_u2 : (setVarHOLFinite (nm "vn") (.val (.word (W + 144#64)))
        (setVarHOLFinite (nm "un") (.val (.word (W + 0#64))) u)).locals.lookup (nm "v") =
        some (.val (.word (W + 560#64))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b5
    have hn_u2 : (setVarHOLFinite (nm "vn") (.val (.word (W + 144#64)))
        (setVarHOLFinite (nm "un") (.val (.word (W + 0#64))) u)).locals.lookup (nm "n") =
        some (.val (.word 2)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b6
    have ha : ev (setVarHOLFinite (nm "vn") (.val (.word (W + 144#64)))
        (setVarHOLFinite (nm "un") (.val (.word (W + 0#64))) u))
        (.op .add [.var .local (nm "v"), .panop .mul [.op .sub [.var .local (nm "n"), cw 1], cw 8]]) =
        some (.val (.word (W + BitVec.ofNat 64 568))) := by
      rw [ev_add2 (ev_var_v hv_u2) (ev_mul2 (ev_sub2 (ev_var_v hn_u2) (ev_cw _ 1)) (ev_cw _ 8))]
      congr 2; rw [BitVec.add_assoc]; congr 1
    obtain ⟨v1, _, rfl, hv1, hnil⟩ := evs_cons_inv havs
    rw [evs_nil] at hnil; cases hnil
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv1
    rw [ha] at hw; cases hw
    have hmemV1 : (setVarHOLFinite (nm "vn") (.val (.word (W + 144#64)))
        (setVarHOLFinite (nm "un") (.val (.word (W + 0#64))) u)).memory (W + BitVec.ofNat 64 568) = .word V1 := by
      change u.memory _ = _; rw [hm]; exact mem_word' s0.memory _
    rw [hmemV1] at hnlz
    have hV1mod : V1.toNat % 2 ^ 32 ≠ 0 := by rw [Nat.mod_eq_of_lt hV1lt]; exact hV1nz
    obtain ⟨S, rfl, hS32, hSnorm⟩ := hnlz vs' rfl V1 rfl hV1mod
    have hgst : st'.globals = s0.globals := (hglob_n (by simp [Good])).trans hg
    have hmst : st'.memory = s0.memory := hmem_n.trans hm
    set u3 := setVarHOLFinite (nm "s") (.val (.word S))
      { st' with locals := (setVarHOLFinite (nm "vn") (.val (.word (W + 144#64)))
          (setVarHOLFinite (nm "un") (.val (.word (W + 0#64))) u)).locals }
    have hBase3 : BaseL u3 := by
      refine ⟨hgst, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
      all_goals simp (disch := decide) only [u3, lk_set_ne, lk_set_self]
      all_goals assumption
    have hs3 : u3.locals.lookup (nm "s") = some (.val (.word S)) := lk_set_self _ _ _
    have hm3 : u3.memory = s0.memory := hmst
    -- Now step through `dmc1; dmc2; dmc3` (normalizing `vn[1], vn[0]`) and `dmc4; dmc5; dmc6; dmc7` (normalizing `un[3..0]`)!
    -- After `dmc1..dmc3`: `vn[1] ∈ [2^31, 2^32)`, `u[1] = U1`, `u[2] = U2`!
    -- We use `VTop.dmc1_hoare`, `VTop.dmc2_hoare`, `VTop.dmc3_hoare`? Better: execute directly since `N = 2, MM = 3`!
    -- `dmc1`: `i := 1`
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
        w.locals.lookup (nm "i") = some (.val (.word 1)) ∧ w.memory = s0.memory) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ hw vi hvi _ => ?_
      subst hw; rw [ev_sub2 (ev_var_v hBase3.2.2.2.2.2.2.1) (ev_cw _ 1)] at hvi; cases hvi
      exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hBase3,
        by rw [lk_set_ne _ _ (by decide)]; exact hs3, lk_set_self _ _ _, hm3⟩
    -- `dmc2`: loop runs for `i = 1` (writing `vn[1] := ((v[1] <<< S) ||| (v[0] >>> (32 - S))) &&& M32`), then `i = 0` exits!
    let InvVN2 (w : PanSemStateFiniteExact 64 σ) : Prop :=
      BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
      rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
      rd w.memory (W + BitVec.ofNat 64 568) = V1 ∧
      ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ 1 ∧
        (I.toNat = 0 → 2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧
          (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32)
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
        rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
        2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := InvVN2) ?_ fun _ _ ⟨_, hB, hs, hi, hm⟩ => ⟨hB, hs, by rw [hm], by rw [hm], by rw [hm], 1, hi, le_rfl, by simp⟩
      refine hoare_while (fun _ h => h) ?_ fun w _ ⟨hB, hs, hu1, hu2, _, I, hi, hI1, hvn1⟩ hc => ?_
      · refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
            rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
            rd w.memory (W + BitVec.ofNat 64 568) = V1 ∧
            w.locals.lookup (nm "i") = some (.val (.word 1)) ∧
            2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_store fun w _ ⟨⟨hB, hs, hu1, hu2, hv1, I, hi, hI1, _⟩, hc⟩ wa val' mem hwa hval' hst => ?_
          obtain ⟨wi, hwi, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") w hc
          rw [hi] at hwi; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwi; subst hwi
          have hIeq : I = 1 := BitVec.eq_of_toNat_eq (by
            rcases Nat.eq_zero_or_pos I.toNat with h0 | h0
            · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
            · simp; omega)
          subst hIeq
          rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.2) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 144 (by decide), show (1 : BitVec 64).toNat = 1 from rfl] at hst
          obtain ⟨x1, x2, hx1, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
          rw [ev_cw] at hx2; cases hx2
          obtain ⟨y1, y2, hy1, _, hyeq⟩ := ev_or2_inv hx1
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hyeq; subst hyeq
          obtain ⟨a1, a2, ha1, ha2, z1, hz1, hz1eq⟩ := Spec.Inv.ev_shift_inv hy1
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hz1eq; subst hz1eq
          obtain ⟨av, hav, -, hvv⟩ := ev_load_one ha1
          rw [ev_add2 (ev_var_v hB.2.2.2.2.2.1) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hav; cases hav
          rw [mul8_off W 560 (by decide), show (1 : BitVec 64).toNat = 1 from rfl, mem_word' w.memory] at hvv
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvv; subst hvv; rw [hv1] at hz1
          rw [ev_var_v hs] at ha2; cases ha2
          simp only [wordShiftHOL, show ¬(64 ≤ S.toNat) by omega, and_false, ↓reduceIte, Option.some.injEq] at hz1; subst hz1
          have hnv := norm_val (X := V1) (S := S) y2 hSnorm
          rw [store_word hst]
          refine ⟨rfl, hB, hs,
            by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu1,
            by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu2,
            by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1,
            hi, by show 2 ^ 31 ≤ (rd (upd w.memory _ _) _).toNat; rw [rd_upd, if_pos rfl]; exact hnv.1,
            by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_pos rfl]; exact hnv.2⟩
        · refine hoare_assign fun w _ ⟨_, hB, hs, hu1, hu2, hv1, hi, h1, h2⟩ val' hval' _ => ?_
          rw [ev_sub2 (ev_var_v hi) (ev_cw _ 1)] at hval'; cases hval'
          refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
            by rw [lk_set_ne _ _ (by decide)]; exact hs, hu1, hu2, hv1, 0, lk_set_self _ _ _, by decide, fun _ => ⟨h1, h2⟩⟩,
            by simp, by simp, by simp⟩
      · have hI0 : I.toNat = 0 := by
          have := cmp_val_false hc (ev_cw _ 0) (ev_var_v hi)
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat,
            show (0 : BitVec 64).toNat = 0 from rfl] at this; omega
        exact ⟨rfl, hB, hs, hu1, hu2, hvn1 hI0⟩
    -- `dmc3`: store `vn[0]` (`W + 144`, disjoint from `152, 432, 440`)
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
        rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
        2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun w _ ⟨_, hB, hs, hu1, hu2, hv1lo, hv1hi⟩ wa val' mem hwa hval' hst => ?_
      rw [ev_var_v hB.2.2.2.2.2.2.2.2] at hwa; cases hwa
      obtain ⟨_, _, _, _, rfl⟩ := Spec.Inv.ev_and2_inv hval'
      rw [store_word hst]
      exact ⟨rfl, hB, hs,
        by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu1,
        by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu2,
        by show 2 ^ 31 ≤ (rd (upd w.memory _ _) _).toNat; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1lo,
        by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1hi⟩
    -- `dmc4`: store `un[3]` (`W + 24`) := `u[2] >>> (32 - S)` = `U2 >>> (32 - S.toNat)`
    set UN3 := U2 >>> (32 - S.toNat)
    set UN2 := ((U2 <<< S.toNat) ||| (U1 >>> (32 - S.toNat))) &&& M32
    have hun3_nat : UN3.toNat = U2.toNat / 2 ^ (32 - S.toNat) := by
      rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
    have hun2_nat : UN2.toNat = ((U2.toNat * 2 ^ S.toNat) ||| (U1.toNat / 2 ^ (32 - S.toNat))) % 2 ^ 32 := by
      rw [BitVec.toNat_and, BitVec.toNat_or, BitVec.toNat_shiftLeft, BitVec.toNat_ushiftRight,
        Nat.shiftLeft_eq, Nat.shiftRight_eq_div_pow, show M32.toNat = 2 ^ 32 - 1 from rfl,
        Nat.and_two_pow_sub_one_eq_mod, Nat.or_mod_two_pow,
        Nat.mod_mod_of_dvd _ (by decide : 2 ^ 32 ∣ 2 ^ 64), ← Nat.or_mod_two_pow]
    have hun32_lt : UN3.toNat * 2 ^ 32 + UN2.toNat < (U2.toNat + 1) * 2 ^ S.toNat := by
      rw [hun3_nat, hun2_nat]; exact shift_pair_le hU2lt hU1lt hS32
    have hun3_lt_2s : UN3.toNat < 2 ^ S.toNat := by
      rw [hun3_nat, Nat.div_lt_iff_lt_mul (Nat.pos_of_ne_zero (by positivity))]
      calc U2.toNat < 2 ^ 32 := hU2lt
        _ = 2 ^ S.toNat * 2 ^ (32 - S.toNat) := by rw [← Nat.pow_add]; congr 1; omega
    have hun2_lt : UN2.toNat < 2 ^ 32 := by rw [hun2_nat]; exact Nat.mod_lt _ (by decide)
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
        rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
        2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32 ∧
        rd w.memory (W + BitVec.ofNat 64 24) = UN3) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun w _ ⟨_, hB, hs, hu1, hu2, hv1lo, hv1hi⟩ wa val' mem hwa hval' hst => ?_
      rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.1) (ev_mul2 (ev_var_v hB.2.2.2.2.1) (ev_cw _ 8))] at hwa; cases hwa
      rw [mul8_off W 0 (by decide), show (3 : BitVec 64).toNat = 3 from rfl] at hst; simp only [Nat.zero_add] at hst
      obtain ⟨a1, a2, ha1, ha2, z1, hz1, rfl⟩ := Spec.Inv.ev_shift_inv hval'
      obtain ⟨au, hau, -, hvu⟩ := ev_load_one ha1
      rw [ev_add2 (ev_var_v hB.2.2.2.1) (ev_mul2 (ev_sub2 (ev_var_v hB.2.2.2.2.1) (ev_cw _ 1)) (ev_cw _ 8))] at hau; cases hau
      rw [mul8_off W 424 (by decide), show (3 - 1#64 : BitVec 64).toNat = 2 from rfl, mem_word' w.memory] at hvu
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvu; subst hvu; rw [hu2] at hz1
      rw [ev_sub2 (ev_cw _ 32) (ev_var_v hs)] at ha2; cases ha2
      have h32s : (BitVec.ofNat 64 32 - S).toNat = 32 - S.toNat := by
        rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
      simp only [wordShiftHOL, h32s, show ¬(64 ≤ 32 - S.toNat) by omega, and_false, ↓reduceIte, Option.some.injEq] at hz1; subst hz1
      rw [store_word hst]
      exact ⟨rfl, hB, hs,
        by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu1,
        by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu2,
        by show 2 ^ 31 ≤ (rd (upd w.memory _ _) _).toNat; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1lo,
        by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1hi,
        by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_pos rfl]⟩
    -- `dmc5`: `i := 2`
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
        w.locals.lookup (nm "i") = some (.val (.word 2)) ∧
        rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
        2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32 ∧
        rd w.memory (W + BitVec.ofNat 64 24) = UN3) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ ⟨_, hB, hs, hu1, hu2, hv1lo, hv1hi, hun3⟩ vi hvi _ => ?_
      rw [ev_sub2 (ev_var_v hB.2.2.2.2.1) (ev_cw _ 1)] at hvi; cases hvi
      exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
        by rw [lk_set_ne _ _ (by decide)]; exact hs, lk_set_self _ _ _, hu1, hu2, hv1lo, hv1hi, hun3⟩
    -- `dmc6`: loop runs for `i = 2` (writing `un[2] := UN2`) and `i = 1` (writing `un[1]`, disjoint from `un[2], un[3], vn[1]`)!
    let InvUN2 (w : PanSemStateFiniteExact 64 σ) : Prop :=
      BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
      rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
      2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32 ∧
      rd w.memory (W + BitVec.ofNat 64 24) = UN3 ∧
      ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ 2 ∧
        (I.toNat ≤ 1 → rd w.memory (W + BitVec.ofNat 64 16) = UN2)
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
        2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32 ∧
        rd w.memory (W + BitVec.ofNat 64 24) = UN3 ∧ rd w.memory (W + BitVec.ofNat 64 16) = UN2) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := InvUN2) ?_ fun _ _ ⟨_, hB, hs, hi, hu1, hu2, hv1lo, hv1hi, hun3⟩ =>
        ⟨hB, hs, hu1, hu2, hv1lo, hv1hi, hun3, 2, hi, le_rfl, by simp⟩
      refine hoare_while (fun _ h => h) ?_ fun w _ ⟨hB, hs, hu1, hu2, hv1lo, hv1hi, hun3, I, hi, hI2, hun2⟩ hc => ?_
      · refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ w.locals.lookup (nm "s") = some (.val (.word S)) ∧
            rd w.memory (W + BitVec.ofNat 64 432) = U1 ∧ rd w.memory (W + BitVec.ofNat 64 440) = U2 ∧
            2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32 ∧
            rd w.memory (W + BitVec.ofNat 64 24) = UN3 ∧ rd w.memory (W + BitVec.ofNat 64 16) = UN2 ∧
            ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ 1 ≤ I.toNat ∧ I.toNat ≤ 2) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_store fun w _ ⟨⟨hB, hs, hu1, hu2, hv1lo, hv1hi, hun3, I, hi, hI2, hun2⟩, hc⟩ wa val' mem hwa hval' hst => ?_
          obtain ⟨wi, hwi, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") w hc
          rw [hi] at hwi; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwi; subst hwi
          have hI1 : 1 ≤ I.toNat := by
            rcases Nat.eq_zero_or_pos I.toNat with h0 | h0
            · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
            · exact h0
          rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.1) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 0 (by omega)] at hst; simp only [Nat.zero_add] at hst
          by_cases hIeq : I.toNat = 2
          · have hI2' : I = 2 := BitVec.eq_of_toNat_eq (by simpa using hIeq)
            subst hI2'
            rw [show (2 : BitVec 64).toNat = 2 from rfl] at hst
            obtain ⟨x1, x2, hx1, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
            rw [ev_cw] at hx2; cases hx2
            obtain ⟨y1, y2, hy1, hy2, hyeq⟩ := ev_or2_inv hx1
            simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hyeq; subst hyeq
            obtain ⟨a1, a2, ha1, ha2, z1, hz1, hz1eq⟩ := Spec.Inv.ev_shift_inv hy1
            simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hz1eq; subst hz1eq
            obtain ⟨au2, hau2, -, hvu2⟩ := ev_load_one ha1
            rw [ev_add2 (ev_var_v hB.2.2.2.1) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hau2; cases hau2
            rw [mul8_off W 424 (by decide), show (2 : BitVec 64).toNat = 2 from rfl, mem_word' w.memory] at hvu2
            simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvu2; subst hvu2; rw [hu2] at hz1
            rw [ev_var_v hs] at ha2; cases ha2
            simp only [wordShiftHOL, show ¬(64 ≤ S.toNat) by omega, and_false, ↓reduceIte, Option.some.injEq] at hz1; subst hz1
            obtain ⟨b1, b2, hb1, hb2, z2, hz2, hz2eq⟩ := Spec.Inv.ev_shift_inv hy2
            simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hz2eq; subst hz2eq
            obtain ⟨au1, hau1, -, hvu1⟩ := ev_load_one hb1
            rw [ev_add2 (ev_var_v hB.2.2.2.1) (ev_mul2 (ev_sub2 (ev_var_v hi) (ev_cw _ 1)) (ev_cw _ 8))] at hau1; cases hau1
            rw [mul8_off W 424 (by decide), show (2 - 1#64 : BitVec 64).toNat = 1 from rfl, mem_word' w.memory] at hvu1
            simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvu1; subst hvu1; rw [hu1] at hz2
            rw [ev_sub2 (ev_cw _ 32) (ev_var_v hs)] at hb2; cases hb2
            have h32s : (BitVec.ofNat 64 32 - S).toNat = 32 - S.toNat := by
              rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
            simp only [wordShiftHOL, h32s, show ¬(64 ≤ 32 - S.toNat) by omega, and_false, ↓reduceIte, Option.some.injEq] at hz2; subst hz2
            rw [store_word hst]
            exact ⟨rfl, hB, hs,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu1,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu2,
              by show 2 ^ 31 ≤ (rd (upd w.memory _ _) _).toNat; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1lo,
              by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1hi,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hun3,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_pos rfl], 2, hi, by decide, by decide⟩
          · have hI1' : I.toNat = 1 := by omega
            have hI1'' : I = 1 := BitVec.eq_of_toNat_eq (by simpa using hI1')
            subst hI1''
            rw [show (1 : BitVec 64).toNat = 1 from rfl] at hst
            obtain ⟨_, _, _, _, rfl⟩ := Spec.Inv.ev_and2_inv hval'
            rw [store_word hst]
            exact ⟨rfl, hB, hs,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu1,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hu2,
              by show 2 ^ 31 ≤ (rd (upd w.memory _ _) _).toNat; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1lo,
              by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1hi,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hun3,
              by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hun2 (by decide),
              1, hi, by decide, by decide⟩
        · refine hoare_assign fun w _ ⟨_, hB, hs, hu1, hu2, hv1lo, hv1hi, hun3, hun2, I, hi, hI1, hI2⟩ val' hval' _ => ?_
          rw [ev_sub2 (ev_var_v hi) (ev_cw _ 1)] at hval'; cases hval'
          have hsub : (I - BitVec.ofNat 64 1).toNat = I.toNat - 1 := toNat_sub1 hI1
          refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
            by rw [lk_set_ne _ _ (by decide)]; exact hs, hu1, hu2, hv1lo, hv1hi, hun3,
            I - BitVec.ofNat 64 1, lk_set_self _ _ _, by omega, fun _ => hun2⟩, by simp, by simp, by simp⟩
      · have hI0 : I.toNat = 0 := by
          have := cmp_val_false hc (ev_cw _ 0) (ev_var_v hi)
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat,
            show (0 : BitVec 64).toNat = 0 from rfl] at this; omega
        exact ⟨rfl, hB, hv1lo, hv1hi, hun3, hun2 (by omega)⟩
    -- `dmc7`: store `un[0]` (`W + 0`, disjoint from `16, 24, 152`)
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
        2 ^ 31 ≤ (rd w.memory (W + BitVec.ofNat 64 152)).toNat ∧ (rd w.memory (W + BitVec.ofNat 64 152)).toNat < 2 ^ 32 ∧
        rd w.memory (W + BitVec.ofNat 64 24) = UN3 ∧ rd w.memory (W + BitVec.ofNat 64 16) = UN2) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun w _ ⟨_, hB, hv1lo, hv1hi, hun3, hun2⟩ wa val' mem hwa hval' hst => ?_
      rw [ev_var_v hB.2.2.2.2.2.2.2.1] at hwa; cases hwa
      obtain ⟨_, _, _, _, rfl⟩ := Spec.Inv.ev_and2_inv hval'
      rw [store_word hst]
      exact ⟨rfl, hB,
        by show 2 ^ 31 ≤ (rd (upd w.memory _ _) _).toNat; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1lo,
        by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hv1hi,
        by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hun3,
        by show rd (upd w.memory _ _) _ = _; rw [rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hun2⟩
    -- `dec vtop := vn[1]; dec vsec := vn[0]; j := 2; while 0 < j { dBody }; dmc9`
    refine hoare_dec_mg (fun _ _ _ h => h) fun w _ ⟨_, hB, hv1lo, hv1hi, hun3, hun2⟩ vvt hvvt _ => ?_
    obtain ⟨avt, havt, -, hvt_eq⟩ := ev_load_one hvvt
    rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.2) (ev_mul2 (ev_sub2 (ev_var_v hB.2.2.2.2.2.2.1) (ev_cw _ 1)) (ev_cw _ 8))] at havt; cases havt
    rw [mul8_off W 144 (by decide), mem_word' w.memory] at hvt_eq
    set VT := rd w.memory (W + BitVec.ofNat 64 152)
    have hvt_v : vvt = .val (.word VT) := hvt_eq
    subst hvt_v
    refine hoare_dec_mg (fun _ _ _ h => h) fun w1 _ hw1 _ _ _ => ?_
    subst hw1
    let InvJ2 (u : PanSemStateFiniteExact 64 σ) : Prop :=
      BaseL u ∧ u.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
      ∃ J : BitVec 64, u.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ 2 ∧
        (J.toNat = 2 → rd u.memory (W + BitVec.ofNat 64 24) = UN3 ∧ rd u.memory (W + BitVec.ofNat 64 16) = UN2) ∧
        (J.toNat ≤ 1 → Q1OK u.memory)
    refine hoare_seq (R := fun r' u => r' = none ∧ InvJ2 u) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w2 _ hw2 vj hvj _ => ?_
      have hB2 : BaseL w2 := by
        rw [hw2]
        exact hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB)
      rw [ev_add2 (ev_sub2 (ev_var_v hB2.2.2.2.2.1) (ev_var_v hB2.2.2.2.2.2.2.1)) (ev_cw _ 1)] at hvj; cases hvj
      subst hw2
      refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB2,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        2, lk_set_self _ _ _, le_rfl, fun _ => ⟨hun3, hun2⟩, by simp⟩
    have hInvJ2_res : ∀ {x : MlS},
        x ≠ nm "q" → x ≠ nm "r" → x ≠ nm "u" → x ≠ nm "m" → x ≠ nm "v" → x ≠ nm "n" →
        x ≠ nm "un" → x ≠ nm "vn" → x ≠ nm "j" → x ≠ nm "vtop" →
        ∀ (r : Option (PanSemResultExact 64)) t m,
          ((r = none → InvJ2 t) ∧ (r = some .continue → InvJ2 t) ∧
            (r = some .break → ((none : Option (PanSemResultExact 64)) = none ∧ BaseL t ∧ Q1OK t.memory)) ∧
            (∀ v, r = some (.returned v) → (r = none ∧ BaseL t ∧ Q1OK t.memory))) →
          let t' := { t with locals := t.locals.resVarEq (x, m) }
          ((r = none → InvJ2 t') ∧ (r = some .continue → InvJ2 t') ∧
            (r = some .break → ((none : Option (PanSemResultExact 64)) = none ∧ BaseL t' ∧ Q1OK t'.memory)) ∧
            (∀ v, r = some (.returned v) → (r = none ∧ BaseL t' ∧ Q1OK t'.memory))) :=
      fun h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 _ t m h =>
        ⟨fun hn => let ⟨hb, hvt, J, hj, hle, h2', h1'⟩ := h.1 hn;
            ⟨hBase_res h1 h2 h3 h4 h5 h6 h7 h8 hb, by rw [lk_res_ne _ _ h10]; exact hvt, J, by rw [lk_res_ne _ _ h9]; exact hj, hle, h2', h1'⟩,
         fun hc => let ⟨hb, hvt, J, hj, hle, h2', h1'⟩ := h.2.1 hc;
            ⟨hBase_res h1 h2 h3 h4 h5 h6 h7 h8 hb, by rw [lk_res_ne _ _ h10]; exact hvt, J, by rw [lk_res_ne _ _ h9]; exact hj, hle, h2', h1'⟩,
         fun hb => ⟨(h.2.2.1 hb).1, hBase_res h1 h2 h3 h4 h5 h6 h7 h8 (h.2.2.1 hb).2.1, (h.2.2.1 hb).2.2⟩,
         fun v hr => ⟨(h.2.2.2 v hr).1, hBase_res h1 h2 h3 h4 h5 h6 h7 h8 (h.2.2.2 v hr).2.1, (h.2.2.2 v hr).2.2⟩⟩
    -- Main `while dCond dBody` loop (`j = 2 → 1 → 0`)
    refine hoare_seq (R := fun r' u => r' = none ∧ BaseL u ∧ Q1OK u.memory) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := InvJ2) ?_ fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ fun u _ ⟨hB, _, J, hj, _, _, hq1le⟩ hc => ?_
      · unfold dBody
        refine hoare_seq (R := fun r' u => r' = none ∧ BaseL u ∧ u.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
            ∃ J : BitVec 64, u.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ 1 ∧
              (J.toNat = 1 → rd u.memory (W + BitVec.ofNat 64 24) = UN3 ∧ rd u.memory (W + BitVec.ofNat 64 16) = UN2) ∧
              (J.toNat = 0 → Q1OK u.memory)) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_assign fun u _ ⟨⟨hB, hvt, J, hj, hJ2, h2', h1'⟩, hc⟩ vj hvj _ => ?_
          obtain ⟨wj, hwj, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "j") u hc
          rw [hj] at hwj; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwj; subst hwj
          have hJ1 : 1 ≤ J.toNat := by
            rcases Nat.eq_zero_or_pos J.toNat with h0 | h0
            · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
            · exact h0
          rw [ev_sub2 (ev_var_v hj) (ev_cw _ 1)] at hvj; cases hvj
          have hsub : (J - BitVec.ofNat 64 1).toNat = J.toNat - 1 := toNat_sub1 hJ1
          exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
            by rw [lk_set_ne _ _ (by decide)]; exact hvt, J - BitVec.ofNat 64 1, lk_set_self _ _ _, by omega,
            fun h => h2' (by omega), fun h => h1' (by omega)⟩
        -- `dec ujn; dec ujn1; dec ujn2; dec qhat; dec rhat; DB.P0`
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun u _ ⟨_, hB, hvt, J, hj, hJ1, hJeq1, hJeq0⟩ vujn hvujn _ => ?_
        unfold dRest
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun u1 _ hu1 vujn1 hvujn1 _ => ?_
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun u2 _ hu2 _ _ _ => ?_
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun u3 _ hu3 _ _ _ => ?_
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun u4 _ hu4 vrhat _ _ => ?_
        set w4 := setVarHOLFinite (nm "rhat") vrhat u4
        change Hoare σ guestCtx (fun t => t = w4) DB.P0 _
        rw [DB.eP0]
        have hB4 : BaseL w4 ∧ w4.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
            w4.locals.lookup (nm "j") = some (.val (.word J)) ∧ w4.memory = u.memory := by
          dsimp only [w4]; subst hu4; subst hu3; subst hu2; subst hu1
          refine ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
            (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
            (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
            (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
            (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB)))),
            by simp (disch := decide) only [lk_set_ne]; exact hvt,
            by simp (disch := decide) only [lk_set_ne]; exact hj, rfl⟩
        have hB4_ujn : J.toNat = 1 → w4.locals.lookup (nm "ujn") = some (.val (.word UN3)) ∧
            w4.locals.lookup (nm "ujn1") = some (.val (.word UN2)) := by
          intro h1
          have hJe : J = 1 := BitVec.eq_of_toNat_eq (by simpa using h1)
          obtain ⟨h24, h16⟩ := hJeq1 h1
          obtain ⟨au, hau, -, hvu⟩ := ev_load_one hvujn
          rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.1) (ev_mul2 (ev_add2 (ev_var_v hj) (ev_var_v hB.2.2.2.2.2.2.1)) (ev_cw _ 8))] at hau; cases hau
          rw [hJe, mul8_off W 0 (by decide), show (1 + 2 : BitVec 64).toNat = 3 from rfl, mem_word' u.memory] at hvu; simp only [Nat.zero_add] at hvu
          rw [h24] at hvu
          have hvujn1' : vujn1 = .val (.word UN2) := by
            rw [hu1] at hvujn1
            obtain ⟨au1, hau1, -, hvu1⟩ := ev_load_one hvujn1
            rw [ev_add2 (ev_var_v (by rw [lk_set_ne _ _ (by decide)]; exact hB.2.2.2.2.2.2.2.1))
              (ev_mul2 (ev_sub2 (ev_add2 (ev_var_v (by rw [lk_set_ne _ _ (by decide)]; exact hj))
                (ev_var_v (by rw [lk_set_ne _ _ (by decide)]; exact hB.2.2.2.2.2.2.1))) (ev_cw _ 1)) (ev_cw _ 8))] at hau1; cases hau1
            rw [hJe, mul8_off W 0 (by decide), show ((1 + 2 : BitVec 64) - 1#64).toNat = 2 from rfl] at hvu1; simp only [Nat.zero_add] at hvu1
            change vujn1 = ValueHOL.val (u.memory _) at hvu1
            rw [mem_word' u.memory, h16] at hvu1; exact hvu1
          dsimp only [w4]; subst hu4; subst hu3; subst hu2; subst hu1
          exact ⟨by simp (disch := decide) only [lk_set_ne, lk_set_self, hvu],
            by simp (disch := decide) only [lk_set_ne, lk_set_self, hvujn1']⟩
        -- Step 1: `DB.ITE`! Preserves memory/BaseL/vtop/j; if `J = 1`, yields `qhat ≤ U2`!
        have hITE_q : Hoare σ guestCtx (fun t => t = w4) DB.ITE (fun r' t => r' = none ∧ BaseL t ∧
            t.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
            t.locals.lookup (nm "j") = some (.val (.word J)) ∧ t.memory = u.memory ∧ QH t ∧
            (J.toNat = 1 → ∃ Q : BitVec 64, t.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat ≤ U2.toNat)) := by
          intro t ht htw hgood; subst htw
          have hjq := ite_hoare w4 ht (hBase_small2 hB4.1) hgood
          have hnone : (evaluateHOLFiniteState w4 DB.ITE).1 = none := hjq.1
          have hpr := hPure_mg (fs := [nm "div64by32"]) (fun f hf => by simp at hf; subst hf; exact hRO_d64)
            hITE_pure ht (by rw [hnone]; simp [Good])
          have hkp : ∀ x, keepsB x DB.ITE = true → (evaluateHOLFiniteState w4 DB.ITE).2.locals.lookup x = w4.locals.lookup x :=
            fun x hk => keepsB_sound (σ := σ) x DB.ITE hk w4 (Or.inl hnone)
          refine ⟨hnone, ⟨hpr.2.trans hB4.1.1,
            (hkp _ (by decide_cbv)).trans hB4.1.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.1,
            (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.1,
            (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.2.1,
            (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.2.2.2⟩,
            (hkp _ (by decide_cbv)).trans hB4.2.1, (hkp _ (by decide_cbv)).trans hB4.2.2.1,
            hpr.1.trans hB4.2.2.2, hjq.2.2, fun hJeq1' => ?_⟩
          obtain ⟨hujn, hujn1⟩ := hB4_ujn hJeq1'
          have hUN3_lt_VT : UN3.toNat < VT.toNat := by
            have : 2 ^ S.toNat ≤ 2 ^ 31 := Nat.pow_le_pow_right (by decide) (by omega)
            omega
          have hITE_j1 : Hoare σ guestCtx (fun s => s = w4) DB.ITE (fun _ s' =>
              ∃ Q : BitVec 64, s'.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat ≤ U2.toNat) := by
            rw [eITE]
            refine hoare_ite ?_ ?_
            · intro s _ ⟨hs, w', hw', hw0⟩ _
              subst hs; exfalso
              change ev w4 (.cmp .notLower (.var .local (nm "ujn")) (.var .local (nm "vtop"))) = some (.val (.word w')) at hw'
              rw [ev_cmp (ev_var_v hujn) (ev_var_v hB4.2.1)] at hw'; cases hw'
              simp only [wordCmpHOL, BitVec.lt_def] at hw0
              have : ¬(¬(UN3.toNat < VT.toNat)) := not_not.mpr hUN3_lt_VT
              simp [hUN3_lt_VT] at hw0
            · refine hoare_decCall' funSpec_div64by32_exact fun s _ ⟨hs, _⟩ avs havs callee vqr st1 hsp1 _ => ?_
              subst hs
              change evs w4 [.var .local (nm "ujn"), .var .local (nm "ujn1"), .var .local (nm "vtop")] = some avs at havs
              rw [evs_cons (ev_var_v hujn) (evs_cons (ev_var_v hujn1) (evs_cons (ev_var_v hB4.2.1) evs_nil))] at havs; cases havs
              obtain ⟨Q, R, rfl, _, hQeq⟩ := hsp1 vqr rfl UN3 UN2 VT rfl hUN3_lt_VT hv1hi hun2_lt
              have hQleU2 : Q.toNat ≤ U2.toNat := by
                rw [hQeq]
                have h2s : 2 ^ S.toNat ≤ VT.toNat := le_trans (Nat.pow_le_pow_right (by decide) (by omega)) hv1lo
                have hlt : UN3.toNat * 2 ^ 32 + UN2.toNat < (U2.toNat + 1) * VT.toNat :=
                  lt_of_lt_of_le hun32_lt (Nat.mul_le_mul_left _ h2s)
                have hdiv : (UN3.toNat * 2 ^ 32 + UN2.toNat) / VT.toNat < U2.toNat + 1 :=
                  (Nat.div_lt_iff_lt_mul (by omega)).mpr hlt
                omega
              refine hoare_seq (R := fun r' s' => r' = none ∧ s'.locals.lookup (nm "qhat") = some (.val (.word Q))) ?_
                (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
              · refine hoare_assign fun s' _ hs' v' hv' _ => ?_
                subst hs'
                have hqr : (setVarHOLFinite (nm "qr") (wv [Q, R]) { st1 with locals := w4.locals }).locals.lookup (nm "qr") =
                    some (wv [Q, R]) := lk_set_self _ _ _
                rw [ev_wv_var hqr (i := 0) (by simp)] at hv'; cases hv'
                exact ⟨rfl, lk_set_self _ _ _⟩
              · refine hoare_assign fun s' _ ⟨_, hq'⟩ _ _ _ => ⟨Q, ?_, hQleU2⟩
                rw [lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hq'
          exact hITE_j1 w4 ht rfl hgood
        refine Spec.hoare_seq hITE_q (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun w5 _ ⟨_, hB5, hvt5, hj5, hm5, hQ5, hJ1q⟩ vag _ _ => ?_
        -- Step 2: `DB.AG`! Preserves memory/BaseL/vtop/j and `QH` (plus `qhat ≤ U2` when `J = 1`)!
        have hAG_q : Hoare σ guestCtx (fun t => t = setVarHOLFinite (nm "again") vag w5) DB.AG
            (fun r' t => r' = none ∧ BaseL t ∧ t.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
              t.locals.lookup (nm "j") = some (.val (.word J)) ∧ t.memory = u.memory ∧
              ∃ Q : BitVec 64, t.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ (J.toNat = 1 → Q.toNat ≤ U2.toNat)) := by
          intro t ht htw hgood; subst htw
          set w5' := setVarHOLFinite (nm "again") vag w5
          have hJQ0 : JQ w5' := ⟨small2_set (by decide) (by decide) (hBase_small2 hB5), qh_set (by decide) hQ5⟩
          have hAG_jq : Hoare σ guestCtx JQ DB.AG (fun r' t => r' = none ∧ JQ t) := by
            rw [eAG]
            refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)
            intro s hs ⟨hJ', hc⟩ hg'
            have hst := ag_step s hJ' hc s hs rfl hg'
            exact ⟨fun _ => hst.2.1, fun h => (by rw [hst.1] at h; cases h), fun h => (by rw [hst.1] at h; cases h),
              fun _ h => (by rw [hst.1] at h; cases h)⟩
          have hnone : (evaluateHOLFiniteState w5' DB.AG).1 = none := (hAG_jq w5' ht hJQ0 hgood).1
          have hpr := hPure_mg (fs := []) (fun _ h => by simp at h) hAG_pure ht (by rw [hnone]; simp [Good])
          have hkp : ∀ x, keepsB x DB.AG = true → (evaluateHOLFiniteState w5' DB.AG).2.locals.lookup x = w5'.locals.lookup x :=
            fun x hk => keepsB_sound (σ := σ) x DB.AG hk w5' (Or.inl hnone)
          have hB5' := hBase_set (x := nm "again") (val := vag) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB5
          obtain ⟨Q0, hQ0, _⟩ := hQ5
          have hQ0' : w5'.locals.lookup (nm "qhat") = some (.val (.word Q0)) := by rw [lk_set_ne _ _ (by decide)]; exact hQ0
          obtain ⟨_, Q1, hQ1, hQ1le⟩ := ag_qhat_mono w5' Q0 hJQ0 hQ0' w5' ht rfl hgood
          refine ⟨hnone, ⟨hpr.2.trans hB5'.1,
            (hkp _ (by decide_cbv)).trans hB5'.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.1,
            (hkp _ (by decide_cbv)).trans hB5'.2.2.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.1,
            (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.2.1,
            (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.2.2.2⟩,
            (hkp _ (by decide_cbv)).trans (by rw [lk_set_ne _ _ (by decide)]; exact hvt5),
            (hkp _ (by decide_cbv)).trans (by rw [lk_set_ne _ _ (by decide)]; exact hj5),
            hpr.1.trans hm5, Q1, hQ1, fun hJeq1' => ?_⟩
          obtain ⟨Q0', hQ0'', hQ0le⟩ := hJ1q hJeq1'
          rw [hQ0] at hQ0''; cases hQ0''; exact le_trans hQ1le hQ0le
        refine hoare_seq hAG_q (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        -- Step 3: `dec k := 0; DB.R1` (`LOOP1` only writes `un[...]`, never `q[1]`! `TAIL` writes `q[J] := Q` or `Q - 1`!)
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun w6 _ ⟨_, hB6, hvt6, hj6, hm6, hJ1q⟩ _ _ _ => ?_
        rw [DB.eR1]
        let InvMS2 (s : PanSemStateFiniteExact 64 σ) : Prop :=
          BaseL s ∧ s.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
          s.locals.lookup (nm "j") = some (.val (.word J)) ∧
          (∃ Q : BitVec 64, s.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ (J.toNat = 1 → Q.toNat ≤ U2.toNat)) ∧
          (J.toNat = 0 → Q1OK s.memory) ∧
          ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ 2
        refine hoare_seq (R := fun r' s => r' = none ∧ InvMS2 s) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_assign fun s _ hs vi hvi _ => ?_
          subst hs; rw [ev_cw] at hvi; cases hvi
          obtain ⟨Q, hQ, hle⟩ := hJ1q
          exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
            (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB6),
            by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hvt6,
            by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hj6,
            ⟨Q, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hQ, hle⟩,
            fun h0 => by show Q1OK w6.memory; rw [hm6]; exact hJeq0 h0,
            0, lk_set_self _ _ _, by decide⟩
        refine hoare_seq (R := fun r' s => r' = none ∧ BaseL s ∧ s.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
            s.locals.lookup (nm "j") = some (.val (.word J)) ∧
            (∃ Q : BitVec 64, s.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ (J.toNat = 1 → Q.toNat ≤ U2.toNat)) ∧
            (J.toNat = 0 → Q1OK s.memory)) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_pre (P := InvMS2) ?_ fun _ _ h => h.2
          refine hoare_while (fun _ h => h) ?_ fun s _ ⟨hB', hvt', hj', hq', hq0', _⟩ _ => ⟨rfl, hB', hvt', hj', hq', hq0'⟩
          -- `DB.B1`: writes only `un[i + j]` (`W + 8*(i+j)` with `i + j ≤ 2`, disjoint from `W + 224`)!
          refine hoare_dec_res (fun _ t m h =>
              ⟨fun hn => let ⟨hb, hvt', hj', ⟨Q, hQ, hQl⟩, hq0', I, hi, hle⟩ := h.1 hn;
                  ⟨hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hb,
                   by rw [lk_res_ne _ _ (by decide)]; exact hvt', by rw [lk_res_ne _ _ (by decide)]; exact hj',
                   ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                   hq0', I, by rw [lk_res_ne _ _ (by decide)]; exact hi, hle⟩,
               fun hc => let ⟨hb, hvt', hj', ⟨Q, hQ, hQl⟩, hq0', I, hi, hle⟩ := h.2.1 hc;
                  ⟨hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hb,
                   by rw [lk_res_ne _ _ (by decide)]; exact hvt', by rw [lk_res_ne _ _ (by decide)]; exact hj',
                   ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                   hq0', I, by rw [lk_res_ne _ _ (by decide)]; exact hi, hle⟩,
               fun hb => let ⟨Q, hQ, hQl⟩ := (h.2.2.1 hb).2.2.2.2.1;
                 ⟨(h.2.2.1 hb).1, hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (h.2.2.1 hb).2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.1 hb).2.2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.1 hb).2.2.2.1,
                 ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                 (h.2.2.1 hb).2.2.2.2.2⟩,
               fun v hr => let ⟨Q, hQ, hQl⟩ := (h.2.2.2 v hr).2.2.2.2.1;
                 ⟨(h.2.2.2 v hr).1, hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (h.2.2.2 v hr).2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.2 v hr).2.2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.2 v hr).2.2.2.1,
                 ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                 (h.2.2.2 v hr).2.2.2.2.2⟩⟩)
            fun s _ ⟨⟨hB', hvt', hj', hq', hq0', I, hi, hI2⟩, hc⟩ vp _ _ => ?_
          obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
          rw [ev_var_v hi] at hx; cases hx; rw [ev_var_v hB'.2.2.2.2.2.2.1] at hy; cases hy
          have hIlt : I.toNat < 2 := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
          refine hoare_dec_res (fun _ t m h =>
              ⟨fun hn => let ⟨hb, hvt', hj', ⟨Q, hQ, hQl⟩, hq0', I', hi', hle⟩ := h.1 hn;
                  ⟨hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hb,
                   by rw [lk_res_ne _ _ (by decide)]; exact hvt', by rw [lk_res_ne _ _ (by decide)]; exact hj',
                   ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                   hq0', I', by rw [lk_res_ne _ _ (by decide)]; exact hi', hle⟩,
               fun hc => let ⟨hb, hvt', hj', ⟨Q, hQ, hQl⟩, hq0', I', hi', hle⟩ := h.2.1 hc;
                  ⟨hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hb,
                   by rw [lk_res_ne _ _ (by decide)]; exact hvt', by rw [lk_res_ne _ _ (by decide)]; exact hj',
                   ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                   hq0', I', by rw [lk_res_ne _ _ (by decide)]; exact hi', hle⟩,
               fun hb => let ⟨Q, hQ, hQl⟩ := (h.2.2.1 hb).2.2.2.2.1;
                 ⟨(h.2.2.1 hb).1, hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (h.2.2.1 hb).2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.1 hb).2.2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.1 hb).2.2.2.1,
                 ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                 (h.2.2.1 hb).2.2.2.2.2⟩,
               fun v hr => let ⟨Q, hQ, hQl⟩ := (h.2.2.2 v hr).2.2.2.2.1;
                 ⟨(h.2.2.2 v hr).1, hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (h.2.2.2 v hr).2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.2 v hr).2.2.1,
                 by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.2 v hr).2.2.2.1,
                 ⟨Q, by rw [lk_res_ne _ _ (by decide)]; exact hQ, hQl⟩,
                 (h.2.2.2 v hr).2.2.2.2.2⟩⟩)
            fun s1 _ hs1 vt _ _ => ?_
          subst hs1
          refine hoare_seq (R := fun r' s' => r' = none ∧ BaseL s' ∧ s'.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
              s'.locals.lookup (nm "j") = some (.val (.word J)) ∧
              (∃ Q : BitVec 64, s'.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ (J.toNat = 1 → Q.toNat ≤ U2.toNat)) ∧
              (J.toNat = 0 → Q1OK s'.memory) ∧
              s'.locals.lookup (nm "i") = some (.val (.word I))) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_store fun s2 _ hs2 wa val' _ hwa hval' hst => ?_
            subst hs2
            obtain ⟨_, _, _, _, rfl⟩ := Spec.Inv.ev_and2_inv hval'
            have hun' : (setVarHOLFinite (nm "t") vt (setVarHOLFinite (nm "p") vp s)).locals.lookup (nm "un") = some (.val (.word (W + 0#64))) := by
              rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hB'.2.2.2.2.2.2.2.1
            have hi' : (setVarHOLFinite (nm "t") vt (setVarHOLFinite (nm "p") vp s)).locals.lookup (nm "i") = some (.val (.word I)) := by
              rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hi
            have hj'' : (setVarHOLFinite (nm "t") vt (setVarHOLFinite (nm "p") vp s)).locals.lookup (nm "j") = some (.val (.word J)) := by
              rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hj'
            rw [ev_add2 (ev_var_v hun') (ev_mul2 (ev_add2 (ev_var_v hi') (ev_var_v hj'')) (ev_cw _ 8))] at hwa; cases hwa
            have hij : (I + J).toNat = I.toNat + J.toNat := by rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
            rw [mul8_off W 0 (by omega), hij] at hst; simp only [Nat.zero_add] at hst
            rw [store_word hst]
            obtain ⟨Q, hQ, hQl⟩ := hq'
            exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
              (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB'),
              by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hvt', hj'',
              ⟨Q, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hQ, hQl⟩,
              fun h0 => by
                have hne := off_ne (W := W) (a := 224) (b := 8 * (I.toNat + J.toNat)) (by decide) (by omega) (by omega)
                unfold Q1OK; rw [rd_upd, if_neg hne]; exact hq0' h0, hi'⟩
          refine hoare_seq (R := fun r' s' => r' = none ∧ BaseL s' ∧ s'.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
              s'.locals.lookup (nm "j") = some (.val (.word J)) ∧
              (∃ Q : BitVec 64, s'.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ (J.toNat = 1 → Q.toNat ≤ U2.toNat)) ∧
              (J.toNat = 0 → Q1OK s'.memory) ∧
              s'.locals.lookup (nm "i") = some (.val (.word I))) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_assign fun s2 _ ⟨_, hB2, hvt2, hj2, ⟨Q, hQ, hQl⟩, hq02, hi2⟩ _ _ _ =>
              ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB2,
                by rw [lk_set_ne _ _ (by decide)]; exact hvt2, by rw [lk_set_ne _ _ (by decide)]; exact hj2,
                ⟨Q, by rw [lk_set_ne _ _ (by decide)]; exact hQ, hQl⟩,
                hq02, by rw [lk_set_ne _ _ (by decide)]; exact hi2⟩
          · refine hoare_assign fun s2 _ ⟨_, hB2, hvt2, hj2, ⟨Q, hQ, hQl⟩, hq02, hi2⟩ val' hval' _ => ?_
            rw [ev_add2 (ev_var_v hi2) (ev_cw _ 1)] at hval'; cases hval'
            have hadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
              rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
            refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB2,
              by rw [lk_set_ne _ _ (by decide)]; exact hvt2, by rw [lk_set_ne _ _ (by decide)]; exact hj2,
              ⟨Q, by rw [lk_set_ne _ _ (by decide)]; exact hQ, hQl⟩,
              hq02, I + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩, by simp, by simp, by simp⟩
        -- `dec tt := ujn - k; DB.TAIL`
        refine hoare_dec_res (hInvJ2_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          fun w7 _ ⟨_, hB7, hvt7, hj7, hq7, hq07⟩ vtt hvtt _ => ?_
        obtain ⟨wtt1, wtt2, _, _, rfl⟩ := Spec.Inv.ev_sub2_inv hvtt
        set wtt := wtt1 - wtt2
        have hExit : ∀ (s : PanSemStateFiniteExact 64 σ), BaseL s →
            s.locals.lookup (nm "vtop") = some (.val (.word VT)) →
            s.locals.lookup (nm "j") = some (.val (.word J)) →
            Q1OK s.memory → InvJ2 s := fun s hBs hvts hjs hq1 =>
          ⟨hBs, hvts, J, hjs, by omega, fun h => by omega, fun _ => hq1⟩
        obtain ⟨c_tail, hc_tail⟩ := DB.eTAIL
        rw [hc_tail]
        refine hoare_ite ?_ ?_
        · -- Add-back branch (`tt <s 0`): stores `q[J] := Q - 1`, then `LOOP2` only writes `un[...]`, then stores `un[J + 2]`!
          rw [DB.eTA]
          refine hoare_seq (R := fun r' s => r' = none ∧ BaseL s ∧ s.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
              s.locals.lookup (nm "j") = some (.val (.word J)) ∧ Q1OK s.memory) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_store fun s _ ⟨hs, _⟩ wa val' _ hwa hval' hst => ?_
            subst hs
            obtain ⟨Q, hQ, hQle'⟩ := hq7
            have hq_l : (setVarHOLFinite (nm "tt") (.val (.word wtt)) w7).locals.lookup (nm "qhat") = some (.val (.word Q)) := by
              rw [lk_set_ne _ _ (by decide)]; exact hQ
            rw [ev_sub2 (ev_var_v hq_l) (ev_cw _ 1)] at hval'; cases hval'
            have hq_s : (setVarHOLFinite (nm "tt") (.val (.word wtt)) w7).locals.lookup (nm "q") = some (.val (.word (W + 216#64))) := by
              rw [lk_set_ne _ _ (by decide)]; exact hB7.2.1
            have hj_s : (setVarHOLFinite (nm "tt") (.val (.word wtt)) w7).locals.lookup (nm "j") = some (.val (.word J)) := by
              rw [lk_set_ne _ _ (by decide)]; exact hj7
            rw [ev_add2 (ev_var_v hq_s) (ev_mul2 (ev_var_v hj_s) (ev_cw _ 8))] at hwa; cases hwa
            rw [mul8_off W 216 (by omega)] at hst; rw [store_word hst]
            refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB7,
              by rw [lk_set_ne _ _ (by decide)]; exact hvt7, hj_s, ?_⟩
            by_cases hJ1' : J.toNat = 1
            · have hQle := hQle' hJ1'
              unfold Q1OK; rw [hJ1', rd_upd, if_pos rfl]
              rcases Nat.eq_zero_or_pos Q.toNat with hQ0' | hQpos
              · have hQz : Q = 0 := BitVec.eq_of_toNat_eq (by simpa using hQ0')
                subst hQz; exact Or.inl (by decide)
              · exact Or.inr (by rw [toNat_sub1 hQpos]; omega)
            · have hJ0' : J.toNat = 0 := by omega
              unfold Q1OK; rw [hJ0', rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hq07 hJ0'
          refine hoare_seq (R := fun r' s => r' = none ∧ BaseL s ∧ s.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
              s.locals.lookup (nm "j") = some (.val (.word J)) ∧ Q1OK s.memory) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_assign fun s _ ⟨_, hB', hvt', hj', hq1'⟩ _ _ _ =>
              ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB',
                by rw [lk_set_ne _ _ (by decide)]; exact hvt', by rw [lk_set_ne _ _ (by decide)]; exact hj', hq1'⟩
          let InvAB2 (s : PanSemStateFiniteExact 64 σ) : Prop :=
            BaseL s ∧ s.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
            s.locals.lookup (nm "j") = some (.val (.word J)) ∧ Q1OK s.memory ∧
            ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ 2
          refine hoare_seq (R := fun r' s => r' = none ∧ InvAB2 s) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_assign fun s _ ⟨_, hB', hvt', hj', hq1'⟩ vi hvi _ => ?_
            rw [ev_cw] at hvi; cases hvi
            exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB',
              by rw [lk_set_ne _ _ (by decide)]; exact hvt', by rw [lk_set_ne _ _ (by decide)]; exact hj', hq1',
              0, lk_set_self _ _ _, by decide⟩
          refine hoare_seq (R := fun r' s => r' = none ∧ BaseL s ∧ s.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
              s.locals.lookup (nm "j") = some (.val (.word J)) ∧ Q1OK s.memory) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_pre (P := InvAB2) ?_ fun _ _ h => h.2
            refine hoare_while (fun _ h => h) ?_ fun s _ ⟨hB', hvt', hj', hq1', _⟩ _ => ⟨rfl, hB', hvt', hj', hq1'⟩
            refine hoare_dec_res (fun _ t m h =>
                ⟨fun hn => let ⟨hb, hvt', hj', hq1', I, hi, hle⟩ := h.1 hn;
                    ⟨hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hb,
                     by rw [lk_res_ne _ _ (by decide)]; exact hvt', by rw [lk_res_ne _ _ (by decide)]; exact hj', hq1',
                     I, by rw [lk_res_ne _ _ (by decide)]; exact hi, hle⟩,
                 fun hc => let ⟨hb, hvt', hj', hq1', I, hi, hle⟩ := h.2.1 hc;
                    ⟨hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hb,
                     by rw [lk_res_ne _ _ (by decide)]; exact hvt', by rw [lk_res_ne _ _ (by decide)]; exact hj', hq1',
                     I, by rw [lk_res_ne _ _ (by decide)]; exact hi, hle⟩,
                 fun hb => ⟨(h.2.2.1 hb).1, hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (h.2.2.1 hb).2.1,
                   by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.1 hb).2.2.1,
                   by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.1 hb).2.2.2.1, (h.2.2.1 hb).2.2.2.2⟩,
                 fun v hr => ⟨(h.2.2.2 v hr).1, hBase_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (h.2.2.2 v hr).2.1,
                   by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.2 v hr).2.2.1,
                   by rw [lk_res_ne _ _ (by decide)]; exact (h.2.2.2 v hr).2.2.2.1, (h.2.2.2 v hr).2.2.2.2⟩⟩)
              fun s _ ⟨⟨hB', hvt', hj', hq1', I, hi, hI2⟩, hc⟩ vt2 _ _ => ?_
            obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
            rw [ev_var_v hi] at hx; cases hx; rw [ev_var_v hB'.2.2.2.2.2.2.1] at hy; cases hy
            have hIlt : I.toNat < 2 := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
            refine hoare_seq (R := fun r' s' => r' = none ∧ BaseL s' ∧ s'.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
                s'.locals.lookup (nm "j") = some (.val (.word J)) ∧ Q1OK s'.memory ∧ s'.locals.lookup (nm "i") = some (.val (.word I))) ?_
              (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
            · refine hoare_store fun s1 _ hs1 wa val' _ hwa hval' hst => ?_
              subst hs1
              obtain ⟨_, _, _, _, rfl⟩ := Spec.Inv.ev_and2_inv hval'
              have hun' : (setVarHOLFinite (nm "t2") vt2 s).locals.lookup (nm "un") = some (.val (.word (W + 0#64))) := by
                rw [lk_set_ne _ _ (by decide)]; exact hB'.2.2.2.2.2.2.2.1
              have hi' : (setVarHOLFinite (nm "t2") vt2 s).locals.lookup (nm "i") = some (.val (.word I)) := by
                rw [lk_set_ne _ _ (by decide)]; exact hi
              have hj'' : (setVarHOLFinite (nm "t2") vt2 s).locals.lookup (nm "j") = some (.val (.word J)) := by
                rw [lk_set_ne _ _ (by decide)]; exact hj'
              rw [ev_add2 (ev_var_v hun') (ev_mul2 (ev_add2 (ev_var_v hi') (ev_var_v hj'')) (ev_cw _ 8))] at hwa; cases hwa
              have hij : (I + J).toNat = I.toNat + J.toNat := by rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
              rw [mul8_off W 0 (by omega), hij] at hst; simp only [Nat.zero_add] at hst
              rw [store_word hst]
              exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB',
                by rw [lk_set_ne _ _ (by decide)]; exact hvt', hj'',
                by unfold Q1OK; rw [rd_upd, if_neg (off_ne (by decide) (by omega) (by omega))]; exact hq1', hi'⟩
            refine hoare_seq (R := fun r' s' => r' = none ∧ BaseL s' ∧ s'.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
                s'.locals.lookup (nm "j") = some (.val (.word J)) ∧ Q1OK s'.memory ∧ s'.locals.lookup (nm "i") = some (.val (.word I))) ?_
              (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
            · refine hoare_assign fun s1 _ ⟨_, hB1, hvt1, hj1, hq1', hi1⟩ _ _ _ =>
                ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB1,
                  by rw [lk_set_ne _ _ (by decide)]; exact hvt1, by rw [lk_set_ne _ _ (by decide)]; exact hj1, hq1',
                  by rw [lk_set_ne _ _ (by decide)]; exact hi1⟩
            · refine hoare_assign fun s1 _ ⟨_, hB1, hvt1, hj1, hq1', hi1⟩ val' hval' _ => ?_
              rw [ev_add2 (ev_var_v hi1) (ev_cw _ 1)] at hval'; cases hval'
              have hadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
                rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
              refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB1,
                by rw [lk_set_ne _ _ (by decide)]; exact hvt1, by rw [lk_set_ne _ _ (by decide)]; exact hj1, hq1',
                I + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩, by simp, by simp, by simp⟩
          · refine hoare_store fun s _ ⟨_, hB', hvt', hj', hq1'⟩ wa val' _ hwa hval' hst => ?_
            obtain ⟨_, _, _, _, rfl⟩ := Spec.Inv.ev_and2_inv hval'
            rw [ev_add2 (ev_var_v hB'.2.2.2.2.2.2.2.1) (ev_mul2 (ev_add2 (ev_var_v hj') (ev_var_v hB'.2.2.2.2.2.2.1)) (ev_cw _ 8))] at hwa; cases hwa
            have hjn : (J + 2 : BitVec 64).toNat = J.toNat + 2 := by rw [BitVec.toNat_add]; simp; omega
            rw [mul8_off W 0 (by rw [hjn]; omega), hjn] at hst; simp only [Nat.zero_add] at hst
            rw [store_word hst]
            refine ⟨fun _ => hExit _ hB' hvt' hj' (by unfold Q1OK; rw [rd_upd, if_neg (off_ne (by decide) (by omega) (by omega))]; exact hq1'),
              by simp, by simp, by simp⟩
        · -- Else branch (`¬ (tt <s 0)`): stores `q[J] := Q`, then `un[J + 2] := tt`!
          refine hoare_seq (R := fun r' s => r' = none ∧ BaseL s ∧ s.locals.lookup (nm "vtop") = some (.val (.word VT)) ∧
              s.locals.lookup (nm "j") = some (.val (.word J)) ∧ Q1OK s.memory ∧
              ∃ TT : BitVec 64, s.locals.lookup (nm "tt") = some (.val (.word TT))) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_store fun s _ ⟨hs, _⟩ wa val' _ hwa hval' hst => ?_
            subst hs
            obtain ⟨Q, hQ, hQle'⟩ := hq7
            have hq_l : (setVarHOLFinite (nm "tt") (.val (.word wtt)) w7).locals.lookup (nm "qhat") = some (.val (.word Q)) := by
              rw [lk_set_ne _ _ (by decide)]; exact hQ
            rw [ev_var_v hq_l] at hval'; cases hval'
            have hq_s : (setVarHOLFinite (nm "tt") (.val (.word wtt)) w7).locals.lookup (nm "q") = some (.val (.word (W + 216#64))) := by
              rw [lk_set_ne _ _ (by decide)]; exact hB7.2.1
            have hj_s : (setVarHOLFinite (nm "tt") (.val (.word wtt)) w7).locals.lookup (nm "j") = some (.val (.word J)) := by
              rw [lk_set_ne _ _ (by decide)]; exact hj7
            rw [ev_add2 (ev_var_v hq_s) (ev_mul2 (ev_var_v hj_s) (ev_cw _ 8))] at hwa; cases hwa
            rw [mul8_off W 216 (by omega)] at hst; rw [store_word hst]
            refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB7,
              by rw [lk_set_ne _ _ (by decide)]; exact hvt7, hj_s, ?_, _, lk_set_self _ _ _⟩
            by_cases hJ1' : J.toNat = 1
            · unfold Q1OK; rw [hJ1', rd_upd, if_pos rfl]; exact Or.inr (hQle' hJ1')
            · have hJ0' : J.toNat = 0 := by omega
              unfold Q1OK; rw [hJ0', rd_upd, if_neg (off_ne (by decide) (by decide) (by decide))]; exact hq07 hJ0'
          · refine hoare_store fun s _ ⟨_, hB', hvt', hj', hq1', TT, htt'⟩ wa val' _ hwa hval' hst => ?_
            rw [ev_var_v htt'] at hval'; cases hval'
            rw [ev_add2 (ev_var_v hB'.2.2.2.2.2.2.2.1) (ev_mul2 (ev_add2 (ev_var_v hj') (ev_var_v hB'.2.2.2.2.2.2.1)) (ev_cw _ 8))] at hwa; cases hwa
            have hjn : (J + 2 : BitVec 64).toNat = J.toNat + 2 := by rw [BitVec.toNat_add]; simp; omega
            rw [mul8_off W 0 (by rw [hjn]; omega), hjn] at hst; simp only [Nat.zero_add] at hst
            rw [store_word hst]
            refine ⟨fun _ => hExit _ hB' hvt' hj' (by unfold Q1OK; rw [rd_upd, if_neg (off_ne (by decide) (by omega) (by omega))]; exact hq1'),
              by simp, by simp, by simp⟩
      · have hJ0 : J.toNat = 0 := by
          have := cmp_val_false hc (ev_cw _ 0) (ev_var_v hj)
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat,
            show (0 : BitVec 64).toNat = 0 from rfl] at this; omega
        exact ⟨rfl, hB, hq1le (by omega)⟩
    -- Final `dmc9`: zeroes `q[2]`, writes `r[0..1]`, returns `0` — never touches `q[1]` (`W + 224`)!
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ Q1OK w.memory ∧
        ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ 2 ≤ J.toNat) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ ⟨_, hB, hq1⟩ vj hvj _ => ?_
      rw [ev_add2 (ev_sub2 (ev_var_v hB.2.2.2.2.1) (ev_var_v hB.2.2.2.2.2.2.1)) (ev_cw _ 1)] at hvj; cases hvj
      exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
        hq1, 2, lk_set_self _ _ _, le_rfl⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ Q1OK w.memory) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := fun w => BaseL w ∧ Q1OK w.memory ∧
          ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ 2 ≤ J.toNat) ?_ fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ (fun _ _ ⟨hB, hq1, _⟩ _ => ⟨rfl, hB, hq1⟩)
      refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ Q1OK w.memory ∧
          ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ 2 ≤ J.toNat ∧ J.toNat < 3) ?_
        (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_store fun w _ ⟨⟨hB, hq1, J, hj, hJ2⟩, hc⟩ wa val' _ hwa hval' hst => ?_
        rw [ev_cw] at hval'; cases hval'
        obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
        rw [ev_var_v hj] at hx; cases hx; rw [ev_var_v hB.2.2.2.2.1] at hy; cases hy
        have hJlt : J.toNat < 3 := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
        rw [ev_add2 (ev_var_v hB.2.1) (ev_mul2 (ev_var_v hj) (ev_cw _ 8))] at hwa; cases hwa
        rw [mul8_off W 216 (by omega)] at hst; rw [store_word hst]
        exact ⟨rfl, hB, by unfold Q1OK; rw [rd_upd, if_neg (off_ne (by decide) (by omega) (by omega))]; exact hq1, J, hj, hJ2, hJlt⟩
      · refine hoare_assign fun w _ ⟨_, hB, hq1, J, hj, hJ2, hJlt⟩ vj hvj _ => ?_
        rw [ev_add2 (ev_var_v hj) (ev_cw _ 1)] at hvj; cases hvj
        have hadd : (J + BitVec.ofNat 64 1).toNat = J.toNat + 1 := by rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
        refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
          hq1, J + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩, by simp, by simp, by simp⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ Q1OK w.memory ∧
        ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I))) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ ⟨_, hB, hq1⟩ vi hvi _ => ?_
      rw [ev_cw] at hvi; cases hvi
      exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
        hq1, 0, lk_set_self _ _ _⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ Q1OK w.memory) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := fun w => BaseL w ∧ Q1OK w.memory ∧ ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I))) ?_
        fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ (fun _ _ ⟨_, hq1, _⟩ _ => ⟨rfl, hq1⟩)
      refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ Q1OK w.memory ∧
          ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat < 2) ?_
        (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_store fun w _ ⟨⟨hB, hq1, I, hi⟩, hc⟩ wa val' _ hwa hval' hst => ?_
        obtain ⟨_, _, _, _, rfl⟩ := ev_or2_inv hval'
        obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
        rw [ev_var_v hi] at hx; cases hx; rw [ev_var_v hB.2.2.2.2.2.2.1] at hy; cases hy
        have hIlt : I.toNat < 2 := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
        rw [ev_add2 (ev_var_v hB.2.2.1) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hwa; cases hwa
        rw [mul8_off W 352 (by omega)] at hst; rw [store_word hst]
        exact ⟨rfl, hB, by unfold Q1OK; rw [rd_upd, if_neg (off_ne (by decide) (by omega) (by omega))]; exact hq1, I, hi, hIlt⟩
      · refine hoare_assign fun w _ ⟨_, hB, hq1, I, hi, hIlt⟩ vi hvi _ => ?_
        rw [ev_add2 (ev_var_v hi) (ev_cw _ 1)] at hvi; cases hvi
        refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
          hq1, I + BitVec.ofNat 64 1, lk_set_self _ _ _⟩, by simp, by simp, by simp⟩
    · exact hoare_return fun w _ ⟨_, hq1⟩ _ _ _ _ => hq1
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-- `digits_divmod(W+424, 8, [d0, 0, 0, 0])` when `2^32 ≤ d0 < 2^64` and `2^64 ≤ wn a < 2^96`:
    `dsum q < wn a / 2^32 + 2^32`. -/
theorem dd_m3_n2_spec : FunSpec σ guestCtx (nm "digits_divmod") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (W d0 a0 a1 : BitVec 64),
      vs = [.val (.word (W + BitVec.ofNat 64 424)), .val (.word 8), wv [d0, 0, 0, 0]] →
      s.globals.lookup (nm "u256_ws") = some (.val (.word W)) →
      2 ^ 32 ≤ d0.toNat → 0 < a1.toNat → a1.toNat < 2 ^ 32 →
      (∀ k, k < 8 → rd s.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, 0, 0] k) →
      t.globals = s.globals ∧
      (∀ k, k < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
      dsum t.memory (W + BitVec.ofNat 64 216) 8 < wn [a0, a1, 0, 0] / 2 ^ 32 + 2 ^ 32) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv W d0 a0 a1 hvs hW0 hd32 ha1pos ha1lt hU0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, _, heqv, _, _, _, hu0, hm0, hd0⟩ := Spec.lookupCode_three code_digits_divmod (by decide) (by decide) (by decide) hl
  rw [hvs] at heqv; simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl, rfl⟩ := heqv; subst hv
  have hu : s0.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by rw [hloc]; exact hu0
  have hm : s0.locals.lookup (nm "m") = some (.val (.word 8)) := by rw [hloc]; exact hm0
  have hd : s0.locals.lookup (nm "d") = some (wv [d0, 0, 0, 0]) := by rw [hloc]; exact hd0
  have hd_dig1 : (digit [d0, 0, 0, 0] 1).toNat = d0.toNat / 2 ^ 32 := by
    simp only [digit, List.getD, List.getElem?_cons_zero, Option.getD_some,
      show (1 / 2 : Nat) = 0 from rfl, show (1 % 2 = 0) = False by decide, ite_false]
    rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
  have hd_dig_hi : ∀ k, 2 ≤ k → k < 8 → digit [d0, 0, 0, 0] k = 0 := by
    intro k hk2 hk8
    have : k = 2 ∨ k = 3 ∨ k = 4 ∨ k = 5 ∨ k = 6 ∨ k = 7 := by omega
    rcases this with rfl | rfl | rfl | rfl | rfl | rfl <;> simp [digit, MemSafe.Helpers.mask32]
  have ha_dig2 : (digit [a0, a1, 0, 0] 2).toNat = a1.toNat := by
    simp only [digit, List.getD, MemSafe.Helpers.mask32, List.getElem?_cons_succ, List.getElem?_cons_zero,
      Option.getD_some, show (2 / 2 : Nat) = 1 from rfl, show (2 % 2 = 0) = True by decide, ite_true]
    rw [BitVec.toNat_and, show (BitVec.ofNat 64 4294967295).toNat = 2 ^ 32 - 1 from rfl,
      Nat.and_two_pow_sub_one_eq_mod, Nat.mod_eq_of_lt ha1lt]
  have ha_dig_hi : ∀ k, 3 ≤ k → k < 8 → digit [a0, a1, 0, 0] k = 0 := by
    intro k hk3 hk8
    have : k = 3 ∨ k = 4 ∨ k = 5 ∨ k = 6 ∨ k = 7 := by omega
    rcases this with rfl | rfl | rfl | rfl | rfl
    · simp only [digit, List.getD, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.getD_some,
        show (3 / 2 : Nat) = 1 from rfl, show (3 % 2 = 0) = False by decide, ite_false]
      apply BitVec.eq_of_toNat_eq; rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow, Nat.div_eq_of_lt ha1lt]; rfl
    · simp [digit, MemSafe.Helpers.mask32]
    · simp [digit, MemSafe.Helpers.mask32]
    · simp [digit, MemSafe.Helpers.mask32]
    · simp [digit, MemSafe.Helpers.mask32]
  have hfin : Hoare σ guestCtx (fun u => u = s0) ddBody (fun r' t => ∀ v', r' = some (.returned v') →
      t.globals = s0.globals ∧
      (∀ k, k < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
      dsum t.memory (W + BitVec.ofNat 64 216) 8 < wn [a0, a1, 0, 0] / 2 ^ 32 + 2 ^ 32) := by
    unfold ddBody
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu1 vq hvq _ => ?_
    subst u
    have hgw : ∀ st : PanSemStateFiniteExact 64 σ, st.globals = s0.globals →
        ev st (.var .global (nm "u256_ws")) = some (.val (.word W)) := fun st hst => by
      simp only [ev, evalHOLExact]; rw [hst]; exact hW0
    rw [ev_add2 (hgw _ rfl) (ev_cw _ 216)] at hvq; cases hvq
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu2 vr hvr _ => ?_
    subst hu2; rw [ev_add2 (hgw (setVarHOLFinite _ _ _) rfl) (ev_cw _ 352)] at hvr; cases hvr
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu3 vv hvv _ => ?_
    subst hu3; rw [ev_add2 (hgw (setVarHOLFinite _ _ (setVarHOLFinite _ _ _)) rfl) (ev_cw _ 560)] at hvv; cases hvv
    refine hoare_seq (R := fun r' u => r' = none ∧ u.globals = s0.globals ∧
        u.locals = (setVarHOLFinite (nm "v") (.val (.word (W + BitVec.ofNat 64 560)))
          (setVarHOLFinite (nm "r") (.val (.word (W + BitVec.ofNat 64 352)))
            (setVarHOLFinite (nm "q") (.val (.word (W + BitVec.ofNat 64 216))) s0))).locals ∧
        (∀ k, k < 8 → rd u.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, 0, 0] k) ∧
        (∀ k, k < 8 → rd u.memory (W + BitVec.ofNat 64 (560 + 8 * k)) = digit [d0, 0, 0, 0] k)) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void u2d_full fun u _ hu4 avs havs callee rv st hsp => ?_
      have hv_lk : u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by rw [hu4]; exact lk_set_self _ _ _
      have hd_lk : u.locals.lookup (nm "d") = some (wv [d0, 0, 0, 0]) := by
        rw [hu4, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hd
      rw [evs_cons (ev_lv_v hv_lk) (evs_cons (ev_lv_v hd_lk) evs_nil)] at havs; cases havs; subst hu4
      obtain ⟨hgst, hdigv, hfrv⟩ := hsp rv rfl (W + BitVec.ofNat 64 560) [d0, 0, 0, 0] rfl rfl
      refine ⟨rfl, hgst, rfl, fun k hk => ?_, fun k hk => by rw [← add_off_eq]; exact hdigv k hk⟩
      rw [hfrv _ (fun j hj => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hU0 k hk
    -- `decCall n := digits_len(v, 8)` → `N' = 2`!
    refine hoare_decCall_mg dl_exact (fun _ _ _ h => h) fun u _ ⟨_, hgu, hlocu, hUu, hVu⟩ avs havs callee vn st hsp _ => ?_
    have hv_lk : u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by rw [hlocu]; exact lk_set_self _ _ _
    rw [evs_cons (ev_lw hv_lk) (evs_cons (ev_cw _ 8) evs_nil)] at havs; cases havs
    obtain ⟨hmst, hgst, N', rfl, hN'8, hN'zr, hN'nz⟩ := hsp vn rfl (W + BitVec.ofNat 64 560) 8 rfl (by decide)
    simp only [callEntryStateHOLFinite, show (8 : BitVec 64).toNat = 8 from rfl] at hmst hgst hN'8 hN'zr hN'nz
    have hN'2 : N' = 2 := by
      apply BitVec.eq_of_toNat_eq; show N'.toNat = 2
      have hge : 2 ≤ N'.toNat := by
        by_contra hlt
        have hz := hN'zr 1 (by omega) (by decide)
        rw [add_off_eq, hVu 1 (by decide)] at hz
        have := congrArg BitVec.toNat hz; rw [hd_dig1] at this; simp at this; omega
      have hle : N'.toNat ≤ 2 := by
        by_contra hgt
        have hnz := hN'nz (by omega)
        rw [add_off_eq, hVu (N'.toNat - 1) (by omega)] at hnz
        exact hnz (hd_dig_hi (N'.toNat - 1) (by omega) (by omega))
      omega
    subst hN'2
    -- `decCall mm := digits_len(u, m)` → `MM = 3`!
    refine hoare_decCall_mg dl_exact (fun _ _ _ h => h) fun u1 _ hu1 avs havs callee vmm st1 hsp1 _ => ?_
    subst hu1
    have hu_lk : (setVarHOLFinite (nm "n") (.val (.word 2)) { st with locals := u.locals }).locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
      rw [lk_set_ne _ _ (by decide), hlocu, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu
    have hm_lk : (setVarHOLFinite (nm "n") (.val (.word 2)) { st with locals := u.locals }).locals.lookup (nm "m") = some (.val (.word 8)) := by
      rw [lk_set_ne _ _ (by decide), hlocu, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hm
    rw [evs_cons (ev_lw hu_lk) (evs_cons (ev_lw hm_lk) evs_nil)] at havs; cases havs
    obtain ⟨hmst1, hgst1, MM, rfl, hMM8, hMMzr, hMMnz⟩ := hsp1 vmm rfl (W + BitVec.ofNat 64 424) 8 rfl (by decide)
    simp only [callEntryStateHOLFinite, setVarHOLFinite, show (8 : BitVec 64).toNat = 8 from rfl] at hmst1 hgst1 hMM8 hMMzr hMMnz
    have hMM3 : MM = 3 := by
      apply BitVec.eq_of_toNat_eq; show MM.toNat = 3
      have hge : 3 ≤ MM.toNat := by
        by_contra hlt
        have hz := hMMzr 2 (by omega) (by decide)
        rw [hmst, add_off_eq, hUu 2 (by decide)] at hz
        have := congrArg BitVec.toNat hz; rw [ha_dig2] at this; simp at this; omega
      have hle : MM.toNat ≤ 3 := by
        by_contra hgt
        have hnz := hMMnz (by omega)
        rw [hmst, add_off_eq, hUu (MM.toNat - 1) (by omega)] at hnz
        exact hnz (ha_dig_hi (MM.toNat - 1) (by omega) (by omega))
      omega
    subst hMM3
    refine hoare_dec_mg (fun _ _ _ h => h) fun u2 _ hu2 vi hvi _ => ?_
    subst hu2; rw [ev_cw] at hvi; cases hvi
    set s2 := setVarHOLFinite (nm "i") (.val (.word 0#64)) (setVarHOLFinite (nm "mm") (.val (.word 3))
      { st1 with locals := (setVarHOLFinite (nm "n") (.val (.word 2)) { st with locals := u.locals }).locals })
    have hs2_g : s2.globals = s0.globals := hgst1.trans (hgst.trans hgu)
    have hs2_m : s2.memory = u.memory := hmst1.trans hmst
    have hs2_q : s2.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
      simp (disch := decide) only [s2, lk_set_ne, lk_set_self, hlocu]
    have hs2_r : s2.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) := by
      simp (disch := decide) only [s2, lk_set_ne, lk_set_self, hlocu]
    have hs2_v : s2.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
      simp (disch := decide) only [s2, lk_set_ne, lk_set_self, hlocu]
    have hs2_u : s2.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
      simp (disch := decide) only [s2, lk_set_ne, lk_set_self, hlocu]; exact hu
    have hs2_n : s2.locals.lookup (nm "n") = some (.val (.word 2)) := by
      simp (disch := decide) only [s2, lk_set_ne, lk_set_self]
    have hs2_mm : s2.locals.lookup (nm "mm") = some (.val (.word 3)) := by
      simp (disch := decide) only [s2, lk_set_ne, lk_set_self]
    have hs2_i : s2.locals.lookup (nm "i") = some (.val (.word 0)) := lk_set_self _ _ _
    unfold ddTail
    -- Zero `q[0..15]`, keeping `u[0..7]` and `v[0..7]`!
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, 0, 0] j) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (560 + 8 * j)) = digit [d0, 0, 0, 0] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_conseq (ddZero_spec (b := "q") (K := 16) (by decide) (by decide) (s0 := s2) (B := W + BitVec.ofNat 64 216))
        (fun w _ hw => by subst hw; exact ⟨rfl, rfl, hs2_q, hs2_i, fun _ _ => rfl⟩)
        fun r' w _ _ ⟨hr', hg', hzq, hfr, hoth⟩ => ⟨hr', hg'.trans hs2_g,
          fun j hj => by rw [← add_off_eq]; exact hzq j hj,
          fun j hj => by
            rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega)), hs2_m]; exact hUu j hj,
          fun j hj => by
            rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega)), hs2_m]; exact hVu j hj,
          hoth⟩
    -- `if mm <+ n` is FALSE (`3 < 2` is false!)
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, 0, 0] j) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (560 + 8 * j)) = digit [d0, 0, 0, 0] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite ?_ (hoare_skip fun w _ ⟨⟨_, hgw, hzq, hUw, hVw, hoth⟩, _⟩ => ⟨rfl, hgw, hzq, hUw, hVw, hoth⟩)
      intro w _ ⟨⟨_, _, _, _, _, hoth⟩, hc⟩ _
      exfalso; obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
      rw [ev_lw ((hoth _ (by decide)).trans hs2_mm)] at hx; cases hx
      rw [ev_lw ((hoth _ (by decide)).trans hs2_n)] at hy; cases hy
      simp [wordCmpHOL] at hxy
    -- `i := 0; ddZero "r" 8; divmnu(q, r, u, 3, v, 2); digits_to_u256(r)`
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        w.locals.lookup (nm "i") = some (.val (.word 0)) ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, 0, 0] j) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (560 + 8 * j)) = digit [d0, 0, 0, 0] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ ⟨_, hgw, hzq, hUw, hVw, hoth⟩ vi hvi _ => ?_
      rw [ev_cw] at hvi; cases hvi
      exact ⟨rfl, hgw, lk_set_self _ _ _, hzq, hUw, hVw, fun n hn => by rw [lk_set_ne _ _ hn.symm]; exact hoth n hn⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, 0, 0] j) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (560 + 8 * j)) = digit [d0, 0, 0, 0] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · intro w hw ⟨_, hgw, hiw, hzq, hUw, hVw, hoth⟩ hgood
      have hzr := ddZero_spec (b := "r") (K := 8) (by decide) (by decide) (s0 := w) (B := W + BitVec.ofNat 64 352)
        w hw ⟨rfl, rfl, (hoth _ (by decide)).trans hs2_r, hiw, fun _ _ => rfl⟩ hgood
      obtain ⟨hr', hg', _, hfr, hoth'⟩ := hzr
      refine ⟨hr', hg'.trans hgw,
        fun j hj => by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hzq j hj,
        fun j hj => by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hUw j hj,
        fun j hj => by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hVw j hj,
        fun n hn => (hoth' n hn).trans (hoth n hn)⟩
    -- `call divmnu(q, r, u, 3, v, 2)`: combine `divmnu_big_spec` + `divmnu_m3_n2_q1`!
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ k, k < 8 → (rd w.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
        dsum w.memory (W + BitVec.ofNat 64 216) 8 < wn [a0, a1, 0, 0] / 2 ^ 32 + 2 ^ 32) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void (divmnu_big_spec.and divmnu_m3_n2_q1) fun w _ ⟨_, hg, hzq, hU', hV', hoth⟩ avs havs callee rv st ⟨hbig, hq1⟩ => ?_
      rw [evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_q))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_r))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_u))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_mm))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_v))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_n)) evs_nil)))))] at havs; cases havs
      obtain ⟨hgst2, hqlo, hqhi⟩ := hbig rv rfl W 3 2 rfl (by simp only [callEntryStateHOLFinite]; rw [hg]; exact hW0)
        (by decide) (by decide) (by decide) (fun j hj => by simp only [callEntryStateHOLFinite]; rw [hU' j (by omega)]; exact digit_lt_2_32 _ _)
        (fun j hj => by simp only [callEntryStateHOLFinite]; exact hzq j (by omega))
      simp only [show (3 : BitVec 64).toNat = 3 from rfl, show (2 : BitVec 64).toNat = 2 from rfl] at hqlo hqhi
      have hV1eq : rd (callEntryStateHOLFinite w callee).memory (W + BitVec.ofNat 64 568) = digit [d0, 0, 0, 0] 1 := hV' 1 (by decide)
      have hV0eq : rd (callEntryStateHOLFinite w callee).memory (W + BitVec.ofNat 64 560) = digit [d0, 0, 0, 0] 0 := hV' 0 (by decide)
      have hU2eq : rd (callEntryStateHOLFinite w callee).memory (W + BitVec.ofNat 64 440) = digit [a0, a1, 0, 0] 2 := hU' 2 (by decide)
      have hq1_disj := hq1 rv rfl W rfl (by simp only [callEntryStateHOLFinite]; rw [hg]; exact hW0)
        (fun j hj => by simp only [callEntryStateHOLFinite]; rw [hU' j (by omega)]; exact digit_lt_2_32 _ _)
        (by rw [hV1eq, hd_dig1]; omega) (by rw [hV1eq]; exact digit_lt_2_32 _ _) (by rw [hV0eq]; exact digit_lt_2_32 _ _)
        (fun j hj => by simp only [callEntryStateHOLFinite]; exact hzq j (by omega))
      have hq1_lt32 : (rd st.memory (W + BitVec.ofNat 64 224)).toNat < 2 ^ 32 := hqlo 1 (by decide)
      have hq1_le : (rd st.memory (W + BitVec.ofNat 64 224)).toNat ≤ a1.toNat := by
        rcases hq1_disj with hmax | hle
        · rw [hmax] at hq1_lt32; simp at hq1_lt32
        · rw [hU2eq, ha_dig2] at hle; exact hle
      have hqall32 : ∀ k, k < 8 → (rd st.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32 := fun k hk => by
        by_cases hk1 : k ≤ 1
        · exact hqlo k hk1
        · rw [hqhi k (by omega) hk]; decide
      refine ⟨rfl, hgst2.trans hg, hqall32, ?_⟩
      rw [dsum_extend_zero (k := 2) (by decide) (fun j hj1 hj2 => by rw [add_off_eq]; exact hqhi j (by omega) hj2)]
      simp only [dsum, Nat.zero_add, add_off_eq, show 216 + 8 * 0 = 216 from rfl, show 216 + 8 * 1 = 224 from rfl]
      have hq0_lt : (rd st.memory (W + BitVec.ofNat 64 216)).toNat < 2 ^ 32 := hqlo 0 (by decide)
      have hwn_div : a1.toNat * 2 ^ 32 ≤ wn [a0, a1, 0, 0] / 2 ^ 32 := by
        simp only [wn_four, wn4, show (0 : BitVec 64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero]
        rw [Nat.le_div_iff_mul_le (by decide)]
        have : a1.toNat * 2 ^ 32 * 2 ^ 32 = a1.toNat * 2 ^ 64 := by ring
        omega
      have : (rd st.memory (W + BitVec.ofNat 64 224)).toNat * 2 ^ 32 ≤ a1.toNat * 2 ^ 32 := Nat.mul_le_mul_right _ hq1_le
      omega
    -- tailCall `digits_to_u256(r)`
    refine hoare_tailCall d2u_mem_pres fun w _ ⟨_, hg, hq32, hdlt⟩ _ _ _ r' st2 hsp _ v' hv' => ?_
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
    obtain ⟨hm2, hg2⟩ := hsp (by simp [Good])
    simp only [emptyLocalsHOLFinite, callEntryStateHOLFinite] at hm2 hg2 ⊢
    exact ⟨hg2.trans hg, fun k hk => by rw [hm2]; exact hq32 k hk, by rw [hm2]; exact hdlt⟩
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-- `u256_div([a0, a1, 0, 0], [d0, 0, 0, 0])` with `a1 < 2^32` and `2^32 ≤ d0 ≤ 2^63`:
    `wn q < wn [a0, a1, 0, 0] / 2^32 + 2^32`. -/
theorem funSpec_u256_div_m3_n2 :
    FunSpec σ guestCtx (nm "u256_div") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ a0 a1 d0 : BitVec 64,
        vs = [wv [a0, a1, 0, 0], wv [d0, 0, 0, 0]] →
        a1.toNat < 2 ^ 32 → 2 ^ 32 ≤ d0.toNat → d0.toNat ≤ 2 ^ 63 →
        ∃ q0 q1 q2 q3 : BitVec 64, v = wv [q0, q1, q2, q3] ∧
          wn [q0, q1, q2, q3] < wn [a0, a1, 0, 0] / 2 ^ 32 + 2 ^ 32) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv a0 a1 d0 hvs ha1lt hd32 hd63
  rcases Nat.eq_zero_or_pos a1.toNat with ha10 | ha1pos
  · have ha1z : a1 = 0 := BitVec.eq_of_toNat_eq (by simpa using ha10)
    subst ha1z
    obtain ⟨q0, q1, q2, q3, hveq, hqeq⟩ := funSpec_u256_div_u64_fast vs body callee rs hl s0 hs0 hloc r hr v hv a0 d0 hvs (by omega) hd63
    refine ⟨q0, q1, q2, q3, hveq, ?_⟩
    have hdiv : a0.toNat / d0.toNat ≤ a0.toNat / 2 ^ 32 := Nat.div_le_div_left hd32 (by decide)
    have hwn : wn [a0, 0, 0, 0] = a0.toNat := by simp [wn_four, wn4]
    omega
  · subst hvs; subst hv
    rw [guestCtx_code] at hl
    obtain ⟨rfl, _, _, _, heqv, _, _, ha0', hb0'⟩ := lookupCode_two code_u256_div (by decide) hl
    simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl⟩ := heqv
    have hBody : udivBody = .decCall (nm "qr") (shK 8) (nm "u256_divmod") [lv (nm "a"), lv (nm "b")]
        (.return (.rstruct [.rfield 0 (lv (nm "qr")), .rfield 1 (lv (nm "qr")), .rfield 2 (lv (nm "qr")), .rfield 3 (lv (nm "qr"))])) := by
      unfold udivBody; conv => lhs; cbv
      conv => rhs; cbv
    have hdm : FunSpec σ guestCtx (nm "u256_divmod") (fun vs' _ r' _ => ∀ v', r' = .returned v' →
        vs' = [wv [a0, a1, 0, 0], wv [d0, 0, 0, 0]] →
        ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
          v' = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
          wn [q0, q1, q2, q3] < wn [a0, a1, 0, 0] / 2 ^ 32 + 2 ^ 32) := by
      intro vs' body' callee' rs' hl' s' hs' hloc' r' hr' v' hv' hvs'
      subst hvs'; subst hv'
      rw [guestCtx_code] at hl'
      obtain ⟨rfl, _, _, _, heqv', _, _, ha0'', hb0''⟩ := lookupCode_two code_u256_divmod (by decide) hl'
      simp only [List.cons.injEq, and_true] at heqv'; obtain ⟨rfl, rfl⟩ := heqv'
      have ha : s'.locals.lookup (nm "a") = some (wv [a0, a1, 0, 0]) := by rw [hloc']; exact ha0''
      have hb : s'.locals.lookup (nm "b") = some (wv [d0, 0, 0, 0]) := by rw [hloc']; exact hb0''
      let Post (r'' : Option (PanSemResultExact 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
        ∀ v'', r'' = some (.returned v'') →
          ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
            v'' = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
            wn [q0, q1, q2, q3] < wn [a0, a1, 0, 0] / 2 ^ 32 + 2 ^ 32
      have hUdm : udmBody =
          .seq (.ite (.cmp .equal (.op .or [.rfield 0 (lv (nm "b")), .rfield 1 (lv (nm "b")), .rfield 2 (lv (nm "b")), .rfield 3 (lv (nm "b"))]) (cw 0))
              (.return (.rstruct [cw 0, cw 0, cw 0, cw 0, cw 0, cw 0, cw 0, cw 0])) .skip)
            (.decCall (nm "lt") .one (nm "u256_lt") [lv (nm "a"), lv (nm "b")]
              (.seq (.ite (.cmp .equal (lv (nm "lt")) (cw 1))
                  (.return (.rstruct [cw 0, cw 0, cw 0, cw 0, .rfield 0 (lv (nm "a")), .rfield 1 (lv (nm "a")), .rfield 2 (lv (nm "a")), .rfield 3 (lv (nm "a"))])) .skip)
                (.seq (.ite (.cmp .equal (.op .or [.rfield 1 (lv (nm "a")), .rfield 2 (lv (nm "a")), .rfield 3 (lv (nm "a")),
                        .rfield 1 (lv (nm "b")), .rfield 2 (lv (nm "b")), .rfield 3 (lv (nm "b"))]) (cw 0))
                    (.decCall (nm "qr") (shK 2) (nm "udivmod") [.rfield 0 (lv (nm "a")), .rfield 0 (lv (nm "b"))]
                      (.return (.rstruct [.rfield 0 (lv (nm "qr")), cw 0, cw 0, cw 0, .rfield 1 (lv (nm "qr")), cw 0, cw 0, cw 0]))) .skip)
                  (.dec (nm "u") .one (.op .add [.var .global (nm "u256_ws"), cw 424])
                    (.seq (.call (some (none, none)) (nm "u256_to_digits") [lv (nm "u"), lv (nm "a")])
                      (.decCall (nm "r") (shK 4) (nm "digits_divmod") [lv (nm "u"), cw 8, lv (nm "b")]
                        (.decCall (nm "q") (shK 4) (nm "digits_to_u256") [.op .add [.var .global (nm "u256_ws"), cw 216]]
                          (.return (.rstruct [.rfield 0 (lv (nm "q")), .rfield 1 (lv (nm "q")), .rfield 2 (lv (nm "q")), .rfield 3 (lv (nm "q")),
                            .rfield 0 (lv (nm "r")), .rfield 1 (lv (nm "r")), .rfield 2 (lv (nm "r")), .rfield 3 (lv (nm "r"))]))))))))) := by
        unfold udmBody; conv => lhs; cbv
        conv => rhs; cbv
      have hfin' : Hoare σ guestCtx (fun u => u = s') udmBody Post := by
        rw [hUdm]
        refine Spec.hoare_seq (R := fun r'' u => r'' = none ∧ u = s') ?_ (fun _ _ _ hr'' _ h => absurd h.1 hr'') ?_
        · refine hoare_ite (fun u _ ⟨hu, hc⟩ _ => ?_) (hoare_skip fun u _ ⟨hu, _⟩ => ⟨rfl, hu⟩)
          subst hu; obtain ⟨w, hw, hw0⟩ := hc
          rw [ev_cmp (ev_or4_wv hb) (ev_cw _ 0)] at hw; cases hw
          simp only [BitVec.or_zero, wordCmpHOL, beq_iff_eq] at hw0
          split at hw0
          · rename_i heq; have hd0' : d0 = 0 := (or_eq_zero_iff.mp heq).1; subst hd0'; simp at hd32
          · exact absurd rfl hw0
        refine hoare_decCall_mg (R := fun _ _ _ _ => True) (fun _ _ _ _ _ _ _ _ _ _ => trivial) (fun _ _ _ h => h)
          fun u _ ⟨_, hu⟩ _ _ _ vlt st _ _ => ?_
        subst u
        refine hoare_seq (R := fun r'' u => (r'' = none ∧ u.locals.lookup (nm "a") = some (wv [a0, a1, 0, 0]) ∧
              u.locals.lookup (nm "b") = some (wv [d0, 0, 0, 0])) ∨ (r'' ≠ none ∧ Post r'' u)) ?_
          (fun r'' u _ hr'' _ h => by rcases h with ⟨h0, _⟩ | ⟨_, hp⟩; exact absurd h0 hr''; exact hp) ?_
        · refine hoare_ite ?_ ?_
          · refine hoare_return fun u _ ⟨hu, _⟩ rv hrv => Or.inr ⟨by simp, fun v'' hv'' => ?_⟩
            subst hu; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv''; subst hv''
            have ha1 : (setVarHOLFinite (nm "lt") vlt { st with locals := s'.locals }).locals.lookup (nm "a") = some (wv [a0, a1, 0, 0]) := by
              rw [lk_set_ne _ _ (by decide)]; exact ha
            rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
              (evs_cons (ev_wv_word ha1 (i := 0) (by simp)) (evs_cons (ev_wv_word ha1 (i := 1) (by simp))
                (evs_cons (ev_wv_word ha1 (i := 2) (by simp)) (evs_cons (ev_wv_word ha1 (i := 3) (by simp)) evs_nil))))))))] at hrv
            cases hrv; exact ⟨0, 0, 0, 0, a0, a1, 0, 0, rfl, by simp [wn_four, wn4]⟩
          · refine hoare_skip fun u _ ⟨hu, _⟩ => Or.inl ⟨rfl, ?_, ?_⟩
            · rw [hu, lk_set_ne _ _ (by decide)]; exact ha
            · rw [hu, lk_set_ne _ _ (by decide)]; exact hb
        -- `if or6 == 0` is FALSE since `a1 ≠ 0`!
        refine hoare_seq (R := fun r'' u => r'' = none ∧ u.locals.lookup (nm "a") = some (wv [a0, a1, 0, 0]) ∧
            u.locals.lookup (nm "b") = some (wv [d0, 0, 0, 0])) ?_ (fun _ _ _ hr'' _ h => absurd h.1 hr'') ?_
        · refine hoare_ite ?_ (hoare_skip fun u _ ⟨hu, _⟩ => let ⟨_, ha1, hb1⟩ := hu.resolve_right (fun h => absurd rfl h.1); ⟨rfl, ha1, hb1⟩)
          intro u _ ⟨hu, hc⟩ _
          exfalso; obtain ⟨_, ha1, hb1⟩ := hu.resolve_right (fun h => absurd rfl h.1)
          obtain ⟨w, hw, hw0⟩ := hc
          rw [ev_cmp (ev_or6_wv ha1 hb1) (ev_cw _ 0)] at hw; cases hw
          simp only [BitVec.or_zero, wordCmpHOL, beq_iff_eq] at hw0
          split at hw0
          · rename_i heq; have : a1 = 0 := (or_eq_zero_iff.mp heq).1; subst this; simp at ha1pos
          · exact absurd rfl hw0
        -- `dec u := u256_ws + 424; u256_to_digits(u, a); r := digits_divmod(u, 8, b); q := digits_to_u256(u256_ws + 216); return <q, r>`
        refine hoare_dec_mg (fun _ _ _ h => h) fun u _ ⟨_, ha1, hb1⟩ vu hvu _ => ?_
        obtain ⟨x, y, hx, hy, hxy⟩ := Inv.ev_add2_inv hvu; rw [ev_cw] at hy; cases hy; subst hxy
        have hWu : u.globals.lookup (nm "u256_ws") = some (.val (.word x)) := hx
        refine hoare_seq (R := fun r'' w => r'' = none ∧ w.globals.lookup (nm "u256_ws") = some (.val (.word x)) ∧
            w.locals.lookup (nm "u") = some (.val (.word (x + BitVec.ofNat 64 424))) ∧
            w.locals.lookup (nm "b") = some (wv [d0, 0, 0, 0]) ∧
            (∀ k, k < 8 → rd w.memory (x + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, 0, 0] k)) ?_
          (fun _ _ _ hr'' _ h => absurd h.1 hr'') ?_
        · refine hoare_call_void u2d_full fun w _ hw avs havs callee rv st1 hsp1 => ?_
          have hu_lk : w.locals.lookup (nm "u") = some (.val (.word (x + BitVec.ofNat 64 424))) := by rw [hw]; exact lk_set_self _ _ _
          have ha_lk : w.locals.lookup (nm "a") = some (wv [a0, a1, 0, 0]) := by rw [hw, lk_set_ne _ _ (by decide)]; exact ha1
          have hb_lk : w.locals.lookup (nm "b") = some (wv [d0, 0, 0, 0]) := by rw [hw, lk_set_ne _ _ (by decide)]; exact hb1
          rw [evs_cons (ev_lv_v hu_lk) (evs_cons (ev_lv_v ha_lk) evs_nil)] at havs; cases havs; subst hw
          obtain ⟨hg1, hdig1, _⟩ := hsp1 rv rfl (x + BitVec.ofNat 64 424) [a0, a1, 0, 0] rfl rfl
          exact ⟨rfl, by rw [hg1]; exact hWu, hu_lk, hb_lk, fun k hk => by rw [← add_off_eq]; exact hdig1 k hk⟩
        refine hoare_decCall_mg dd_m3_n2_spec (fun _ _ _ h => h) fun w _ ⟨_, hgw, hu_lk, hb_lk, hdig⟩ avs havs callee vr st2 hsp2 hsh2 => ?_
        rw [evs_cons (ev_lv_v hu_lk) (evs_cons (ev_cw _ 8) (evs_cons (ev_lv_v hb_lk) evs_nil))] at havs; cases havs
        obtain ⟨hg2, hq32, hdlt⟩ := hsp2 vr rfl x d0 a0 a1 rfl hgw hd32 ha1pos ha1lt hdig
        obtain ⟨rs', hrs4, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh2
        match rs', hrs4 with
        | [r0, r1, r2, r3], _ =>
        refine hoare_decCall_mg (funSpec_digits_to_u256 guestCtx_code) (fun _ _ _ h => h)
          fun w1 _ hw1 avs1 havs1 callee1 vq st3 hsp3 _ => ?_
        subst hw1
        have hgw1 : ev (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st2 with locals := w.locals })
            (.op .add [.var .global (nm "u256_ws"), cw 216]) = some (.val (.word (x + BitVec.ofNat 64 216))) := by
          refine ev_add2 ?_ (ev_cw _ 216)
          simp only [ev, evalHOLExact, setVarHOLFinite]; rw [hg2]; exact hgw
        rw [evs_cons hgw1 evs_nil] at havs1; cases havs1
        obtain ⟨_, _, hretq⟩ := hsp3 (x + BitVec.ofNat 64 216) rfl (by simp [Good])
        simp only [callEntryStateHOLFinite, setVarHOLFinite, PanSemResultExact.returned.injEq] at hretq; subst hretq
        refine hoare_return fun w2 _ hw2 rv hrv v'' hv'' => ?_
        subst hw2; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv''; subst hv''
        have hq_lk : (setVarHOLFinite (nm "q") (wv [limbOf st2.memory (x + BitVec.ofNat 64 216) 0,
            limbOf st2.memory (x + BitVec.ofNat 64 216) 1, limbOf st2.memory (x + BitVec.ofNat 64 216) 2,
            limbOf st2.memory (x + BitVec.ofNat 64 216) 3])
            { st3 with locals := (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st2 with locals := w.locals }).locals }).locals.lookup (nm "q") =
            some (wv [limbOf st2.memory (x + BitVec.ofNat 64 216) 0,
              limbOf st2.memory (x + BitVec.ofNat 64 216) 1, limbOf st2.memory (x + BitVec.ofNat 64 216) 2,
              limbOf st2.memory (x + BitVec.ofNat 64 216) 3]) := lk_set_self _ _ _
        have hr_lk : (setVarHOLFinite (nm "q") (wv [limbOf st2.memory (x + BitVec.ofNat 64 216) 0,
            limbOf st2.memory (x + BitVec.ofNat 64 216) 1, limbOf st2.memory (x + BitVec.ofNat 64 216) 2,
            limbOf st2.memory (x + BitVec.ofNat 64 216) 3])
            { st3 with locals := (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st2 with locals := w.locals }).locals }).locals.lookup (nm "r") =
            some (wv [r0, r1, r2, r3]) := by
          rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
        rw [ev_rstruct (evs_cons (ev_wv_word hq_lk (i := 0) (by simp)) (evs_cons (ev_wv_word hq_lk (i := 1) (by simp))
          (evs_cons (ev_wv_word hq_lk (i := 2) (by simp)) (evs_cons (ev_wv_word hq_lk (i := 3) (by simp))
            (evs_cons (ev_wv_word hr_lk (i := 0) (by simp)) (evs_cons (ev_wv_word hr_lk (i := 1) (by simp))
              (evs_cons (ev_wv_word hr_lk (i := 2) (by simp)) (evs_cons (ev_wv_word hr_lk (i := 3) (by simp)) evs_nil))))))))] at hrv
        cases hrv
        refine ⟨_, _, _, _, r0, r1, r2, r3, rfl, ?_⟩
        dsimp only [List.getElem_cons_zero, List.getElem_cons_succ]
        rw [wn_limbOf_eq_dsum (fun j hj => by rw [add_off_eq]; exact hq32 j hj)]
        exact hdlt
      exact hfin' s' hs' rfl (by rw [hr']; trivial) v' hr'
    have hfin : Hoare σ guestCtx (fun u => u = s0) udivBody (fun r' _ => ∀ v', r' = some (.returned v') →
        ∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3] ∧
          wn [q0, q1, q2, q3] < wn [a0, a1, 0, 0] / 2 ^ 32 + 2 ^ 32) := by
      rw [hBody]
      refine hoare_decCall_mg hdm (fun _ _ _ h => h) fun u _ hu avs havs callee vqr st hsp _ => ?_
      subst u
      rw [evs_cons (ev_lv_v (by rw [hloc]; exact ha0')) (evs_cons (ev_lv_v (by rw [hloc]; exact hb0')) evs_nil)] at havs; cases havs
      obtain ⟨q0, q1, q2, q3, r0, r1, r2, r3, rfl, hlt⟩ := hsp vqr rfl rfl
      refine hoare_return fun w _ hw rv hrv v' hv' => ?_
      subst hw
      have hqr : (setVarHOLFinite (nm "qr") (wv [q0, q1, q2, q3, r0, r1, r2, r3]) { st with locals := s0.locals }).locals.lookup (nm "qr") =
          some (wv [q0, q1, q2, q3, r0, r1, r2, r3]) := lk_set_self _ _ _
      rw [ev_rstruct (evs_cons (ev_wv_word hqr (i := 0) (by simp)) (evs_cons (ev_wv_word hqr (i := 1) (by simp))
        (evs_cons (ev_wv_word hqr (i := 2) (by simp)) (evs_cons (ev_wv_word hqr (i := 3) (by simp)) evs_nil))))] at hrv
      cases hrv; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
      exact ⟨q0, q1, q2, q3, rfl, hlt⟩
    exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-! ## 4. Exact 405-iteration bound for `taylor_exponential`, `calculate_blob_gas_price`, `op_blobbasefee` -/

def minAcc144 : Nat → Nat
  | 0 => D_BLOB
  | k + 1 => (minAcc144 k * 144) / (k + 1)

theorem minAcc144_overflow : 2 ^ 256 ≤ minAcc144 130 * (144 * D_BLOB) := by decide

def maxAccAll : Nat → Nat
  | 0 => D_BLOB
  | k + 1 =>
    if k + 1 ≤ 367 then (maxAccAll k * (144 * D_BLOB - 1)) / ((k + 1) * D_BLOB)
    else if maxAccAll k * (144 * D_BLOB - 1) < 2 ^ 64 then (maxAccAll k * (144 * D_BLOB - 1)) / ((k + 1) * D_BLOB)
    else (maxAccAll k * (144 * D_BLOB - 1)) / 2 ^ 32 + 2 ^ 32

theorem maxAccAll_405 : maxAccAll 405 = 0 := by decide

theorem maxAccAll_367_lt : ∀ k, 367 ≤ k → k ≤ 405 → maxAccAll k * (144 * D_BLOB - 1) < 2 ^ 96 := by decide

/-- One-iteration Hoare step combining exact small divisor, 64-bit fast path, and `MM = 3, N = 2`. -/
theorem teLoopBody_step_tight (N : BitVec 64) (s0 : PanSemStateFiniteExact 64 σ)
    (hB : TeBase N s0)
    {a0 a1 a2 a3 I : BitVec 64}
    (hacc0 : s0.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]))
    (hi0 : s0.locals.lookup (nm "i") = some (.val (.word I)))
    (hI_lt : I.toNat ≤ 406) :
    Hoare σ guestCtx (fun s => s = s0) teLoopBody (fun r t => r = none →
      TeBase N t ∧ wn [a0, a1, a2, a3] * N.toNat < 2 ^ 256 ∧
      t.locals.lookup (nm "i") = some (.val (.word (I + BitVec.ofNat 64 1))) ∧
      ∃ q0 q1 q2 q3 : BitVec 64,
        t.locals.lookup (nm "acc") = some (wv [q0, q1, q2, q3]) ∧
        t.locals.lookup (nm "nz") = some (.val (.word (isZeroF q0 q1 q2 q3))) ∧
        (1 ≤ I.toNat → I.toNat * D_BLOB < 2 ^ 32 →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (1 ≤ I.toNat → wn [a0, a1, a2, a3] * N.toNat < 2 ^ 64 →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (2 ^ 32 ≤ I.toNat * D_BLOB → wn [a0, a1, a2, a3] * N.toNat < 2 ^ 96 →
          wn [q0, q1, q2, q3] < (wn [a0, a1, a2, a3] * N.toNat) / 2 ^ 32 + 2 ^ 32)) := by
  obtain ⟨hden0, hnum0, a0', a1', a2', a3', I', NZ, ha', hi', hnz', _⟩ := hB
  rw [hacc0] at ha'; have ea := wv_inj (Option.some.inj ha'); simp only [List.cons.injEq, and_true] at ea
  obtain ⟨rfl, rfl, rfl, rfl⟩ := ea; rw [hi0] at hi'; cases hi'
  unfold teLoopBody
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
      t.locals.lookup (nm "i") = some (.val (.word I))) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_call_loc (R := fun _ _ _ _ => True) (fun _ _ _ _ _ _ _ _ _ _ => trivial)
      fun s _ hs _ _ _ _ _ _ _ => ?_
    subst hs
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden0,
      by rw [lk_set_ne _ _ (by decide)]; exact hnum0,
      by rw [lk_set_ne _ _ (by decide)]; exact hacc0,
      by rw [lk_set_ne _ _ (by decide)]; exact hi0⟩
  refine hoare_decCall' (funSpec_u256_mul_full1 guestCtx_code) fun u _ hu avs havs callee vprod st hsp _ => ?_
  obtain ⟨hden1, hnum1, hacc1, hi1⟩ := hu rfl
  rw [evs_cons (ev_lv_v hacc1) (evs_cons (ev_lv_v hnum1) evs_nil)] at havs; cases havs
  obtain ⟨_, _, r0, r1, r2, r3, r4, hretp, hmul⟩ := hsp a0 a1 a2 a3 N rfl (by simp [Good])
  simp only [PanSemResultExact.returned.injEq] at hretp; subst hretp
  refine hoare_seq (R := fun r t => r = none →
      r4 = 0 ∧
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      t.locals.lookup (nm "prod") = some (wv [r0, r1, r2, r3, 0, 0, 0, 0])) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_call_void (funSpec_trap_with_abn guestCtx_code) fun w _ _ _ _ _ rv _ habn _ => ?_
      rcases habn (by simp [Good]) with ⟨_, _, hc⟩ | ⟨_, hc⟩ <;> cases hc
    · refine hoare_skip fun w _ ⟨hw, hc⟩ _ => ?_
      subst hw
      have hprod_lk : (setVarHOLFinite (nm "prod") (wv [r0, r1, r2, r3, r4, 0, 0, 0]) { st with locals := u.locals }).locals.lookup (nm "prod") =
          some (wv [r0, r1, r2, r3, r4, 0, 0, 0]) := lk_set_self _ _ _
      have hor4 : ev (setVarHOLFinite (nm "prod") (wv [r0, r1, r2, r3, r4, 0, 0, 0]) { st with locals := u.locals })
          (.op .or [.rfield 4 (lv (nm "prod")), .rfield 5 (lv (nm "prod")), .rfield 6 (lv (nm "prod")), .rfield 7 (lv (nm "prod"))]) =
          some (.val (.word r4)) := by
        have hevs : evs (setVarHOLFinite (nm "prod") (wv [r0, r1, r2, r3, r4, 0, 0, 0]) { st with locals := u.locals })
            [.rfield 4 (lv (nm "prod")), .rfield 5 (lv (nm "prod")), .rfield 6 (lv (nm "prod")), .rfield 7 (lv (nm "prod"))] =
            some [.val (.word r4), .val (.word 0), .val (.word 0), .val (.word 0)] :=
          evs_cons (ev_wv_word hprod_lk (i := 4) (by simp)) (evs_cons (ev_wv_word hprod_lk (i := 5) (by simp))
            (evs_cons (ev_wv_word hprod_lk (i := 6) (by simp)) (evs_cons (ev_wv_word hprod_lk (i := 7) (by simp)) evs_nil)))
        simp only [ev, evs] at hevs ⊢; rw [evalHOLExact, hevs]
        simp only [List.all_cons, List.all_nil, valueIsWord, Bool.and_true, ite_true,
          List.map_cons, List.map_nil, valueWord, wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil,
          Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq]
        change r4 ||| (0#64 ||| (0#64 ||| (0#64 ||| 0#64))) = r4; simp only [BitVec.or_zero]
      have hf := cmp_val_false hc hor4 (ev_cw _ 0)
      have hr40 : r4 = 0 := by simpa [wordCmpHOL] using hf
      subst hr40
      exact ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact hden1,
        by rw [lk_set_ne _ _ (by decide)]; exact hnum1,
        by rw [lk_set_ne _ _ (by decide)]; exact hi1, hprod_lk⟩
  refine hoare_dec fun w _ hw vp hvp _ => ?_
  obtain ⟨hr40, hden2, hnum2, hi2, hprod2⟩ := hw rfl; subst hr40
  simp only [show (0 : BitVec 64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero] at hmul
  have hp_lt : wn [a0, a1, a2, a3] * N.toNat < 2 ^ 256 := by
    rw [← hmul, wn_four, wn4]; have := r0.isLt; have := r1.isLt; have := r2.isLt; have := r3.isLt; omega
  rw [ev_rstruct (evs_cons (ev_wv_word hprod2 (i := 0) (by simp)) (evs_cons (ev_wv_word hprod2 (i := 1) (by simp))
    (evs_cons (ev_wv_word hprod2 (i := 2) (by simp)) (evs_cons (ev_wv_word hprod2 (i := 3) (by simp)) evs_nil))))] at hvp
  cases hvp
  refine hoare_decCall' (R := fun vs' s' r' t' => ∀ w' : BitVec 64, vs' = [.val (.word w')] → Good (some r') →
      r' = .returned (wv [w', 0, 0, 0]))
    (fun vs' body' callee' rs' hl' s' hs' hloc' r' hr' w' hvs' hg' => by
      obtain ⟨_, _, v', hret, hspec⟩ := pure_u256_from_word guestCtx_code vs' body' callee' rs' hl' s' hs' hloc' r' hr' hg'
      rw [hret, hspec w' hvs'])
    fun w1 _ hw1 avs havs callee vdi st1 hsp1 _ => ?_
  have hi3 : w1.locals.lookup (nm "i") = some (.val (.word I)) := by rw [hw1, lk_set_ne _ _ (by decide)]; exact hi2
  rw [evs_cons (ev_lw hi3) evs_nil] at havs; cases havs; subst hw1
  have hvdi := hsp1 I rfl (by simp [Good]); simp only [PanSemResultExact.returned.injEq] at hvdi; subst hvdi
  set dLo := BitVec.ofNat 64 (I.toNat * D_BLOB)
  have hdHi0 : BitVec.ofNat 64 (I.toNat * D_BLOB / 2 ^ 64) = 0 := by
    rw [Nat.div_eq_of_lt (by unfold D_BLOB; omega)]; rfl
  have hdLo_nat : dLo.toNat = I.toNat * D_BLOB := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by unfold D_BLOB; omega)]
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      t.locals.lookup (nm "p") = some (wv [r0, r1, r2, r3]) ∧
      t.locals.lookup (nm "di") = some (wv [dLo, 0, 0, 0])) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_call_loc (funSpec_u256_mul1 guestCtx_code) fun w2 _ hw2 avs havs callee v st2 hsp2 _ => ?_
    have hdi_lk : w2.locals.lookup (nm "di") = some (wv [I, 0, 0, 0]) := by rw [hw2]; exact lk_set_self _ _ _
    have hden_lk : w2.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [hw2, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hden2
    have hnum_lk : w2.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by
      rw [hw2, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnum2
    have hi_lk : w2.locals.lookup (nm "i") = some (.val (.word I)) := by rw [hw2, lk_set_ne _ _ (by decide)]; exact hi3
    have hp_lk : w2.locals.lookup (nm "p") = some (wv [r0, r1, r2, r3]) := by rw [hw2, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    rw [evs_cons (ev_lv_v hdi_lk) (evs_cons (ev_lv_v hden_lk) evs_nil)] at havs; cases havs; subst hw2
    obtain ⟨_, _, hretm⟩ := hsp2 I (BitVec.ofNat 64 D_BLOB) rfl (by simp [Good])
    simp only [PanSemResultExact.returned.injEq] at hretm; subst hretm
    have hdN : (BitVec.ofNat 64 D_BLOB).toNat = D_BLOB := by decide
    rw [hdN, hdHi0]
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden_lk, by rw [lk_set_ne _ _ (by decide)]; exact hnum_lk,
      by rw [lk_set_ne _ _ (by decide)]; exact hi_lk, by rw [lk_set_ne _ _ (by decide)]; exact hp_lk, lk_set_self _ _ _⟩
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      ∃ q0 q1 q2 q3 : BitVec 64, t.locals.lookup (nm "acc") = some (wv [q0, q1, q2, q3]) ∧
        (1 ≤ I.toNat → I.toNat * D_BLOB < 2 ^ 32 →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (1 ≤ I.toNat → wn [a0, a1, a2, a3] * N.toNat < 2 ^ 64 →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (2 ^ 32 ≤ I.toNat * D_BLOB → wn [a0, a1, a2, a3] * N.toNat < 2 ^ 96 →
          wn [q0, q1, q2, q3] < (wn [a0, a1, a2, a3] * N.toNat) / 2 ^ 32 + 2 ^ 32)) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · have hDivShape : FunSpec σ guestCtx (nm "u256_div") (fun _ _ r' _ => ∀ v', r' = .returned v' →
        ∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3]) := by
      intro vs' body' callee' rs' hl' s' hs' _ r' hr' v' hv'
      subst hv'; rw [guestCtx_code] at hl'
      obtain ⟨rfl, _, _, _, rfl, _, _, _, _⟩ := lookupCode_two code_u256_div (by decide) hl'
      have hBody : udivBody = .decCall (nm "qr") (shK 8) (nm "u256_divmod") [lv (nm "a"), lv (nm "b")]
          (.return (.rstruct [.rfield 0 (lv (nm "qr")), .rfield 1 (lv (nm "qr")), .rfield 2 (lv (nm "qr")), .rfield 3 (lv (nm "qr"))])) := by
        unfold udivBody; conv => lhs; cbv
        conv => rhs; cbv
      have hsh : Hoare σ guestCtx (fun _ => True) udivBody (fun r'' _ => ∀ v'', r'' = some (.returned v'') →
          ∃ q0 q1 q2 q3 : BitVec 64, v'' = wv [q0, q1, q2, q3]) := by
        rw [hBody]
        refine hoare_decCall_mg (R := fun _ _ _ _ => True) (fun _ _ _ _ _ _ _ _ _ _ => trivial) (fun _ _ _ h => h)
          fun w _ _ _ _ _ vqr st _ hsh => ?_
        obtain ⟨qs, hq8, rfl⟩ := eq_wv_of_shapeEq' hsh
        rcases qs with _ | ⟨q0, _ | ⟨q1, _ | ⟨q2, _ | ⟨q3, rest⟩⟩⟩⟩ <;> simp at hq8
        refine hoare_return fun w' _ hw' rv hrv v'' hv'' => ?_
        subst hw'
        have hqr : (setVarHOLFinite (nm "qr") (wv (q0 :: q1 :: q2 :: q3 :: rest)) { st with locals := w.locals }).locals.lookup (nm "qr") =
            some (wv (q0 :: q1 :: q2 :: q3 :: rest)) := lk_set_self _ _ _
        rw [ev_rstruct (evs_cons (ev_wv_word hqr (i := 0) (by simp)) (evs_cons (ev_wv_word hqr (i := 1) (by simp))
          (evs_cons (ev_wv_word hqr (i := 2) (by simp)) (evs_cons (ev_wv_word hqr (i := 3) (by simp)) evs_nil))))] at hrv
        cases hrv; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv''; subst hv''
        exact ⟨q0, q1, q2, q3, rfl⟩
      exact hsh s' hs' trivial (by rw [hr']; trivial) v' hr'
    refine hoare_call_loc (hDivShape.and (funSpec_u256_div_small.and (funSpec_u256_div_u64_fast.and funSpec_u256_div_m3_n2)))
      fun w2 _ hw2 avs havs callee v st2 ⟨hsh4, hsm, hu64, hm3⟩ _ => ?_
    obtain ⟨hden3, hnum3, hi4, hp3, hdi3⟩ := hw2 rfl
    rw [evs_cons (ev_lv_v hp3) (evs_cons (ev_lv_v hdi3) evs_nil)] at havs; cases havs
    obtain ⟨q0, q1, q2, q3, rfl⟩ := hsh4 v rfl
    refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden3, by rw [lk_set_ne _ _ (by decide)]; exact hnum3,
      by rw [lk_set_ne _ _ (by decide)]; exact hi4, q0, q1, q2, q3, lk_set_self _ _ _, ?_, ?_, ?_⟩
    · intro hI1 hlt32
      obtain ⟨q0', q1', q2', q3', heq, hdiv⟩ := hsm _ rfl r0 r1 r2 r3 dLo rfl (by rw [hdLo_nat]; unfold D_BLOB; omega) (by rw [hdLo_nat]; exact hlt32)
      have e := wv_inj heq; simp only [List.cons.injEq, and_true] at e
      obtain ⟨rfl, rfl, rfl, rfl⟩ := e; rw [hdiv, hmul, hdLo_nat]
    · intro hI1 hlt64
      have hr123 : r1 = 0 ∧ r2 = 0 ∧ r3 = 0 := by
        rw [← hmul, wn_four, wn4] at hlt64
        exact ⟨BitVec.eq_of_toNat_eq (by simp; omega), BitVec.eq_of_toNat_eq (by simp; omega), BitVec.eq_of_toNat_eq (by simp; omega)⟩
      obtain ⟨rfl, rfl, rfl⟩ := hr123
      obtain ⟨q0', q1', q2', q3', heq, hdiv⟩ := hu64 _ rfl r0 dLo rfl (by rw [hdLo_nat]; unfold D_BLOB; omega) (by rw [hdLo_nat]; unfold D_BLOB; omega)
      have e := wv_inj heq; simp only [List.cons.injEq, and_true] at e
      obtain ⟨rfl, rfl, rfl, rfl⟩ := e
      have hr0_eq : wn [a0, a1, a2, a3] * N.toNat = r0.toNat := by rw [← hmul]; simp [wn_four, wn4]
      rw [hdiv, hr0_eq, hdLo_nat]
    · intro hge32 hlt96
      have hr23 : r2 = 0 ∧ r3 = 0 ∧ r1.toNat < 2 ^ 32 := by
        rw [← hmul, wn_four, wn4] at hlt96
        exact ⟨BitVec.eq_of_toNat_eq (by simp; omega), BitVec.eq_of_toNat_eq (by simp; omega), by omega⟩
      obtain ⟨rfl, rfl, hr1lt⟩ := hr23
      obtain ⟨q0', q1', q2', q3', heq, hdiv⟩ := hm3 _ rfl r0 r1 dLo rfl hr1lt (by rw [hdLo_nat]; exact hge32) (by rw [hdLo_nat]; unfold D_BLOB; omega)
      have e := wv_inj heq; simp only [List.cons.injEq, and_true] at e
      obtain ⟨rfl, rfl, rfl, rfl⟩ := e; rw [← hmul]; exact hdiv
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word (I + BitVec.ofNat 64 1))) ∧
      ∃ q0 q1 q2 q3 : BitVec 64, t.locals.lookup (nm "acc") = some (wv [q0, q1, q2, q3]) ∧
        (1 ≤ I.toNat → I.toNat * D_BLOB < 2 ^ 32 →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (1 ≤ I.toNat → wn [a0, a1, a2, a3] * N.toNat < 2 ^ 64 →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (2 ^ 32 ≤ I.toNat * D_BLOB → wn [a0, a1, a2, a3] * N.toNat < 2 ^ 96 →
          wn [q0, q1, q2, q3] < (wn [a0, a1, a2, a3] * N.toNat) / 2 ^ 32 + 2 ^ 32)) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_assign fun w2 _ hw2 vi hvi _ => ?_
    obtain ⟨hden3, hnum3, hi4, q0, q1, q2, q3, hacc3, h1, h2, h3⟩ := hw2 rfl
    rw [ev_add2 (ev_lw hi4) (ev_cw _ 1)] at hvi; cases hvi
    exact fun _ => ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden3, by rw [lk_set_ne _ _ (by decide)]; exact hnum3,
      lk_set_self _ _ _, q0, q1, q2, q3, by rw [lk_set_ne _ _ (by decide)]; exact hacc3, h1, h2, h3⟩
  · refine hoare_call_loc (R := fun vs' _ r' _ => ∀ a0' a1' a2' a3' : BitVec 64,
        vs' = [wv [a0', a1', a2', a3']] → Good (some r') → r' = .returned (.val (.word (isZeroF a0' a1' a2' a3'))))
      (fun vs' b' c' rs' hl' s' hs' hloc' r' hr' a0' a1' a2' a3' hvs' hg' => by
        obtain ⟨_, _, v', hret, hsp⟩ := pure_u256_is_zero guestCtx_code vs' b' c' rs' hl' s' hs' hloc' r' hr' hg'
        rw [hret, hsp a0' a1' a2' a3' hvs'])
      fun w2 _ hw2 avs havs callee v st2 hsp2 _ => ?_
    obtain ⟨hden3, hnum3, hi4, q0, q1, q2, q3, hacc3, h1, h2, h3⟩ := hw2 rfl
    rw [evs_cons (ev_lv_v hacc3) evs_nil] at havs; cases havs
    have hv := hsp2 q0 q1 q2 q3 rfl (by simp [Good]); simp only [PanSemResultExact.returned.injEq] at hv; subst hv
    refine ⟨⟨by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hden3,
      by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnum3,
      q0, q1, q2, q3, I + 1, isZeroF q0 q1 q2 q3,
      by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hacc3,
      by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hi4,
      by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide)]; exact lk_set_self _ _ _, rfl⟩,
      hp_lt, by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hi4,
      q0, q1, q2, q3,
      by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hacc3,
      by rw [lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide), lk_res_ne _ _ (by decide)]; exact lk_set_self _ _ _, h1, h2, h3⟩

/-- Case 1 (`N ≥ 144 * D_BLOB`): `while teCond teLoopBody` runs at most `131` iterations. -/
theorem te_while_case1_tight {N : BitVec 64} (hN : 144 * D_BLOB ≤ N.toNat) :
    Inv.CostP σ guestCtx (fun s => TeBase N s ∧
      ∃ a0 a1 a2 a3 I : BitVec 64,
        s.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
        s.locals.lookup (nm "i") = some (.val (.word I)) ∧
        1 ≤ I.toNat ∧ I.toNat ≤ 131 ∧ minAcc144 (I.toNat - 1) ≤ wn [a0, a1, a2, a3])
      (.while teCond teLoopBody) (132 * (teLoopBodyB + 1)) := by
  let Inv1 (s : PanSemStateFiniteExact 64 σ) : Prop :=
    TeBase N s ∧ ∃ a0 a1 a2 a3 I : BitVec 64,
      s.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
      s.locals.lookup (nm "i") = some (.val (.word I)) ∧
      1 ≤ I.toNat ∧ I.toNat ≤ 131 ∧ minAcc144 (I.toNat - 1) ≤ wn [a0, a1, a2, a3]
  let μ1 (s : PanSemStateFiniteExact 64 σ) : Nat :=
    match s.locals.lookup (nm "i") with
    | some (.val (.word I)) => 132 - I.toNat
    | _ => 0
  have hstep : ∀ k, Hoare σ guestCtx (fun s => Inv1 s ∧ CondTrue s teCond ∧ μ1 s = k) teLoopBody
      (fun r t => (r = none ∨ r = some .continue) → Inv1 t ∧ μ1 t < k) := by
    intro k s hs ⟨⟨hB, a0, a1, a2, a3, I, hacc, hi, hI1, hI131, hmin⟩, _, hk⟩ htr
    have hnone_step := teLoopBody_step_tight N s hB hacc hi (by omega) s hs rfl htr
    rintro (hnone | hcont)
    · obtain ⟨hB', hp_lt, hi', q0, q1, q2, q3, hacc', _, hsm, _, _⟩ := hnone_step hnone
      have hI_lt131 : I.toNat < 131 := by
        by_contra hge
        have hIeq : I.toNat = 131 := by omega
        rw [hIeq] at hmin
        have hov := minAcc144_overflow
        have hmul : minAcc144 130 * (144 * D_BLOB) ≤ wn [a0, a1, a2, a3] * N.toNat := Nat.mul_le_mul hmin hN
        omega
      have hqeq := hsm hI1 (by unfold D_BLOB; omega)
      have hIadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
      have hmin' : minAcc144 I.toNat ≤ wn [q0, q1, q2, q3] := by
        rw [hqeq]
        have hki : I.toNat = (I.toNat - 1) + 1 := by omega
        conv_lhs => rw [hki]
        unfold minAcc144
        have hdpos : 0 < D_BLOB := by decide
        have hmul_div : (minAcc144 (I.toNat - 1) * 144) / ((I.toNat - 1) + 1) =
            (minAcc144 (I.toNat - 1) * (144 * D_BLOB)) / (I.toNat * D_BLOB) := by
          rw [← hki, show minAcc144 (I.toNat - 1) * (144 * D_BLOB) = (minAcc144 (I.toNat - 1) * 144) * D_BLOB by ring,
            Nat.mul_div_mul_right _ _ hdpos]
        rw [hmul_div]
        exact Nat.div_le_div_right (Nat.mul_le_mul hmin hN)
      refine ⟨⟨hB', q0, q1, q2, q3, I + BitVec.ofNat 64 1, hacc', hi', by omega, by omega, by rw [hIadd]; simpa using hmin'⟩, ?_⟩
      simp only [μ1, hi, hi'] at hk ⊢; omega
    · exfalso
      have hnc : noContB teLoopBody = true := by decide_cbv
      exact noContB_sound teLoopBody hnc s hcont
  refine Inv.costP_while (I := Inv1) μ1 131 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost teLoopBody_cost)
    (fun s hs h hg hr => (hstep (μ1 s) s hs ⟨h.1, h.2, rfl⟩ hg hr).1)
    (fun s _ ⟨_, a0, a1, a2, a3, I, _, hi, hI1, hI131, _⟩ => by simp only [μ1, hi]; omega)
    (fun k s hs h hg hr => (hstep k s hs h hg hr).2)

/-- Case 2 (`N < 144 * D_BLOB`): `while teCond teLoopBody` runs at most `405` iterations. -/
theorem te_while_case2_tight {N : BitVec 64} (hN : N.toNat < 144 * D_BLOB) :
    Inv.CostP σ guestCtx (fun s => TeBase N s ∧
      ∃ a0 a1 a2 a3 I : BitVec 64,
        s.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
        s.locals.lookup (nm "i") = some (.val (.word I)) ∧
        1 ≤ I.toNat ∧ I.toNat ≤ 406 ∧ wn [a0, a1, a2, a3] ≤ maxAccAll (I.toNat - 1))
      (.while teCond teLoopBody) (406 * (teLoopBodyB + 1)) := by
  let Inv2 (s : PanSemStateFiniteExact 64 σ) : Prop :=
    TeBase N s ∧ ∃ a0 a1 a2 a3 I : BitVec 64,
      s.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
      s.locals.lookup (nm "i") = some (.val (.word I)) ∧
      1 ≤ I.toNat ∧ I.toNat ≤ 406 ∧ wn [a0, a1, a2, a3] ≤ maxAccAll (I.toNat - 1)
  let μ2 (s : PanSemStateFiniteExact 64 σ) : Nat :=
    match s.locals.lookup (nm "i") with
    | some (.val (.word I)) => 406 - I.toNat
    | _ => 0
  have hstep : ∀ k, Hoare σ guestCtx (fun s => Inv2 s ∧ CondTrue s teCond ∧ μ2 s = k) teLoopBody
      (fun r t => (r = none ∨ r = some .continue) → Inv2 t ∧ μ2 t < k) := by
    intro k s hs ⟨⟨hB, a0, a1, a2, a3, I, hacc, hi, hI1, hI406, hmax⟩, hc, hk⟩ htr
    -- `CondTrue s teCond` implies `nz = 0`, so `wn [a0, a1, a2, a3] ≠ 0`, so `I.toNat ≤ 405`!
    have ⟨_, _, a0', a1', a2', a3', I', NZ, ha', hi', hnz', hnzEq⟩ := hB
    rw [hacc] at ha'; have ea := wv_inj (Option.some.inj ha'); simp only [List.cons.injEq, and_true] at ea
    obtain ⟨rfl, rfl, rfl, rfl⟩ := ea; rw [hi] at hi'; cases hi'
    have hwn_nz : wn [a0, a1, a2, a3] ≠ 0 := by
      obtain ⟨w, hw, hw0⟩ := hc
      unfold teCond at hw; change ev s _ = _ at hw; rw [ev_cmp (ev_lv_v hnz') (ev_cw _ 0)] at hw; cases hw
      have hNZ0 : NZ = 0 := by simpa [wordCmpHOL] using hw0
      rw [hnzEq] at hNZ0
      exact (isZeroF_eq_zero_iff a0 a1 a2 a3).mp hNZ0
    have hI405 : I.toNat ≤ 405 := by
      by_contra hgt
      have hIeq : I.toNat = 406 := by omega
      rw [hIeq, show (406 - 1 : Nat) = 405 from rfl, maxAccAll_405] at hmax
      exact hwn_nz (by omega)
    have hnone_step := teLoopBody_step_tight N s hB hacc hi (by omega) s hs rfl htr
    rintro (hnone | hcont)
    · obtain ⟨hB', _, hi', q0, q1, q2, q3, hacc', _, hsm, hu64, hm3⟩ := hnone_step hnone
      have hIadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
      have hNle : N.toNat ≤ 144 * D_BLOB - 1 := by omega
      have hprod_le : wn [a0, a1, a2, a3] * N.toNat ≤ maxAccAll (I.toNat - 1) * (144 * D_BLOB - 1) :=
        Nat.mul_le_mul hmax hNle
      have hmax' : wn [q0, q1, q2, q3] ≤ maxAccAll I.toNat := by
        have hki : I.toNat = (I.toNat - 1) + 1 := by omega
        conv_rhs => rw [hki]; unfold maxAccAll
        rw [← hki]
        by_cases h367 : I.toNat ≤ 367
        · rw [if_pos h367, hsm hI1 (by unfold D_BLOB; omega)]
          exact Nat.div_le_div_right hprod_le
        · rw [if_neg h367]
          by_cases h64 : maxAccAll (I.toNat - 1) * (144 * D_BLOB - 1) < 2 ^ 64
          · rw [if_pos h64, hu64 hI1 (by omega)]
            exact Nat.div_le_div_right hprod_le
          · rw [if_neg h64]
            have h96 := maxAccAll_367_lt (I.toNat - 1) (by omega) (by omega)
            have hlt := hm3 (by unfold D_BLOB; omega) (by omega)
            have hdiv := Nat.div_le_div_right (c := 2 ^ 32) hprod_le
            omega
      refine ⟨⟨hB', q0, q1, q2, q3, I + BitVec.ofNat 64 1, hacc', hi', by omega, by omega, by rw [hIadd]; simpa using hmax'⟩, ?_⟩
      simp only [μ2, hi, hi'] at hk ⊢; omega
    · exfalso
      have hnc : noContB teLoopBody = true := by decide_cbv
      exact noContB_sound teLoopBody hnc s hcont
  refine Inv.costP_while (I := Inv2) μ2 405 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost teLoopBody_cost)
    (fun s hs h hg hr => (hstep (μ2 s) s hs ⟨h.1, h.2, rfl⟩ hg hr).1)
    (fun s _ ⟨_, a0, a1, a2, a3, I, _, hi, hI1, _, _⟩ => by simp only [μ2, hi]; omega)
    (fun k s hs h hg hr => (hstep k s hs h hg hr).2)

abbrev bTeWhileTight : Nat := 406 * (teLoopBodyB + 1)
abbrev bTaylorTight : Nat := 1 + 0 + (1 + 0 + (1 + 0 + (8 + (1 + 0 + (bTeWhileTight + (932 + 0))))))
abbrev bCalcBlobTight : Nat := 1 + bTaylorTight
abbrev bOpBlobbasefeeTight : Nat := 9663676433 + bCalcBlobTight + 5

theorem taylor_exp_costP_tight :
    Inv.CalleeCostP σ guestCtx (nm "taylor_exponential")
      (fun vs _ => ∃ vN, vs = [.val (.word 1), vN, .val (.word (BitVec.ofNat 64 D_BLOB))])
      bTaylorTight := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, F, N0, D, rfl, -, hsN, -, hf0, hn0, hd0⟩ :=
    Spec.lookupCode_three code_taylor_exp (by decide) (by decide) (by decide) hl
  obtain ⟨Nw, rfl⟩ := val_of_shapeEq_one hsN
  rw [teBody_eq]; unfold teFull bTaylorTight
  have hUfwC : CalleeCost σ guestCtx (nm "u256_from_word") 0 :=
    CompactCostReplay.accepted (f := nm "u256_from_word") (B := 0) (by decide_cbv)
  have hUmulC : CalleeCost σ guestCtx (nm "u256_mul") 7 :=
    CompactCostReplay.accepted (f := nm "u256_mul") (B := 7) (by decide_cbv)
  have hUzC : CalleeCost σ guestCtx (nm "u256_is_zero") 0 :=
    CompactCostReplay.accepted (f := nm "u256_is_zero") (B := 0) (by decide_cbv)
  have hUfwS : FunSpec σ guestCtx (nm "u256_from_word") (fun vs' _ r' _ => ∀ w' : BitVec 64,
      vs' = [.val (.word w')] → Good (some r') → r' = .returned (wv [w', 0, 0, 0])) := by
    intro vs' b' c' rs' hl' s' hs' hloc' r' hr' w' hvs' hg'
    obtain ⟨_, _, v', hret, hsp⟩ := pure_u256_from_word guestCtx_code vs' b' c' rs' hl' s' hs' hloc' r' hr' hg'
    rw [hret, hsp w' hvs']
  have hUzS : FunSpec σ guestCtx (nm "u256_is_zero") (fun vs' _ r' _ => ∀ a0 a1 a2 a3 : BitVec 64,
      vs' = [wv [a0, a1, a2, a3]] → Good (some r') → r' = .returned (.val (.word (isZeroF a0 a1 a2 a3)))) := by
    intro vs' b' c' rs' hl' s' hs' hloc' r' hr' a0 a1 a2 a3 hvs' hg'
    obtain ⟨_, _, v', hret, hsp⟩ := pure_u256_is_zero guestCtx_code vs' b' c' rs' hl' s' hs' hloc' r' hr' hg'
    rw [hret, hsp a0 a1 a2 a3 hvs']
  refine Inv.CostP.pre (P := fun s => ∃ N : BitVec 64,
      s.locals.lookup (nm "factor") = some (.val (.word 1)) ∧
      s.locals.lookup (nm "numerator") = some (.val (.word N)) ∧
      s.locals.lookup (nm "denominator") = some (.val (.word (BitVec.ofNat 64 D_BLOB)))) ?_ ?_
  swap
  · rintro s _ ⟨hloc, vN, hvs⟩
    simp only [List.cons.injEq, and_true] at hvs; obtain ⟨rfl, rfl, rfl⟩ := hvs
    exact ⟨Nw, by rw [hloc]; exact hf0, by rw [hloc]; exact hn0, by rw [hloc]; exact hd0⟩
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUfwC)
    (fun _ _ _ _ _ _ => trivial) hUfwS fun s _ ⟨N, hf1, hn1, hd1⟩ avs havs _ vden _ hsp _ _ => ?_
  rw [evs_cons (ev_lw hd1) evs_nil] at havs; cases havs
  have hvden := hsp (BitVec.ofNat 64 D_BLOB) rfl (by simp [Good]); simp only [PanSemResultExact.returned.injEq] at hvden; subst hvden
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUfwC)
    (fun _ _ _ _ _ _ => trivial) hUfwS fun s1 _ hs1 avs havs _ vnum _ hsp1 _ _ => ?_
  have hn2 : s1.locals.lookup (nm "numerator") = some (.val (.word N)) := by rw [hs1, lk_set_ne _ _ (by decide)]; exact hn1
  rw [evs_cons (ev_lw hn2) evs_nil] at havs; cases havs; subst hs1
  have hvnum := hsp1 N rfl (by simp [Good]); simp only [PanSemResultExact.returned.injEq] at hvnum; subst hvnum
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUfwC)
    (fun _ _ _ _ _ _ => trivial) hUfwS fun s2 _ hs2 avs havs _ vacc _ hsp2 _ _ => ?_
  have hf2 : s2.locals.lookup (nm "factor") = some (.val (.word 1)) := by
    rw [hs2, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hf1
  rw [evs_cons (ev_lw hf2) evs_nil] at havs; cases havs; subst hs2
  have hvacc := hsp2 1 rfl (by simp [Good]); simp only [PanSemResultExact.returned.injEq] at hvacc; subst hvacc
  refine Inv.costP_seq (R := fun t =>
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]))
    (Inv.costP_of_cost (Cost.mono (cost_call (Bh := 0) hUmulC (fun _ _ _ _ h => by cases h)) (by decide))) ?_ ?_
  · refine hoare_call_loc (funSpec_u256_mul1 guestCtx_code) fun s3 _ hs3 avs havs _ v _ hsp3 => ?_
    have hacc3 : s3.locals.lookup (nm "acc") = some (wv [1, 0, 0, 0]) := by rw [hs3]; exact lk_set_self _ _ _
    have hden3 : s3.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [hs3, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnum3 : s3.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by rw [hs3, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    rw [evs_cons (ev_lv_v hacc3) (evs_cons (ev_lv_v hden3) evs_nil)] at havs; cases havs
    obtain ⟨_, _, hretm⟩ := hsp3 1 (BitVec.ofNat 64 D_BLOB) rfl (by simp [Good])
    simp only [PanSemResultExact.returned.injEq] at hretm; subst hretm
    have heq1 : BitVec.ofNat 64 ((1 : BitVec 64).toNat * (BitVec.ofNat 64 D_BLOB).toNat) = BitVec.ofNat 64 D_BLOB := by decide
    have heq2 : BitVec.ofNat 64 ((1 : BitVec 64).toNat * (BitVec.ofNat 64 D_BLOB).toNat / 2 ^ 64) = 0 := by decide
    rw [heq1, heq2]
    exact fun _ => ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden3, by rw [lk_set_ne _ _ (by decide)]; exact hnum3, lk_set_self _ _ _⟩
  refine Inv.costP_dec fun s4 _ ⟨hden4, hnum4, hacc4⟩ _ _ _ => ?_
  refine Inv.costP_dec fun s5 _ hs5 vi hvi _ => ?_
  subst hs5; rw [ev_cw] at hvi; cases hvi
  refine Inv.costP_dec fun s6 _ hs6 _ _ _ => ?_
  subst hs6
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUzC)
    (fun _ _ _ _ _ _ => trivial) hUzS fun s7 _ hs7 avs havs _ vnz _ hsp4 _ _ => ?_
  have hacc7 : s7.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
    rw [hs7, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hacc4
  rw [evs_cons (ev_lv_v hacc7) evs_nil] at havs; cases havs; subst hs7
  have hvnz := hsp4 (BitVec.ofNat 64 D_BLOB) 0 0 0 rfl (by simp [Good]); simp only [PanSemResultExact.returned.injEq] at hvnz; subst hvnz
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (Cost.mono (cost_call (Bh := 0) Blob6.u256_div_cost (fun _ _ _ _ h => by cases h)) (by decide)) (cost_return _)))
  by_cases hNbig : 144 * D_BLOB ≤ N.toNat
  · refine Inv.CostP.mono (Inv.CostP.pre (te_while_case1_tight hNbig) ?_) (by decide)
    intro t _ ht
    have hden8 : t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hden4
    have hnum8 : t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnum4
    have hacc8 : t.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by rw [ht, lk_set_ne _ _ (by decide)]; exact hacc7
    have hi8 : t.locals.lookup (nm "i") = some (.val (.word 1)) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnz8 : t.locals.lookup (nm "nz") = some (.val (.word (isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0))) := by rw [ht]; exact lk_set_self _ _ _
    exact ⟨⟨hden8, hnum8, BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0, hacc8, hi8, hnz8, rfl⟩,
      BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, hacc8, hi8, by decide, by decide, by decide⟩
  · refine Inv.CostP.pre (te_while_case2_tight (N := N) (by omega)) ?_
    intro t _ ht
    have hden8 : t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hden4
    have hnum8 : t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnum4
    have hacc8 : t.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by rw [ht, lk_set_ne _ _ (by decide)]; exact hacc7
    have hi8 : t.locals.lookup (nm "i") = some (.val (.word 1)) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnz8 : t.locals.lookup (nm "nz") = some (.val (.word (isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0))) := by rw [ht]; exact lk_set_self _ _ _
    exact ⟨⟨hden8, hnum8, BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0, hacc8, hi8, hnz8, rfl⟩,
      BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, hacc8, hi8, by decide, by decide, by decide⟩

theorem calc_blob_cost_tight : CalleeCost σ guestCtx (nm "calculate_blob_gas_price") bCalcBlobTight := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, rfl, -, -⟩ := lookupCode_one code_calc_blob hl
  refine Inv.cost_of_costP_true ?_
  refine FourthConditionalCallCost.costP_decCall taylor_exp_costP_tight ?_ (funSpec_true _)
    fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_return _)
  intro s _ _ avs havs _
  obtain ⟨v1, r1, rfl, hv1, hr1⟩ := evs_cons_inv havs
  obtain ⟨v2, r2, rfl, _, hr2⟩ := evs_cons_inv hr1
  obtain ⟨v3, r3, rfl, hv3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3; rw [ev_cw] at hv1; cases hv1; rw [ev_cw] at hv3; cases hv3
  exact ⟨v2, rfl⟩

open AcceptedCostOverrideRules in
private def opBlobTblTight : TblState :=
  ([(nm "stack_push", 9663676433), (nm "pc_add", 0), (nm "charge_gas", 0),
    (nm "calculate_blob_gas_price", bCalcBlobTight), (nm "block_env", 0)], [], [])

open AcceptedCostOverrideRules in
private theorem opBlobTblTight_sound : StateSound σ guestCtx opBlobTblTight :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "block_env") (B := 0) (by decide_cbv)))
    calc_blob_cost_tight)
    (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "pc_add") (B := 0) (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))

theorem op_blobbasefee_cost_tight : CalleeCost σ guestCtx (nm "op_blobbasefee") bOpBlobbasefeeTight :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_op_blobbasefee) opBlobTblTight_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 553) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#eval ("bCalcBlobTight", bCalcBlobTight)
#eval ("bOpBlobbasefeeTight", bOpBlobbasefeeTight)
#print axioms calc_blob_cost_tight
#print axioms op_blobbasefee_cost_tight

end InitECandidate.Solver.Tight2
