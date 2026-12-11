import InitECandidate.Solver.Divm.BlobArith1
import InitECandidate.Solver.Divm.DDV
import InitECandidate.Solver.Divm.Again2

/-!
# Arithmetic specs for `u256_div` used by `taylor_exponential` (Part 2)

Two clean `FunSpec` theorems for `u256_div` on `guestCtx`:
1. `funSpec_u256_div_small`: for `0 < d < 2^32`, `u256_div(a, [d, 0, 0, 0])` returns `q` with
   `wn q = wn a / d.toNat` (exact).
2. `funSpec_u256_div_big`: for `d1 ≠ 0` and `wn a < 2 ^ (32 * K)` (`K ≤ 8`),
   `u256_div(a, [d0, d1, 0, 0])` returns `q` with
   `wn q < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.BlobArith2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Divm InitECandidate.Solver.Divm.DDV InitECandidate.Solver.Divm.VTop
open InitECandidate.Solver.Divm.BlobArith
open InitECandidate.Solver.MemSafe.Struct (PureR ev_wv_word)
open InitECandidate.Solver.Spec.Inv (rd Mem upd rd_upd store_word)
open InitECandidate.Solver.MemSafe.Helpers (digit u2dBody code_u256_to_digits dlBody code_digits_len
  dlAddr ev_dlAddr ddZero ddBody code_digits_divmod ddTail ixA)

variable {σ : Type}

theorem hoare_decCall' {X : Ctx 64} {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 →
      PanSemStateFiniteExact 64 σ → Prop} (hf : FunSpec σ X f R)
    (h : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : PanSemStateFiniteExact 64 σ),
        R vs (callEntryStateHOLFinite s callee) (.returned v) st →
        shapeEqHOL (shapeOfHOLExact v) sh = true →
        Hoare σ X (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k
          (fun r t => Q r { t with locals := t.locals.resVarEq (rn, s.locals.lookup rn) })) :
    Hoare σ X P (.decCall rn sh f args k) Q :=
  hoare_decCallS hf fun s hs hp vs hvs callee v st hR _ hsh => h s hs hp vs hvs callee v st hR hsh

theorem lk_res_ne (m : HolFiniteMapExact MlS (ValueHOL 64)) {x y : MlS}
    (ov : Option (ValueHOL 64)) (h : x ≠ y) : (m.resVarEq (x, ov)).lookup y = m.lookup y :=
  lookup_resVarEq_ne m ov h

theorem hoare_dec_res {X : Ctx 64} {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    (hQ : ∀ r t m, Q r t → Q r { t with locals := t.locals.resVarEq (x, m) })
    (h : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      Hoare σ X (fun t => t = setVarHOLFinite x v s) body Q) :
    Hoare σ X P (.dec x sh e body) Q :=
  hoare_dec fun s hs hp v hv hsh =>
    hoare_post (h s hs hp v hv hsh) fun r t _ _ hq => hQ r t _ hq

theorem hoare_decCall_mg {X : Ctx 64} {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 →
      PanSemStateFiniteExact 64 σ → Prop} (hf : FunSpec σ X f R)
    (hQ : ∀ r t m, Q r t → Q r { t with locals := m })
    (h : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : PanSemStateFiniteExact 64 σ),
        R vs (callEntryStateHOLFinite s callee) (.returned v) st →
        shapeEqHOL (shapeOfHOLExact v) sh = true →
        Hoare σ X (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Q) :
    Hoare σ X P (.decCall rn sh f args k) Q :=
  hoare_decCall' hf fun s hs hp vs hvs callee v st hR hsh =>
    hoare_post (h s hs hp vs hvs callee v st hR hsh) fun r t _ _ hq => hQ r t _ hq

theorem hoare_call_void {X : Ctx 64} {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {f : MlS} {args : List (ExpHOL 64)}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 →
      PanSemStateFiniteExact 64 σ → Prop} (hf : FunSpec σ X f R)
    (h : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : PanSemStateFiniteExact 64 σ),
        R vs (callEntryStateHOLFinite s callee) (.returned v) st →
        Q none { st with locals := s.locals }) :
    Hoare σ X P (.call (some (none, none)) f args) Q := by
  intro s hs hp
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) f args)]
  dsimp only
  split
  · intro ht; exact absurd ht (by simp)
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro ht; exact absurd ht (by simp)
    · rename_i body callee rs hlook
      split
      · intro ht; exact absurd ht (by simp)
      · have hspec := hf vs body callee rs hlook _ (entry_inCtx hs callee) rfl
        cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          rw [ho] at hspec; dsimp only at hspec
          cases r with
          | none => dsimp only; intro ht; exact absurd ht (by simp)
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · intro _; exact h s hs hp vs hvs callee v st (hspec _ rfl)
              · intro ht; exact absurd ht (by simp)
            | «break» | «continue» | error | timeOut | exception _ _ | finalFfi _ =>
              dsimp only; intro ht; exact absurd ht (by simp)

theorem ev_var_v {s : PanSemStateFiniteExact 64 σ} {x : MlS} {v : ValueHOL 64}
    (h : s.locals.lookup x = some v) : ev s (.var .local x) = some v := by
  simp only [ev, evalHOLExact]; exact h

theorem ev_lv_v {s : PanSemStateFiniteExact 64 σ} {x : MlS} {v : ValueHOL 64}
    (h : s.locals.lookup x = some v) : ev s (lv x) = some v := by
  rw [ev_lv]; exact h

theorem ev_wv_var {s : PanSemStateFiniteExact 64 σ} {x : MlS} {ws : List (BitVec 64)}
    (h : s.locals.lookup x = some (wv ws)) {i : Nat} (hi : i < ws.length) :
    ev s (.rfield i (.var .local x)) = some (.val (.word (ws.get ⟨i, hi⟩))) := by
  change ev s (.rfield i (lv x)) = _
  exact ev_wv_word h hi

theorem condTrue_cmp_inv {s : PanSemStateFiniteExact 64 σ} {o : Cmp} {a b : ExpHOL 64}
    (hc : CondTrue s (.cmp o a b)) :
    ∃ x y, ev s a = some (.val (.word x)) ∧ ev s b = some (.val (.word y)) ∧
      wordCmpHOL o x y = true := by
  obtain ⟨w, hw, hw0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  refine ⟨x, y, hx, hy, ?_⟩
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
  by_contra hf; simp only [Bool.not_eq_true] at hf; rw [hf] at hxy; simp at hxy; exact hw0 hxy

/-! ## 1. Base-`2^32` digit sums and `u256` limb conversion -/

/-- Sum of `k` base-`2^32` digits read from memory starting at `P`. -/
def dsum (M : Mem) (P : BitVec 64) : Nat → Nat
  | 0 => 0
  | k + 1 => dsum M P k + (rd M (P + BitVec.ofNat 64 (8 * k))).toNat * 2 ^ (32 * k)

theorem dsum_congr {M1 M2 : Mem} {P : BitVec 64} {k : Nat}
    (h : ∀ j, j < k → rd M1 (P + BitVec.ofNat 64 (8 * j)) = rd M2 (P + BitVec.ofNat 64 (8 * j))) :
    dsum M1 P k = dsum M2 P k := by
  induction k with
  | zero => rfl
  | succ k ih =>
    simp only [dsum]
    rw [ih (fun j hj => h j (by omega)), h k (by omega)]

theorem dsum_extend_zero {M : Mem} {P : BitVec 64} {k n : Nat} (hle : k ≤ n)
    (hz : ∀ j, k ≤ j → j < n → rd M (P + BitVec.ofNat 64 (8 * j)) = 0) :
    dsum M P n = dsum M P k := by
  induction n with
  | zero =>
    have hk0 : k = 0 := by omega
    subst hk0; rfl
  | succ n ih =>
    by_cases hkn : k = n + 1
    · subst hkn; rfl
    · simp only [dsum, hz n (by omega) (by omega), show (0 : BitVec 64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero]
      exact ih (by omega) (fun j h1 h2 => hz j h1 (by omega))

theorem dsum_lt {M : Mem} {P : BitVec 64} {k : Nat}
    (h : ∀ j, j < k → (rd M (P + BitVec.ofNat 64 (8 * j))).toNat < 2 ^ 32) :
    dsum M P k < 2 ^ (32 * k) := by
  induction k with
  | zero => simp [dsum]
  | succ k ih =>
    simp only [dsum]
    have h1 := ih (fun j hj => h j (by omega))
    have h2 := h k (by omega)
    have hp : 2 ^ (32 * (k + 1)) = 2 ^ 32 * 2 ^ (32 * k) := by
      rw [Nat.mul_add, Nat.mul_one, Nat.pow_add, Nat.mul_comm]
    rw [hp]
    have hle : (rd M (P + BitVec.ofNat 64 (8 * k))).toNat + 1 ≤ 2 ^ 32 := by omega
    have hmul : ((rd M (P + BitVec.ofNat 64 (8 * k))).toNat + 1) * 2 ^ (32 * k) ≤ 2 ^ 32 * 2 ^ (32 * k) :=
      Nat.mul_le_mul_right _ hle
    rw [Nat.add_mul, Nat.one_mul] at hmul
    omega

private theorem nat_lor_mul_two_pow (k a b : Nat) (ha : a < 2 ^ k) :
    a ||| (b * 2 ^ k) = a + b * 2 ^ k := by
  apply Nat.eq_of_testBit_eq
  intro i
  rw [Nat.testBit_or]
  have h1 : ∀ n m, n.testBit m = ((n / 2 ^ m) % 2 == 1) := by
    intro n m
    simp [Nat.testBit, Nat.shiftRight_eq_div_pow, Nat.and_one_is_mod]
  by_cases hi : i < k
  · have hmul : (b * 2 ^ k).testBit i = false := by
      rw [← Nat.shiftLeft_eq, Nat.testBit_shiftLeft]
      simp [show ¬(k ≤ i) by omega]
    rw [hmul, Bool.or_false, h1, h1]
    have hpow : 2 ^ k = 2 ^ i * 2 ^ (k - i) := by rw [← Nat.pow_add, Nat.add_sub_cancel' (by omega)]
    have hge1 : 2 ^ (k - i) = 2 * 2 ^ (k - i - 1) := by
      conv => lhs; rw [show k - i = (k - i - 1) + 1 by omega, Nat.pow_succ, Nat.mul_comm]
    have hmul' : b * 2 ^ k = (b * 2 ^ (k - i)) * 2 ^ i := by
      rw [hpow, Nat.mul_comm (2 ^ i), ← Nat.mul_assoc]
    rw [hmul', Nat.add_mul_div_right _ _ (Nat.two_pow_pos i),
        hge1, ← Nat.mul_assoc, Nat.mul_comm b 2, Nat.mul_assoc,
        Nat.add_mul_mod_self_left]
  · have ha0 : a.testBit i = false :=
      Nat.testBit_lt_two_pow (lt_of_lt_of_le ha (Nat.pow_le_pow_right (by decide) (by omega)))
    rw [ha0, Bool.false_or, h1, h1]
    have hpow : 2 ^ i = 2 ^ k * 2 ^ (i - k) := by rw [← Nat.pow_add, Nat.add_sub_cancel' (by omega)]
    rw [hpow, ← Nat.div_div_eq_div_mul, ← Nat.div_div_eq_div_mul,
        Nat.add_mul_div_right _ _ (Nat.two_pow_pos k),
        Nat.div_eq_of_lt ha, Nat.zero_add,
        Nat.mul_div_cancel _ (Nat.two_pow_pos k)]

theorem limbOf_toNat {M : Mem} {P : BitVec 64} {j : Nat}
    (hlo : (rd M (P + BitVec.ofNat 64 (16 * j))).toNat < 2 ^ 32)
    (hhi : (rd M (P + BitVec.ofNat 64 (16 * j + 8))).toNat < 2 ^ 32) :
    (limbOf M P j).toNat =
      (rd M (P + BitVec.ofNat 64 (16 * j))).toNat + (rd M (P + BitVec.ofNat 64 (16 * j + 8))).toNat * 2 ^ 32 := by
  unfold limbOf
  change (rd M (P + BitVec.ofNat 64 (16 * j)) ||| (rd M (P + BitVec.ofNat 64 (16 * j + 8)) <<< (32 : Nat))).toNat = _
  rw [BitVec.toNat_or, BitVec.toNat_shiftLeft, Nat.shiftLeft_eq]
  have hlt : (rd M (P + BitVec.ofNat 64 (16 * j + 8))).toNat * 2 ^ 32 < 2 ^ 64 := by omega
  rw [Nat.mod_eq_of_lt hlt]
  exact nat_lor_mul_two_pow 32 _ _ hlo

theorem wn_limbOf_eq_dsum {M : Mem} {P : BitVec 64}
    (h32 : ∀ j, j < 8 → (rd M (P + BitVec.ofNat 64 (8 * j))).toNat < 2 ^ 32) :
    wn [limbOf M P 0, limbOf M P 1, limbOf M P 2, limbOf M P 3] = dsum M P 8 := by
  rw [wn_four, wn4]
  have h0 := limbOf_toNat (M := M) (P := P) (j := 0) (h32 0 (by decide)) (h32 1 (by decide))
  have h1 := limbOf_toNat (M := M) (P := P) (j := 1) (h32 2 (by decide)) (h32 3 (by decide))
  have h2 := limbOf_toNat (M := M) (P := P) (j := 2) (h32 4 (by decide)) (h32 5 (by decide))
  have h3 := limbOf_toNat (M := M) (P := P) (j := 3) (h32 6 (by decide)) (h32 7 (by decide))
  simp only [dsum]
  rw [h0, h1, h2, h3]
  ring

theorem digit_lt_2_32 (as : List (BitVec 64)) (k : Nat) : (digit as k).toNat < 2 ^ 32 := by
  unfold digit
  split
  · rw [BitVec.toNat_and]
    have h1 : MemSafe.Helpers.mask32.toNat = 2 ^ 32 - 1 := by decide
    rw [h1, Nat.and_two_pow_sub_one_eq_mod]
    exact Nat.mod_lt _ (by decide)
  · rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
    have := (as.getD (k / 2) 0).isLt
    omega

theorem word_split32 (w : BitVec 64) :
    (w &&& BitVec.ofNat 64 4294967295).toNat + (w >>> (32 : Nat)).toNat * 2 ^ 32 = w.toNat := by
  rw [BitVec.toNat_and, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
  have h1 : (BitVec.ofNat 64 4294967295).toNat = 2 ^ 32 - 1 := by decide
  rw [h1, Nat.and_two_pow_sub_one_eq_mod]
  have := Nat.mod_add_div w.toNat (2 ^ 32)
  linarith

theorem dsum_of_digits {M : Mem} {P : BitVec 64} {a0 a1 a2 a3 : BitVec 64}
    (h : ∀ k, k < 8 → rd M (P + BitVec.ofNat 64 (8 * k)) = digit [a0, a1, a2, a3] k) :
    dsum M P 8 = wn [a0, a1, a2, a3] := by
  simp only [dsum, wn_four, wn4]
  rw [h 0 (by decide), h 1 (by decide), h 2 (by decide), h 3 (by decide),
      h 4 (by decide), h 5 (by decide), h 6 (by decide), h 7 (by decide)]
  simp only [digit, List.getD, MemSafe.Helpers.mask32,
    show (0 / 2 : Nat) = 0 from rfl, show (2 / 2 : Nat) = 1 from rfl,
    show (4 / 2 : Nat) = 2 from rfl, show (6 / 2 : Nat) = 3 from rfl,
    show (1 % 2 = 0) = False by decide, ite_true, ite_false,
    List.getElem?_cons_zero, List.getElem?_cons_succ, Option.getD_some]
  rw [← word_split32 a0, ← word_split32 a1, ← word_split32 a2, ← word_split32 a3]
  ring

theorem digit_zero_of_wn_lt {a0 a1 a2 a3 : BitVec 64} {K k : Nat} (hk : K ≤ k) (hk8 : k < 8)
    (hlt : wn [a0, a1, a2, a3] < 2 ^ (32 * K)) :
    digit [a0, a1, a2, a3] k = 0 := by
  have hpow : 2 ^ (32 * K) ≤ 2 ^ (32 * k) := Nat.pow_le_pow_right (by decide) (by omega)
  -- Express wn in terms of digits via dsum on an auxiliary memory
  let M : Mem := fun addr => .word (if h : ∃ j < 8, addr = BitVec.ofNat 64 (8 * j) then
    digit [a0, a1, a2, a3] (addr.toNat / 8) else 0)
  have hM : ∀ j, j < 8 → rd M (0 + BitVec.ofNat 64 (8 * j)) = digit [a0, a1, a2, a3] j := by
    intro j hj
    rw [show (0 : BitVec 64) + BitVec.ofNat 64 (8 * j) = BitVec.ofNat 64 (8 * j) from BitVec.zero_add _]
    simp only [rd, M]
    rw [dif_pos ⟨j, hj, rfl⟩]
    have hdiv : (BitVec.ofNat 64 (8 * j)).toNat / 8 = j := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega
    rw [hdiv]
  have hsum := dsum_of_digits (M := M) (P := 0) (a0 := a0) (a1 := a1) (a2 := a2) (a3 := a3) hM
  -- Every term in dsum is ≤ dsum M 0 8
  have hterm : ∀ j, j < 8 → (rd M (0 + BitVec.ofNat 64 (8 * j))).toNat * 2 ^ (32 * j) ≤ dsum M 0 8 := by
    intro j hj
    have aux : ∀ n, j < n → (rd M (0 + BitVec.ofNat 64 (8 * j))).toNat * 2 ^ (32 * j) ≤ dsum M 0 n := by
      intro n
      induction n with
      | zero => intro h; omega
      | succ n ih =>
        intro hjn
        simp only [dsum]
        by_cases heq : j = n
        · subst heq; omega
        · have := ih (by omega); omega
    exact aux 8 hj
  have htk := hterm k hk8
  rw [hM k hk8, hsum] at htk
  have hzero : (digit [a0, a1, a2, a3] k).toNat = 0 := by
    by_contra hnz
    have hge1 : 1 ≤ (digit [a0, a1, a2, a3] k).toNat := by omega
    have h1 : 2 ^ (32 * k) ≤ (digit [a0, a1, a2, a3] k).toNat * 2 ^ (32 * k) := by
      simpa using Nat.mul_le_mul_right (2 ^ (32 * k)) hge1
    omega
  exact BitVec.eq_of_toNat_eq (by simpa using hzero)

/-! ## 2. Exact `digits_len`, `ddZero`, and `u256_to_digits` frame specs -/

/-- Disjointness helper: distinct byte offsets `< 2^64` from the same base `W` never collide. -/
theorem off_ne {W : BitVec 64} {a b : Nat} (ha : a < 2 ^ 64) (hb : b < 2 ^ 64) (hab : a ≠ b) :
    W + BitVec.ofNat 64 a ≠ W + BitVec.ofNat 64 b :=
  add_ne_add (by simp only [BitVec.toNat_ofNat, Nat.mod_eq_of_lt ha, Nat.mod_eq_of_lt hb]; exact hab)

theorem add_off_eq (W : BitVec 64) (a b : Nat) :
    W + BitVec.ofNat 64 a + BitVec.ofNat 64 b = W + BitVec.ofNat 64 (a + b) := by
  rw [BitVec.add_assoc]; congr 1; apply BitVec.eq_of_toNat_eq; simp [Nat.add_mod]

theorem mul8_off (W : BitVec 64) (base : Nat) {I : BitVec 64} (hI : I.toNat < 2 ^ 50) :
    (W + BitVec.ofNat 64 base) + I * BitVec.ofNat 64 8 = W + BitVec.ofNat 64 (base + 8 * I.toNat) := by
  have hm : I * BitVec.ofNat 64 8 = BitVec.ofNat 64 (8 * I.toNat) := by
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
    rw [Nat.mod_eq_of_lt (by omega : 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    ring
  rw [hm, add_off_eq]

/-- `u256_to_digits(P, a)` writes ONLY to `{P + 8*j | j < 8}` and preserves `globals` and all other memory. -/
theorem u2d_full : FunSpec σ guestCtx (nm "u256_to_digits") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (P : BitVec 64) (as : List (BitVec 64)), vs = [.val (.word P), wv as] → as.length = 4 →
      t.globals = s.globals ∧
      (∀ k, k < 8 → rd t.memory (P + BitVec.ofNat 64 (8 * k)) = digit as k) ∧
      (∀ addr, (∀ k, k < 8 → addr ≠ P + BitVec.ofNat 64 (8 * k)) → rd t.memory addr = rd s.memory addr)) := by
  intro vs body callee rs hl s hs hloc r hr v hv P as hvs hlen
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hla, hlb⟩ := lookupCode_two code_u256_to_digits (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  subst hv
  have hp : s.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hla
  have ha : s.locals.lookup (nm "a") = some (wv as) := by rw [hloc]; exact hlb
  have hev : ∀ j, j < 4 → ∀ t' : PanSemStateFiniteExact 64 σ, t'.locals = s.locals →
      ev t' (.op .and [.rfield j (lv (nm "a")), cw 4294967295]) =
        some (.val (.word (digit as (2 * j)))) ∧
      ev t' (.shift .lsr (.rfield j (lv (nm "a"))) (cw 32)) =
        some (.val (.word (digit as (2 * j + 1)))) := fun j hj t' h' =>
    ⟨MemSafe.Helpers.ev_digit_even (by omega) (by rw [h']; exact ha),
     MemSafe.Helpers.ev_digit_odd (by omega) (by rw [h']; exact ha)⟩
  let InvU (k : Nat) (t : PanSemStateFiniteExact 64 σ) : Prop :=
    t.locals = s.locals ∧ t.globals = s.globals ∧
    (∀ j, j < k → rd t.memory (P + BitVec.ofNat 64 (8 * j)) = digit as j) ∧
    (∀ addr, (∀ j, j < k → addr ≠ P + BitVec.ofNat 64 (8 * j)) → rd t.memory addr = rd s.memory addr)
  have step : ∀ {k : Nat} (hk : k < 8) {e : ExpHOL 64} {rest : ProgHOL 64}
      {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop},
      (∀ t' : PanSemStateFiniteExact 64 σ, t'.locals = s.locals → ev t' e = some (.val (.word (digit as k)))) →
      Hoare σ guestCtx (InvU (k + 1)) rest Q →
      Hoare σ guestCtx (InvU k) (.seq (.store (MemSafe.Helpers.offP (nm "p") (8 * k)) e) rest) Q := by
    intro k hk e rest Q he hrest
    refine hoare_seq (R := fun r t => r = none ∧ InvU (k + 1) t) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr')
      (hoare_pre hrest fun _ _ h => h.2)
    refine hoare_store fun u _ ⟨hlocu, hgu, hd, hfr⟩ w val mem hwa hval hst => ?_
    rw [he u hlocu] at hval; cases hval
    rw [MemSafe.Helpers.ev_offP (by rw [hlocu]; exact hp)] at hwa; cases hwa
    rw [store_word hst]
    refine ⟨rfl, hlocu, hgu, fun j hj => ?_, fun addr had => ?_⟩
    · show rd (upd u.memory _ _) _ = _
      rw [rd_upd]
      by_cases hjk : j = k
      · subst hjk; rw [if_pos rfl]
      · rw [if_neg (ofNat_ne (by omega) hk hjk)]; exact hd j (by omega)
    · show rd (upd u.memory _ _) addr = _
      rw [rd_upd, if_neg (had k (by omega))]
      exact hfr addr (fun j hj => had j (by omega))
  have hfin : Hoare σ guestCtx (InvU 0) u2dBody (fun r t => ∀ v, r = some (.returned v) →
      t.globals = s.globals ∧
      (∀ k, k < 8 → rd t.memory (P + BitVec.ofNat 64 (8 * k)) = digit as k) ∧
      (∀ addr, (∀ k, k < 8 → addr ≠ P + BitVec.ofNat 64 (8 * k)) → rd t.memory addr = rd s.memory addr)) := by
    unfold u2dBody
    refine step (k := 0) (by decide) (fun t' h => (hev 0 (by decide) t' h).1) ?_
    refine step (k := 1) (by decide) (fun t' h => (hev 0 (by decide) t' h).2) ?_
    refine step (k := 2) (by decide) (fun t' h => (hev 1 (by decide) t' h).1) ?_
    refine step (k := 3) (by decide) (fun t' h => (hev 1 (by decide) t' h).2) ?_
    refine step (k := 4) (by decide) (fun t' h => (hev 2 (by decide) t' h).1) ?_
    refine step (k := 5) (by decide) (fun t' h => (hev 2 (by decide) t' h).2) ?_
    refine step (k := 6) (by decide) (fun t' h => (hev 3 (by decide) t' h).1) ?_
    refine step (k := 7) (by decide) (fun t' h => (hev 3 (by decide) t' h).2) ?_
    exact hoare_return fun t' _ h _ _ _ _ => ⟨h.2.1, h.2.2.1, h.2.2.2⟩
  exact hfin s hs ⟨rfl, rfl, fun _ h => absurd h (by omega), fun _ _ => rfl⟩ (by rw [hr]; trivial) _ hr

/-- Exact specification of `digits_len(P, N)` (`N ≤ 8`): memory & globals preserved,
    returns `N' ≤ N`, every digit at `N' .. N - 1` is `0`, and if `N' ≥ 1` digit `N' - 1` is nonzero. -/
theorem dl_exact : FunSpec σ guestCtx (nm "digits_len") (fun vs s r t => ∀ v, r = .returned v →
    ∀ P N : BitVec 64, vs = [.val (.word P), .val (.word N)] → N.toNat ≤ 8 →
      t.memory = s.memory ∧ t.globals = s.globals ∧
      ∃ N' : BitVec 64, v = .val (.word N') ∧ N'.toNat ≤ N.toNat ∧
        (∀ j, N'.toNat ≤ j → j < N.toNat → rd s.memory (P + BitVec.ofNat 64 (8 * j)) = 0) ∧
        (1 ≤ N'.toNat → rd s.memory (P + BitVec.ofNat 64 (8 * (N'.toNat - 1))) ≠ 0)) := by
  intro vs body callee rs hl s hs hloc r hr v hv P N hvs hN8
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hla, hlb⟩ := lookupCode_two code_digits_len (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs; subst hv
  let InvDL (u : PanSemStateFiniteExact 64 σ) : Prop :=
    u.memory = s.memory ∧ u.globals = s.globals ∧
    u.locals.lookup (nm "p") = some (.val (.word P)) ∧
    ∃ NN : BitVec 64, u.locals.lookup (nm "n") = some (.val (.word NN)) ∧ NN.toNat ≤ N.toNat ∧
      ∀ j, NN.toNat ≤ j → j < N.toNat → rd s.memory (P + BitVec.ofNat 64 (8 * j)) = 0
  let PostDL (r' : Option (PanSemResultExact 64)) (u : PanSemStateFiniteExact 64 σ) : Prop :=
    ∀ v', r' = some (.returned v') →
      u.memory = s.memory ∧ u.globals = s.globals ∧
      ∃ N' : BitVec 64, v' = .val (.word N') ∧ N'.toNat ≤ N.toNat ∧
        (∀ j, N'.toNat ≤ j → j < N.toNat → rd s.memory (P + BitVec.ofNat 64 (8 * j)) = 0) ∧
        (1 ≤ N'.toNat → rd s.memory (P + BitVec.ofNat 64 (8 * (N'.toNat - 1))) ≠ 0)
  have hfin : Hoare σ guestCtx InvDL dlBody PostDL := by
    unfold dlBody
    refine hoare_seq (R := fun r' u => (r' = none ∧ InvDL u ∧
        ∃ NN : BitVec 64, u.locals.lookup (nm "n") = some (.val (.word NN)) ∧ NN.toNat = 0) ∨
        (r' ≠ none ∧ PostDL r' u)) ?_
      (fun r' u _ hr' _ h => by rcases h with ⟨h0, _⟩ | ⟨_, hp⟩; exact absurd h0 hr'; exact hp) ?_
    · refine hoare_while (fun u h => h) ?_ fun u _ hI hc => ?_
      · refine Spec.hoare_seq (R := fun r' u => (r' = none ∧ InvDL u ∧
            ∃ NN : BitVec 64, u.locals.lookup (nm "n") = some (.val (.word NN)) ∧ 1 ≤ NN.toNat ∧
              rd s.memory (P + BitVec.ofNat 64 (8 * (NN.toNat - 1))) = 0) ∨
            ((∃ v', r' = some (.returned v')) ∧ PostDL r' u)) ?_ ?_ ?_
        · refine hoare_ite ?_ ?_
          · refine hoare_return fun u _ ⟨⟨⟨hm, hg, hp, NN, hn, hle, hzr⟩, hc⟩, w, hw, hw0⟩ rv hrv => Or.inr ⟨⟨rv, rfl⟩, ?_⟩
            intro v' hv'; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
            rw [ev_lw hn] at hrv; cases hrv
            refine ⟨hm, hg, NN, rfl, hle, hzr, fun h1 => ?_⟩
            obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
            obtain ⟨a, ha, -, hxv⟩ := ev_load_one hx
            rw [ev_dlAddr hp hn h1] at ha; cases ha
            rw [ev_cw] at hy; cases hy
            intro hz; apply hw0
            have hx0 : x = 0 := by
              rw [mem_word' u.memory, hm] at hxv
              simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxv
              rw [hxv]; exact hz
            subst hx0; simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
            rw [hxy]; simp [wordCmpHOL]
          · refine hoare_skip fun u _ ⟨⟨⟨hm, hg, hp, NN, hn, hle, hzr⟩, hc⟩, hfc⟩ => Or.inl ⟨rfl, ⟨hm, hg, hp, NN, hn, hle, hzr⟩, NN, hn, ?_, ?_⟩
            · obtain ⟨w, hw, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "n") u hc
              rw [hn] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw; subst hw
              rcases Nat.eq_zero_or_pos NN.toNat with h0 | h0
              · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
              · exact h0
            · have h1 : 1 ≤ NN.toNat := by
                obtain ⟨w, hw, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "n") u hc
                rw [hn] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw; subst hw
                rcases Nat.eq_zero_or_pos NN.toNat with h0 | h0
                · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
                · exact h0
              have hev : ev u (.load .one dlAddr) =
                  some (.val (.word (rd s.memory (P + BitVec.ofNat 64 (8 * (NN.toNat - 1)))))) := by
                have hd : u.memaddrs (P + BitVec.ofNat 64 (8 * (NN.toNat - 1))) := by
                  obtain ⟨x, _, hx, _, _⟩ := ev_cmp_inv hfc
                  obtain ⟨a, ha, hda, _⟩ := ev_load_one hx
                  rw [ev_dlAddr hp hn h1] at ha; cases ha; exact hda
                rw [ev_load_one_of (ev_dlAddr hp hn h1) hd, mem_word' u.memory, hm]
              have hne0 := cmp_val_false hfc hev (ev_cw _ 0)
              simpa [wordCmpHOL] using hne0
        · rintro r' u _ hr' _ (⟨h0, _⟩ | ⟨⟨v', rfl⟩, hp⟩)
          · exact absurd h0 hr'
          · exact ⟨fun h => (by cases h), fun h => (by cases h), fun h => (by cases h),
              fun _ _ => Or.inr ⟨by simp, hp⟩⟩
        · refine hoare_assign fun u _ h val hval _ => ?_
          rcases h with ⟨_, ⟨hm, hg, hp, NN, hn, hle, hzr⟩, NN', hn', h1, hz1⟩ | ⟨⟨_, hne⟩, _⟩
          · rw [hn] at hn'; cases hn'
            rw [ev_sub2 (ev_lw hn) (ev_cw _ 1)] at hval; cases hval
            have hsub : (NN - BitVec.ofNat 64 1).toNat = NN.toNat - 1 := by
              rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using h1)]; simp
            refine ⟨fun _ => ⟨hm, hg, by rw [lk_set_ne _ _ (by decide)]; exact hp, NN - BitVec.ofNat 64 1,
                lk_set_self _ _ _, by omega, fun j hj1 hj2 => ?_⟩, by simp, by simp, by simp⟩
            by_cases hjeq : j = NN.toNat - 1
            · subst hjeq; exact hz1
            · exact hzr j (by omega) hj2
          · cases hne
      · obtain ⟨hm, hg, hp, NN, hn, hle, hzr⟩ := hI
        have hN0 : NN.toNat = 0 := by
          have := cmp_val_false hc (ev_cw _ 0) (ev_lw hn)
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat] at this
          omega
        exact Or.inl ⟨rfl, ⟨hm, hg, hp, NN, hn, hle, hzr⟩, NN, hn, hN0⟩
    · refine hoare_return fun u _ h rv hrv => ?_
      rcases h with ⟨_, ⟨hm, hg, _, NN, hn, hle, hzr⟩, NN', hn', h0⟩ | ⟨hne, _⟩
      · rw [hn] at hn'; cases hn'
        rw [ev_cw] at hrv; cases hrv
        intro v' hv'; simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
        refine ⟨hm, hg, 0, rfl, by simp, fun j _ hj2 => hzr j (by omega) hj2, fun h1 => by simp at h1⟩
      · exact absurd rfl hne
  exact hfin s hs ⟨rfl, rfl, by rw [hloc]; exact hla, N, by rw [hloc]; exact hlb, le_refl _, fun _ h1 h2 => by omega⟩
    (by rw [hr]; trivial) _ hr

/-- `ddZero b K` writes `0` to `B + 8*j` for all `j < K`, preserves `globals`, all locals except `i`,
    and every memory address outside `{B + 8*j | j < K}`. -/
theorem ddZero_spec {b : String} {K : Nat} (hK : K ≤ 16) (hbi : nm "i" ≠ nm b)
    {s0 : PanSemStateFiniteExact 64 σ} {B : BitVec 64} :
    Hoare σ guestCtx (fun s => s.memory = s0.memory ∧ s.globals = s0.globals ∧
        s.locals.lookup (nm b) = some (.val (.word B)) ∧
        s.locals.lookup (nm "i") = some (.val (.word 0)) ∧
        ∀ n, n ≠ nm "i" → s.locals.lookup n = s0.locals.lookup n)
      (ddZero b K)
      (fun r t => r = none ∧ t.globals = s0.globals ∧
        (∀ j, j < K → rd t.memory (B + BitVec.ofNat 64 (8 * j)) = 0) ∧
        (∀ addr, (∀ j, j < K → addr ≠ B + BitVec.ofNat 64 (8 * j)) → rd t.memory addr = rd s0.memory addr) ∧
        ∀ n, n ≠ nm "i" → t.locals.lookup n = s0.locals.lookup n) := by
  let InvZ (s : PanSemStateFiniteExact 64 σ) : Prop :=
    s.globals = s0.globals ∧ s.locals.lookup (nm b) = some (.val (.word B)) ∧
    (∀ n, n ≠ nm "i" → s.locals.lookup n = s0.locals.lookup n) ∧
    ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ K ∧
      (∀ j, j < I.toNat → rd s.memory (B + BitVec.ofNat 64 (8 * j)) = 0) ∧
      (∀ addr, (∀ j, j < I.toNat → addr ≠ B + BitVec.ofNat 64 (8 * j)) → rd s.memory addr = rd s0.memory addr)
  refine hoare_pre (P := InvZ) ?_ fun s _ ⟨hm, hg, hb, hi, hoth⟩ =>
    ⟨hg, hb, hoth, 0, hi, by simp, fun _ h => by simp at h, fun _ _ => by rw [hm]⟩
  unfold ddZero
  refine hoare_while (fun _ h => h) ?_ fun s _ ⟨hg, hb, hoth, I, hi, hle, hzr, hfr⟩ hc => ?_
  · refine hoare_seq (R := fun r t => r = none ∧ t.globals = s0.globals ∧
        t.locals.lookup (nm b) = some (.val (.word B)) ∧
        (∀ n, n ≠ nm "i" → t.locals.lookup n = s0.locals.lookup n) ∧
        ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat < K ∧
          (∀ j, j < I.toNat + 1 → rd t.memory (B + BitVec.ofNat 64 (8 * j)) = 0) ∧
          (∀ addr, (∀ j, j < I.toNat + 1 → addr ≠ B + BitVec.ofNat 64 (8 * j)) → rd t.memory addr = rd s0.memory addr)) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_store fun s _ ⟨⟨hg, hb, hoth, I, hi, hle, hzr, hfr⟩, hc⟩ w v mem ha hv hst => ?_
      obtain ⟨I', hI', hlt⟩ := cond_var_const hc
      rw [hi] at hI'; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hI'; subst hI'
      have hIlt : I.toNat < K := by
        have := lower_true hlt
        rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)] at this; exact this
      rw [ev_cw] at hv; cases hv
      unfold ixA at ha
      rw [ev_add2 (ev_lw hb) (ev_mul2 (ev_lw hi) (ev_cw _ 8))] at ha; cases ha
      have hmul : I * BitVec.ofNat 64 8 = BitVec.ofNat 64 (8 * I.toNat) := by
        apply BitVec.eq_of_toNat_eq
        rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by omega : 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; ring
      rw [store_word hst, hmul]
      refine ⟨rfl, hg, hb, hoth, I, hi, hIlt, fun j hj => ?_, fun addr had => ?_⟩
      · show rd (upd s.memory _ _) _ = _
        rw [rd_upd]
        by_cases hjeq : j = I.toNat
        · subst hjeq; rw [if_pos rfl]; rfl
        · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hzr j (by omega)
      · show rd (upd s.memory _ _) addr = _
        rw [rd_upd, if_neg (had I.toNat (by omega))]
        exact hfr addr (fun j hj => had j (by omega))
    · refine hoare_assign fun s _ ⟨_, hg, hb, hoth, I, hi, hIlt, hzr, hfr⟩ v hv _ => ?_
      rw [ev_add2 (ev_lw hi) (ev_cw _ 1)] at hv; cases hv
      have hadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega)]
      refine ⟨fun _ => ⟨hg, by rw [lk_set_ne _ _ hbi]; exact hb,
        fun n hn => by rw [lk_set_ne _ _ hn.symm]; exact hoth n hn,
        I + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega,
        fun j hj => hzr j (by omega), fun addr had => hfr addr (fun j hj => had j (by omega))⟩,
        by simp, by simp, by simp⟩
  · have hge : K ≤ I.toNat := by
      have := cmp_val_false hc (ev_lw hi) (ev_cw _ K)
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat,
        Nat.mod_eq_of_lt (by omega : K < 2 ^ 64)] at this
      exact this
    have hEq : I.toNat = K := by omega
    rw [hEq] at hzr hfr
    exact ⟨rfl, hg, hzr, hfr, hoth⟩

/-! ## 3. `divmnu` when `n = 1` (exact schoolbook division by `d < 2^32`) -/

private def qtailOf (W : BitVec 64) (MM : Nat) (M : Mem) (j : Nat) : Nat :=
  if h : j < MM then
    (rd M (W + BitVec.ofNat 64 (216 + 8 * j))).toNat * 2 ^ (32 * j) + qtailOf W MM M (j + 1)
  else 0
termination_by MM - j

theorem divmnu_n1_spec : FunSpec σ guestCtx (nm "divmnu") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (W MM D : BitVec 64),
      vs = [.val (.word (W + BitVec.ofNat 64 216)), .val (.word (W + BitVec.ofNat 64 352)),
            .val (.word (W + BitVec.ofNat 64 424)), .val (.word MM),
            .val (.word (W + BitVec.ofNat 64 560)), .val (.word 1)] →
      1 ≤ MM.toNat → MM.toNat ≤ 8 →
      rd s.memory (W + BitVec.ofNat 64 560) = D → 0 < D.toNat → D.toNat < 2 ^ 32 →
      (∀ j, j < MM.toNat → (rd s.memory (W + BitVec.ofNat 64 (424 + 8 * j))).toNat < 2 ^ 32) →
      (∀ j, MM.toNat ≤ j → j < 8 → rd s.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) →
      t.globals = s.globals ∧
      (∀ j, j < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * j))).toNat < 2 ^ 32) ∧
      dsum t.memory (W + BitVec.ofNat 64 216) 8 = dsum s.memory (W + BitVec.ofNat 64 424) MM.toNat / D.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv W MM D hvs hMM1 hMM8 hD hDpos hD32 hU32 hQhi
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := MemSafe.lookupCode_gen code_dm hl
  subst hvs; subst hv
  have hq0 : s0.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
    rw [hloc]; exact (hall 0 (by simp [dmParams]) (by simp)).1
  have hr0 : s0.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) := by
    rw [hloc]; exact (hall 1 (by simp [dmParams]) (by simp)).1
  have hu0 : s0.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
    rw [hloc]; exact (hall 2 (by simp [dmParams]) (by simp)).1
  have hm0 : s0.locals.lookup (nm "m") = some (.val (.word MM)) := by
    rw [hloc]; exact (hall 3 (by simp [dmParams]) (by simp)).1
  have hv0 : s0.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
    rw [hloc]; exact (hall 4 (by simp [dmParams]) (by simp)).1
  have hn0 : s0.locals.lookup (nm "n") = some (.val (.word 1)) := by
    rw [hloc]; exact (hall 5 (by simp [dmParams]) (by simp)).1
  -- Partial quotient sum `∑_{t=j}^{MM-1} q[t] * 2^(32*t)`
  let qtail := qtailOf W MM.toNat
  have qtail_eq_dsum : ∀ (M : Mem) (j : Nat), j ≤ MM.toNat →
      dsum M (W + BitVec.ofNat 64 216) j + qtail M j = dsum M (W + BitVec.ofNat 64 216) MM.toNat := by
    intro M j hj
    induction hdiff : MM.toNat - j generalizing j with
    | zero =>
      have heq : j = MM.toNat := by omega
      subst heq
      dsimp only [qtail]; rw [qtailOf]; simp
    | succ d ih =>
      have hlt : j < MM.toNat := by omega
      dsimp only [qtail]; rw [qtailOf, dif_pos hlt]
      have h1 := ih (j + 1) (by omega) (by omega)
      dsimp only [qtail] at h1
      have hd : dsum M (W + BitVec.ofNat 64 216) (j + 1) =
          dsum M (W + BitVec.ofNat 64 216) j + (rd M (W + BitVec.ofNat 64 216 + BitVec.ofNat 64 (8 * j))).toNat * 2 ^ (32 * j) := rfl
      rw [add_off_eq] at hd
      omega
  have qtail_congr : ∀ {M1 M2 : Mem} (j : Nat),
      (∀ t, j ≤ t → t < MM.toNat → rd M1 (W + BitVec.ofNat 64 (216 + 8 * t)) = rd M2 (W + BitVec.ofNat 64 (216 + 8 * t))) →
      qtail M1 j = qtail M2 j := by
    intro M1 M2 j h
    induction hdiff : MM.toNat - j generalizing j with
    | zero =>
      have : ¬(j < MM.toNat) := by omega
      dsimp only [qtail]; rw [qtailOf, dif_neg this, qtailOf, dif_neg this]
    | succ d ih =>
      have hlt : j < MM.toNat := by omega
      dsimp only [qtail]
      conv_lhs => rw [qtailOf, dif_pos hlt]
      conv_rhs => rw [qtailOf, dif_pos hlt]
      have hih := ih (j + 1) (fun t h1 h2 => h t (by omega) h2) (by omega)
      dsimp only [qtail] at hih
      rw [h j (le_refl _) hlt, hih]
  let InvA (u : PanSemStateFiniteExact 64 σ) : Prop :=
    u.globals = s0.globals ∧
    u.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    u.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    u.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
    u.locals.lookup (nm "d") = some (.val (.word D)) ∧
    (∀ t, t < MM.toNat → rd u.memory (W + BitVec.ofNat 64 (424 + 8 * t)) = rd s0.memory (W + BitVec.ofNat 64 (424 + 8 * t))) ∧
    (∀ t, MM.toNat ≤ t → t < 8 → rd u.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
    ∃ J K : BitVec 64,
      u.locals.lookup (nm "j") = some (.val (.word J)) ∧
      u.locals.lookup (nm "k") = some (.val (.word K)) ∧
      J.toNat ≤ MM.toNat ∧ K.toNat < D.toNat ∧
      (∀ t, J.toNat ≤ t → t < MM.toNat → (rd u.memory (W + BitVec.ofNat 64 (216 + 8 * t))).toNat < 2 ^ 32) ∧
      qtail u.memory J.toNat * D.toNat + K.toNat * 2 ^ (32 * J.toNat) +
        dsum s0.memory (W + BitVec.ofNat 64 424) J.toNat =
        dsum s0.memory (W + BitVec.ofNat 64 424) MM.toNat
  let PostA (r' : Option (PanSemResultExact 64)) (t : PanSemStateFiniteExact 64 σ) : Prop :=
    r' ≠ none ∧ t.globals = s0.globals ∧
    (∀ j, j < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * j))).toNat < 2 ^ 32) ∧
    dsum t.memory (W + BitVec.ofNat 64 216) 8 = dsum s0.memory (W + BitVec.ofNat 64 424) MM.toNat / D.toNat
  have hfin : Hoare σ guestCtx (fun u => u = s0) dmBody PostA := by
    unfold dmBody
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vi hvi _ => ?_
    subst u; rw [ev_cw] at hvi; cases hvi
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vj hvj _ => ?_
    subst u; rw [ev_cw] at hvj; cases hvj
    refine Spec.hoare_seq (R := PostA) ?_ (fun _ _ _ _ _ h => h) (fun _ _ h _ => (h.1 rfl).elim)
    refine hoare_ite ?_ (fun u _ ⟨hu, hc⟩ _ => ?_)
    swap
    · subst hu
      have hn' : (setVarHOLFinite (nm "j") (.val (.word 0#64)) (setVarHOLFinite (nm "i") (.val (.word 0#64)) s0)).locals.lookup (nm "n") = some (.val (.word 1)) := by
        rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn0
      rw [ev_cmp (ev_var_v hn') (ev_cw _ 1)] at hc; simp [wordCmpHOL] at hc
    -- `n == 1` branch!
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ ⟨hu, _⟩ vd hvd _ => ?_
    subst hu
    obtain ⟨a, ha, -, hdv⟩ := ev_load_one hvd
    have hv' : (setVarHOLFinite (nm "j") (.val (.word 0#64)) (setVarHOLFinite (nm "i") (.val (.word 0#64)) s0)).locals.lookup (nm "v") =
        some (.val (.word (W + BitVec.ofNat 64 560))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hv0
    rw [ev_var_v hv'] at ha; cases ha
    have hvd' : vd = .val (.word D) := by
      rw [hdv, mem_word' (setVarHOLFinite (nm "j") (.val (.word 0#64)) (setVarHOLFinite (nm "i") (.val (.word 0#64)) s0)).memory]
      exact congrArg (fun x => ValueHOL.val (.word x)) hD
    subst hvd'
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vk hvk _ => ?_
    subst hu; rw [ev_cw] at hvk; cases hvk
    refine hoare_seq (R := fun r' u => r' = none ∧ InvA u) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun u _ hu vj hvj _ => ?_
      have hm' : u.locals.lookup (nm "m") = some (.val (.word MM)) := by
        rw [hu, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hm0
      rw [ev_var_v hm'] at hvj; cases hvj
      subst hu
      refine ⟨rfl, rfl,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hq0,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hr0,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu0,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        fun _ _ => rfl, hQhi, MM, 0, lk_set_self _ _ _,
        by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        le_refl _, by simpa using hDpos, fun _ h1 h2 => by omega, ?_⟩
      dsimp only [qtail]; rw [qtailOf, dif_neg (Nat.lt_irrefl _)]; simp
    refine hoare_seq (R := fun r' u => r' = none ∧ InvA u ∧
        ∃ K : BitVec 64, u.locals.lookup (nm "j") = some (.val (.word 0)) ∧
          u.locals.lookup (nm "k") = some (.val (.word K))) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := InvA) ?_ fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ fun u _ hI hc => ?_
      · refine hoare_seq (R := fun r' u => r' = none ∧ u.globals = s0.globals ∧
            u.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
            u.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
            u.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
            u.locals.lookup (nm "d") = some (.val (.word D)) ∧
            (∀ t, t < MM.toNat → rd u.memory (W + BitVec.ofNat 64 (424 + 8 * t)) = rd s0.memory (W + BitVec.ofNat 64 (424 + 8 * t))) ∧
            (∀ t, MM.toNat ≤ t → t < 8 → rd u.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
            ∃ J K : BitVec 64,
              u.locals.lookup (nm "j") = some (.val (.word J)) ∧
              u.locals.lookup (nm "k") = some (.val (.word K)) ∧
              J.toNat < MM.toNat ∧ K.toNat < D.toNat ∧
              (∀ t, J.toNat + 1 ≤ t → t < MM.toNat → (rd u.memory (W + BitVec.ofNat 64 (216 + 8 * t))).toNat < 2 ^ 32) ∧
              qtail u.memory (J.toNat + 1) * D.toNat + K.toNat * 2 ^ (32 * (J.toNat + 1)) +
                dsum s0.memory (W + BitVec.ofNat 64 424) (J.toNat + 1) =
                dsum s0.memory (W + BitVec.ofNat 64 424) MM.toNat) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_assign fun u _ ⟨⟨hg, hq, hr', hu, hd, hU, hQh, J, K, hj, hk, hJle, hKD, hQ32, heq⟩, hc⟩ vj hvj _ => ?_
          obtain ⟨w, hw, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "j") u hc
          rw [hj] at hw; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw; subst hw
          have hJpos : 1 ≤ J.toNat := by
            rcases Nat.eq_zero_or_pos J.toNat with h0 | h0
            · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
            · exact h0
          rw [ev_sub2 (ev_var_v hj) (ev_cw _ 1)] at hvj; cases hvj
          have hsub : (J - BitVec.ofNat 64 1).toNat = J.toNat - 1 := by
            rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using hJpos)]; simp
          have hsucc : (J - BitVec.ofNat 64 1).toNat + 1 = J.toNat := by omega
          refine ⟨rfl, hg, by rw [lk_set_ne _ _ (by decide)]; exact hq,
            by rw [lk_set_ne _ _ (by decide)]; exact hr', by rw [lk_set_ne _ _ (by decide)]; exact hu,
            by rw [lk_set_ne _ _ (by decide)]; exact hd, hU, hQh, J - BitVec.ofNat 64 1, K,
            lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hk,
            by omega, hKD, by rw [hsucc]; exact hQ32, by rw [hsucc]; exact heq⟩
        · refine hoare_decCall' (funSpec_div64by32_exact guestCtx_code) fun u _ ⟨_, hg, hq, hr', hu, hd, hU, hQh, J, K, hj, hk, hJlt, hKD, hQ32, heq⟩ avs havs callee val st hspec _ => ?_
          obtain ⟨v1, r1, rfl, hv1, hr1⟩ := evs_cons_inv havs
          obtain ⟨v2, r2, rfl, hv2, hr2⟩ := evs_cons_inv hr1
          obtain ⟨v3, r3, rfl, hv3, hr3⟩ := evs_cons_inv hr2
          rw [evs_nil] at hr3; cases hr3
          rw [ev_var_v hk] at hv1; cases hv1
          rw [ev_var_v hd] at hv3; cases hv3
          obtain ⟨au, hau, -, hval2⟩ := ev_load_one hv2
          rw [ev_add2 (ev_var_v hu) (ev_mul2 (ev_var_v hj) (ev_cw _ 8))] at hau; cases hau
          rw [mul8_off W 424 (by omega)] at hval2
          have hv2w : v2 = .val (.word (rd s0.memory (W + BitVec.ofNat 64 (424 + 8 * J.toNat)))) := by
            rw [hval2, mem_word' u.memory, hU J.toNat hJlt]
          subst hv2w
          have hsp := hspec K (rd s0.memory (W + BitVec.ofNat 64 (424 + 8 * J.toNat))) D rfl hKD hD32 (hU32 J.toNat hJlt) (by simp [Tracked])
          obtain ⟨hmst, hgst, Q, R, hret, hQlt, hRD, hdiv⟩ := hsp
          simp only [callEntryStateHOLFinite] at hmst hgst
          simp only [PanSemResultExact.returned.injEq] at hret; subst hret
          refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
              w.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
              w.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
              w.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
              w.locals.lookup (nm "d") = some (.val (.word D)) ∧
              w.locals.lookup (nm "j") = some (.val (.word J)) ∧
              w.locals.lookup (nm "qr") = some (wv [Q, R]) ∧
              (∀ t, t < MM.toNat → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * t)) = rd s0.memory (W + BitVec.ofNat 64 (424 + 8 * t))) ∧
              (∀ t, MM.toNat ≤ t → t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
              (∀ t, J.toNat ≤ t → t < MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t))).toNat < 2 ^ 32) ∧
              qtail w.memory J.toNat * D.toNat + R.toNat * 2 ^ (32 * J.toNat) +
                dsum s0.memory (W + BitVec.ofNat 64 424) J.toNat =
                dsum s0.memory (W + BitVec.ofNat 64 424) MM.toNat) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_store fun w _ hw wa val' mem hwa hval' hst => ?_
            subst hw
            have hqr : (setVarHOLFinite (nm "qr") (wv [Q, R]) { st with locals := u.locals }).locals.lookup (nm "qr") = some (wv [Q, R]) :=
              lk_set_self _ _ _
            have hq' : (setVarHOLFinite (nm "qr") (wv [Q, R]) { st with locals := u.locals }).locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
              rw [lk_set_ne _ _ (by decide)]; exact hq
            have hj' : (setVarHOLFinite (nm "qr") (wv [Q, R]) { st with locals := u.locals }).locals.lookup (nm "j") = some (.val (.word J)) := by
              rw [lk_set_ne _ _ (by decide)]; exact hj
            rw [ev_wv_var hqr (i := 0) (by simp)] at hval'; cases hval'
            rw [ev_add2 (ev_var_v hq') (ev_mul2 (ev_var_v hj') (ev_cw _ 8))] at hwa; cases hwa
            rw [mul8_off W 216 (by omega)] at hst
            rw [store_word hst]
            have hqt : qtail (upd st.memory (W + BitVec.ofNat 64 (216 + 8 * J.toNat)) Q) J.toNat =
                Q.toNat * 2 ^ (32 * J.toNat) + qtail u.memory (J.toNat + 1) := by
              conv_lhs => dsimp only [qtail]; rw [qtailOf, dif_pos hJlt]
              have hself : rd (upd st.memory (W + BitVec.ofNat 64 (216 + 8 * J.toNat)) Q)
                  (W + BitVec.ofNat 64 (216 + 8 * J.toNat)) = Q := by rw [rd_upd, if_pos rfl]
              rw [hself]
              congr 1
              apply qtail_congr
              intro t ht1 ht2
              rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega)), hmst]
            refine ⟨rfl, hgst.trans hg, hq',
              by rw [lk_set_ne _ _ (by decide)]; exact hr',
              by rw [lk_set_ne _ _ (by decide)]; exact hu,
              by rw [lk_set_ne _ _ (by decide)]; exact hd,
              hj', hqr,
              fun t ht => by
                show rd (upd st.memory _ _) _ = _
                rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega)), hmst]; exact hU t ht,
              fun t ht1 ht2 => by
                show rd (upd st.memory _ _) _ = _
                rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega)), hmst]; exact hQh t ht1 ht2,
              fun t ht1 ht2 => by
                show (rd (upd st.memory _ _) _).toNat < 2 ^ 32
                rw [rd_upd]
                by_cases hteq : t = J.toNat
                · subst hteq; rw [if_pos rfl]; exact hQlt
                · rw [if_neg (off_ne (by omega) (by omega) (by omega)), hmst]; exact hQ32 t (by omega) ht2,
              ?_⟩
            show qtail (upd st.memory (W + BitVec.ofNat 64 (216 + 8 * J.toNat)) Q) J.toNat * _ + _ + _ = _
            rw [hqt]
            have hdstep : dsum s0.memory (W + BitVec.ofNat 64 424) (J.toNat + 1) =
                dsum s0.memory (W + BitVec.ofNat 64 424) J.toNat +
                (rd s0.memory (W + BitVec.ofNat 64 (424 + 8 * J.toNat))).toNat * 2 ^ (32 * J.toNat) := by
              simp only [dsum, add_off_eq]
            have hpow : 2 ^ (32 * (J.toNat + 1)) = 2 ^ 32 * 2 ^ (32 * J.toNat) := by
              rw [Nat.mul_add, Nat.mul_one, Nat.pow_add, Nat.mul_comm]
            rw [hdstep, hpow] at heq
            have hmul : (Q.toNat * D.toNat + R.toNat) * 2 ^ (32 * J.toNat) =
                (K.toNat * 2 ^ 32 + (rd s0.memory (W + BitVec.ofNat 64 (424 + 8 * J.toNat))).toNat) * 2 ^ (32 * J.toNat) :=
              congrArg (· * 2 ^ (32 * J.toNat)) hdiv
            linarith
          · refine hoare_assign fun w _ ⟨_, hgw, hqw, hrw, huw, hdw, hjw, hqr, hUw, hQhw, hQ32w, heqw⟩ val' hval' _ => ?_
            rw [ev_wv_var hqr (i := 1) (by simp)] at hval'; cases hval'
            refine ⟨fun _ => ⟨hgw,
              by rw [lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hqw,
              by rw [lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hrw,
              by rw [lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact huw,
              by rw [lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hdw,
              hUw, hQhw, J, R,
              by rw [lk_res_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hjw,
              by rw [lk_res_ne _ _ (by decide)]; exact lk_set_self _ _ _,
              by omega, hRD, hQ32w, heqw⟩, by simp, by simp, by simp⟩
      · obtain ⟨hg, hq, hr', hu, hd, hU, hQh, J, K, hj, hk, hJle, hKD, hQ32, heq⟩ := hI
        have hJ0 : J = 0 := by
          have := cmp_val_false hc (ev_cw _ 0) (ev_var_v hj)
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat, Nat.zero_mod] at this
          exact BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega)
        subst hJ0
        exact ⟨rfl, ⟨hg, hq, hr', hu, hd, hU, hQh, 0, K, hj, hk, hJle, hKD, hQ32, heq⟩, K, hj, hk⟩
    -- Final `store r k; return 0`
    refine hoare_seq (R := fun r' u => r' = none ∧ u.globals = s0.globals ∧
        (∀ j, j < 8 → (rd u.memory (W + BitVec.ofNat 64 (216 + 8 * j))).toNat < 2 ^ 32) ∧
        dsum u.memory (W + BitVec.ofNat 64 216) 8 = dsum s0.memory (W + BitVec.ofNat 64 424) MM.toNat / D.toNat) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun u _ ⟨_, ⟨hg, hq, hr', hu, hd, hU, hQh, J, K, hj, hk, hJle, hKD, hQ32, heq⟩, K', hj0, hk'⟩ wa val' mem hwa hval' hst => ?_
      rw [hj] at hj0; cases hj0
      rw [ev_var_v hr'] at hwa; cases hwa
      rw [ev_var_v hk] at hval'; cases hval'
      rw [store_word hst]
      have hqpres : ∀ j, j < 8 → rd (upd u.memory (W + BitVec.ofNat 64 352) K) (W + BitVec.ofNat 64 (216 + 8 * j)) =
          rd u.memory (W + BitVec.ofNat 64 (216 + 8 * j)) := fun j hj8 => by
        rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]
      refine ⟨rfl, hg, fun j hj8 => ?_, ?_⟩
      · rw [hqpres j hj8]
        by_cases hjm : j < MM.toNat
        · exact hQ32 j (by simp) hjm
        · rw [hQh j (by omega) hj8]; decide
      · have hcongr : dsum (upd u.memory (W + BitVec.ofNat 64 352) K) (W + BitVec.ofNat 64 216) 8 =
            dsum u.memory (W + BitVec.ofNat 64 216) 8 := by
          apply dsum_congr; intro j hj8; rw [add_off_eq]; exact hqpres j hj8
        rw [hcongr, dsum_extend_zero hMM8 (fun j h1 h2 => by rw [add_off_eq]; exact hQh j h1 h2)]
        have hqt0 := qtail_eq_dsum u.memory 0 (Nat.zero_le _)
        simp only [dsum, Nat.zero_add] at hqt0
        simp only [show (0 : BitVec 64).toNat = 0 from rfl, Nat.mul_zero, Nat.pow_zero, Nat.mul_one, dsum, Nat.add_zero] at heq
        rw [← hqt0]
        -- `qtail * D + K = dsum u` with `K < D` → `qtail = dsum u / D`!
        rw [← heq, Nat.mul_comm (qtail u.memory 0) D.toNat, Nat.mul_add_div hDpos, Nat.div_eq_of_lt hKD, Nat.add_zero]
    · exact hoare_return fun u _ ⟨_, hg, h32, hd⟩ _ _ => ⟨by simp, hg, h32, hd⟩
  have hres := hfin s0 hs0 rfl (by rw [hr]; trivial)
  exact hres.2

/-! ## 4. `divmnu` when `2 ≤ n ≤ mm ≤ 8`: `q[0..mm-n] < 2^32` and `q[mm-n+1..7] = 0` -/

/-- Arithmetic core for Knuth D's multiply-subtract loop:
    if `un < 2^32`, `0 ≤ k ≤ 2^32 + 1`, `qhat < 2^32`, `vn < 2^32`, then
    `k' = (p >>> 32) - (t >>>s 32)` satisfies `0 ≤ k' ≤ 2^32 + 1`, and if `qhat = 0 ∧ k = 0` then `k' = 0`. -/
theorem mulsub_carry_bound {un k qhat vn : BitVec 64}
    (hun : un.toNat < 2 ^ 32) (hk : k.toNat ≤ 2 ^ 32 + 1)
    (hq : qhat.toNat < 2 ^ 32) (hvn : vn.toNat < 2 ^ 32) :
    let p := qhat * vn
    let t := un - k - (p &&& M32)
    let k' := (p >>> 32) - BitVec.sshiftRight t 32
    k'.toNat ≤ 2 ^ 32 + 1 ∧ (qhat = 0 → k = 0 → k' = 0) := by
  intro p t k'
  have hp_nat : p.toNat = qhat.toNat * vn.toNat := by
    rw [BitVec.toNat_mul, Nat.mod_eq_of_lt (by nlinarith)]
  have hphi : (p >>> 32).toNat < 2 ^ 32 := by
    change (p >>> (32 : Nat)).toNat < 2 ^ 32
    rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow, hp_nat]
    have : qhat.toNat * vn.toNat < 2 ^ 64 := by nlinarith
    omega
  have hplo : (p &&& M32).toNat < 2 ^ 32 := by
    rw [BitVec.toNat_and, show M32.toNat = 2 ^ 32 - 1 from rfl, Nat.and_two_pow_sub_one_eq_mod]
    exact Nat.mod_lt _ (by decide)
  -- Express `t.toInt` cleanly!
  have ht_int : t.toInt = (un.toNat : Int) - (k.toNat : Int) - ((p &&& M32).toNat : Int) := by
    have h1 : (un - k).toInt = (un.toNat : Int) - (k.toNat : Int) := by
      rw [BitVec.toInt_sub, BitVec.toInt_eq_toNat_of_lt (by omega), BitVec.toInt_eq_toNat_of_lt (by omega)]
      rw [Int.bmod_eq_of_le (by omega) (by omega)]
    rw [BitVec.toInt_sub, h1, BitVec.toInt_eq_toNat_of_lt (by omega)]
    rw [Int.bmod_eq_of_le (by omega) (by omega)]
  have hasr_int : (BitVec.sshiftRight t 32).toInt = t.toInt / (2 ^ 32 : Int) := by
    rw [BitVec.toInt_sshiftRight, Int.shiftRight_eq_div_pow]
    norm_num
  have hasr_range : -2 ≤ (BitVec.sshiftRight t 32).toInt ∧ (BitVec.sshiftRight t 32).toInt ≤ 0 := by
    rw [hasr_int]
    have hlo : -(2 * (2 ^ 32 : Int)) ≤ t.toInt := by omega
    have hhi : t.toInt < (2 ^ 32 : Int) := by omega
    omega
  constructor
  · -- `k' = (p >>> 32) - (t >>>s 32)` has `0 ≤ k'.toInt ≤ 2^32 + 1`!
    have hk'_int : k'.toInt = ((p >>> 32).toNat : Int) - (BitVec.sshiftRight t 32).toInt := by
      rw [BitVec.toInt_sub, BitVec.toInt_eq_toNat_of_lt (by omega)]
      rw [Int.bmod_eq_of_le (by omega) (by omega)]
    have hk'_nn : 0 ≤ k'.toInt := by omega
    have hk'_toNat : (k'.toNat : Int) = k'.toInt := by
      rw [BitVec.toInt_eq_toNat_of_lt]
      by_contra hge
      have hlt : k'.toInt < 0 := by
        rw [BitVec.toInt_eq_toNat_cond]; split <;> omega
      omega
    omega
  · intro hq0 hk0
    subst hq0; subst hk0
    have hp0 : p = 0 := by simp [p]
    have ht0 : t = un := by simp [t, hp0]
    have hasr0 : BitVec.sshiftRight un 32 = 0 := by
      apply BitVec.eq_of_toInt_eq
      rw [BitVec.toInt_sshiftRight, BitVec.toInt_eq_toNat_of_lt (by omega), Int.shiftRight_eq_div_pow]
      change (un.toNat : Int) / (2 ^ 32 : Int) = (0 : BitVec 64).toInt
      rw [show (0 : BitVec 64).toInt = 0 from rfl]
      omega
    simp [k', hp0, ht0, hasr0]

theorem divmnu_big_spec : FunSpec σ guestCtx (nm "divmnu") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (W MM N : BitVec 64),
      vs = [.val (.word (W + BitVec.ofNat 64 216)), .val (.word (W + BitVec.ofNat 64 352)),
            .val (.word (W + BitVec.ofNat 64 424)), .val (.word MM),
            .val (.word (W + BitVec.ofNat 64 560)), .val (.word N)] →
      s.globals.lookup (nm "u256_ws") = some (.val (.word W)) →
      2 ≤ N.toNat → N.toNat ≤ MM.toNat → MM.toNat ≤ 8 →
      (∀ j, j < MM.toNat → (rd s.memory (W + BitVec.ofNat 64 (424 + 8 * j))).toNat < 2 ^ 32) →
      (∀ j, j < 8 → rd s.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) →
      t.globals = s.globals ∧
      (∀ j, j ≤ MM.toNat - N.toNat → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * j))).toNat < 2 ^ 32) ∧
      (∀ j, MM.toNat - N.toNat < j → j < 8 → rd t.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0)) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv W MM N hvs hW0 hN2 hNM hMM8 hU32 hQ0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := MemSafe.lookupCode_gen code_dm hl
  subst hvs; subst hv
  have hq0 : s0.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
    rw [hloc]; exact (hall 0 (by simp [dmParams]) (by simp)).1
  have hr0 : s0.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) := by
    rw [hloc]; exact (hall 1 (by simp [dmParams]) (by simp)).1
  have hu0 : s0.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
    rw [hloc]; exact (hall 2 (by simp [dmParams]) (by simp)).1
  have hm0 : s0.locals.lookup (nm "m") = some (.val (.word MM)) := by
    rw [hloc]; exact (hall 3 (by simp [dmParams]) (by simp)).1
  have hv0 : s0.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
    rw [hloc]; exact (hall 4 (by simp [dmParams]) (by simp)).1
  have hn0 : s0.locals.lookup (nm "n") = some (.val (.word N)) := by
    rw [hloc]; exact (hall 5 (by simp [dmParams]) (by simp)).1
  let MemOK (M : Mem) : Prop :=
    (∀ t, t ≤ MM.toNat → (rd M (W + BitVec.ofNat 64 (8 * t))).toNat < 2 ^ 32) ∧
    (∀ t, t < N.toNat → (rd M (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ∧
    (∀ t, t ≤ MM.toNat - N.toNat → (rd M (W + BitVec.ofNat 64 (216 + 8 * t))).toNat < 2 ^ 32) ∧
    (∀ t, MM.toNat - N.toNat < t → t < 8 → rd M (W + BitVec.ofNat 64 (216 + 8 * t)) = 0)
  let BaseL (u : PanSemStateFiniteExact 64 σ) : Prop :=
    u.globals = s0.globals ∧
    u.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
    u.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
    u.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
    u.locals.lookup (nm "m") = some (.val (.word MM)) ∧
    u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
    u.locals.lookup (nm "n") = some (.val (.word N)) ∧
    u.locals.lookup (nm "un") = some (.val (.word (W + BitVec.ofNat 64 0))) ∧
    u.locals.lookup (nm "vn") = some (.val (.word (W + BitVec.ofNat 64 144)))
  let PostB (r' : Option (PanSemResultExact 64)) (t : PanSemStateFiniteExact 64 σ) : Prop :=
    ∀ v', r' = some (.returned v') →
      t.globals = s0.globals ∧
      (∀ j, j ≤ MM.toNat - N.toNat → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * j))).toNat < 2 ^ 32) ∧
      (∀ j, MM.toNat - N.toNat < j → j < 8 → rd t.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0)
  have hBase_set : ∀ {x : MlS} {val : ValueHOL 64} {u : PanSemStateFiniteExact 64 σ},
      x ≠ nm "q" → x ≠ nm "r" → x ≠ nm "u" → x ≠ nm "m" → x ≠ nm "v" → x ≠ nm "n" →
      x ≠ nm "un" → x ≠ nm "vn" → BaseL u → BaseL (setVarHOLFinite x val u) := by
    intro x val u h1 h2 h3 h4 h5 h6 h7 h8 ⟨hg, b1, b2, b3, b4, b5, b6, b7, b8⟩
    exact ⟨hg, by rw [lk_set_ne _ _ h1]; exact b1, by rw [lk_set_ne _ _ h2]; exact b2,
      by rw [lk_set_ne _ _ h3]; exact b3, by rw [lk_set_ne _ _ h4]; exact b4,
      by rw [lk_set_ne _ _ h5]; exact b5, by rw [lk_set_ne _ _ h6]; exact b6,
      by rw [lk_set_ne _ _ h7]; exact b7, by rw [lk_set_ne _ _ h8]; exact b8⟩
  have hBase_res : ∀ {x : MlS} {m : Option (ValueHOL 64)} {u : PanSemStateFiniteExact 64 σ},
      x ≠ nm "q" → x ≠ nm "r" → x ≠ nm "u" → x ≠ nm "m" → x ≠ nm "v" → x ≠ nm "n" →
      x ≠ nm "un" → x ≠ nm "vn" → BaseL u → BaseL { u with locals := u.locals.resVarEq (x, m) } := by
    intro x m u h1 h2 h3 h4 h5 h6 h7 h8 ⟨hg, b1, b2, b3, b4, b5, b6, b7, b8⟩
    exact ⟨hg, by rw [lk_res_ne _ _ h1]; exact b1, by rw [lk_res_ne _ _ h2]; exact b2,
      by rw [lk_res_ne _ _ h3]; exact b3, by rw [lk_res_ne _ _ h4]; exact b4,
      by rw [lk_res_ne _ _ h5]; exact b5, by rw [lk_res_ne _ _ h6]; exact b6,
      by rw [lk_res_ne _ _ h7]; exact b7, by rw [lk_res_ne _ _ h8]; exact b8⟩
  have hResLoop : ∀ {I : PanSemStateFiniteExact 64 σ → Prop} {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
      {x : MlS},
      (∀ t m, I t → I { t with locals := t.locals.resVarEq (x, m) }) →
      (∀ r t m, Q r t → Q r { t with locals := t.locals.resVarEq (x, m) }) →
      ∀ (r : Option (PanSemResultExact 64)) t m,
        ((r = none → I t) ∧ (r = some .continue → I t) ∧ (r = some .break → Q none t) ∧ (∀ v, r = some (.returned v) → Q r t)) →
        let t' := { t with locals := t.locals.resVarEq (x, m) }
        ((r = none → I t') ∧ (r = some .continue → I t') ∧ (r = some .break → Q none t') ∧ (∀ v, r = some (.returned v) → Q r t')) :=
    fun hI hQ _ t m ⟨h1, h2, h3, h4⟩ => ⟨fun h => hI t m (h1 h), fun h => hI t m (h2 h), fun h => hQ none t m (h3 h), fun v h => hQ _ t m (h4 v h)⟩
  have hBase_small2 : ∀ {u : PanSemStateFiniteExact 64 σ}, BaseL u → Small2 u := fun h =>
    ⟨MM, N, h.2.2.2.2.1, h.2.2.2.2.2.2.1, hNM, hMM8⟩
  have hmem_mask : ∀ w : BitVec 64, (w &&& M32).toNat < 2 ^ 32 := fun w => by
    rw [BitVec.toNat_and, show M32.toNat = 2 ^ 32 - 1 from rfl, Nat.and_two_pow_sub_one_eq_mod]
    exact Nat.mod_lt _ (by decide)
  have hPure_mg : ∀ {fs : List MlS}, (∀ f, fs.contains f = true → MemSafe.Helpers.ROSpec σ guestCtx f) →
      ∀ {p : ProgHOL 64}, MemSafe.Helpers.pureR fs p = true → ∀ {s : PanSemStateFiniteExact 64 σ}, InCtx s guestCtx →
      Good (evaluateHOLFiniteState s p).1 →
      (evaluateHOLFiniteState s p).2.memory = s.memory ∧ (evaluateHOLFiniteState s p).2.globals = s.globals := by
    intro fs hfs p hp s hs hg
    have h := MemSafe.Helpers.hoareG_pureR (Rf := fun _ => False) (s0 := s) hfs p hp s hs ⟨rfl, fun _ _ => rfl⟩ hg
    exact ⟨funext fun a => h.1.2 a id, h.1.1⟩
  have hRO_d64 : MemSafe.Helpers.ROSpec σ guestCtx (nm "div64by32") := by
    have hpr : MemSafe.Helpers.pureR [] d64Body = true := by decide_cbv
    intro vs' body' callee' rs' hl' s' hs' _ r' hr' hg'
    rw [guestCtx_code] at hl'
    obtain ⟨ps', hps'⟩ := lookupCode_some hl'
    rw [code_d64] at hps'
    have hb : body' = d64Body := (congrArg (fun e => e.2.1) (Option.some.inj hps')).symm
    subst hb
    have hmem := hPure_mg (fs := []) (fun _ h => by simp at h) hpr hs' (by rw [hr']; exact hg')
    exact ⟨hmem.2, hmem.1⟩
  have hRO_nlz : MemSafe.Helpers.ROSpec σ guestCtx (nm "nlz32") := by
    have hpr : MemSafe.Helpers.pureR [] (fnEntry Guest.Software.guestFn_nlz32).2.2.1 = true := by decide_cbv
    intro vs' body' callee' rs' hl' s' hs' _ r' hr' hg'
    rw [guestCtx_code] at hl'
    have hcn : guestCode (nm "nlz32") = some ([(nm "x", .one)], (fnEntry Guest.Software.guestFn_nlz32).2.2.1, .one) := by
      have h : fnEntry Guest.Software.guestFn_nlz32 =
          (nm "nlz32", [(nm "x", .one)], (fnEntry Guest.Software.guestFn_nlz32).2.2.1, .one) := by
        conv => lhs; cbv
        conv => rhs; cbv
      exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 62) (by decide)) ⟨_, rfl⟩ h
    obtain ⟨ps', hps'⟩ := lookupCode_some hl'
    rw [hcn] at hps'
    have hb : body' = (fnEntry Guest.Software.guestFn_nlz32).2.2.1 := (congrArg (fun e => e.2.1) (Option.some.inj hps')).symm
    subst hb
    have hmem := hPure_mg (fs := []) (fun _ h => by simp at h) hpr hs' (by rw [hr']; exact hg')
    exact ⟨hmem.2, hmem.1⟩
  have hITE_pure : MemSafe.Helpers.pureR [nm "div64by32"] DB.ITE = true := by decide_cbv
  have hAG_pure : MemSafe.Helpers.pureR [] DB.AG = true := by decide_cbv
  have hfin : Hoare σ guestCtx (fun u => u = s0) dmBody PostB := by
    unfold dmBody
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vi hvi _ => ?_
    subst u; rw [ev_cw] at hvi; cases hvi
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu vj hvj _ => ?_
    subst u; rw [ev_cw] at hvj; cases hvj
    -- `dmc0`: `n == 1` is FALSE since `2 ≤ N.toNat`
    refine Spec.hoare_seq (R := fun r' u => r' = none ∧ u.memory = s0.memory ∧ u.globals = s0.globals ∧
        u.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) ∧
        u.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) ∧
        u.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
        u.locals.lookup (nm "m") = some (.val (.word MM)) ∧
        u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) ∧
        u.locals.lookup (nm "n") = some (.val (.word N))) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite (fun u _ ⟨hu, hc⟩ _ => ?_) (hoare_skip fun u _ ⟨hu, _⟩ => ?_)
      · subst hu
        have hn' : (setVarHOLFinite (nm "j") (.val (.word 0#64)) (setVarHOLFinite (nm "i") (.val (.word 0#64)) s0)).locals.lookup (nm "n") = some (.val (.word N)) := by
          rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn0
        obtain ⟨w, hw, hw0⟩ := hc
        rw [ev_cmp (ev_var_v hn') (ev_cw _ 1)] at hw; cases hw
        simp only [wordCmpHOL, beq_iff_eq] at hw0
        split at hw0
        · rename_i heq; have := congrArg BitVec.toNat heq; simp at this; omega
        · exact absurd rfl hw0
      · subst hu
        exact ⟨rfl, rfl, rfl,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hq0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hr0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hm0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hv0,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn0⟩
    -- `un := u256_ws + 0; vn := u256_ws + 144; s := nlz32(...)`
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ ⟨_, hm, hg, b1, b2, b3, b4, b5, b6⟩ vun hvun _ => ?_
    have hgw : ev u (.var .global (nm "u256_ws")) = some (.val (.word W)) := by
      simp only [ev, evalHOLExact, hg]; exact hW0
    rw [ev_add2 hgw (ev_cw _ 0)] at hvun; cases hvun
    refine hoare_dec_mg (fun _ _ _ h => h) fun u1 _ hu1 vvn hvvn _ => ?_
    subst hu1
    have hgw1 : ev (setVarHOLFinite (nm "un") (.val (.word (W + BitVec.ofNat 64 0))) u) (.var .global (nm "u256_ws")) =
        some (.val (.word W)) := by simp only [ev, evalHOLExact, setVarHOLFinite]; rw [hg]; exact hW0
    rw [ev_add2 hgw1 (ev_cw _ 144)] at hvvn; cases hvvn
    refine hoare_decCall_mg (R := fun vs' s' r' t' => ∀ v', r' = .returned v' → t'.memory = s'.memory ∧ t'.globals = s'.globals)
      (fun vs' body' callee' rs' hl' s' hs' hloc' r' hr' v' hv' => by
        have h := hRO_nlz vs' body' callee' rs' hl' s' hs' hloc' r' hr' (by subst hv'; simp [Good])
        exact ⟨h.2, h.1⟩)
      (fun _ _ _ h => h)
      fun u2 _ hu2 _ _ _ vs' st' hsp _ => ?_
    subst hu2
    obtain ⟨hmst, hgst⟩ := hsp vs' rfl
    -- Now in state `u3 := setVarHOLFinite (nm "s") vs' { st' with locals := ... }`:
    -- `BaseL u3`, `u3.memory = s0.memory`!
    have hBase3 : BaseL (setVarHOLFinite (nm "s") vs' { st' with locals := (setVarHOLFinite (nm "vn") (.val (.word (W + BitVec.ofNat 64 144))) (setVarHOLFinite (nm "un") (.val (.word (W + BitVec.ofNat 64 0))) u)).locals }) := by
      refine ⟨hgst.trans hg, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b1
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b2
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b3
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b4
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b5
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact b6
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
      · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hmem3 : (setVarHOLFinite (nm "s") vs' { st' with locals := (setVarHOLFinite (nm "vn") (.val (.word (W + BitVec.ofNat 64 144))) (setVarHOLFinite (nm "un") (.val (.word (W + BitVec.ofNat 64 0))) u)).locals }).memory = s0.memory :=
      hmst.trans hm
    -- Step A: `dmc1; dmc2; dmc3` fills `vn[0..N-1]` with `< 2^32`, leaving `u[0..MM-1]` and `q[0..7]` untouched.
    let InvVN (w : PanSemStateFiniteExact 64 σ) : Prop :=
      BaseL w ∧
      (∀ t, t < MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (424 + 8 * t))).toNat < 2 ^ 32) ∧
      (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
      ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat < N.toNat ∧
        ∀ t, I.toNat < t → t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32
    refine hoare_seq (R := fun r' w => r' = none ∧ InvVN w) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ hw vi hvi _ => ?_
      subst hw
      rw [ev_sub2 (ev_var_v hBase3.2.2.2.2.2.2.1) (ev_cw _ 1)] at hvi; cases hvi
      have hsub : (N - BitVec.ofNat 64 1).toNat = N.toNat - 1 := toNat_sub1 (by omega)
      refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hBase3,
        by rw [show st'.memory = s0.memory from hmst.trans hm]; exact hU32,
        by rw [show st'.memory = s0.memory from hmst.trans hm]; exact hQ0, N - BitVec.ofNat 64 1, lk_set_self _ _ _,
        by omega, fun t ht1 ht2 => by omega⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
        (∀ t, t < MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (424 + 8 * t))).toNat < 2 ^ 32) ∧
        (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
        ∀ t, 1 ≤ t → t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := InvVN) ?_ fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ fun w _ ⟨hB, hU, hQ, I, hi, hIN, hvn⟩ hc => ?_
      · refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
            (∀ t, t < MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (424 + 8 * t))).toNat < 2 ^ 32) ∧
            (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
            ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ 1 ≤ I.toNat ∧ I.toNat < N.toNat ∧
              ∀ t, I.toNat ≤ t → t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_store fun w _ ⟨⟨hB, hU, hQ, I, hi, hIN, hvn⟩, hc⟩ wa val' mem hwa hval' hst => ?_
          obtain ⟨wi, hwi, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") w hc
          rw [hi] at hwi; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwi; subst hwi
          have hI1 : 1 ≤ I.toNat := by
            rcases Nat.eq_zero_or_pos I.toNat with h0 | h0
            · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
            · exact h0
          rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.2) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 144 (by omega)] at hst
          obtain ⟨x1, x2, -, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
          rw [ev_cw] at hx2; cases hx2
          rw [store_word hst]
          refine ⟨rfl, hB,
            fun t ht => by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hU t ht,
            fun t ht => by show rd (upd w.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ t ht,
            I, hi, hI1, hIN, fun t ht1 ht2 => ?_⟩
          show (rd (upd w.memory _ _) _).toNat < 2 ^ 32
          rw [rd_upd]
          by_cases hteq : t = I.toNat
          · subst hteq; rw [if_pos rfl]; exact hmem_mask x1
          · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hvn t (by omega) ht2
        · refine hoare_assign fun w _ ⟨_, hB, hU, hQ, I, hi, hI1, hIN, hvn⟩ val' hval' _ => ?_
          rw [ev_sub2 (ev_var_v hi) (ev_cw _ 1)] at hval'; cases hval'
          have hsub : (I - BitVec.ofNat 64 1).toNat = I.toNat - 1 := toNat_sub1 hI1
          refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
            hU, hQ, I - BitVec.ofNat 64 1, lk_set_self _ _ _, by omega, fun t ht1 ht2 => hvn t (by omega) ht2⟩,
            by simp, by simp, by simp⟩
      · have hI0 : I.toNat = 0 := by
          have := cmp_val_false hc (ev_cw _ 0) (ev_var_v hi)
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat,
            show (0 : BitVec 64).toNat = 0 from rfl] at this; omega
        exact ⟨rfl, hB, hU, hQ, fun t ht1 ht2 => hvn t (by omega) ht2⟩
    -- `dmc3`: store `vn[0]`
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
        (∀ t, t < MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (424 + 8 * t))).toNat < 2 ^ 32) ∧
        (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
        ∀ t, t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun w _ ⟨_, hB, hU, hQ, hvn⟩ wa val' mem hwa hval' hst => ?_
      rw [ev_var_v hB.2.2.2.2.2.2.2.2] at hwa; cases hwa
      obtain ⟨x1, x2, -, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
      rw [ev_cw] at hx2; cases hx2
      rw [store_word hst]
      refine ⟨rfl, hB,
        fun t ht => by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hU t ht,
        fun t ht => by show rd (upd w.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ t ht,
        fun t ht => ?_⟩
      show (rd (upd w.memory _ _) _).toNat < 2 ^ 32
      rw [rd_upd]
      rcases Nat.eq_zero_or_pos t with rfl | htpos
      · rw [if_pos rfl]; exact hmem_mask x1
      · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hvn t htpos ht
    -- Step B: `dmc4; dmc5; dmc6; dmc7` fills `un[0..MM]` with `< 2^32`, leaving `vn[0..N-1]` and `q[0..7]` untouched!
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
        (∀ t, t < MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (424 + 8 * t))).toNat < 2 ^ 32) ∧
        (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
        (∀ t, t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ∧
        (rd w.memory (W + BitVec.ofNat 64 (8 * MM.toNat))).toNat < 2 ^ 32) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun w _ ⟨_, hB, hU, hQ, hvn⟩ wa val' mem hwa hval' hst => ?_
      rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.1) (ev_mul2 (ev_var_v hB.2.2.2.2.1) (ev_cw _ 8))] at hwa; cases hwa
      rw [mul8_off W 0 (by omega)] at hst; simp only [Nat.zero_add] at hst
      obtain ⟨y1, y2, hy1, -, z, hz, rfl⟩ := Spec.Inv.ev_shift_inv hval'
      obtain ⟨au, hau, -, hvu⟩ := ev_load_one hy1
      rw [ev_add2 (ev_var_v hB.2.2.2.1) (ev_mul2 (ev_sub2 (ev_var_v hB.2.2.2.2.1) (ev_cw _ 1)) (ev_cw _ 8))] at hau; cases hau
      have hsub : (MM - BitVec.ofNat 64 1).toNat = MM.toNat - 1 := toNat_sub1 (by omega)
      rw [mul8_off W 424 (by omega), hsub] at hvu
      have hy1lt : y1.toNat < 2 ^ 32 := by
        rw [mem_word' w.memory] at hvu
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvu
        rw [hvu]; exact hU (MM.toNat - 1) (by omega)
      have hzlt : z.toNat < 2 ^ 32 := by
        simp only [wordShiftHOL] at hz
        split at hz
        · cases hz
        · simp only [Option.some.injEq] at hz; subst hz
          rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
          exact lt_of_le_of_lt (Nat.div_le_self _ _) hy1lt
      rw [store_word hst]
      refine ⟨rfl, hB,
        fun t ht => by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hU t ht,
        fun t ht => by show rd (upd w.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ t ht,
        fun t ht => by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hvn t ht,
        by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_pos rfl]; exact hzlt⟩
    -- `dmc5; dmc6; dmc7`
    let InvUN (w : PanSemStateFiniteExact 64 σ) : Prop :=
      BaseL w ∧
      (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
      (∀ t, t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ∧
      ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat < MM.toNat ∧
        ∀ t, I.toNat < t → t ≤ MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (8 * t))).toNat < 2 ^ 32
    refine hoare_seq (R := fun r' w => r' = none ∧ InvUN w) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ ⟨_, hB, hU, hQ, hvn, hunm⟩ vi hvi _ => ?_
      rw [ev_sub2 (ev_var_v hB.2.2.2.2.1) (ev_cw _ 1)] at hvi; cases hvi
      have hsub : (MM - BitVec.ofNat 64 1).toNat = MM.toNat - 1 := toNat_sub1 (by omega)
      refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
        hQ, hvn, MM - BitVec.ofNat 64 1, lk_set_self _ _ _, by omega, fun t ht1 ht2 => ?_⟩
      have hteq : t = MM.toNat := by omega
      subst hteq; exact hunm
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
        (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
        (∀ t, t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ∧
        ∀ t, 1 ≤ t → t ≤ MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (8 * t))).toNat < 2 ^ 32) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := InvUN) ?_ fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ fun w _ ⟨hB, hQ, hvn, I, hi, hIM, hun⟩ hc => ?_
      · refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧
            (∀ t, t < 8 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * t)) = 0) ∧
            (∀ t, t < N.toNat → (rd w.memory (W + BitVec.ofNat 64 (144 + 8 * t))).toNat < 2 ^ 32) ∧
            ∃ I : BitVec 64, w.locals.lookup (nm "i") = some (.val (.word I)) ∧ 1 ≤ I.toNat ∧ I.toNat < MM.toNat ∧
              ∀ t, I.toNat ≤ t → t ≤ MM.toNat → (rd w.memory (W + BitVec.ofNat 64 (8 * t))).toNat < 2 ^ 32) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_store fun w _ ⟨⟨hB, hQ, hvn, I, hi, hIM, hun⟩, hc⟩ wa val' mem hwa hval' hst => ?_
          obtain ⟨wi, hwi, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "i") w hc
          rw [hi] at hwi; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwi; subst hwi
          have hI1 : 1 ≤ I.toNat := by
            rcases Nat.eq_zero_or_pos I.toNat with h0 | h0
            · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
            · exact h0
          rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.1) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 0 (by omega)] at hst; simp only [Nat.zero_add] at hst
          obtain ⟨x1, x2, -, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
          rw [ev_cw] at hx2; cases hx2
          rw [store_word hst]
          refine ⟨rfl, hB,
            fun t ht => by show rd (upd w.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ t ht,
            fun t ht => by show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hvn t ht,
            I, hi, hI1, hIM, fun t ht1 ht2 => ?_⟩
          show (rd (upd w.memory _ _) _).toNat < 2 ^ 32
          rw [rd_upd]
          by_cases hteq : t = I.toNat
          · subst hteq; rw [if_pos rfl]; exact hmem_mask x1
          · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hun t (by omega) ht2
        · refine hoare_assign fun w _ ⟨_, hB, hQ, hvn, I, hi, hI1, hIM, hun⟩ val' hval' _ => ?_
          rw [ev_sub2 (ev_var_v hi) (ev_cw _ 1)] at hval'; cases hval'
          have hsub : (I - BitVec.ofNat 64 1).toNat = I.toNat - 1 := toNat_sub1 hI1
          refine ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
            hQ, hvn, I - BitVec.ofNat 64 1, lk_set_self _ _ _, by omega, fun t ht1 ht2 => hun t (by omega) ht2⟩,
            by simp, by simp, by simp⟩
      · have hI0 : I.toNat = 0 := by
          have := cmp_val_false hc (ev_cw _ 0) (ev_var_v hi)
          simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, BitVec.toNat_ofNat,
            show (0 : BitVec 64).toNat = 0 from rfl] at this; omega
        exact ⟨rfl, hB, hQ, hvn, fun t ht1 ht2 => hun t (by omega) ht2⟩
    -- `dmc7`: store `un[0]` → establishes `MemOK`!
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ MemOK w.memory) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun w _ ⟨_, hB, hQ, hvn, hun⟩ wa val' mem hwa hval' hst => ?_
      rw [ev_var_v hB.2.2.2.2.2.2.2.1] at hwa; cases hwa
      obtain ⟨x1, x2, -, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
      rw [ev_cw] at hx2; cases hx2
      rw [store_word hst]
      refine ⟨rfl, hB, ?_, ?_, ?_, ?_⟩
      · intro t ht
        show (rd (upd w.memory _ _) _).toNat < 2 ^ 32
        rw [rd_upd]
        rcases Nat.eq_zero_or_pos t with rfl | htpos
        · rw [if_pos rfl]; exact hmem_mask x1
        · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hun t htpos ht
      · intro t ht
        show (rd (upd w.memory _ _) _).toNat < 2 ^ 32
        rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hvn t ht
      · intro t ht
        show (rd (upd w.memory _ _) _).toNat < 2 ^ 32
        rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega)), hQ t (by omega)]; decide
      · intro t ht1 ht2
        show rd (upd w.memory _ _) _ = 0
        rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ t ht2
    -- `dec vtop; dec vsec; j := m - n + 1; while 0 < j { dBody }; dmc9`
    refine hoare_dec_mg (fun _ _ _ h => h) fun w _ ⟨_, hB, hM⟩ _ _ _ => ?_
    refine hoare_dec_mg (fun _ _ _ h => h) fun w1 _ hw1 _ _ _ => ?_
    subst hw1
    let InvJ (w : PanSemStateFiniteExact 64 σ) : Prop :=
      BaseL w ∧ MemOK w.memory ∧
      ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ MM.toNat - N.toNat + 1
    refine hoare_seq (R := fun r' w => r' = none ∧ InvJ w) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w2 _ hw2 vj hvj _ => ?_
      have hB2 : BaseL w2 := by
        rw [hw2]
        exact hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB)
      rw [ev_add2 (ev_sub2 (ev_var_v hB2.2.2.2.2.1) (ev_var_v hB2.2.2.2.2.2.2.1)) (ev_cw _ 1)] at hvj; cases hvj
      subst hw2
      have hsub : (MM - N).toNat = MM.toNat - N.toNat := BitVec.toNat_sub_of_le (BitVec.le_def.mpr hNM)
      have hadd : (MM - N + BitVec.ofNat 64 1).toNat = MM.toNat - N.toNat + 1 := by
        rw [BitVec.toNat_add, hsub, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
      refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB2,
        hM, MM - N + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩
    -- Main `while dCond dBody` loop!
    have hInvJ_res : ∀ {x : MlS},
        x ≠ nm "q" → x ≠ nm "r" → x ≠ nm "u" → x ≠ nm "m" → x ≠ nm "v" → x ≠ nm "n" →
        x ≠ nm "un" → x ≠ nm "vn" → x ≠ nm "j" →
        ∀ (r : Option (PanSemResultExact 64)) t m,
          ((r = none → InvJ t) ∧ (r = some .continue → InvJ t) ∧
            (r = some .break → ((none : Option (PanSemResultExact 64)) = none ∧ BaseL t ∧ MemOK t.memory)) ∧
            (∀ v, r = some (.returned v) → (r = none ∧ BaseL t ∧ MemOK t.memory))) →
          let t' := { t with locals := t.locals.resVarEq (x, m) }
          ((r = none → InvJ t') ∧ (r = some .continue → InvJ t') ∧
            (r = some .break → ((none : Option (PanSemResultExact 64)) = none ∧ BaseL t' ∧ MemOK t'.memory)) ∧
            (∀ v, r = some (.returned v) → (r = none ∧ BaseL t' ∧ MemOK t'.memory))) :=
      fun h1 h2 h3 h4 h5 h6 h7 h8 h9 _ t m h =>
        ⟨fun hn => let ⟨hb, hm, J, hj, hle⟩ := h.1 hn; ⟨hBase_res h1 h2 h3 h4 h5 h6 h7 h8 hb, hm, J, by rw [lk_res_ne _ _ h9]; exact hj, hle⟩,
         fun hc => let ⟨hb, hm, J, hj, hle⟩ := h.2.1 hc; ⟨hBase_res h1 h2 h3 h4 h5 h6 h7 h8 hb, hm, J, by rw [lk_res_ne _ _ h9]; exact hj, hle⟩,
         fun hb => ⟨(h.2.2.1 hb).1, hBase_res h1 h2 h3 h4 h5 h6 h7 h8 (h.2.2.1 hb).2.1, (h.2.2.1 hb).2.2⟩,
         fun v hr => ⟨(h.2.2.2 v hr).1, hBase_res h1 h2 h3 h4 h5 h6 h7 h8 (h.2.2.2 v hr).2.1, (h.2.2.2 v hr).2.2⟩⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ MemOK w.memory) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := InvJ) ?_ fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ fun w _ ⟨hB, hM, _⟩ _ => ⟨rfl, hB, hM⟩
      unfold dBody
      refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ MemOK w.memory ∧
          ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ MM.toNat - N.toNat) ?_
        (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_assign fun w _ ⟨⟨hB, hM, J, hj, hJle⟩, hc⟩ vj hvj _ => ?_
        obtain ⟨wj, hwj, hne⟩ := nonzero_lower_zero (σ := σ) (width := 64) (nm "j") w hc
        rw [hj] at hwj; simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwj; subst hwj
        have hJ1 : 1 ≤ J.toNat := by
          rcases Nat.eq_zero_or_pos J.toNat with h0 | h0
          · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h0)) hne
          · exact h0
        rw [ev_sub2 (ev_var_v hj) (ev_cw _ 1)] at hvj; cases hvj
        have hsub : (J - BitVec.ofNat 64 1).toNat = J.toNat - 1 := toNat_sub1 hJ1
        exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
          hM, J - BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩
      -- `dec ujn := un[j + n]`
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun w _ ⟨_, hB, hM, J, hj, hJle⟩ vujn hvujn _ => ?_
      obtain ⟨au, hau, -, hvu⟩ := ev_load_one hvujn
      rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.1) (ev_mul2 (ev_add2 (ev_var_v hj) (ev_var_v hB.2.2.2.2.2.2.1)) (ev_cw _ 8))] at hau; cases hau
      have hjn : (J + N).toNat = J.toNat + N.toNat := by
        rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
      rw [mul8_off W 0 (by omega), hjn] at hvu; simp only [Nat.zero_add] at hvu
      set UJN := rd w.memory (W + BitVec.ofNat 64 (8 * (J.toNat + N.toNat)))
      have hUJNlt : UJN.toNat < 2 ^ 32 := hM.1 (J.toNat + N.toNat) (by omega)
      have hvujn' : vujn = .val (.word UJN) := by rw [hvu, mem_word' w.memory]
      subst hvujn'
      -- `dRest`: 4 `dec`s (`ujn1, ujn2, qhat, rhat`), then `DB.P0`!
      unfold dRest
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun w1 _ hw1 _ _ _ => ?_
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun w2 _ hw2 _ _ _ => ?_
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun w3 _ hw3 _ _ _ => ?_
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun w4 _ hw4 vrhat _ _ => ?_
      set w4' := setVarHOLFinite (nm "rhat") vrhat w4
      change Hoare σ guestCtx (fun t => t = w4') DB.P0 _
      rw [DB.eP0]
      have hB4 : BaseL w4' ∧ MemOK w4'.memory ∧ w4'.locals.lookup (nm "j") = some (.val (.word J)) ∧
          w4'.locals.lookup (nm "ujn") = some (.val (.word UJN)) := by
        dsimp only [w4']; subst hw4; subst hw3; subst hw2; subst hw1
        refine ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
          (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB)))),
          hM, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hj,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _⟩
      -- `DB.ITE`: preserves memory, globals, `BaseL`, `j`, `ujn`, and yields `QH` (`qhat < 2^32`)!
      have hITE_full : Hoare σ guestCtx (fun t => t = w4') DB.ITE (fun r' t => r' = none ∧ BaseL t ∧ MemOK t.memory ∧
          t.locals.lookup (nm "j") = some (.val (.word J)) ∧ t.locals.lookup (nm "ujn") = some (.val (.word UJN)) ∧ QH t) := by
        intro t ht htw hgood
        subst htw
        have hjq := ite_hoare w4' ht (hBase_small2 hB4.1) hgood
        have hpr := hPure_mg (fs := [nm "div64by32"])
          (fun f hf => by simp at hf; subst hf; exact hRO_d64) hITE_pure ht (by
            rcases h : (evaluateHOLFiniteState w4' DB.ITE).1 with _ | r'
            · simp [Good]
            · rw [h] at hjq; exact absurd hjq.1 (by simp))
        have hnone : (evaluateHOLFiniteState w4' DB.ITE).1 = none := hjq.1
        have hkp : ∀ x, keepsB x DB.ITE = true → (evaluateHOLFiniteState w4' DB.ITE).2.locals.lookup x = w4'.locals.lookup x :=
          fun x hk => keepsB_sound (σ := σ) x DB.ITE hk w4' (Or.inl hnone)
        refine ⟨hnone, ⟨hpr.2.trans hB4.1.1,
          (hkp _ (by decide_cbv)).trans hB4.1.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.1,
          (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.1,
          (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.2.1,
          (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB4.1.2.2.2.2.2.2.2.2⟩,
          by rw [hpr.1]; exact hB4.2.1,
          (hkp _ (by decide_cbv)).trans hB4.2.2.1,
          (hkp _ (by decide_cbv)).trans hB4.2.2.2, hjq.2.2⟩
      refine Spec.hoare_seq hITE_full (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun w5 _ ⟨_, hB5, hM5, hj5, hujn5, hQ5⟩ vag hvag _ => ?_
      -- `DB.AG`: preserves memory, globals, `BaseL`, `j`, `ujn`, and preserves `QH`!
      have hAG_full : Hoare σ guestCtx (fun t => t = setVarHOLFinite (nm "again") vag w5) DB.AG
          (fun r' t => r' = none ∧ BaseL t ∧ MemOK t.memory ∧
            t.locals.lookup (nm "j") = some (.val (.word J)) ∧ t.locals.lookup (nm "ujn") = some (.val (.word UJN)) ∧ QH t) := by
        have hAG_jq : Hoare σ guestCtx JQ DB.AG (fun r' t => r' = none ∧ JQ t) := by
          rw [eAG]
          refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)
          intro s hs ⟨hJ, hc⟩ hgood
          have hst := ag_step s hJ hc s hs rfl hgood
          exact ⟨fun _ => hst.2.1, fun h => (by rw [hst.1] at h; cases h), fun h => (by rw [hst.1] at h; cases h),
            fun _ h => (by rw [hst.1] at h; cases h)⟩
        intro t ht htw hgood
        subst htw
        have hJQ0 : JQ (setVarHOLFinite (nm "again") vag w5) :=
          ⟨small2_set (by decide) (by decide) (hBase_small2 hB5), qh_set (by decide) hQ5⟩
        have hres := hAG_jq _ ht hJQ0 hgood
        have hnone : (evaluateHOLFiniteState _ DB.AG).1 = none := hres.1
        have hpr := hPure_mg (fs := []) (fun _ h => by simp at h) hAG_pure ht (by rw [hnone]; simp [Good])
        have hkp : ∀ x, keepsB x DB.AG = true → (evaluateHOLFiniteState _ DB.AG).2.locals.lookup x = (setVarHOLFinite (nm "again") vag w5).locals.lookup x :=
          fun x hk => keepsB_sound (σ := σ) x DB.AG hk _ (Or.inl hnone)
        have hB5' := hBase_set (x := nm "again") (val := vag) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB5
        refine ⟨hnone, ⟨hpr.2.trans hB5'.1,
          (hkp _ (by decide_cbv)).trans hB5'.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.1,
          (hkp _ (by decide_cbv)).trans hB5'.2.2.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.1,
          (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.2.1,
          (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.2.2.1, (hkp _ (by decide_cbv)).trans hB5'.2.2.2.2.2.2.2.2⟩,
          by rw [hpr.1]; exact hM5,
          (hkp _ (by decide_cbv)).trans (by rw [lk_set_ne _ _ (by decide)]; exact hj5),
          (hkp _ (by decide_cbv)).trans (by rw [lk_set_ne _ _ (by decide)]; exact hujn5), hres.2.2⟩
      refine hoare_seq hAG_full (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      -- `dec k := 0; DB.R1`
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun w6 _ ⟨_, hB6, hM6, hj6, hujn6, Q, hQ6, hQlt⟩ vk hvk _ => ?_
      rw [ev_cw] at hvk; cases hvk
      rw [DB.eR1]
      -- Invariant for multiply-subtract loop `LOOP1`
      let InvMS (u : PanSemStateFiniteExact 64 σ) : Prop :=
        BaseL u ∧ MemOK u.memory ∧
        u.locals.lookup (nm "j") = some (.val (.word J)) ∧
        u.locals.lookup (nm "ujn") = some (.val (.word UJN)) ∧
        u.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧
        ∃ I K : BitVec 64,
          u.locals.lookup (nm "i") = some (.val (.word I)) ∧
          u.locals.lookup (nm "k") = some (.val (.word K)) ∧
          I.toNat ≤ N.toNat ∧ K.toNat ≤ 2 ^ 32 + 1 ∧ (Q = 0 → K = 0)
      refine hoare_seq (R := fun r' u => r' = none ∧ InvMS u) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_assign fun u _ hu vi hvi _ => ?_
        subst hu; rw [ev_cw] at hvi; cases hvi
        exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
            (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB6),
          hM6, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hj6,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hujn6,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hQ6,
          0, 0, lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
          by simp, by decide, fun _ => rfl⟩
      refine hoare_seq (R := fun r' u => r' = none ∧ InvMS u) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_pre (P := InvMS) ?_ fun _ _ h => h.2
        refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)
        -- Body `DB.B1` of multiply-subtract loop
        have hInvMS_res : ∀ {x : MlS},
            x ≠ nm "q" → x ≠ nm "r" → x ≠ nm "u" → x ≠ nm "m" → x ≠ nm "v" → x ≠ nm "n" →
            x ≠ nm "un" → x ≠ nm "vn" → x ≠ nm "j" → x ≠ nm "ujn" → x ≠ nm "qhat" → x ≠ nm "i" → x ≠ nm "k" →
            ∀ t m, InvMS t → InvMS { t with locals := t.locals.resVarEq (x, m) } := by
          intro x h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 t m ⟨hb, hm, hj', hujn', hq', I, K, hi, hk, h1', h2', h3'⟩
          exact ⟨hBase_res h1 h2 h3 h4 h5 h6 h7 h8 hb, hm, by rw [lk_res_ne _ _ h9]; exact hj',
            by rw [lk_res_ne _ _ h10]; exact hujn', by rw [lk_res_ne _ _ h11]; exact hq',
            I, K, by rw [lk_res_ne _ _ h12]; exact hi, by rw [lk_res_ne _ _ h13]; exact hk, h1', h2', h3'⟩
        change Hoare σ guestCtx _ (ProgHOL.dec (nm "p") .one _ (ProgHOL.dec (nm "t") .one _ _)) _
        refine hoare_dec_res (hResLoop (I := InvMS) (Q := fun r' u => r' = none ∧ InvMS u)
          (hInvMS_res (x := nm "p") (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          (fun _ t m h => ⟨h.1, hInvMS_res (x := nm "p") (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) t m h.2⟩))
          fun u _ ⟨⟨hB, hM, hj', hujn', hq', I, K, hi, hk, hIN, hKbd, hQ0K⟩, hc⟩ vp hvp _ => ?_
        obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
        rw [ev_var_v hi] at hx; cases hx
        rw [ev_var_v hB.2.2.2.2.2.2.1] at hy; cases hy
        have hIlt : I.toNat < N.toNat := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
        obtain ⟨a1, a2, ha1, ha2, hpv⟩ := Spec.Inv.ev_mul2_inv hvp
        rw [ev_var_v hq'] at ha1; cases ha1
        obtain ⟨av, hav, -, hvv⟩ := ev_load_one ha2
        rw [ev_add2 (ev_var_v hB.2.2.2.2.2.2.2.2) (ev_mul2 (ev_var_v hi) (ev_cw _ 8))] at hav; cases hav
        rw [mul8_off W 144 (by omega)] at hvv
        set VN := rd u.memory (W + BitVec.ofNat 64 (144 + 8 * I.toNat))
        have hVNlt : VN.toNat < 2 ^ 32 := hM.2.1 I.toNat hIlt
        have ha2' : a2 = VN := by
          rw [mem_word' u.memory] at hvv; simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvv; exact hvv
        subst ha2'
        set P := Q * VN
        have hvp' : vp = .val (.word P) := hpv
        subst hvp'
        refine hoare_dec_res (hResLoop (I := InvMS) (Q := fun r' u => r' = none ∧ InvMS u)
          (hInvMS_res (x := nm "t") (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
          (fun _ t m h => ⟨h.1, hInvMS_res (x := nm "t") (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) t m h.2⟩))
          fun u1 _ hu1 vt hvt _ => ?_
        subst hu1
        have hhi1 : (setVarHOLFinite (nm "p") (.val (.word P)) u).locals.lookup (nm "i") = some (.val (.word I)) := by
          rw [lk_set_ne _ _ (by decide)]; exact hi
        have hhj1 : (setVarHOLFinite (nm "p") (.val (.word P)) u).locals.lookup (nm "j") = some (.val (.word J)) := by
          rw [lk_set_ne _ _ (by decide)]; exact hj'
        have hhk1 : (setVarHOLFinite (nm "p") (.val (.word P)) u).locals.lookup (nm "k") = some (.val (.word K)) := by
          rw [lk_set_ne _ _ (by decide)]; exact hk
        have hun1 : (setVarHOLFinite (nm "p") (.val (.word P)) u).locals.lookup (nm "un") = some (.val (.word (W + BitVec.ofNat 64 0))) := by
          rw [lk_set_ne _ _ (by decide)]; exact hB.2.2.2.2.2.2.2.1
        have hp1 : (setVarHOLFinite (nm "p") (.val (.word P)) u).locals.lookup (nm "p") = some (.val (.word P)) :=
          lk_set_self _ _ _
        obtain ⟨b1, b2, hb1, hb2, rfl⟩ := Spec.Inv.ev_sub2_inv hvt
        obtain ⟨c1, c2, hc1, hc2, hb1'⟩ := Spec.Inv.ev_sub2_inv hb1
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hb1'; subst hb1'
        obtain ⟨au', hau', -, hvu'⟩ := ev_load_one hc1
        rw [ev_add2 (ev_var_v hun1) (ev_mul2 (ev_add2 (ev_var_v hhi1) (ev_var_v hhj1)) (ev_cw _ 8))] at hau'; cases hau'
        have hij : (I + J).toNat = I.toNat + J.toNat := by rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
        rw [mul8_off W 0 (by omega), hij] at hvu'; simp only [Nat.zero_add] at hvu'
        set UN := rd u.memory (W + BitVec.ofNat 64 (8 * (I.toNat + J.toNat)))
        have hUNlt : UN.toNat < 2 ^ 32 := hM.1 (I.toNat + J.toNat) (by omega)
        have hc1' : c1 = UN := by
          rw [mem_word' (setVarHOLFinite (nm "p") (.val (.word P)) u).memory] at hvu'
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvu'; exact hvu'
        subst hc1'
        rw [ev_var_v hhk1] at hc2; cases hc2
        obtain ⟨p1, p2, hp1', hp2', hb2'⟩ := Spec.Inv.ev_and2_inv hb2
        rw [ev_var_v hp1] at hp1'; cases hp1'
        rw [ev_cw] at hp2'; cases hp2'
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hb2'; subst hb2'
        set T := UN - K - (P &&& M32)
        have hcb := mulsub_carry_bound hUNlt hKbd hQlt hVNlt
        -- Now store `un[i+j] := T &&& M32`, `k := (P >>> 32) - (T >>>s 32)`, `i := i + 1`!
        refine hoare_seq (R := fun r' u2 => r' = none ∧ BaseL u2 ∧ MemOK u2.memory ∧
            u2.locals.lookup (nm "j") = some (.val (.word J)) ∧
            u2.locals.lookup (nm "ujn") = some (.val (.word UJN)) ∧
            u2.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧
            u2.locals.lookup (nm "i") = some (.val (.word I)) ∧
            u2.locals.lookup (nm "p") = some (.val (.word P)) ∧
            u2.locals.lookup (nm "t") = some (.val (.word T))) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_store fun u2 _ hu2 wa val' mem hwa hval' hst => ?_
          subst hu2
          have ht2 : (setVarHOLFinite (nm "t") (.val (.word T)) (setVarHOLFinite (nm "p") (.val (.word P)) u)).locals.lookup (nm "t") = some (.val (.word T)) := lk_set_self _ _ _
          have hi2 : (setVarHOLFinite (nm "t") (.val (.word T)) (setVarHOLFinite (nm "p") (.val (.word P)) u)).locals.lookup (nm "i") = some (.val (.word I)) := by
            rw [lk_set_ne _ _ (by decide)]; exact hhi1
          have hj2 : (setVarHOLFinite (nm "t") (.val (.word T)) (setVarHOLFinite (nm "p") (.val (.word P)) u)).locals.lookup (nm "j") = some (.val (.word J)) := by
            rw [lk_set_ne _ _ (by decide)]; exact hhj1
          have hun2 : (setVarHOLFinite (nm "t") (.val (.word T)) (setVarHOLFinite (nm "p") (.val (.word P)) u)).locals.lookup (nm "un") = some (.val (.word (W + BitVec.ofNat 64 0))) := by
            rw [lk_set_ne _ _ (by decide)]; exact hun1
          rw [ev_add2 (ev_var_v hun2) (ev_mul2 (ev_add2 (ev_var_v hi2) (ev_var_v hj2)) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 0 (by omega), hij] at hst; simp only [Nat.zero_add] at hst
          obtain ⟨t1, t2, ht1', ht2', rfl⟩ := Spec.Inv.ev_and2_inv hval'
          rw [ev_var_v ht2] at ht1'; cases ht1'
          rw [ev_cw] at ht2'; cases ht2'
          rw [store_word hst]
          refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
              (hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB),
            ⟨fun t ht => by
                show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd]
                by_cases hteq : t = I.toNat + J.toNat
                · subst hteq; rw [if_pos rfl]; exact hmem_mask T
                · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.1 t ht,
             fun t ht => by show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.1 t ht,
             fun t ht => by show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.2.1 t ht,
             fun t ht1 ht2 => by show rd (upd u.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.2.2 t ht1 ht2⟩,
            hj2, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hujn',
            by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hq', hi2,
            by rw [lk_set_ne _ _ (by decide)]; exact hp1, ht2⟩
        refine hoare_seq (R := fun r' u3 => r' = none ∧ BaseL u3 ∧ MemOK u3.memory ∧
            u3.locals.lookup (nm "j") = some (.val (.word J)) ∧
            u3.locals.lookup (nm "ujn") = some (.val (.word UJN)) ∧
            u3.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧
            u3.locals.lookup (nm "i") = some (.val (.word I)) ∧
            ∃ K' : BitVec 64, u3.locals.lookup (nm "k") = some (.val (.word K')) ∧
              K'.toNat ≤ 2 ^ 32 + 1 ∧ (Q = 0 → K' = 0)) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_assign fun u2 _ ⟨_, hB2, hM2, hj2, hujn2, hq2, hi2, hp2, ht2⟩ vk' hvk' _ => ?_
          have hsh1 : ev u2 (.shift .lsr (.var .local (nm "p")) (cw 32)) = some (.val (.word (P >>> 32))) := by
            rw [ev_shift (ev_var_v hp2) (ev_cw _ 32)]; simp [wordShiftHOL]
          have hsh2 : ev u2 (.shift .asr (.var .local (nm "t")) (cw 32)) = some (.val (.word (BitVec.sshiftRight T 32))) := by
            rw [ev_shift (ev_var_v ht2) (ev_cw _ 32)]; simp [wordShiftHOL]
          rw [ev_sub2 hsh1 hsh2] at hvk'; cases hvk'
          exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB2,
            hM2, by rw [lk_set_ne _ _ (by decide)]; exact hj2,
            by rw [lk_set_ne _ _ (by decide)]; exact hujn2,
            by rw [lk_set_ne _ _ (by decide)]; exact hq2,
            by rw [lk_set_ne _ _ (by decide)]; exact hi2,
            (P >>> 32) - BitVec.sshiftRight T 32, lk_set_self _ _ _, hcb.1, fun hq0 => hcb.2 hq0 (hQ0K hq0)⟩
        · refine hoare_assign fun u3 _ ⟨_, hB3, hM3, hj3, hujn3, hq3, hi3, K', hk3, hK'bd, hK'0⟩ vi' hvi' _ => ?_
          rw [ev_add2 (ev_var_v hi3) (ev_cw _ 1)] at hvi'; cases hvi'
          have hadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
          exact ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB3,
            hM3, by rw [lk_set_ne _ _ (by decide)]; exact hj3,
            by rw [lk_set_ne _ _ (by decide)]; exact hujn3,
            by rw [lk_set_ne _ _ (by decide)]; exact hq3,
            I + BitVec.ofNat 64 1, K', lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hk3,
            by omega, hK'bd, hK'0⟩, by simp, by simp, by simp⟩
      -- `dec tt := ujn - k; DB.TAIL`
      refine hoare_dec_res (hInvJ_res (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide))
        fun u _ ⟨_, hB, hM, hj', hujn', hq', I, K, hi, hk, hIN, hKbd, hQ0K⟩ vtt hvtt _ => ?_
      rw [ev_sub2 (ev_var_v hujn') (ev_var_v hk)] at hvtt; cases hvtt
      set TT := UJN - K
      have hExit : ∀ (u' : PanSemStateFiniteExact 64 σ), BaseL u' → MemOK u'.memory →
          u'.locals.lookup (nm "j") = some (.val (.word J)) → InvJ u' :=
        fun u' hBu hMu hju => ⟨hBu, hMu, J, hju, by omega⟩
      -- `DB.TAIL = ite (tt <s 0) TA TB`
      change Hoare σ guestCtx _ (.ite (.cmp .less (.var .local (nm "tt")) (cw 0)) _ _) _
      refine hoare_ite ?_ ?_
      · -- Branch `tt <s 0`: `Q ≠ 0`, so `(Q - 1) < 2^32`!
        refine hoare_seq (R := fun r' u1 => r' = none ∧ BaseL u1 ∧ MemOK u1.memory ∧
            u1.locals.lookup (nm "j") = some (.val (.word J))) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_store fun u1 _ ⟨hu1, hc⟩ wa val' mem hwa hval' hst => ?_
          subst hu1
          have htt1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "tt") = some (.val (.word TT)) := lk_set_self _ _ _
          have hq1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
            rw [lk_set_ne _ _ (by decide)]; exact hB.2.1
          have hj1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "j") = some (.val (.word J)) := by
            rw [lk_set_ne _ _ (by decide)]; exact hj'
          have hqh1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "qhat") = some (.val (.word Q)) := by
            rw [lk_set_ne _ _ (by decide)]; exact hq'
          -- Prove `1 ≤ Q.toNat` from `TT <s 0`!
          have hQpos : 1 ≤ Q.toNat := by
            by_contra h0
            have hQ0 : Q = 0 := BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega)
            have hK0 : K = 0 := hQ0K hQ0
            have hTT : TT = UJN := by simp [TT, hK0]
            obtain ⟨w, hw, hw0⟩ := hc
            rw [ev_cmp (ev_var_v htt1) (ev_cw _ 0)] at hw; cases hw
            rw [hTT] at hw0
            have hu63 : UJN.toNat < 2 ^ (64 - 1) := by omega
            have h063 : (BitVec.ofNat 64 0).toNat < 2 ^ (64 - 1) := by decide
            simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, hu63, h063, ite_true] at hw0
            simp at hw0
          have hQm1 : (Q - BitVec.ofNat 64 1).toNat < 2 ^ 32 := by
            rw [toNat_sub1 hQpos]; omega
          rw [ev_add2 (ev_var_v hq1) (ev_mul2 (ev_var_v hj1) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 216 (by omega)] at hst
          rw [ev_sub2 (ev_var_v hqh1) (ev_cw _ 1)] at hval'; cases hval'
          rw [store_word hst]
          refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
            ⟨fun t ht => by show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.1 t ht,
             fun t ht => by show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.1 t ht,
             fun t ht => by
               show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd]
               by_cases hteq : t = J.toNat
               · subst hteq; rw [if_pos rfl]; exact hQm1
               · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.2.1 t ht,
             fun t ht1 ht2 => by show rd (upd u.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.2.2 t ht1 ht2⟩,
            hj1⟩
        -- `k := 0; i := 0; while i < n { add-back }; un[j+n] := (tt + k) &&& M32`
        refine hoare_seq (R := fun r' u2 => r' = none ∧ BaseL u2 ∧ MemOK u2.memory ∧ u2.locals.lookup (nm "j") = some (.val (.word J))) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · exact hoare_assign fun u1 _ ⟨_, hB1, hM1, hj1⟩ _ _ _ =>
            ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB1,
              hM1, by rw [lk_set_ne _ _ (by decide)]; exact hj1⟩
        refine hoare_seq (R := fun r' u2 => r' = none ∧ BaseL u2 ∧ MemOK u2.memory ∧ u2.locals.lookup (nm "j") = some (.val (.word J))) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · exact hoare_assign fun u1 _ ⟨_, hB1, hM1, hj1⟩ _ _ _ =>
            ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB1,
              hM1, by rw [lk_set_ne _ _ (by decide)]; exact hj1⟩
        refine hoare_seq (R := fun r' u2 => r' = none ∧ BaseL u2 ∧ MemOK u2.memory ∧ u2.locals.lookup (nm "j") = some (.val (.word J))) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_pre (P := fun u2 => BaseL u2 ∧ MemOK u2.memory ∧ u2.locals.lookup (nm "j") = some (.val (.word J))) ?_
            fun _ _ h => h.2
          refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)
          refine hoare_dec fun u2 _ ⟨⟨hB2, hM2, hj2⟩, hc⟩ vt2 _ _ => ?_
          obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
          rw [ev_var_v hB2.2.2.2.2.2.2.1] at hy; cases hy
          have hI2 : u2.locals.lookup (nm "i") = some (.val (.word x)) := by
            simp only [ev, evalHOLExact] at hx; exact hx
          have hI2lt : x.toNat < N.toNat := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
          refine hoare_seq (R := fun r' u3 => r' = none ∧ BaseL u3 ∧ MemOK u3.memory ∧ u3.locals.lookup (nm "j") = some (.val (.word J))) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · refine hoare_store fun u3 _ hu3 wa val' mem hwa hval' hst => ?_
            subst hu3
            have hun3 : (setVarHOLFinite (nm "t2") vt2 u2).locals.lookup (nm "un") = some (.val (.word (W + BitVec.ofNat 64 0))) := by
              rw [lk_set_ne _ _ (by decide)]; exact hB2.2.2.2.2.2.2.2.1
            have hi3 : (setVarHOLFinite (nm "t2") vt2 u2).locals.lookup (nm "i") = some (.val (.word x)) := by
              rw [lk_set_ne _ _ (by decide)]; exact hI2
            have hj3 : (setVarHOLFinite (nm "t2") vt2 u2).locals.lookup (nm "j") = some (.val (.word J)) := by
              rw [lk_set_ne _ _ (by decide)]; exact hj2
            rw [ev_add2 (ev_var_v hun3) (ev_mul2 (ev_add2 (ev_var_v hi3) (ev_var_v hj3)) (ev_cw _ 8))] at hwa; cases hwa
            have hij2 : (x + J).toNat = x.toNat + J.toNat := by rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
            rw [mul8_off W 0 (by omega), hij2] at hst; simp only [Nat.zero_add] at hst
            obtain ⟨x1, x2, -, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
            rw [ev_cw] at hx2; cases hx2
            rw [store_word hst]
            refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB2,
              ⟨fun t ht => by
                  show (rd (upd u2.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd]
                  by_cases hteq : t = x.toNat + J.toNat
                  · subst hteq; rw [if_pos rfl]; exact hmem_mask x1
                  · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.1 t ht,
               fun t ht => by show (rd (upd u2.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.2.1 t ht,
               fun t ht => by show (rd (upd u2.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.2.2.1 t ht,
               fun t ht1 ht2 => by show rd (upd u2.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.2.2.2 t ht1 ht2⟩,
              hj3⟩
          refine hoare_seq (R := fun r' u3 => r' = none ∧ BaseL u3 ∧ MemOK u3.memory ∧ u3.locals.lookup (nm "j") = some (.val (.word J))) ?_
            (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
          · exact hoare_assign fun u3 _ ⟨_, hB3, hM3, hj3⟩ _ _ _ =>
              ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB3,
                hM3, by rw [lk_set_ne _ _ (by decide)]; exact hj3⟩
          · refine hoare_assign fun u3 _ ⟨_, hB3, hM3, hj3⟩ vi3 _ _ => ?_
            have hB3' := hBase_set (x := nm "i") (val := vi3) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB3
            refine ⟨fun _ => ⟨⟨hB3'.1, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩, hM3, ?_⟩, by simp, by simp, by simp⟩ <;>
              (rw [lk_res_ne _ _ (by decide)]; first | exact hB3'.2.1 | exact hB3'.2.2.1 | exact hB3'.2.2.2.1 | exact hB3'.2.2.2.2.1 | exact hB3'.2.2.2.2.2.1 | exact hB3'.2.2.2.2.2.2.1 | exact hB3'.2.2.2.2.2.2.2.1 | exact hB3'.2.2.2.2.2.2.2.2 | (rw [lk_set_ne _ _ (by decide)]; exact hj3))
        · refine hoare_store fun u2 _ ⟨_, hB2, hM2, hj2⟩ wa val' mem hwa hval' hst => ?_
          rw [ev_add2 (ev_var_v hB2.2.2.2.2.2.2.2.1) (ev_mul2 (ev_add2 (ev_var_v hj2) (ev_var_v hB2.2.2.2.2.2.2.1)) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 0 (by omega), hjn] at hst; simp only [Nat.zero_add] at hst
          obtain ⟨x1, x2, -, hx2, rfl⟩ := Spec.Inv.ev_and2_inv hval'
          rw [ev_cw] at hx2; cases hx2
          rw [store_word hst]
          refine ⟨fun _ => hExit _ hB2 ⟨fun t ht => ?_, fun t ht => ?_, fun t ht => ?_, fun t ht1 ht2 => ?_⟩ hj2,
            by simp, by simp, by simp⟩
          · show (rd (upd u2.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd]
            by_cases hteq : t = J.toNat + N.toNat
            · subst hteq; rw [if_pos rfl]; exact hmem_mask x1
            · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.1 t ht
          · show (rd (upd u2.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.2.1 t ht
          · show (rd (upd u2.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.2.2.1 t ht
          · show rd (upd u2.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM2.2.2.2 t ht1 ht2
      · -- Else branch (`¬ (tt <s 0)`): `TT < 2^32`, store `q[j] := Q < 2^32` and `un[j+n] := TT < 2^32`!
        refine hoare_seq (R := fun r' u1 => r' = none ∧ BaseL u1 ∧ MemOK u1.memory ∧
            u1.locals.lookup (nm "j") = some (.val (.word J)) ∧
            u1.locals.lookup (nm "tt") = some (.val (.word TT)) ∧ TT.toNat < 2 ^ 32) ?_
          (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
        · refine hoare_store fun u1 _ ⟨hu1, hc⟩ wa val' mem hwa hval' hst => ?_
          subst hu1
          have htt1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "tt") = some (.val (.word TT)) := lk_set_self _ _ _
          have hq1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
            rw [lk_set_ne _ _ (by decide)]; exact hB.2.1
          have hj1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "j") = some (.val (.word J)) := by
            rw [lk_set_ne _ _ (by decide)]; exact hj'
          have hqh1 : (setVarHOLFinite (nm "tt") (.val (.word TT)) u).locals.lookup (nm "qhat") = some (.val (.word Q)) := by
            rw [lk_set_ne _ _ (by decide)]; exact hq'
          -- Prove `TT.toNat < 2^32` from `¬ (TT <s 0)` and `UJN < 2^32, K ≤ 2^32 + 1`!
          have hTTlt : TT.toNat < 2 ^ 32 := by
            have hge := cmp_val_false hc (ev_var_v htt1) (ev_cw _ 0)
            have h063 : (BitVec.ofNat 64 0).toNat < 2 ^ (64 - 1) := by decide
            simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h063, ite_true] at hge
            have hTT63 : TT.toNat < 2 ^ 63 := by
              by_contra hlt
              have hn : ¬(TT.toNat < 2 ^ (64 - 1)) := by omega
              rw [if_neg hn] at hge
              simp at hge
            have hTTnn : 0 ≤ TT.toInt := by
              rw [BitVec.toInt_eq_toNat_of_lt (by omega)]; omega
            have hTTint : TT.toInt = (UJN.toNat : Int) - (K.toNat : Int) := by
              rw [show TT = UJN - K from rfl, BitVec.toInt_sub,
                BitVec.toInt_eq_toNat_of_lt (by omega), BitVec.toInt_eq_toNat_of_lt (by omega),
                Int.bmod_eq_of_le (by omega) (by omega)]
            have hKU : K.toNat ≤ UJN.toNat := by omega
            rw [show TT = UJN - K from rfl, BitVec.toNat_sub_of_le (BitVec.le_def.mpr hKU)]
            omega
          rw [ev_add2 (ev_var_v hq1) (ev_mul2 (ev_var_v hj1) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 216 (by omega)] at hst
          rw [ev_var_v hqh1] at hval'; cases hval'
          rw [store_word hst]
          refine ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
            ⟨fun t ht => by show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.1 t ht,
             fun t ht => by show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.1 t ht,
             fun t ht => by
               show (rd (upd u.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd]
               by_cases hteq : t = J.toNat
               · subst hteq; rw [if_pos rfl]; exact hQlt
               · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.2.1 t ht,
             fun t ht1 ht2 => by show rd (upd u.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM.2.2.2 t ht1 ht2⟩,
            hj1, htt1, hTTlt⟩
        · refine hoare_store fun u1 _ ⟨_, hB1, hM1, hj1, htt1, hTTlt⟩ wa val' mem hwa hval' hst => ?_
          rw [ev_add2 (ev_var_v hB1.2.2.2.2.2.2.2.1) (ev_mul2 (ev_add2 (ev_var_v hj1) (ev_var_v hB1.2.2.2.2.2.2.1)) (ev_cw _ 8))] at hwa; cases hwa
          rw [mul8_off W 0 (by omega), hjn] at hst; simp only [Nat.zero_add] at hst
          rw [ev_var_v htt1] at hval'; cases hval'
          rw [store_word hst]
          refine ⟨fun _ => hExit _ hB1 ⟨fun t ht => ?_, fun t ht => ?_, fun t ht => ?_, fun t ht1 ht2 => ?_⟩ hj1,
            by simp, by simp, by simp⟩
          · show (rd (upd u1.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd]
            by_cases hteq : t = J.toNat + N.toNat
            · subst hteq; rw [if_pos rfl]; exact hTTlt
            · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM1.1 t ht
          · show (rd (upd u1.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM1.2.1 t ht
          · show (rd (upd u1.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM1.2.2.1 t ht
          · show rd (upd u1.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hM1.2.2.2 t ht1 ht2
    -- Final `dmc9`: zeroes `q[m - n + 1 .. m - 1]`, writes `r[0..n-1]`, returns `0`!
    let QOK (M : Mem) : Prop :=
      (∀ t, t ≤ MM.toNat - N.toNat → (rd M (W + BitVec.ofNat 64 (216 + 8 * t))).toNat < 2 ^ 32) ∧
      (∀ t, MM.toNat - N.toNat < t → t < 8 → rd M (W + BitVec.ofNat 64 (216 + 8 * t)) = 0)
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ QOK w.memory ∧
        ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ MM.toNat - N.toNat < J.toNat) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ ⟨_, hB, hM⟩ vj hvj _ => ?_
      rw [ev_add2 (ev_sub2 (ev_var_v hB.2.2.2.2.1) (ev_var_v hB.2.2.2.2.2.2.1)) (ev_cw _ 1)] at hvj; cases hvj
      have hsub : (MM - N).toNat = MM.toNat - N.toNat := BitVec.toNat_sub_of_le (BitVec.le_def.mpr hNM)
      have hadd : (MM - N + BitVec.ofNat 64 1).toNat = MM.toNat - N.toNat + 1 := by
        rw [BitVec.toNat_add, hsub, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
      exact ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
        ⟨hM.2.2.1, hM.2.2.2⟩, MM - N + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ QOK w.memory) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := fun w => BaseL w ∧ QOK w.memory ∧
          ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ MM.toNat - N.toNat < J.toNat) ?_
        fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ (fun _ _ ⟨hB, hQ, _⟩ _ => ⟨rfl, hB, hQ⟩)
      refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ QOK w.memory ∧
          ∃ J : BitVec 64, w.locals.lookup (nm "j") = some (.val (.word J)) ∧ MM.toNat - N.toNat < J.toNat ∧ J.toNat < MM.toNat) ?_
        (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_store fun w _ ⟨⟨hB, hQ, J, hj, hJgt⟩, hc⟩ wa val' mem hwa hval' hst => ?_
        obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
        rw [ev_var_v hj] at hx; cases hx; rw [ev_var_v hB.2.2.2.2.1] at hy; cases hy
        have hJlt : J.toNat < MM.toNat := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
        rw [ev_add2 (ev_var_v hB.2.1) (ev_mul2 (ev_var_v hj) (ev_cw _ 8))] at hwa; cases hwa
        rw [mul8_off W 216 (by omega)] at hst; rw [ev_cw] at hval'; cases hval'
        rw [store_word hst]
        refine ⟨rfl, hB, ⟨fun t ht => by
            show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ.1 t ht,
          fun t ht1 ht2 => by
            show rd (upd w.memory _ _) _ = 0; rw [rd_upd]
            by_cases hteq : t = J.toNat
            · subst hteq; rw [if_pos rfl]; rfl
            · rw [if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ.2 t ht1 ht2⟩,
          J, hj, hJgt, hJlt⟩
      · refine hoare_assign fun w _ ⟨_, hB, hQ, J, hj, hJgt, hJlt⟩ vj hvj _ => ?_
        rw [ev_add2 (ev_var_v hj) (ev_cw _ 1)] at hvj; cases hvj
        have hadd : (J + BitVec.ofNat 64 1).toNat = J.toNat + 1 := by
          rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
        exact ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB,
          hQ, J + BitVec.ofNat 64 1, lk_set_self _ _ _, by omega⟩, by simp, by simp, by simp⟩
    -- `i := 0; while i < n { r[i] := ... }; return 0`
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ QOK w.memory) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · exact hoare_assign fun w _ ⟨_, hB, hQ⟩ _ _ _ =>
        ⟨rfl, hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB, hQ⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ QOK w.memory) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_pre (P := fun w => BaseL w ∧ QOK w.memory) ?_ fun _ _ h => h.2
      refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)
      refine hoare_seq (R := fun r' w => r' = none ∧ BaseL w ∧ QOK w.memory) ?_
        (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
      · refine hoare_store fun w _ ⟨⟨hB, hQ⟩, hc⟩ wa val' mem hwa hval' hst => ?_
        obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
        rw [ev_var_v hB.2.2.2.2.2.2.1] at hy; cases hy
        have hI3 : w.locals.lookup (nm "i") = some (.val (.word x)) := by
          simp only [ev, evalHOLExact] at hx; exact hx
        have hI3lt : x.toNat < N.toNat := BitVec.lt_def.mp (by simpa [wordCmpHOL] using hxy)
        rw [ev_add2 (ev_var_v hB.2.2.1) (ev_mul2 (ev_var_v hI3) (ev_cw _ 8))] at hwa; cases hwa
        rw [mul8_off W 352 (by omega)] at hst
        obtain ⟨wval, rfl⟩ := ev_op_word hval'
        rw [store_word hst]
        refine ⟨rfl, hB, fun t ht => ?_, fun t ht1 ht2 => ?_⟩
        · show (rd (upd w.memory _ _) _).toNat < 2 ^ 32; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ.1 t ht
        · show rd (upd w.memory _ _) _ = 0; rw [rd_upd, if_neg (off_ne (by omega) (by omega) (by omega))]; exact hQ.2 t ht1 ht2
      · exact hoare_assign fun w _ ⟨_, hB, hQ⟩ _ _ _ =>
          ⟨fun _ => ⟨hBase_set (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hB, hQ⟩,
            by simp, by simp, by simp⟩
    · exact hoare_return fun w _ ⟨_, hB, hQ⟩ _ _ _ _ => ⟨hB.1, hQ.1, hQ.2⟩
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-! ## 5. `digits_divmod` and `u256_div` specs (small divisor + big divisor) -/

/-- Pure memory preservation of `digits_to_u256`. -/
theorem d2u_mem_pres : FunSpec σ guestCtx (nm "digits_to_u256") (fun _ s r t =>
    Good (some r) → t.memory = s.memory ∧ t.globals = s.globals) := by
  intro vs body callee rs hl s hs hloc r hr hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, P, rfl, hP, hlp⟩ := lookupCode_one code_digits_to_u256 hl
  obtain ⟨p, rfl⟩ := val_of_shapeEq_one hP
  have h := funSpec_digits_to_u256 guestCtx_code [.val (.word p)] d2uBody callee rs
    (by rw [guestCtx_code]; exact hl) s hs hloc r hr p rfl hg
  exact ⟨h.1, h.2.1⟩

/-- `digits_divmod(W + 424, 8, [d, 0, 0, 0])` with `0 < d < 2^32`, `u` holding `a`, `wn a ≥ 2^64`:
    leaves `q = W + 216` with `q[0..7] < 2^32` and `dsum q 8 = wn a / d`. -/
theorem dd_small_spec : FunSpec σ guestCtx (nm "digits_divmod") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (W d : BitVec 64) (a0 a1 a2 a3 : BitVec 64),
      vs = [.val (.word (W + BitVec.ofNat 64 424)), .val (.word 8), wv [d, 0, 0, 0]] →
      s.globals.lookup (nm "u256_ws") = some (.val (.word W)) →
      0 < d.toNat → d.toNat < 2 ^ 32 → ¬(a1 = 0 ∧ a2 = 0 ∧ a3 = 0) →
      (∀ k, k < 8 → rd s.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, a2, a3] k) →
      t.globals = s.globals ∧
      (∀ k, k < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
      dsum t.memory (W + BitVec.ofNat 64 216) 8 = wn [a0, a1, a2, a3] / d.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv W d a0 a1 a2 a3 hvs hW0 hdpos hd32 haBig hU0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, _, heqv, _, _, _, hu0, hm0, hd0⟩ := Spec.lookupCode_three code_digits_divmod (by decide) (by decide) (by decide) hl
  rw [hvs] at heqv; simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl, rfl⟩ := heqv
  subst hv
  have hu : s0.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by rw [hloc]; exact hu0
  have hm : s0.locals.lookup (nm "m") = some (.val (.word 8)) := by rw [hloc]; exact hm0
  have hd : s0.locals.lookup (nm "d") = some (wv [d, 0, 0, 0]) := by rw [hloc]; exact hd0
  -- Note `digit [d, 0, 0, 0] 0 = d` and `digit [d, 0, 0, 0] k = 0` for `k ≥ 1`
  have hd_dig0 : digit [d, 0, 0, 0] 0 = d := by
    simp only [digit, List.getD, MemSafe.Helpers.mask32,
      show (0 / 2 : Nat) = 0 from rfl,
      ite_true, List.getElem?_cons_zero, Option.getD_some]
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_and, show (BitVec.ofNat 64 4294967295).toNat = 2 ^ 32 - 1 from rfl,
      Nat.and_two_pow_sub_one_eq_mod, Nat.mod_eq_of_lt hd32]
  have hd_dig_hi : ∀ k, 1 ≤ k → k < 8 → digit [d, 0, 0, 0] k = 0 := by
    intro k hk1 hk8
    have hlt : wn [d, 0, 0, 0] < 2 ^ (32 * 1) := by simp [wn_four]; omega
    exact digit_zero_of_wn_lt hk1 hk8 hlt
  have hfin : Hoare σ guestCtx (fun u => u = s0) ddBody (fun r' t => ∀ v', r' = some (.returned v') →
      t.globals = s0.globals ∧
      (∀ k, k < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
      dsum t.memory (W + BitVec.ofNat 64 216) 8 = wn [a0, a1, a2, a3] / d.toNat) := by
    unfold ddBody
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu1 vq hvq _ => ?_
    subst u
    have hgw : ∀ st : PanSemStateFiniteExact 64 σ, st.globals = s0.globals →
        ev st (.var .global (nm "u256_ws")) = some (.val (.word W)) := fun st hst => by
      simp only [ev, evalHOLExact]; rw [hst]; exact hW0
    rw [ev_add2 (hgw _ rfl) (ev_cw _ 216)] at hvq; cases hvq
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu2 vr hvr _ => ?_
    subst hu2; rw [ev_add2 (hgw (setVarHOLFinite (nm "q") (.val (.word (W + 216#64))) s0) rfl) (ev_cw _ 352)] at hvr; cases hvr
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu3 vv hvv _ => ?_
    subst hu3; rw [ev_add2 (hgw (setVarHOLFinite (nm "r") (.val (.word (W + 352#64))) (setVarHOLFinite (nm "q") (.val (.word (W + 216#64))) s0)) rfl) (ev_cw _ 560)] at hvv; cases hvv
    -- `call u256_to_digits(v, d)`
    refine hoare_seq (R := fun r' u => r' = none ∧ u.globals = s0.globals ∧
        u.locals = (setVarHOLFinite (nm "v") (.val (.word (W + BitVec.ofNat 64 560)))
          (setVarHOLFinite (nm "r") (.val (.word (W + BitVec.ofNat 64 352)))
            (setVarHOLFinite (nm "q") (.val (.word (W + BitVec.ofNat 64 216))) s0))).locals ∧
        (∀ k, k < 8 → rd u.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, a2, a3] k) ∧
        (∀ k, k < 8 → rd u.memory (W + BitVec.ofNat 64 (560 + 8 * k)) = digit [d, 0, 0, 0] k)) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void u2d_full fun u _ hu4 avs havs callee rv st hsp => ?_
      have hv_lk : u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
        rw [hu4]; exact lk_set_self _ _ _
      have hd_lk : u.locals.lookup (nm "d") = some (wv [d, 0, 0, 0]) := by
        rw [hu4, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hd
      rw [evs_cons (ev_lv_v hv_lk) (evs_cons (ev_lv_v hd_lk) evs_nil)] at havs; cases havs
      subst hu4
      obtain ⟨hgst, hdigv, hfrv⟩ := hsp rv rfl (W + BitVec.ofNat 64 560) [d, 0, 0, 0] rfl rfl
      refine ⟨rfl, hgst, rfl, fun k hk => ?_, fun k hk => by rw [← add_off_eq]; exact hdigv k hk⟩
      rw [hfrv _ (fun j hj => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]
      exact hU0 k hk
    -- `decCall n := digits_len(v, 8)` → `n = 1`!
    refine hoare_decCall_mg dl_exact (fun _ _ _ h => h) fun u _ ⟨_, hgu, hlocu, hUu, hVu⟩ avs havs callee vn st hsp _ => ?_
    have hv_lk : u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by rw [hlocu]; exact lk_set_self _ _ _
    rw [evs_cons (ev_lw hv_lk) (evs_cons (ev_cw _ 8) evs_nil)] at havs; cases havs
    obtain ⟨hmst, hgst, N', rfl, hN'8, hN'zr, hN'nz⟩ := hsp vn rfl (W + BitVec.ofNat 64 560) 8 rfl (by decide)
    simp only [callEntryStateHOLFinite, show (8 : BitVec 64).toNat = 8 from rfl] at hmst hgst hN'8 hN'zr hN'nz
    have hN'1 : N' = 1 := by
      have hne0 : N'.toNat ≠ 0 := by
        intro h0
        have hz0 := hN'zr 0 (by omega) (by decide)
        rw [add_off_eq, hVu 0 (by decide), hd_dig0] at hz0
        have : d.toNat = 0 := by rw [hz0]; rfl
        omega
      have hle1 : N'.toNat ≤ 1 := by
        by_contra hgt
        have hnz := hN'nz (by omega)
        rw [add_off_eq, hVu (N'.toNat - 1) (by omega), hd_dig_hi (N'.toNat - 1) (by omega) (by omega)] at hnz
        exact hnz rfl
      exact BitVec.eq_of_toNat_eq (by rw [show (1 : BitVec 64).toNat = 1 from rfl]; omega)
    subst hN'1
    -- `decCall mm := digits_len(u, m)` → `1 ≤ MM ≤ 8` and `u[MM..7] = 0`!
    refine hoare_decCall_mg dl_exact (fun _ _ _ h => h) fun u1 _ hu1 avs havs callee vmm st1 hsp1 _ => ?_
    subst hu1
    have hu_lk : (setVarHOLFinite (nm "n") (.val (.word 1)) { st with locals := u.locals }).locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
      rw [lk_set_ne _ _ (by decide), hlocu, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu
    have hm_lk : (setVarHOLFinite (nm "n") (.val (.word 1)) { st with locals := u.locals }).locals.lookup (nm "m") = some (.val (.word 8)) := by
      rw [lk_set_ne _ _ (by decide), hlocu, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hm
    rw [evs_cons (ev_lw hu_lk) (evs_cons (ev_lw hm_lk) evs_nil)] at havs; cases havs
    obtain ⟨hmst1, hgst1, MM, rfl, hMM8, hMMzr, hMMnz⟩ := hsp1 vmm rfl (W + BitVec.ofNat 64 424) 8 rfl (by decide)
    simp only [callEntryStateHOLFinite, setVarHOLFinite, show (8 : BitVec 64).toNat = 8 from rfl] at hmst1 hgst1 hMM8 hMMzr hMMnz
    have hMM1 : 1 ≤ MM.toNat := by
      by_contra h0
      have hM0 : MM.toNat = 0 := by omega
      have hall0 : ∀ j, j < 8 → digit [a0, a1, a2, a3] j = 0 := fun j hj => by
        have := hMMzr j (by omega) hj
        rw [hmst, add_off_eq, hUu j hj] at this; exact this
      have hwn0 : wn [a0, a1, a2, a3] = 0 := by
        rw [← dsum_of_digits (M := u.memory) (P := W + BitVec.ofNat 64 424) (fun k hk => by rw [add_off_eq]; exact hUu k hk)]
        rw [dsum_extend_zero (k := 0) (by decide) (fun j _ hj => by rw [add_off_eq, hUu j hj]; exact hall0 j hj)]
        rfl
      rw [wn_four, wn4] at hwn0
      exact haBig ⟨BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega),
        BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega),
        BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega)⟩
    -- `dec i := 0; ddTail`
    refine hoare_dec_mg (fun _ _ _ h => h) fun u2 _ hu2 vi hvi _ => ?_
    subst hu2; rw [ev_cw] at hvi; cases hvi
    set s2 := setVarHOLFinite (nm "i") (.val (.word 0#64)) (setVarHOLFinite (nm "mm") (.val (.word MM))
      { st1 with locals := (setVarHOLFinite (nm "n") (.val (.word 1)) { st with locals := u.locals }).locals })
    have hs2_g : s2.globals = s0.globals := hgst1.trans (hgst.trans hgu)
    have hs2_m : s2.memory = u.memory := hmst1.trans hmst
    have hs2_q : s2.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hlocu,
          lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hs2_r : s2.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hlocu,
          lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hs2_v : s2.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hlocu]; exact lk_set_self _ _ _
    have hs2_u : s2.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu_lk
    have hs2_n : s2.locals.lookup (nm "n") = some (.val (.word 1)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hs2_mm : s2.locals.lookup (nm "mm") = some (.val (.word MM)) := by
      rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    -- Step 1: `ddZero "q" 16`
    unfold ddTail
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        rd w.memory (W + BitVec.ofNat 64 560) = d ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_conseq (ddZero_spec (b := "q") (K := 16) (by decide) (by decide) (s0 := s2) (B := W + BitVec.ofNat 64 216))
        (fun w _ hw => by subst hw; exact ⟨rfl, rfl, hs2_q, lk_set_self _ _ _, fun _ _ => rfl⟩)
        fun r' w _ _ ⟨hr', hg', hzq, hfr, hoth⟩ => ⟨hr', hg'.trans hs2_g,
          fun j hj => by rw [← add_off_eq]; exact hzq j hj,
          fun j hj => by
            rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega)), hs2_m]; exact hUu j hj,
          by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega)), hs2_m]; simpa using (hVu 0 (by decide)).trans hd_dig0,
          hoth⟩
    -- Step 2: `if mm <+ n` is FALSE (since `1 ≤ MM.toNat` and `n = 1`)
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        rd w.memory (W + BitVec.ofNat 64 560) = d ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite (fun w _ ⟨⟨_, _, _, _, _, hoth⟩, hc⟩ _ => ?_) (hoare_skip fun w _ ⟨h, _⟩ => h)
      obtain ⟨x, y, hx, hy, hxy⟩ := condTrue_cmp_inv hc
      rw [ev_lw ((hoth _ (by decide)).trans hs2_mm)] at hx; cases hx
      rw [ev_lw ((hoth _ (by decide)).trans hs2_n)] at hy; cases hy
      have hcmp : wordCmpHOL .lower MM 1 = false := by
        simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt, show (1 : BitVec 64).toNat = 1 from rfl]; omega
      rw [hcmp] at hxy; cases hxy
    -- Step 3: `i := 0; ddZero "r" 8`
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        w.locals.lookup (nm "i") = some (.val (.word 0)) ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        rd w.memory (W + BitVec.ofNat 64 560) = d ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ ⟨_, hgw, hzq, hUw, hdw, hoth⟩ vi hvi _ => ?_
      rw [ev_cw] at hvi; cases hvi
      exact ⟨rfl, hgw, lk_set_self _ _ _, hzq, hUw, hdw, fun n hn => by rw [lk_set_ne _ _ hn.symm]; exact hoth n hn⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        rd w.memory (W + BitVec.ofNat 64 560) = d ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · intro w hw ⟨_, hgw, hiw, hzq, hUw, hdw, hoth⟩ hgood
      have hzr := ddZero_spec (b := "r") (K := 8) (by decide) (by decide) (s0 := w) (B := W + BitVec.ofNat 64 352)
        w hw ⟨rfl, rfl, (hoth _ (by decide)).trans hs2_r, hiw, fun _ _ => rfl⟩ hgood
      obtain ⟨hr', hg', _, hfr, hoth'⟩ := hzr
      refine ⟨hr', hg'.trans hgw,
        fun j hj => by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hzq j hj,
        fun j hj => by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hUw j hj,
        by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hdw,
        fun n hn => (hoth' n hn).trans (hoth n hn)⟩
    -- Step 4: `call divmnu(q, r, u, mm, v, 1)` + tail call `digits_to_u256(r)`!
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ k, k < 8 → (rd w.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
        dsum w.memory (W + BitVec.ofNat 64 216) 8 = wn [a0, a1, a2, a3] / d.toNat) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void divmnu_n1_spec fun w _ ⟨_, hgw, hzq, hUw, hdw, hoth⟩ avs havs callee rv st2 hsp => ?_
      rw [evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_q))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_r))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_u))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_mm))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_v))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_n)) evs_nil)))))] at havs; cases havs
      obtain ⟨hg2, hq32, hdsum⟩ := hsp rv rfl W MM d rfl hMM1 (by simpa using hMM8) hdw hdpos hd32
        (fun j hj => by simp only [callEntryStateHOLFinite]; rw [hUw j (by omega)]; exact digit_lt_2_32 _ _)
        (fun j _ hj8 => by simp only [callEntryStateHOLFinite]; exact hzq j (by omega))
      simp only [callEntryStateHOLFinite] at hg2 hdsum
      have hdsum_a : dsum w.memory (W + BitVec.ofNat 64 424) MM.toNat = wn [a0, a1, a2, a3] := by
        rw [← dsum_extend_zero (n := 8) (by simpa using hMM8) (fun j h1 h2 => by
            rw [add_off_eq, hUw j h2]
            have := hMMzr j h1 (by simpa using h2)
            rw [hmst, add_off_eq, hUu j h2] at this; exact this)]
        exact dsum_of_digits (fun k hk => by rw [add_off_eq]; exact hUw k hk)
      rw [hdsum_a] at hdsum
      exact ⟨rfl, hg2.trans hgw, hq32, hdsum⟩
    · refine hoare_tailCall d2u_mem_pres fun w _ ⟨_, hgw, hq32, hdsum⟩ _ _ _ r' t' hsp _ v' hv' => ?_
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
      obtain ⟨hmt, hgt⟩ := hsp (by simp [Good])
      simp only [emptyLocalsHOLFinite, callEntryStateHOLFinite] at hmt hgt ⊢
      exact ⟨hgt.trans hgw, by rw [hmt]; exact hq32, by rw [hmt]; exact hdsum⟩
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-- `digits_divmod(W + 424, 8, [d0, d1, 0, 0])` with `d1 ≠ 0` and `wn a < 2^(32*K)` (`K ≤ 8`):
    leaves `q = W + 216` with `q[0..7] < 2^32` and `q[k] = 0` for all `k ≥ K - 2` (or all `k` if `K ≤ 2`). -/
theorem dd_big_spec : FunSpec σ guestCtx (nm "digits_divmod") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (W d0 d1 : BitVec 64) (a0 a1 a2 a3 : BitVec 64) (K : Nat),
      vs = [.val (.word (W + BitVec.ofNat 64 424)), .val (.word 8), wv [d0, d1, 0, 0]] →
      s.globals.lookup (nm "u256_ws") = some (.val (.word W)) →
      d1 ≠ 0 → K ≤ 8 → wn [a0, a1, a2, a3] < 2 ^ (32 * K) →
      (∀ k, k < 8 → rd s.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, a2, a3] k) →
      t.globals = s.globals ∧
      (∀ k, k < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
      dsum t.memory (W + BitVec.ofNat 64 216) 8 < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv W d0 d1 a0 a1 a2 a3 K hvs hW0 hd1 hK8 haLt hU0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, _, heqv, _, _, _, hu0, hm0, hd0⟩ := Spec.lookupCode_three code_digits_divmod (by decide) (by decide) (by decide) hl
  rw [hvs] at heqv; simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl, rfl⟩ := heqv
  subst hv
  have hu : s0.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by rw [hloc]; exact hu0
  have hm : s0.locals.lookup (nm "m") = some (.val (.word 8)) := by rw [hloc]; exact hm0
  have hd : s0.locals.lookup (nm "d") = some (wv [d0, d1, 0, 0]) := by rw [hloc]; exact hd0
  -- Since `d1 ≠ 0`, either `digit [d0, d1, 0, 0] 2 ≠ 0` or `digit [d0, d1, 0, 0] 3 ≠ 0`!
  have hd_nz : digit [d0, d1, 0, 0] 2 ≠ 0 ∨ digit [d0, d1, 0, 0] 3 ≠ 0 := by
    by_contra hall
    have h2 : digit [d0, d1, 0, 0] 2 = 0 := Classical.byContradiction (fun h => hall (Or.inl h))
    have h3 : digit [d0, d1, 0, 0] 3 = 0 := Classical.byContradiction (fun h => hall (Or.inr h))
    simp only [digit, List.getD, MemSafe.Helpers.mask32,
      show (2 / 2 : Nat) = 1 from rfl,
      show (3 % 2 = 0) = False by decide,
      ite_true, ite_false, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.getD_some] at h2 h3
    have hsp := word_split32 d1
    rw [h2, h3] at hsp
    simp only [show (0 : BitVec 64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero] at hsp
    exact hd1 (BitVec.eq_of_toNat_eq hsp.symm)
  have hfin : Hoare σ guestCtx (fun u => u = s0) ddBody (fun r' t => ∀ v', r' = some (.returned v') →
      t.globals = s0.globals ∧
      (∀ k, k < 8 → (rd t.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
      dsum t.memory (W + BitVec.ofNat 64 216) 8 < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))) := by
    unfold ddBody
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu1 vq hvq _ => ?_
    subst u
    have hgw : ∀ st : PanSemStateFiniteExact 64 σ, st.globals = s0.globals →
        ev st (.var .global (nm "u256_ws")) = some (.val (.word W)) := fun st hst => by
      simp only [ev, evalHOLExact]; rw [hst]; exact hW0
    rw [ev_add2 (hgw _ rfl) (ev_cw _ 216)] at hvq; cases hvq
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu2 vr hvr _ => ?_
    subst hu2; rw [ev_add2 (hgw (setVarHOLFinite (nm "q") (.val (.word (W + 216#64))) s0) rfl) (ev_cw _ 352)] at hvr; cases hvr
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ hu3 vv hvv _ => ?_
    subst hu3; rw [ev_add2 (hgw (setVarHOLFinite (nm "r") (.val (.word (W + 352#64))) (setVarHOLFinite (nm "q") (.val (.word (W + 216#64))) s0)) rfl) (ev_cw _ 560)] at hvv; cases hvv
    refine hoare_seq (R := fun r' u => r' = none ∧ u.globals = s0.globals ∧
        u.locals = (setVarHOLFinite (nm "v") (.val (.word (W + BitVec.ofNat 64 560)))
          (setVarHOLFinite (nm "r") (.val (.word (W + BitVec.ofNat 64 352)))
            (setVarHOLFinite (nm "q") (.val (.word (W + BitVec.ofNat 64 216))) s0))).locals ∧
        (∀ k, k < 8 → rd u.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, a2, a3] k) ∧
        (∀ k, k < 8 → rd u.memory (W + BitVec.ofNat 64 (560 + 8 * k)) = digit [d0, d1, 0, 0] k)) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void u2d_full fun u _ hu4 avs havs callee rv st hsp => ?_
      have hv_lk : u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
        rw [hu4]; exact lk_set_self _ _ _
      have hd_lk : u.locals.lookup (nm "d") = some (wv [d0, d1, 0, 0]) := by
        rw [hu4, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hd
      rw [evs_cons (ev_lv_v hv_lk) (evs_cons (ev_lv_v hd_lk) evs_nil)] at havs; cases havs
      subst hu4
      obtain ⟨hgst, hdigv, hfrv⟩ := hsp rv rfl (W + BitVec.ofNat 64 560) [d0, d1, 0, 0] rfl rfl
      refine ⟨rfl, hgst, rfl, fun k hk => ?_, fun k hk => by rw [← add_off_eq]; exact hdigv k hk⟩
      rw [hfrv _ (fun j hj => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]
      exact hU0 k hk
    -- `decCall n := digits_len(v, 8)` → `3 ≤ N' ≤ 8`!
    refine hoare_decCall_mg dl_exact (fun _ _ _ h => h) fun u _ ⟨_, hgu, hlocu, hUu, hVu⟩ avs havs callee vn st hsp _ => ?_
    have hv_lk : u.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by rw [hlocu]; exact lk_set_self _ _ _
    rw [evs_cons (ev_lw hv_lk) (evs_cons (ev_cw _ 8) evs_nil)] at havs; cases havs
    obtain ⟨hmst, hgst, N', rfl, hN'8, hN'zr, hN'nz⟩ := hsp vn rfl (W + BitVec.ofNat 64 560) 8 rfl (by decide)
    simp only [callEntryStateHOLFinite, show (8 : BitVec 64).toNat = 8 from rfl] at hmst hgst hN'8 hN'zr hN'nz
    have hN'3 : 3 ≤ N'.toNat := by
      by_contra hlt
      rcases hd_nz with h2 | h3
      · have hz := hN'zr 2 (by omega) (by decide)
        rw [add_off_eq, hVu 2 (by decide)] at hz; exact h2 hz
      · have hz := hN'zr 3 (by omega) (by decide)
        rw [add_off_eq, hVu 3 (by decide)] at hz; exact h3 hz
    -- `decCall mm := digits_len(u, m)` → `MM ≤ K`!
    refine hoare_decCall_mg dl_exact (fun _ _ _ h => h) fun u1 _ hu1 avs havs callee vmm st1 hsp1 _ => ?_
    subst hu1
    have hu_lk : (setVarHOLFinite (nm "n") (.val (.word N')) { st with locals := u.locals }).locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
      rw [lk_set_ne _ _ (by decide), hlocu, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu
    have hm_lk : (setVarHOLFinite (nm "n") (.val (.word N')) { st with locals := u.locals }).locals.lookup (nm "m") = some (.val (.word 8)) := by
      rw [lk_set_ne _ _ (by decide), hlocu, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hm
    rw [evs_cons (ev_lw hu_lk) (evs_cons (ev_lw hm_lk) evs_nil)] at havs; cases havs
    obtain ⟨hmst1, hgst1, MM, rfl, hMM8, hMMzr, hMMnz⟩ := hsp1 vmm rfl (W + BitVec.ofNat 64 424) 8 rfl (by decide)
    simp only [callEntryStateHOLFinite, setVarHOLFinite, show (8 : BitVec 64).toNat = 8 from rfl] at hmst1 hgst1 hMM8 hMMzr hMMnz
    have hMMK : MM.toNat ≤ K := by
      by_contra hgt
      have hnz := hMMnz (by omega)
      rw [hmst, add_off_eq, hUu (MM.toNat - 1) (by omega)] at hnz
      exact hnz (digit_zero_of_wn_lt (by omega) (by omega) haLt)
    -- `dec i := 0; ddTail`
    refine hoare_dec_mg (fun _ _ _ h => h) fun u2 _ hu2 vi hvi _ => ?_
    subst hu2; rw [ev_cw] at hvi; cases hvi
    set s2 := setVarHOLFinite (nm "i") (.val (.word 0#64)) (setVarHOLFinite (nm "mm") (.val (.word MM))
      { st1 with locals := (setVarHOLFinite (nm "n") (.val (.word N')) { st with locals := u.locals }).locals })
    have hs2_g : s2.globals = s0.globals := hgst1.trans (hgst.trans hgu)
    have hs2_m : s2.memory = u.memory := hmst1.trans hmst
    have hs2_q : s2.locals.lookup (nm "q") = some (.val (.word (W + BitVec.ofNat 64 216))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hlocu,
          lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hs2_r : s2.locals.lookup (nm "r") = some (.val (.word (W + BitVec.ofNat 64 352))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hlocu,
          lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hs2_v : s2.locals.lookup (nm "v") = some (.val (.word (W + BitVec.ofNat 64 560))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hlocu]; exact lk_set_self _ _ _
    have hs2_u : s2.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hu_lk
    have hs2_n : s2.locals.lookup (nm "n") = some (.val (.word N')) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hs2_mm : s2.locals.lookup (nm "mm") = some (.val (.word MM)) := by
      rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    unfold ddTail
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_conseq (ddZero_spec (b := "q") (K := 16) (by decide) (by decide) (s0 := s2) (B := W + BitVec.ofNat 64 216))
        (fun w _ hw => by subst hw; exact ⟨rfl, rfl, hs2_q, lk_set_self _ _ _, fun _ _ => rfl⟩)
        fun r' w _ _ ⟨hr', hg', hzq, hfr, hoth⟩ => ⟨hr', hg'.trans hs2_g,
          fun j hj => by rw [← add_off_eq]; exact hzq j hj,
          fun j hj => by
            rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega)), hs2_m]; exact hUu j hj,
          hoth⟩
    -- `if mm <+ n`: if TRUE, early tailCall `digits_to_u256(u)` leaves `q[0..7] = 0` → `dsum q 8 = 0`!
    refine hoare_seq (R := fun r' w => (r' = none ∧ w.globals = s0.globals ∧ N'.toNat ≤ MM.toNat ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ∨
        (r' ≠ none ∧ ∀ v', r' = some (.returned v') → w.globals = s0.globals ∧
          (∀ k, k < 8 → (rd w.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
          dsum w.memory (W + BitVec.ofNat 64 216) 8 < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2))))) ?_
      (fun r' w _ hr' _ h => by rcases h with ⟨h0, _⟩ | ⟨_, hp⟩; exact absurd h0 hr'; exact hp) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_tailCall d2u_mem_pres fun w _ ⟨⟨_, hgw, hzq, _, _⟩, _⟩ _ _ _ r' t' hsp _ => Or.inr ⟨by simp, fun v' hv' => ?_⟩
        simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
        obtain ⟨hmt, hgt⟩ := hsp (by simp [Good])
        simp only [emptyLocalsHOLFinite, callEntryStateHOLFinite] at hmt hgt ⊢
        refine ⟨hgt.trans hgw, fun k hk => by rw [hmt, hzq k (by omega)]; decide, ?_⟩
        rw [hmt, dsum_extend_zero (k := 0) (by decide) (fun j _ hj => by rw [add_off_eq]; exact hzq j (by omega))]
        simp only [dsum]
        split <;> [omega; exact Nat.pow_pos (by decide)]
      · refine hoare_skip fun w _ ⟨⟨_, hgw, hzq, hUw, hoth⟩, hc⟩ => Or.inl ⟨rfl, hgw, ?_, hzq, hUw, hoth⟩
        have := cmp_val_false hc (ev_lw ((hoth _ (by decide)).trans hs2_mm)) (ev_lw ((hoth _ (by decide)).trans hs2_n))
        simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, not_lt] at this
        exact this
    -- `i := 0; ddZero "r" 8; divmnu(q, r, u, mm, v, n); digits_to_u256(r)`
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧ N'.toNat ≤ MM.toNat ∧
        w.locals.lookup (nm "i") = some (.val (.word 0)) ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun w _ h vi hvi _ => ?_
      rcases h with ⟨_, hgw, hNM', hzq, hUw, hoth⟩ | ⟨hne, _⟩
      · rw [ev_cw] at hvi; cases hvi
        exact ⟨rfl, hgw, hNM', lk_set_self _ _ _, hzq, hUw, fun n hn => by rw [lk_set_ne _ _ hn.symm]; exact hoth n hn⟩
      · exact absurd rfl hne
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧ N'.toNat ≤ MM.toNat ∧
        (∀ j, j < 16 → rd w.memory (W + BitVec.ofNat 64 (216 + 8 * j)) = 0) ∧
        (∀ j, j < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * j)) = digit [a0, a1, a2, a3] j) ∧
        ∀ n, n ≠ nm "i" → w.locals.lookup n = s2.locals.lookup n) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · intro w hw ⟨_, hgw, hNM', hiw, hzq, hUw, hoth⟩ hgood
      have hzr := ddZero_spec (b := "r") (K := 8) (by decide) (by decide) (s0 := w) (B := W + BitVec.ofNat 64 352)
        w hw ⟨rfl, rfl, (hoth _ (by decide)).trans hs2_r, hiw, fun _ _ => rfl⟩ hgood
      obtain ⟨hr', hg', _, hfr, hoth'⟩ := hzr
      refine ⟨hr', hg'.trans hgw, hNM',
        fun j hj => by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hzq j hj,
        fun j hj => by rw [hfr _ (fun t ht => by rw [add_off_eq]; exact off_ne (by omega) (by omega) (by omega))]; exact hUw j hj,
        fun n hn => (hoth' n hn).trans (hoth n hn)⟩
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = s0.globals ∧
        (∀ k, k < 8 → (rd w.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32) ∧
        dsum w.memory (W + BitVec.ofNat 64 216) 8 < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void divmnu_big_spec fun w _ ⟨_, hgw, hNM', hzq, hUw, hoth⟩ avs havs callee rv st2 hsp => ?_
      rw [evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_q))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_r))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_u))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_mm))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_v))
        (evs_cons (ev_lw ((hoth _ (by decide)).trans hs2_n)) evs_nil)))))] at havs; cases havs
      obtain ⟨hg2, hqlo, hqhi⟩ := hsp rv rfl W MM N' rfl (by simp only [callEntryStateHOLFinite]; rw [hgw]; exact hW0) (by omega) hNM' (by simpa using hMM8)
        (fun j hj => by simp only [callEntryStateHOLFinite]; rw [hUw j (by omega)]; exact digit_lt_2_32 _ _)
        (fun j hj => by simp only [callEntryStateHOLFinite]; exact hzq j (by omega))
      simp only [callEntryStateHOLFinite] at hg2
      have hq32 : ∀ k, k < 8 → (rd st2.memory (W + BitVec.ofNat 64 (216 + 8 * k))).toNat < 2 ^ 32 := by
        intro k hk
        by_cases hkle : k ≤ MM.toNat - N'.toNat
        · exact hqlo k hkle
        · rw [hqhi k (by omega) hk]; decide
      have hKge3 : ¬(K ≤ 2) := by omega
      have hlen_le : MM.toNat - N'.toNat + 1 ≤ K - 2 := by omega
      refine ⟨rfl, hg2.trans hgw, hq32, ?_⟩
      rw [if_neg hKge3]
      rw [dsum_extend_zero (k := K - 2) (by omega) (fun j h1 h2 => by
          rw [add_off_eq]; exact hqhi j (by omega) h2)]
      exact dsum_lt (fun j hj => by rw [add_off_eq]; exact hq32 j (by omega))
    · refine hoare_tailCall d2u_mem_pres fun w _ ⟨_, hgw, hq32, hlt⟩ _ _ _ r' t' hsp _ v' hv' => ?_
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
      obtain ⟨hmt, hgt⟩ := hsp (by simp [Good])
      simp only [emptyLocalsHOLFinite, callEntryStateHOLFinite] at hmt hgt ⊢
      exact ⟨hgt.trans hgw, by rw [hmt]; exact hq32, by rw [hmt]; exact hlt⟩
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-! ## 6. `u256_divmod` and `u256_div` top-level `FunSpec`s -/

def udmBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_u256_divmod).2.2.1
def udivBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_u256_div).2.2.1

theorem code_u256_divmod :
    guestCode (nm "u256_divmod") = some ([(nm "a", shK 4), (nm "b", shK 4)], udmBody, shK 8) := by
  have h : fnEntry Guest.Software.guestFn_u256_divmod =
      (nm "u256_divmod", [(nm "a", shK 4), (nm "b", shK 4)], udmBody, shK 8) := by
    unfold udmBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 69) (by decide)) ⟨_, rfl⟩ h

theorem code_u256_div :
    guestCode (nm "u256_div") = some ([(nm "a", shK 4), (nm "b", shK 4)], udivBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_u256_div =
      (nm "u256_div", [(nm "a", shK 4), (nm "b", shK 4)], udivBody, shK 4) := by
    unfold udivBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 70) (by decide)) ⟨_, rfl⟩ h

theorem ev_or4_wv {s : PanSemStateFiniteExact 64 σ} {x : MlS} {w0 w1 w2 w3 : BitVec 64}
    (h : s.locals.lookup x = some (wv [w0, w1, w2, w3])) :
    ev s (.op .or [.rfield 0 (lv x), .rfield 1 (lv x), .rfield 2 (lv x), .rfield 3 (lv x)]) =
      some (.val (.word (w0 ||| (w1 ||| (w2 ||| w3))))) := by
  have hevs : evs s [.rfield 0 (lv x), .rfield 1 (lv x), .rfield 2 (lv x), .rfield 3 (lv x)] =
      some [.val (.word w0), .val (.word w1), .val (.word w2), .val (.word w3)] :=
    evs_cons (ev_wv_word h (i := 0) (by simp)) (evs_cons (ev_wv_word h (i := 1) (by simp))
      (evs_cons (ev_wv_word h (i := 2) (by simp)) (evs_cons (ev_wv_word h (i := 3) (by simp)) evs_nil)))
  simp only [ev, evs] at hevs ⊢
  rw [evalHOLExact, hevs]
  simp only [List.all_cons, List.all_nil, valueIsWord, Bool.and_true, ite_true,
    List.map_cons, List.map_nil, valueWord, wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil,
    Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq]
  change w0 ||| (w1 ||| (w2 ||| (w3 ||| 0#64))) = _
  rw [BitVec.or_zero]

theorem ev_or6_wv {s : PanSemStateFiniteExact 64 σ} {a b : MlS} {a0 a1 a2 a3 b0 b1 b2 b3 : BitVec 64}
    (ha : s.locals.lookup a = some (wv [a0, a1, a2, a3]))
    (hb : s.locals.lookup b = some (wv [b0, b1, b2, b3])) :
    ev s (.op .or [.rfield 1 (lv a), .rfield 2 (lv a), .rfield 3 (lv a),
        .rfield 1 (lv b), .rfield 2 (lv b), .rfield 3 (lv b)]) =
      some (.val (.word (a1 ||| (a2 ||| (a3 ||| (b1 ||| (b2 ||| b3))))))) := by
  have hevs : evs s [.rfield 1 (lv a), .rfield 2 (lv a), .rfield 3 (lv a),
        .rfield 1 (lv b), .rfield 2 (lv b), .rfield 3 (lv b)] =
      some [.val (.word a1), .val (.word a2), .val (.word a3),
            .val (.word b1), .val (.word b2), .val (.word b3)] :=
    evs_cons (ev_wv_word ha (i := 1) (by simp)) (evs_cons (ev_wv_word ha (i := 2) (by simp))
      (evs_cons (ev_wv_word ha (i := 3) (by simp)) (evs_cons (ev_wv_word hb (i := 1) (by simp))
        (evs_cons (ev_wv_word hb (i := 2) (by simp)) (evs_cons (ev_wv_word hb (i := 3) (by simp)) evs_nil)))))
  simp only [ev, evs] at hevs ⊢
  rw [evalHOLExact, hevs]
  simp only [List.all_cons, List.all_nil, valueIsWord, Bool.and_true, ite_true,
    List.map_cons, List.map_nil, valueWord, wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil,
    Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq]
  change a1 ||| (a2 ||| (a3 ||| (b1 ||| (b2 ||| (b3 ||| 0#64))))) = _
  rw [BitVec.or_zero]

theorem or_eq_zero_iff {x y : BitVec 64} : (x ||| y) = 0 ↔ x = 0 ∧ y = 0 := by
  constructor
  · intro h
    constructor <;> (apply BitVec.eq_of_getLsbD_eq; intro i; have hi := congrArg (fun z => z.getLsbD i) h; simp at hi ⊢; tauto)
  · rintro ⟨rfl, rfl⟩; simp

/-- Exact quotient and remainder from `udivmod(A, B)` when `0 < B ≤ 2^32`. -/
theorem funSpec_udivmod_exact :
    FunSpec σ guestCtx (nm "udivmod") (fun vs _ r _ => ∀ v, r = .returned v → ∀ A B : BitVec 64,
      vs = [.val (.word A), .val (.word B)] → 0 < B.toNat → B.toNat ≤ 2 ^ 32 →
      ∃ Q R : BitVec 64, v = wv [Q, R] ∧ Q.toNat = A.toNat / B.toNat) := by
  refine funSpec_of_hoare (R := fun vs _ v _ => ∀ A B : BitVec 64,
      vs = [.val (.word A), .val (.word B)] → 0 < B.toNat → B.toNat ≤ 2 ^ 32 →
      ∃ Q R : BitVec 64, v = wv [Q, R] ∧ Q.toNat = A.toNat / B.toNat) ?_
  intro vs body callee rs hl s0 _ hloc
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two MemSafe.Rec.code_udivmod (by decide) hl
  obtain ⟨A, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨B, rfl⟩ := val_of_shapeEq_one hsB
  by_cases hN : 0 < B.toNat ∧ B.toNat ≤ 2 ^ 32
  swap
  · intro s _ _ _ v _ A' B' hvs h1 h2
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨-, rfl⟩ := hvs; exact absurd ⟨h1, h2⟩ hN
  obtain ⟨hB0, hB32⟩ := hN
  have hla : s0.locals.lookup (nm "a") = some (.val (.word A)) := by rw [hloc]; exact hlA
  have hlb : s0.locals.lookup (nm "b") = some (.val (.word B)) := by rw [hloc]; exact hlB
  have hpost : ∀ (Q R : BitVec 64), Q.toNat * B.toNat + R.toNat = A.toNat → R.toNat < B.toNat →
      ∀ A' B' : BitVec 64, [ValueHOL.val (.word A), ValueHOL.val (.word B)] = [.val (.word A'), .val (.word B')] →
        0 < B'.toNat → B'.toNat ≤ 2 ^ 32 →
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
        0 < B'.toNat → B'.toNat ≤ 2 ^ 32 →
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
  · refine hoare_pre (MemSafe.Rec.ud_loop hB32) ?_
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

/-- `u256_divmod(a, [d, 0, 0, 0])` with `0 < d < 2^32`: exact quotient `wn q = wn a / d`. -/
theorem funSpec_u256_divmod_small :
    FunSpec σ guestCtx (nm "u256_divmod") (fun vs s r t => ∀ v, r = .returned v →
      ∀ a0 a1 a2 a3 d : BitVec 64,
        vs = [wv [a0, a1, a2, a3], wv [d, 0, 0, 0]] →
        0 < d.toNat → d.toNat < 2 ^ 32 →
        ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
          v = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
          wn [q0, q1, q2, q3] = wn [a0, a1, a2, a3] / d.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv a0 a1 a2 a3 d hvs hdpos hd32
  subst hvs; subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, heqv, _, _, ha0, hb0⟩ := lookupCode_two code_u256_divmod (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl⟩ := heqv
  have ha : s0.locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) := by rw [hloc]; exact ha0
  have hb : s0.locals.lookup (nm "b") = some (wv [d, 0, 0, 0]) := by rw [hloc]; exact hb0
  let Post (r' : Option (PanSemResultExact 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
    ∀ v', r' = some (.returned v') →
      ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
        v' = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
        wn [q0, q1, q2, q3] = wn [a0, a1, a2, a3] / d.toNat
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
    unfold udmBody
    conv => lhs; cbv
    conv => rhs; cbv
  have hfin : Hoare σ guestCtx (fun u => u = s0) udmBody Post := by
    rw [hBody]
    -- 1. `if or b == 0` is FALSE (since `d ≠ 0`)
    refine Spec.hoare_seq (R := fun r' u => r' = none ∧ u = s0) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite (fun u _ ⟨hu, hc⟩ _ => ?_) (hoare_skip fun u _ ⟨hu, _⟩ => ⟨rfl, hu⟩)
      subst hu
      obtain ⟨w, hw, hw0⟩ := hc
      rw [ev_cmp (ev_or4_wv hb) (ev_cw _ 0)] at hw; cases hw
      simp only [BitVec.or_zero, wordCmpHOL, beq_iff_eq] at hw0
      split at hw0
      · rename_i heq
        have hd0 : d = 0 := (or_eq_zero_iff.mp heq).1
        subst hd0; simp at hdpos
      · exact absurd rfl hw0
    -- 2. `decCall lt := u256_lt(a, b)`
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
    have hvlt := hsp vlt rfl [a0, a1, a2, a3] [d, 0, 0, 0] rfl rfl rfl
    subst hvlt
    -- 3. `if lt == 1`: returns `q = 0` when `wn a < d`!
    refine hoare_seq (R := fun r' u => (r' = none ∧ ¬(wn [a0, a1, a2, a3] < wn [d, 0, 0, 0]) ∧
          u.locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) ∧
          u.locals.lookup (nm "b") = some (wv [d, 0, 0, 0])) ∨
          (r' ≠ none ∧ Post r' u)) ?_
      (fun r' u _ hr' _ h => by rcases h with ⟨h0, _⟩ | ⟨_, hp⟩; exact absurd h0 hr'; exact hp) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_return fun u _ ⟨hu, hc⟩ rv hrv => Or.inr ⟨by simp, fun v' hv' => ?_⟩
        subst hu
        have hlt_lk : (setVarHOLFinite (nm "lt") (.val (.word (if wn [a0, a1, a2, a3] < wn [d, 0, 0, 0] then 1 else 0))) { st with locals := s0.locals }).locals.lookup (nm "lt") =
            some (.val (.word (if wn [a0, a1, a2, a3] < wn [d, 0, 0, 0] then 1 else 0))) := lk_set_self _ _ _
        have ha_lk : (setVarHOLFinite (nm "lt") (.val (.word (if wn [a0, a1, a2, a3] < wn [d, 0, 0, 0] then 1 else 0))) { st with locals := s0.locals }).locals.lookup (nm "a") =
            some (wv [a0, a1, a2, a3]) := by rw [lk_set_ne _ _ (by decide)]; exact ha
        have hlt : wn [a0, a1, a2, a3] < d.toNat := by
          obtain ⟨w, hw, hw0⟩ := hc
          rw [ev_cmp (ev_lw hlt_lk) (ev_cw _ 1)] at hw; cases hw
          split at hw0
          · rename_i hlt'; simpa [wn_four, wn4] using hlt'
          · simp [wordCmpHOL] at hw0
        rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
          (evs_cons (ev_wv_word ha_lk (i := 0) (by simp)) (evs_cons (ev_wv_word ha_lk (i := 1) (by simp))
          (evs_cons (ev_wv_word ha_lk (i := 2) (by simp)) (evs_cons (ev_wv_word ha_lk (i := 3) (by simp)) evs_nil))))))))] at hrv
        cases hrv
        simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
        refine ⟨0, 0, 0, 0, a0, a1, a2, a3, rfl, ?_⟩
        rw [wn_four, wn4, Nat.div_eq_of_lt hlt]; simp
      · refine hoare_skip fun u _ ⟨hu, hc⟩ => Or.inl ⟨rfl, ?_, ?_, ?_⟩
        · subst hu
          have hlt_lk : (setVarHOLFinite (nm "lt") (.val (.word (if wn [a0, a1, a2, a3] < wn [d, 0, 0, 0] then 1 else 0))) { st with locals := s0.locals }).locals.lookup (nm "lt") =
              some (.val (.word (if wn [a0, a1, a2, a3] < wn [d, 0, 0, 0] then 1 else 0))) := lk_set_self _ _ _
          have hf := cmp_val_false hc (ev_lw hlt_lk) (ev_cw _ 1)
          split at hf
          · simp [wordCmpHOL] at hf
          · assumption
        · subst hu; rw [lk_set_ne _ _ (by decide)]; exact ha
        · subst hu; rw [lk_set_ne _ _ (by decide)]; exact hb
    -- 4. `if a1|a2|a3|b1|b2|b3 == 0`: calls `udivmod(a0, d)`!
    refine hoare_seq (R := fun r' u => (r' = none ∧ ¬(a1 = 0 ∧ a2 = 0 ∧ a3 = 0) ∧
          u.locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) ∧
          u.locals.lookup (nm "b") = some (wv [d, 0, 0, 0])) ∨
          (r' ≠ none ∧ Post r' u)) ?_
      (fun r' u _ hr' _ h => by rcases h with ⟨h0, _⟩ | ⟨_, hp⟩; exact absurd h0 hr'; exact hp) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_decCall' funSpec_udivmod_exact fun u _ ⟨h, hc⟩ avs havs callee vqr st1 hsp1 _ => ?_
        rcases h with ⟨_, _, hau, hbu⟩ | ⟨hne, _⟩
        swap; · exact absurd rfl hne
        have ha123 : a1 = 0 ∧ a2 = 0 ∧ a3 = 0 := by
          obtain ⟨w, hw, hw0⟩ := hc
          rw [ev_cmp (ev_or6_wv hau hbu) (ev_cw _ 0)] at hw; cases hw
          simp only [wordCmpHOL, beq_iff_eq] at hw0
          split at hw0
          · rename_i heq
            change _ = (0 : BitVec 64) at heq
            simp only [or_eq_zero_iff] at heq
            exact ⟨heq.1, heq.2.1, heq.2.2.1⟩
          · exact absurd rfl hw0
        rw [evs_cons (ev_wv_word hau (i := 0) (by simp)) (evs_cons (ev_wv_word hbu (i := 0) (by simp)) evs_nil)] at havs; cases havs
        obtain ⟨Q, R, rfl, hQeq⟩ := hsp1 vqr rfl a0 d rfl hdpos (by omega)
        refine hoare_return fun w _ hw rv hrv => Or.inr ⟨by simp, fun v' hv' => ?_⟩
        subst hw
        have hqr_lk : (setVarHOLFinite (nm "qr") (wv [Q, R]) { st1 with locals := u.locals }).locals.lookup (nm "qr") =
            some (wv [Q, R]) := lk_set_self _ _ _
        rw [ev_rstruct (evs_cons (ev_wv_word hqr_lk (i := 0) (by simp))
          (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
          (evs_cons (ev_wv_word hqr_lk (i := 1) (by simp)) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil))))))))] at hrv
        cases hrv
        simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
        refine ⟨Q, 0, 0, 0, R, 0, 0, 0, rfl, ?_⟩
        obtain ⟨rfl, rfl, rfl⟩ := ha123
        simp only [wn_four, wn4, show (0 : BitVec 64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero]
        exact hQeq
      · refine hoare_skip fun u _ ⟨h, hc⟩ => ?_
        rcases h with ⟨_, _, hau, hbu⟩ | ⟨hne, _⟩
        swap; · exact absurd rfl hne
        refine Or.inl ⟨rfl, ?_, hau, hbu⟩
        have hf := cmp_val_false hc (ev_or6_wv hau hbu) (ev_cw _ 0)
        rintro ⟨rfl, rfl, rfl⟩
        simp [wordCmpHOL] at hf
    -- 5. Slow path: `u := u256_ws + 424; u256_to_digits(u, a); r := digits_divmod(u, 8, b); q := digits_to_u256(u256_ws + 216); return <q, r>`
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ h vu hvu _ => ?_
    rcases h with ⟨_, haBig, hau, hbu⟩ | ⟨hne, _⟩
    swap; · exact absurd rfl hne
    obtain ⟨W, x2, hW, hx2, rfl⟩ := Spec.Inv.ev_add2_inv hvu
    rw [ev_cw] at hx2; cases hx2
    have hWu : u.globals.lookup (nm "u256_ws") = some (.val (.word W)) := by
      simp only [ev, evalHOLExact] at hW; exact hW
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = u.globals ∧
        w.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
        w.locals.lookup (nm "b") = some (wv [d, 0, 0, 0]) ∧
        ∀ k, k < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, a2, a3] k) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void u2d_full fun w _ hw avs havs callee rv st1 hsp => ?_
      subst hw
      have hu1 : (setVarHOLFinite (nm "u") (.val (.word (W + BitVec.ofNat 64 424))) u).locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := lk_set_self _ _ _
      have ha1 : (setVarHOLFinite (nm "u") (.val (.word (W + BitVec.ofNat 64 424))) u).locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) := by
        rw [lk_set_ne _ _ (by decide)]; exact hau
      have hb1 : (setVarHOLFinite (nm "u") (.val (.word (W + BitVec.ofNat 64 424))) u).locals.lookup (nm "b") = some (wv [d, 0, 0, 0]) := by
        rw [lk_set_ne _ _ (by decide)]; exact hbu
      rw [evs_cons (ev_lv_v hu1) (evs_cons (ev_lv_v ha1) evs_nil)] at havs; cases havs
      obtain ⟨hgst, hdiga, _⟩ := hsp rv rfl (W + BitVec.ofNat 64 424) [a0, a1, a2, a3] rfl rfl
      exact ⟨rfl, hgst, hu1, hb1, fun k hk => by rw [← add_off_eq]; exact hdiga k hk⟩
    refine hoare_decCall_mg dd_small_spec (fun _ _ _ h => h) fun w _ ⟨_, hgw, huw, hbw, hUw⟩ avs havs callee vr st1 hsp1 hsh1 => ?_
    rw [evs_cons (ev_lv_v huw) (evs_cons (ev_cw _ 8) (evs_cons (ev_lv_v hbw) evs_nil))] at havs; cases havs
    obtain ⟨hg1, hq32, hdsum⟩ := hsp1 vr rfl W d a0 a1 a2 a3 rfl (by simp only [callEntryStateHOLFinite]; rw [hgw]; exact hWu) hdpos hd32 haBig hUw
    obtain ⟨rs, hrs4, rfl⟩ := eq_wv_of_shapeEq' hsh1
    rcases rs with _ | ⟨r0, _ | ⟨r1, _ | ⟨r2, _ | ⟨r3, _ | _⟩⟩⟩⟩ <;> simp at hrs4
    refine hoare_decCall_mg (funSpec_digits_to_u256 guestCtx_code) (fun _ _ _ h => h) fun w1 _ hw1 avs havs callee vq st2 hsp2 _ => ?_
    subst hw1
    have hgw1 : ev (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st1 with locals := w.locals }) (.var .global (nm "u256_ws")) =
        some (.val (.word W)) := by simp only [ev, evalHOLExact, setVarHOLFinite, callEntryStateHOLFinite, hg1, hgw]; exact hWu
    rw [evs_cons (ev_add2 hgw1 (ev_cw _ 216)) evs_nil] at havs; cases havs
    obtain ⟨_, _, hretq⟩ := hsp2 (W + BitVec.ofNat 64 216) rfl (by simp [Good])
    simp only [callEntryStateHOLFinite, setVarHOLFinite, PanSemResultExact.returned.injEq] at hretq; subst hretq
    refine hoare_return fun w2 _ hw2 rv hrv => fun v' hv' => ?_
    subst hw2
    have hq_lk : (setVarHOLFinite (nm "q") (wv [limbOf st1.memory (W + BitVec.ofNat 64 216) 0,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 1, limbOf st1.memory (W + BitVec.ofNat 64 216) 2,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 3])
        { st2 with locals := (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st1 with locals := w.locals }).locals }).locals.lookup (nm "q") =
        some (wv [limbOf st1.memory (W + BitVec.ofNat 64 216) 0,
          limbOf st1.memory (W + BitVec.ofNat 64 216) 1, limbOf st1.memory (W + BitVec.ofNat 64 216) 2,
          limbOf st1.memory (W + BitVec.ofNat 64 216) 3]) := lk_set_self _ _ _
    have hr_lk : (setVarHOLFinite (nm "q") (wv [limbOf st1.memory (W + BitVec.ofNat 64 216) 0,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 1, limbOf st1.memory (W + BitVec.ofNat 64 216) 2,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 3])
        { st2 with locals := (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st1 with locals := w.locals }).locals }).locals.lookup (nm "r") =
        some (wv [r0, r1, r2, r3]) := by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    rw [ev_rstruct (evs_cons (ev_wv_word hq_lk (i := 0) (by simp)) (evs_cons (ev_wv_word hq_lk (i := 1) (by simp))
      (evs_cons (ev_wv_word hq_lk (i := 2) (by simp)) (evs_cons (ev_wv_word hq_lk (i := 3) (by simp))
      (evs_cons (ev_wv_word hr_lk (i := 0) (by simp)) (evs_cons (ev_wv_word hr_lk (i := 1) (by simp))
      (evs_cons (ev_wv_word hr_lk (i := 2) (by simp)) (evs_cons (ev_wv_word hr_lk (i := 3) (by simp)) evs_nil))))))))] at hrv
    cases hrv
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
    refine ⟨_, _, _, _, r0, r1, r2, r3, rfl, ?_⟩
    dsimp only [List.getElem_cons_zero, List.getElem_cons_succ]
    rw [wn_limbOf_eq_dsum (fun j hj => by rw [add_off_eq]; exact hq32 j hj)]
    exact hdsum
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-- `u256_divmod(a, [d0, d1, 0, 0])` with `d1 ≠ 0` and `wn a < 2^(32*K)` (`K ≤ 8`). -/
theorem funSpec_u256_divmod_big :
    FunSpec σ guestCtx (nm "u256_divmod") (fun vs s r t => ∀ v, r = .returned v →
      ∀ (a0 a1 a2 a3 d0 d1 : BitVec 64) (K : Nat),
        vs = [wv [a0, a1, a2, a3], wv [d0, d1, 0, 0]] →
        d1 ≠ 0 → K ≤ 8 → wn [a0, a1, a2, a3] < 2 ^ (32 * K) →
        ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
          v = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
          wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv a0 a1 a2 a3 d0 d1 K hvs hd1 hK8 haLt
  subst hvs; subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, heqv, _, _, ha0, hb0⟩ := lookupCode_two code_u256_divmod (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl⟩ := heqv
  have ha : s0.locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) := by rw [hloc]; exact ha0
  have hb : s0.locals.lookup (nm "b") = some (wv [d0, d1, 0, 0]) := by rw [hloc]; exact hb0
  let Post (r' : Option (PanSemResultExact 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
    ∀ v', r' = some (.returned v') →
      ∃ q0 q1 q2 q3 r0 r1 r2 r3 : BitVec 64,
        v' = wv [q0, q1, q2, q3, r0, r1, r2, r3] ∧
        wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))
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
    unfold udmBody
    conv => lhs; cbv
    conv => rhs; cbv
  have hfin : Hoare σ guestCtx (fun u => u = s0) udmBody Post := by
    rw [hBody]
    refine Spec.hoare_seq (R := fun r' u => r' = none ∧ u = s0) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite (fun u _ ⟨hu, hc⟩ _ => ?_) (hoare_skip fun u _ ⟨hu, _⟩ => ⟨rfl, hu⟩)
      subst hu
      obtain ⟨w, hw, hw0⟩ := hc
      rw [ev_cmp (ev_or4_wv hb) (ev_cw _ 0)] at hw; cases hw
      simp only [BitVec.or_zero, wordCmpHOL, beq_iff_eq] at hw0
      split at hw0
      · rename_i heq; exact absurd (or_eq_zero_iff.mp (or_eq_zero_iff.mp heq).2).1 hd1
      · exact absurd rfl hw0
    refine hoare_decCall_mg (R := fun _ _ _ _ => True) (fun _ _ _ _ _ _ _ _ _ _ => trivial)
      (fun _ _ _ h => h)
      fun u _ ⟨_, hu⟩ avs havs callee vlt st _ _ => ?_
    subst u
    refine hoare_seq (R := fun r' u => (r' = none ∧
          u.locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) ∧
          u.locals.lookup (nm "b") = some (wv [d0, d1, 0, 0])) ∨
          (r' ≠ none ∧ Post r' u)) ?_
      (fun r' u _ hr' _ h => by rcases h with ⟨h0, _⟩ | ⟨_, hp⟩; exact absurd h0 hr'; exact hp) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_return fun u _ ⟨hu, _⟩ rv hrv => Or.inr ⟨by simp, fun v' hv' => ?_⟩
        subst hu
        have ha_lk : (setVarHOLFinite (nm "lt") vlt { st with locals := s0.locals }).locals.lookup (nm "a") =
            some (wv [a0, a1, a2, a3]) := by rw [lk_set_ne _ _ (by decide)]; exact ha
        rw [ev_rstruct (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0)
          (evs_cons (ev_wv_word ha_lk (i := 0) (by simp)) (evs_cons (ev_wv_word ha_lk (i := 1) (by simp))
          (evs_cons (ev_wv_word ha_lk (i := 2) (by simp)) (evs_cons (ev_wv_word ha_lk (i := 3) (by simp)) evs_nil))))))))] at hrv
        cases hrv
        simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
        refine ⟨0, 0, 0, 0, a0, a1, a2, a3, rfl, ?_⟩
        simp only [wn_four, wn4, show (0 : BitVec 64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero]
        split <;> [omega; exact Nat.pow_pos (by decide)]
      · refine hoare_skip fun u _ ⟨hu, _⟩ => Or.inl ⟨rfl, ?_, ?_⟩
        · subst hu; rw [lk_set_ne _ _ (by decide)]; exact ha
        · subst hu; rw [lk_set_ne _ _ (by decide)]; exact hb
    -- `if a1|a2|a3|d1|0|0 == 0` is FALSE since `d1 ≠ 0`!
    refine hoare_seq (R := fun r' u => r' = none ∧
        u.locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) ∧
        u.locals.lookup (nm "b") = some (wv [d0, d1, 0, 0])) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_ite (fun u _ ⟨h, hc⟩ _ => ?_) (hoare_skip fun u _ ⟨h, _⟩ => ?_)
      · rcases h with ⟨_, hau, hbu⟩ | ⟨hne, _⟩
        swap; · exact absurd rfl hne
        obtain ⟨w, hw, hw0⟩ := hc
        rw [ev_cmp (ev_or6_wv hau hbu) (ev_cw _ 0)] at hw; cases hw
        simp only [BitVec.or_zero, wordCmpHOL, beq_iff_eq] at hw0
        split at hw0
        · rename_i heq
          change _ = (0 : BitVec 64) at heq
          simp only [or_eq_zero_iff] at heq
          exact absurd heq.2.2.2.1 hd1
        · exact absurd rfl hw0
      · rcases h with ⟨_, hau, hbu⟩ | ⟨hne, _⟩
        · exact ⟨rfl, hau, hbu⟩
        · exact absurd rfl hne
    refine hoare_dec_mg (fun _ _ _ h => h) fun u _ ⟨_, hau, hbu⟩ vu hvu _ => ?_
    obtain ⟨W, x2, hW, hx2, rfl⟩ := Spec.Inv.ev_add2_inv hvu
    rw [ev_cw] at hx2; cases hx2
    have hWu : u.globals.lookup (nm "u256_ws") = some (.val (.word W)) := by
      simp only [ev, evalHOLExact] at hW; exact hW
    refine hoare_seq (R := fun r' w => r' = none ∧ w.globals = u.globals ∧
        w.locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) ∧
        w.locals.lookup (nm "b") = some (wv [d0, d1, 0, 0]) ∧
        ∀ k, k < 8 → rd w.memory (W + BitVec.ofNat 64 (424 + 8 * k)) = digit [a0, a1, a2, a3] k) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_call_void u2d_full fun w _ hw avs havs callee rv st1 hsp => ?_
      subst hw
      have hu1 : (setVarHOLFinite (nm "u") (.val (.word (W + BitVec.ofNat 64 424))) u).locals.lookup (nm "u") = some (.val (.word (W + BitVec.ofNat 64 424))) := lk_set_self _ _ _
      have ha1 : (setVarHOLFinite (nm "u") (.val (.word (W + BitVec.ofNat 64 424))) u).locals.lookup (nm "a") = some (wv [a0, a1, a2, a3]) := by
        rw [lk_set_ne _ _ (by decide)]; exact hau
      have hb1 : (setVarHOLFinite (nm "u") (.val (.word (W + BitVec.ofNat 64 424))) u).locals.lookup (nm "b") = some (wv [d0, d1, 0, 0]) := by
        rw [lk_set_ne _ _ (by decide)]; exact hbu
      rw [evs_cons (ev_lv_v hu1) (evs_cons (ev_lv_v ha1) evs_nil)] at havs; cases havs
      obtain ⟨hgst, hdiga, _⟩ := hsp rv rfl (W + BitVec.ofNat 64 424) [a0, a1, a2, a3] rfl rfl
      exact ⟨rfl, hgst, hu1, hb1, fun k hk => by rw [← add_off_eq]; exact hdiga k hk⟩
    refine hoare_decCall_mg dd_big_spec (fun _ _ _ h => h) fun w _ ⟨_, hgw, huw, hbw, hUw⟩ avs havs callee vr st1 hsp1 hsh1 => ?_
    rw [evs_cons (ev_lv_v huw) (evs_cons (ev_cw _ 8) (evs_cons (ev_lv_v hbw) evs_nil))] at havs; cases havs
    obtain ⟨hg1, hq32, hdsum⟩ := hsp1 vr rfl W d0 d1 a0 a1 a2 a3 K rfl (by simp only [callEntryStateHOLFinite]; rw [hgw]; exact hWu) hd1 hK8 haLt hUw
    obtain ⟨rs, hrs4, rfl⟩ := eq_wv_of_shapeEq' hsh1
    rcases rs with _ | ⟨r0, _ | ⟨r1, _ | ⟨r2, _ | ⟨r3, _ | _⟩⟩⟩⟩ <;> simp at hrs4
    refine hoare_decCall_mg (funSpec_digits_to_u256 guestCtx_code) (fun _ _ _ h => h) fun w1 _ hw1 avs havs callee vq st2 hsp2 _ => ?_
    subst hw1
    have hgw1 : ev (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st1 with locals := w.locals }) (.var .global (nm "u256_ws")) =
        some (.val (.word W)) := by simp only [ev, evalHOLExact, setVarHOLFinite, callEntryStateHOLFinite, hg1, hgw]; exact hWu
    rw [evs_cons (ev_add2 hgw1 (ev_cw _ 216)) evs_nil] at havs; cases havs
    obtain ⟨_, _, hretq⟩ := hsp2 (W + BitVec.ofNat 64 216) rfl (by simp [Good])
    simp only [callEntryStateHOLFinite, setVarHOLFinite, PanSemResultExact.returned.injEq] at hretq; subst hretq
    refine hoare_return fun w2 _ hw2 rv hrv => fun v' hv' => ?_
    subst hw2
    have hq_lk : (setVarHOLFinite (nm "q") (wv [limbOf st1.memory (W + BitVec.ofNat 64 216) 0,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 1, limbOf st1.memory (W + BitVec.ofNat 64 216) 2,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 3])
        { st2 with locals := (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st1 with locals := w.locals }).locals }).locals.lookup (nm "q") =
        some (wv [limbOf st1.memory (W + BitVec.ofNat 64 216) 0,
          limbOf st1.memory (W + BitVec.ofNat 64 216) 1, limbOf st1.memory (W + BitVec.ofNat 64 216) 2,
          limbOf st1.memory (W + BitVec.ofNat 64 216) 3]) := lk_set_self _ _ _
    have hr_lk : (setVarHOLFinite (nm "q") (wv [limbOf st1.memory (W + BitVec.ofNat 64 216) 0,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 1, limbOf st1.memory (W + BitVec.ofNat 64 216) 2,
        limbOf st1.memory (W + BitVec.ofNat 64 216) 3])
        { st2 with locals := (setVarHOLFinite (nm "r") (wv [r0, r1, r2, r3]) { st1 with locals := w.locals }).locals }).locals.lookup (nm "r") =
        some (wv [r0, r1, r2, r3]) := by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    rw [ev_rstruct (evs_cons (ev_wv_word hq_lk (i := 0) (by simp)) (evs_cons (ev_wv_word hq_lk (i := 1) (by simp))
      (evs_cons (ev_wv_word hq_lk (i := 2) (by simp)) (evs_cons (ev_wv_word hq_lk (i := 3) (by simp))
      (evs_cons (ev_wv_word hr_lk (i := 0) (by simp)) (evs_cons (ev_wv_word hr_lk (i := 1) (by simp))
      (evs_cons (ev_wv_word hr_lk (i := 2) (by simp)) (evs_cons (ev_wv_word hr_lk (i := 3) (by simp)) evs_nil))))))))] at hrv
    cases hrv
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
    refine ⟨_, _, _, _, r0, r1, r2, r3, rfl, ?_⟩
    dsimp only [List.getElem_cons_zero, List.getElem_cons_succ]
    rw [wn_limbOf_eq_dsum (fun j hj => by rw [add_off_eq]; exact hq32 j hj)]
    exact hdsum
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

/-- `u256_div(a, [d, 0, 0, 0])` with `0 < d < 2^32`: exact quotient `wn q = wn a / d`. -/
theorem funSpec_u256_div_small :
    FunSpec σ guestCtx (nm "u256_div") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ a0 a1 a2 a3 d : BitVec 64,
        vs = [wv [a0, a1, a2, a3], wv [d, 0, 0, 0]] →
        0 < d.toNat → d.toNat < 2 ^ 32 →
        ∃ q0 q1 q2 q3 : BitVec 64, v = wv [q0, q1, q2, q3] ∧
          wn [q0, q1, q2, q3] = wn [a0, a1, a2, a3] / d.toNat) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv a0 a1 a2 a3 d hvs hdpos hd32
  subst hvs; subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, heqv, _, _, ha0, hb0⟩ := lookupCode_two code_u256_div (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl⟩ := heqv
  have hBody : udivBody = .decCall (nm "qr") (shK 8) (nm "u256_divmod") [lv (nm "a"), lv (nm "b")]
      (.return (.rstruct [.rfield 0 (lv (nm "qr")), .rfield 1 (lv (nm "qr")), .rfield 2 (lv (nm "qr")), .rfield 3 (lv (nm "qr"))])) := by
    unfold udivBody
    conv => lhs; cbv
    conv => rhs; cbv
  have hfin : Hoare σ guestCtx (fun u => u = s0) udivBody (fun r' _ => ∀ v', r' = some (.returned v') →
      ∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3] ∧
        wn [q0, q1, q2, q3] = wn [a0, a1, a2, a3] / d.toNat) := by
    rw [hBody]
    refine hoare_decCall_mg funSpec_u256_divmod_small (fun _ _ _ h => h) fun u _ hu avs havs callee vqr st hsp _ => ?_
    subst u
    rw [evs_cons (ev_lv_v (by rw [hloc]; exact ha0)) (evs_cons (ev_lv_v (by rw [hloc]; exact hb0)) evs_nil)] at havs; cases havs
    obtain ⟨q0, q1, q2, q3, r0, r1, r2, r3, rfl, heq⟩ := hsp vqr rfl a0 a1 a2 a3 d rfl hdpos hd32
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

/-- `u256_div(a, [d0, d1, 0, 0])` with `d1 ≠ 0` and `wn a < 2^(32*K)` (`K ≤ 8`). -/
theorem funSpec_u256_div_big :
    FunSpec σ guestCtx (nm "u256_div") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ (a0 a1 a2 a3 d0 d1 : BitVec 64) (K : Nat),
        vs = [wv [a0, a1, a2, a3], wv [d0, d1, 0, 0]] →
        d1 ≠ 0 → K ≤ 8 → wn [a0, a1, a2, a3] < 2 ^ (32 * K) →
        ∃ q0 q1 q2 q3 : BitVec 64, v = wv [q0, q1, q2, q3] ∧
          wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv a0 a1 a2 a3 d0 d1 K hvs hd1 hK8 haLt
  subst hvs; subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, heqv, _, _, ha0, hb0⟩ := lookupCode_two code_u256_div (by decide) hl
  simp only [List.cons.injEq, and_true] at heqv; obtain ⟨rfl, rfl⟩ := heqv
  have hBody : udivBody = .decCall (nm "qr") (shK 8) (nm "u256_divmod") [lv (nm "a"), lv (nm "b")]
      (.return (.rstruct [.rfield 0 (lv (nm "qr")), .rfield 1 (lv (nm "qr")), .rfield 2 (lv (nm "qr")), .rfield 3 (lv (nm "qr"))])) := by
    unfold udivBody
    conv => lhs; cbv
    conv => rhs; cbv
  have hfin : Hoare σ guestCtx (fun u => u = s0) udivBody (fun r' _ => ∀ v', r' = some (.returned v') →
      ∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3] ∧
        wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2)))) := by
    rw [hBody]
    refine hoare_decCall_mg funSpec_u256_divmod_big (fun _ _ _ h => h) fun u _ hu avs havs callee vqr st hsp _ => ?_
    subst u
    rw [evs_cons (ev_lv_v (by rw [hloc]; exact ha0)) (evs_cons (ev_lv_v (by rw [hloc]; exact hb0)) evs_nil)] at havs; cases havs
    obtain ⟨q0, q1, q2, q3, r0, r1, r2, r3, rfl, hlt⟩ := hsp vqr rfl a0 a1 a2 a3 d0 d1 K rfl hd1 hK8 haLt
    refine hoare_return fun w _ hw rv hrv => fun v' hv' => ?_
    subst hw
    have hqr : (setVarHOLFinite (nm "qr") (wv [q0, q1, q2, q3, r0, r1, r2, r3]) { st with locals := s0.locals }).locals.lookup (nm "qr") =
        some (wv [q0, q1, q2, q3, r0, r1, r2, r3]) := lk_set_self _ _ _
    rw [ev_rstruct (evs_cons (ev_wv_word hqr (i := 0) (by simp)) (evs_cons (ev_wv_word hqr (i := 1) (by simp))
      (evs_cons (ev_wv_word hqr (i := 2) (by simp)) (evs_cons (ev_wv_word hqr (i := 3) (by simp)) evs_nil))))] at hrv
    cases hrv
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'; subst hv'
    exact ⟨q0, q1, q2, q3, rfl, hlt⟩
  exact hfin s0 hs0 rfl (by rw [hr]; trivial) v hr

end InitECandidate.Solver.Divm.BlobArith2
