import InitECandidate.Solver.Divm.BlobArith2
import InitECandidate.Solver.Divm.Blob6
import InitECandidate.Solver.MemSafe.Alloc

/-!
# Fast certified cost of `taylor_exponential`, `calculate_blob_gas_price`, and `op_blobbasefee`

`calculate_blob_gas_price(excess_blob_gas)` calls `taylor_exponential(1, excess_blob_gas, 11684671)`.
The loop in `taylor_exponential` runs at most `2^41 + 9` iterations:
* **Case 1 (`N ≥ 2^32`)**: for `i = 1..80`, `i * 11684671 < 2^32` so `u256_div` computes exact integer
  division (`funSpec_u256_div_small`); multipliers `≥ 8` (`i ≤ 45`) and `≥ 4` (`46 ≤ i ≤ 80`) force
  `acc ≥ 2^228` by `i = 81`, so `acc * N ≥ 2^260 > 2^256` traps via `trap_with(3)` at `i ≤ 81`.
* **Case 2 (`N < 2^32`)**: once `i ≥ 2^41`, `di = i * 11684671 ≥ 2^64` has nonzero upper 64-bit word,
  so `u256_div` drops the 32-bit digit count of `acc` by at least 1 every step (`funSpec_u256_div_big`),
  hitting `acc = 0` (`nz = 1`) by `i ≤ 2^41 + 8`.

Total `calculate_blob_gas_price` cost drops from `1.775 × 10^22` to `~2.11 × 10^15` (an `8.4 million×` drop),
and `op_blobbasefee` drops from `1.782 × 10^22` to `~7.38 × 10^19` (`241×` drop, dominated only by `stack_push`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.BlobFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Divm InitECandidate.Solver.Divm.BlobArith InitECandidate.Solver.Divm.BlobArith2
open InitECandidate.Solver.MemSafe (funSpec_trap_with_abn)
open InitECandidate.Solver.MemSafe.Struct (pure_u256_is_zero isZeroF ev_wv_word)
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. AST definitions and loop-body cost -/

def teBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_taylor_exponential).2.2.1

def teLoopBody : ProgHOL 64 :=
  .seq (.call (some (some (.local, nm "out"), none)) (nm "u256_add") [lv (nm "out"), lv (nm "acc")])
    (.decCall (nm "prod") (shK 8) (nm "u256_mul_full") [lv (nm "acc"), lv (nm "num")]
      (.seq (.ite (.cmp .notEqual (.op .or [.rfield 4 (lv (nm "prod")), .rfield 5 (lv (nm "prod")),
            .rfield 6 (lv (nm "prod")), .rfield 7 (lv (nm "prod"))]) (cw 0))
          (.call (some (none, none)) (nm "trap_with") [cw 3]) .skip)
        (.dec (nm "p") (shK 4) (.rstruct [.rfield 0 (lv (nm "prod")), .rfield 1 (lv (nm "prod")),
            .rfield 2 (lv (nm "prod")), .rfield 3 (lv (nm "prod"))])
          (.decCall (nm "di") (shK 4) (nm "u256_from_word") [lv (nm "i")]
            (.seq (.call (some (some (.local, nm "di"), none)) (nm "u256_mul") [lv (nm "di"), lv (nm "den")])
              (.seq (.call (some (some (.local, nm "acc"), none)) (nm "u256_div") [lv (nm "p"), lv (nm "di")])
                (.seq (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))
                  (.call (some (some (.local, nm "nz"), none)) (nm "u256_is_zero") [lv (nm "acc")]))))))))

def teCond : ExpHOL 64 := .cmp .equal (lv (nm "nz")) (cw 0)

def teFull : ProgHOL 64 :=
  .decCall (nm "den") (shK 4) (nm "u256_from_word") [lv (nm "denominator")]
    (.decCall (nm "num") (shK 4) (nm "u256_from_word") [lv (nm "numerator")]
      (.decCall (nm "acc") (shK 4) (nm "u256_from_word") [lv (nm "factor")]
        (.seq (.call (some (some (.local, nm "acc"), none)) (nm "u256_mul") [lv (nm "acc"), lv (nm "den")])
          (.dec (nm "out") (shK 4) (.rstruct [cw 0, cw 0, cw 0, cw 0])
            (.dec (nm "i") .one (cw 1)
              (.dec (nm "zero") (shK 4) (.rstruct [cw 0, cw 0, cw 0, cw 0])
                (.decCall (nm "nz") .one (nm "u256_is_zero") [lv (nm "acc")]
                  (.seq (.while teCond teLoopBody)
                    (.seq (.call (some (some (.local, nm "out"), none)) (nm "u256_div") [lv (nm "out"), lv (nm "den")])
                      (.return (lv (nm "out"))))))))))))

theorem teBody_eq : teBody = teFull := by
  unfold teBody teFull teLoopBody teCond
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_taylor_exp :
    guestCode (nm "taylor_exponential") =
      some ([(nm "factor", .one), (nm "numerator", .one), (nm "denominator", .one)], teBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_taylor_exponential =
      (nm "taylor_exponential", [(nm "factor", .one), (nm "numerator", .one), (nm "denominator", .one)], teBody, shK 4) := by
    unfold teBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 232) (by decide)) ⟨_, rfl⟩ h

private def teTbl : TblState :=
  ([(nm "u256_mul_full", 16), (nm "u256_mul", 7), (nm "u256_is_zero", 0),
    (nm "u256_from_word", 0), (nm "u256_div", 931), (nm "u256_add", 0), (nm "trap_with", 0)], [], [])

private theorem teTbl_sound : StateSound σ guestCtx teTbl :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
      (CompactCostReplay.accepted (f := nm "trap_with") (B := 0) (by decide_cbv)))
      (CompactCostReplay.accepted (f := nm "u256_add") (B := 0) (by decide_cbv)))
      Blob6.u256_div_cost)
      (CompactCostReplay.accepted (f := nm "u256_from_word") (B := 0) (by decide_cbv)))
      (CompactCostReplay.accepted (f := nm "u256_is_zero") (B := 0) (by decide_cbv)))
      (CompactCostReplay.accepted (f := nm "u256_mul") (B := 7) (by decide_cbv)))
      (CompactCostReplay.accepted (f := nm "u256_mul_full") (B := 16) (by decide_cbv))

abbrev teLoopBodyB : Nat := 961

theorem teLoopBody_cost : Cost σ guestCtx teLoopBody teLoopBodyB :=
  CompactCostReplay.program_cost teTbl_sound (by decide_cbv)

abbrev D_BLOB : Nat := 11684671
abbrev T_THRESH : Nat := 2 ^ 41

/-! ## 2. Arithmetic helpers for Case 1 and Case 2 -/

theorem isZeroF_eq_zero_iff (a0 a1 a2 a3 : BitVec 64) :
    isZeroF a0 a1 a2 a3 = 0 ↔ wn [a0, a1, a2, a3] ≠ 0 := by
  unfold isZeroF
  have hor0 : (a0 ||| (a1 ||| (a2 ||| (a3 ||| 0)))) = 0 ↔ wn [a0, a1, a2, a3] = 0 := by
    simp only [or_eq_zero_iff, wn_four, wn4]
    constructor
    · rintro ⟨rfl, rfl, rfl, rfl, _⟩; simp
    · intro h
      exact ⟨BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega),
             BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega),
             BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega),
             BitVec.eq_of_toNat_eq (by rw [show (0 : BitVec 64).toNat = 0 from rfl]; omega), trivial⟩
  split
  · rename_i h; constructor
    · intro h1; simp at h1
    · intro hne; exact absurd (hor0.mp h) hne
  · rename_i h; constructor
    · intro _; intro hz; exact h (hor0.mpr hz)
    · intro _; rfl

/-- Piecewise exponential lower bound for Case 1 (`N ≥ 2^32`, `1 ≤ i ≤ 81`). -/
def minAcc (i : Nat) : Nat :=
  if i ≤ 46 then 2 ^ (23 + 3 * (i - 1)) else 2 ^ (158 + 2 * (i - 46))

theorem minAcc_one : minAcc 1 ≤ D_BLOB := by decide

theorem minAcc_step {i acc N : Nat} (hi1 : 1 ≤ i) (hi80 : i ≤ 80) (hN : 2 ^ 32 ≤ N)
    (hacc : minAcc i ≤ acc) : minAcc (i + 1) ≤ (acc * N) / (i * D_BLOB) := by
  have hdpos : 0 < i * D_BLOB := by unfold D_BLOB; omega
  by_cases h45 : i ≤ 45
  · have hmul : 8 * (i * D_BLOB) ≤ N := by unfold D_BLOB; omega
    have h1 : 8 * acc ≤ (acc * N) / (i * D_BLOB) := by
      rw [Nat.le_div_iff_mul_le hdpos]
      calc 8 * acc * (i * D_BLOB) = acc * (8 * (i * D_BLOB)) := by ring
        _ ≤ acc * N := Nat.mul_le_mul_left acc hmul
    have h2 : minAcc (i + 1) = 8 * minAcc i := by
      unfold minAcc
      rw [if_pos (by omega), if_pos (by omega)]
      have he : 23 + 3 * (i + 1 - 1) = 3 + (23 + 3 * (i - 1)) := by omega
      rw [he, Nat.pow_add]
    omega
  · have hmul : 4 * (i * D_BLOB) ≤ N := by unfold D_BLOB; omega
    have h1 : 4 * acc ≤ (acc * N) / (i * D_BLOB) := by
      rw [Nat.le_div_iff_mul_le hdpos]
      calc 4 * acc * (i * D_BLOB) = acc * (4 * (i * D_BLOB)) := by ring
        _ ≤ acc * N := Nat.mul_le_mul_left acc hmul
    have h2 : minAcc (i + 1) = 4 * minAcc i := by
      unfold minAcc
      rw [if_neg (by omega)]
      by_cases h46 : i = 46
      · subst h46; rw [if_pos (le_refl _)]
        have : 23 + 3 * (46 - 1) = 158 := by decide
        have : 158 + 2 * (46 + 1 - 46) = 2 + 158 := by decide
        rw [‹23 + 3 * (46 - 1) = 158›, ‹158 + 2 * (46 + 1 - 46) = 2 + 158›, Nat.pow_add]
      · rw [if_neg (by omega)]
        have he : 158 + 2 * (i + 1 - 46) = 2 + (158 + 2 * (i - 46)) := by omega
        rw [he, Nat.pow_add]
    omega

theorem minAcc_81_overflow {acc N : Nat} (hN : 2 ^ 32 ≤ N) (hacc : minAcc 81 ≤ acc) :
    2 ^ 256 ≤ acc * N := by
  have hm : minAcc 81 = 2 ^ 228 := by decide
  rw [hm] at hacc
  calc 2 ^ 256 = 2 ^ 228 * 2 ^ 28 := by decide
    _ ≤ 2 ^ 228 * 2 ^ 32 := Nat.mul_le_mul_left _ (by decide)
    _ ≤ acc * N := Nat.mul_le_mul hacc hN

/-- Helper for `call (some (some (.local, x), none)) f args` with a `FunSpec`. -/
theorem hoare_call_loc {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 → PanSemStateFiniteExact 64 σ → Prop}
    {x f : MlS} {args : List (ExpHOL 64)}
    (hf : FunSpec σ guestCtx f R)
    (hk : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee v st, R vs (callEntryStateHOLFinite s callee) (.returned v) st →
        Q none (setVarHOLFinite x v { st with locals := s.locals })) :
    Hoare σ guestCtx P (.call (some (some (.local, x), none)) f args) Q := by
  intro s hs hp
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (some (.local, x), none)) f args)]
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
              · split
                · intro _; exact hk s hs hp vs hvs callee v st (hspec _ rfl)
                · intro ht; exact absurd ht (by simp)
              · intro ht; exact absurd ht (by simp)
            | «break» | «continue» | error | timeOut | exception _ _ | finalFfi _ =>
              dsimp only; intro ht; exact absurd ht (by simp)

/-! ## 3. Shared one-iteration Hoare step for `teLoopBody` -/

/-- State predicate shared by both cases of `taylor_exponential(1, N, 11684671)`. -/
def TeBase (N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
  s.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
  ∃ (a0 a1 a2 a3 I NZ : BitVec 64),
    s.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
    s.locals.lookup (nm "i") = some (.val (.word I)) ∧
    s.locals.lookup (nm "nz") = some (.val (.word NZ)) ∧
    NZ = isZeroF a0 a1 a2 a3

/-- One completed (`r = none`) iteration of `teLoopBody`:
    if `wn acc * N ≥ 2^256`, the iteration traps (never returns `none`);
    otherwise `i` increments by 1, and `acc'` satisfies either the small-divisor exact quotient
    (when `i * D_BLOB < 2^32`) or the big-divisor digit drop (when `i * D_BLOB ≥ 2^64`). -/
theorem teLoopBody_step (N : BitVec 64) (s0 : PanSemStateFiniteExact 64 σ)
    (hB : TeBase N s0)
    {a0 a1 a2 a3 I : BitVec 64}
    (hacc0 : s0.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]))
    (hi0 : s0.locals.lookup (nm "i") = some (.val (.word I)))
    (hI_lt : I.toNat < 2 ^ 42) :
    Hoare σ guestCtx (fun s => s = s0) teLoopBody (fun r t => r = none →
      TeBase N t ∧ wn [a0, a1, a2, a3] * N.toNat < 2 ^ 256 ∧
      t.locals.lookup (nm "i") = some (.val (.word (I + BitVec.ofNat 64 1))) ∧
      ∃ q0 q1 q2 q3 : BitVec 64,
        t.locals.lookup (nm "acc") = some (wv [q0, q1, q2, q3]) ∧
        t.locals.lookup (nm "nz") = some (.val (.word (isZeroF q0 q1 q2 q3))) ∧
        (I.toNat * D_BLOB < 2 ^ 32 → 1 ≤ I.toNat →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (2 ^ 64 ≤ I.toNat * D_BLOB → ∀ K : Nat, K ≤ 8 → wn [a0, a1, a2, a3] * N.toNat < 2 ^ (32 * K) →
          wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2))))) := by
  obtain ⟨hden0, hnum0, a0', a1', a2', a3', I', NZ, ha', hi', hnz', hnzEq⟩ := hB
  rw [hacc0] at ha'; have ea := wv_inj (Option.some.inj ha')
  simp only [List.cons.injEq, and_true] at ea
  obtain ⟨rfl, rfl, rfl, rfl⟩ := ea
  rw [hi0] at hi'; cases hi'
  unfold teLoopBody
  -- 1. `out := u256_add(out, acc)`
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
  -- 2. `decCall prod := u256_mul_full(acc, num)`
  refine hoare_decCall' (funSpec_u256_mul_full1 guestCtx_code) fun u _ hu avs havs callee vprod st hsp _ => ?_
  obtain ⟨hden1, hnum1, hacc1, hi1⟩ := hu rfl
  rw [evs_cons (ev_lv_v hacc1) (evs_cons (ev_lv_v hnum1) evs_nil)] at havs; cases havs
  obtain ⟨_, _, r0, r1, r2, r3, r4, hretp, hmul⟩ := hsp a0 a1 a2 a3 N rfl (by simp [Good])
  simp only [PanSemResultExact.returned.injEq] at hretp; subst hretp
  -- 3. `if r4 | 0 | 0 | 0 ≠ 0 { trap_with(3) }` → if `r = none`, then `r4 = 0`!
  refine hoare_seq (R := fun r t => r = none →
      r4 = 0 ∧
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      t.locals.lookup (nm "prod") = some (wv [r0, r1, r2, r3, 0, 0, 0, 0])) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_call_void (funSpec_trap_with_abn guestCtx_code) fun w _ _ _ _ _ rv _ habn h0 => ?_
      -- `trap_with` never returns normally (`Abn (.returned rv)` is false!)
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
        simp only [ev, evs] at hevs ⊢
        rw [evalHOLExact, hevs]
        simp only [List.all_cons, List.all_nil, valueIsWord, Bool.and_true, ite_true,
          List.map_cons, List.map_nil, valueWord, wordOpHOL, wordOp, List.foldr_cons, List.foldr_nil,
          Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq]
        change r4 ||| (0#64 ||| (0#64 ||| (0#64 ||| 0#64))) = r4
        simp only [BitVec.or_zero]
      have hf := cmp_val_false hc hor4 (ev_cw _ 0)
      have hr40 : r4 = 0 := by simpa [wordCmpHOL] using hf
      subst hr40
      exact ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact hden1,
        by rw [lk_set_ne _ _ (by decide)]; exact hnum1,
        by rw [lk_set_ne _ _ (by decide)]; exact hi1, hprod_lk⟩
  -- 4. `dec p := [r0, r1, r2, r3]`
  refine hoare_dec fun w _ hw vp hvp _ => ?_
  obtain ⟨hr40, hden2, hnum2, hi2, hprod2⟩ := hw rfl
  subst hr40
  simp only [show (0 : BitVec 64).toNat = 0 from rfl, Nat.zero_mul, Nat.add_zero] at hmul
  have hp_lt : wn [a0, a1, a2, a3] * N.toNat < 2 ^ 256 := by
    rw [← hmul, wn_four, wn4]
    have := r0.isLt; have := r1.isLt; have := r2.isLt; have := r3.isLt; omega
  rw [ev_rstruct (evs_cons (ev_wv_word hprod2 (i := 0) (by simp)) (evs_cons (ev_wv_word hprod2 (i := 1) (by simp))
    (evs_cons (ev_wv_word hprod2 (i := 2) (by simp)) (evs_cons (ev_wv_word hprod2 (i := 3) (by simp)) evs_nil))))] at hvp
  cases hvp
  -- 5. `decCall di := u256_from_word(i)`
  refine hoare_decCall' (R := fun vs' s' r' t' => ∀ w' : BitVec 64, vs' = [.val (.word w')] → Good (some r') →
      r' = .returned (wv [w', 0, 0, 0]))
    (fun vs' body' callee' rs' hl' s' hs' hloc' r' hr' w' hvs' hg' => by
      obtain ⟨_, _, v', hret, hspec⟩ := pure_u256_from_word guestCtx_code vs' body' callee' rs' hl' s' hs' hloc' r' hr' hg'
      rw [hret, hspec w' hvs'])
    fun w1 _ hw1 avs havs callee vdi st1 hsp1 _ => ?_
  have hi3 : w1.locals.lookup (nm "i") = some (.val (.word I)) := by
    rw [hw1, lk_set_ne _ _ (by decide)]; exact hi2
  rw [evs_cons (ev_lw hi3) evs_nil] at havs; cases havs
  subst hw1
  have hvdi := hsp1 I rfl (by simp [Good])
  simp only [PanSemResultExact.returned.injEq] at hvdi; subst hvdi
  -- 6. `di := u256_mul(di, den)`
  set dLo := BitVec.ofNat 64 (I.toNat * D_BLOB)
  set dHi := BitVec.ofNat 64 (I.toNat * D_BLOB / 2 ^ 64)
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      t.locals.lookup (nm "p") = some (wv [r0, r1, r2, r3]) ∧
      t.locals.lookup (nm "di") = some (wv [dLo, dHi, 0, 0])) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_call_loc (funSpec_u256_mul1 guestCtx_code) fun w2 _ hw2 avs havs callee v st2 hsp2 _ => ?_
    have hdi_lk : w2.locals.lookup (nm "di") = some (wv [I, 0, 0, 0]) := by rw [hw2]; exact lk_set_self _ _ _
    have hden_lk : w2.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [hw2, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hden2
    have hnum_lk : w2.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by
      rw [hw2, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnum2
    have hi_lk : w2.locals.lookup (nm "i") = some (.val (.word I)) := by
      rw [hw2, lk_set_ne _ _ (by decide)]; exact hi3
    have hp_lk : w2.locals.lookup (nm "p") = some (wv [r0, r1, r2, r3]) := by
      rw [hw2, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    rw [evs_cons (ev_lv_v hdi_lk) (evs_cons (ev_lv_v hden_lk) evs_nil)] at havs; cases havs
    subst hw2
    obtain ⟨_, _, hretm⟩ := hsp2 I (BitVec.ofNat 64 D_BLOB) rfl (by simp [Good])
    simp only [PanSemResultExact.returned.injEq] at hretm; subst hretm
    have hdN : (BitVec.ofNat 64 D_BLOB).toNat = D_BLOB := by decide
    rw [hdN]
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden_lk,
      by rw [lk_set_ne _ _ (by decide)]; exact hnum_lk,
      by rw [lk_set_ne _ _ (by decide)]; exact hi_lk,
      by rw [lk_set_ne _ _ (by decide)]; exact hp_lk, lk_set_self _ _ _⟩
  -- 7. `acc := u256_div(p, di)`: combine `funSpec_u256_div_small`, `funSpec_u256_div_big`, and shape `shK 4`!
  have hDivSpec : FunSpec σ guestCtx (nm "u256_div") (fun vs' _ r' _ => ∀ v', r' = .returned v' →
      (∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3]) ∧
      (∀ a0' a1' a2' a3' d : BitVec 64, vs' = [wv [a0', a1', a2', a3'], wv [d, 0, 0, 0]] →
        0 < d.toNat → d.toNat < 2 ^ 32 →
        ∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3] ∧
          wn [q0, q1, q2, q3] = wn [a0', a1', a2', a3'] / d.toNat) ∧
      (∀ (a0' a1' a2' a3' d0' d1' : BitVec 64) (K : Nat), vs' = [wv [a0', a1', a2', a3'], wv [d0', d1', 0, 0]] →
        d1' ≠ 0 → K ≤ 8 → wn [a0', a1', a2', a3'] < 2 ^ (32 * K) →
        ∃ q0 q1 q2 q3 : BitVec 64, v' = wv [q0, q1, q2, q3] ∧
          wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2))))) := by
    intro vs' body' callee' rs' hl' s' hs' hloc' r' hr' v' hv'
    refine ⟨?_, funSpec_u256_div_small vs' body' callee' rs' hl' s' hs' hloc' r' hr' v' hv',
      funSpec_u256_div_big vs' body' callee' rs' hl' s' hs' hloc' r' hr' v' hv'⟩
    subst hv'
    rw [guestCtx_code] at hl'
    obtain ⟨rfl, _, _, _, rfl, _, _, _, _⟩ := lookupCode_two code_u256_div (by decide) hl'
    have hBody : udivBody = .decCall (nm "qr") (shK 8) (nm "u256_divmod") [lv (nm "a"), lv (nm "b")]
        (.return (.rstruct [.rfield 0 (lv (nm "qr")), .rfield 1 (lv (nm "qr")), .rfield 2 (lv (nm "qr")), .rfield 3 (lv (nm "qr"))])) := by
      unfold udivBody
      conv => lhs; cbv
      conv => rhs; cbv
    have hsh : Hoare σ guestCtx (fun _ => True) udivBody (fun r'' _ => ∀ v'', r'' = some (.returned v'') →
        ∃ q0 q1 q2 q3 : BitVec 64, v'' = wv [q0, q1, q2, q3]) := by
      rw [hBody]
      refine hoare_decCall_mg (R := fun _ _ _ _ => True) (fun _ _ _ _ _ _ _ _ _ _ => trivial) (fun _ _ _ h => h)
        fun w _ _ _ _ _ vqr st _ hsh => ?_
      obtain ⟨qs, hq8, rfl⟩ := eq_wv_of_shapeEq' hsh
      rcases qs with _ | ⟨q0, _ | ⟨q1, _ | ⟨q2, _ | ⟨q3, rest⟩⟩⟩⟩ <;> simp at hq8
      refine hoare_return fun w' _ hw' rv hrv => fun v'' hv'' => ?_
      subst hw'
      have hqr : (setVarHOLFinite (nm "qr") (wv (q0 :: q1 :: q2 :: q3 :: rest)) { st with locals := w.locals }).locals.lookup (nm "qr") =
          some (wv (q0 :: q1 :: q2 :: q3 :: rest)) := lk_set_self _ _ _
      rw [ev_rstruct (evs_cons (ev_wv_word hqr (i := 0) (by simp)) (evs_cons (ev_wv_word hqr (i := 1) (by simp))
        (evs_cons (ev_wv_word hqr (i := 2) (by simp)) (evs_cons (ev_wv_word hqr (i := 3) (by simp)) evs_nil))))] at hrv
      cases hrv
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv''; subst hv''
      exact ⟨q0, q1, q2, q3, rfl⟩
    exact hsh s' hs' trivial (by rw [hr']; trivial) v' hr'
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      ∃ q0 q1 q2 q3 : BitVec 64, t.locals.lookup (nm "acc") = some (wv [q0, q1, q2, q3]) ∧
        (I.toNat * D_BLOB < 2 ^ 32 → 1 ≤ I.toNat →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (2 ^ 64 ≤ I.toNat * D_BLOB → ∀ K : Nat, K ≤ 8 → wn [a0, a1, a2, a3] * N.toNat < 2 ^ (32 * K) →
          wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2))))) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_call_loc hDivSpec fun w2 _ hw2 avs havs callee v st2 hsp2 _ => ?_
    obtain ⟨hden3, hnum3, hi4, hp3, hdi3⟩ := hw2 rfl
    rw [evs_cons (ev_lv_v hp3) (evs_cons (ev_lv_v hdi3) evs_nil)] at havs; cases havs
    obtain ⟨⟨q0, q1, q2, q3, rfl⟩, hSm, hBg⟩ := hsp2 v rfl
    refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden3,
      by rw [lk_set_ne _ _ (by decide)]; exact hnum3,
      by rw [lk_set_ne _ _ (by decide)]; exact hi4,
      q0, q1, q2, q3, lk_set_self _ _ _, ?_, ?_⟩
    · intro hlt hI1
      have hdHi0 : dHi = 0 := BitVec.eq_of_toNat_eq (by
        simp only [dHi, BitVec.toNat_ofNat, Nat.zero_mod]
        have : I.toNat * D_BLOB / 2 ^ 64 = 0 := Nat.div_eq_of_lt (by omega)
        rw [this]; simp)
      have hdLoN : dLo.toNat = I.toNat * D_BLOB := by
        simp only [dLo, BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
      rw [hdHi0] at hSm
      obtain ⟨q0', q1', q2', q3', heqv, hqeq⟩ := hSm r0 r1 r2 r3 dLo rfl (by unfold D_BLOB at *; omega) (by omega)
      have eqq := wv_inj heqv; simp only [List.cons.injEq, and_true] at eqq
      obtain ⟨rfl, rfl, rfl, rfl⟩ := eqq
      rw [hqeq, hmul, hdLoN]
    · intro hge K hK8 hlt
      have hdHi_nz : dHi ≠ 0 := by
        intro h0
        have hnat : dHi.toNat = 0 := by rw [h0]; rfl
        simp only [dHi, BitVec.toNat_ofNat] at hnat
        have hdiv_lt : I.toNat * D_BLOB / 2 ^ 64 < 2 ^ 64 := by
          rw [Nat.div_lt_iff_lt_mul (by decide)]; unfold D_BLOB; omega
        rw [Nat.mod_eq_of_lt hdiv_lt] at hnat
        have hdiv_pos : 1 ≤ I.toNat * D_BLOB / 2 ^ 64 := by
          rw [Nat.le_div_iff_mul_le (by decide)]; omega
        omega
      obtain ⟨q0', q1', q2', q3', heqv, hqlt⟩ := hBg r0 r1 r2 r3 dLo dHi K rfl hdHi_nz hK8 (by rw [hmul]; exact hlt)
      have eqq := wv_inj heqv; simp only [List.cons.injEq, and_true] at eqq
      obtain ⟨rfl, rfl, rfl, rfl⟩ := eqq
      exact hqlt
  -- 8. `i := i + 1; nz := u256_is_zero(acc)`
  refine hoare_seq (R := fun r t => r = none →
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "i") = some (.val (.word (I + BitVec.ofNat 64 1))) ∧
      ∃ q0 q1 q2 q3 : BitVec 64, t.locals.lookup (nm "acc") = some (wv [q0, q1, q2, q3]) ∧
        (I.toNat * D_BLOB < 2 ^ 32 → 1 ≤ I.toNat →
          wn [q0, q1, q2, q3] = (wn [a0, a1, a2, a3] * N.toNat) / (I.toNat * D_BLOB)) ∧
        (2 ^ 64 ≤ I.toNat * D_BLOB → ∀ K : Nat, K ≤ 8 → wn [a0, a1, a2, a3] * N.toNat < 2 ^ (32 * K) →
          wn [q0, q1, q2, q3] < (if K ≤ 2 then 1 else 2 ^ (32 * (K - 2))))) ?_
    (fun _ _ _ hr _ _ h0 => absurd h0 hr) ?_
  · refine hoare_assign fun w2 _ hw2 vi hvi _ _ => ?_
    obtain ⟨hden3, hnum3, hi4, q0, q1, q2, q3, hacc3, hSm, hBg⟩ := hw2 rfl
    rw [ev_add2 (ev_lw hi4) (ev_cw _ 1)] at hvi; cases hvi
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden3,
      by rw [lk_set_ne _ _ (by decide)]; exact hnum3,
      lk_set_self _ _ _, q0, q1, q2, q3, by rw [lk_set_ne _ _ (by decide)]; exact hacc3, hSm, hBg⟩
  · refine hoare_call_loc (R := fun vs' s' r' t' => ∀ q0 q1 q2 q3, vs' = [wv [q0, q1, q2, q3]] → Good (some r') →
        r' = .returned (.val (.word (isZeroF q0 q1 q2 q3))))
      (fun vs' body' callee' rs' hl' s' hs' hloc' r' hr' q0 q1 q2 q3 hvs' hg' => by
        obtain ⟨_, _, v', hret, hspec⟩ := pure_u256_is_zero guestCtx_code vs' body' callee' rs' hl' s' hs' hloc' r' hr' hg'
        rw [hret, hspec q0 q1 q2 q3 hvs'])
      fun w2 _ hw2 avs havs callee v st2 hsp2 _ => ?_
    obtain ⟨hden3, hnum3, hi4, q0, q1, q2, q3, hacc3, hSm, hBg⟩ := hw2 rfl
    rw [evs_cons (ev_lv_v hacc3) evs_nil] at havs; cases havs
    have hvz := hsp2 q0 q1 q2 q3 rfl (by simp [Good])
    simp only [PanSemResultExact.returned.injEq] at hvz; subst hvz
    -- Note `decCall di`, `dec p`, `decCall prod` restore their locals on exit!
    have hRes : ∀ {m : HolFiniteMapExact MlS (ValueHOL 64)} {x : MlS} {val : ValueHOL 64}
        {o1 o2 o3 : Option (ValueHOL 64)},
        x ≠ nm "di" → x ≠ nm "p" → x ≠ nm "prod" → m.lookup x = some val →
        (((m.resVarEq (nm "di", o1)).resVarEq (nm "p", o2)).resVarEq (nm "prod", o3)).lookup x = some val := by
      intro m x val o1 o2 o3 h1 h2 h3 hlk
      rw [lk_res_ne _ _ h3.symm, lk_res_ne _ _ h2.symm, lk_res_ne _ _ h1.symm, hlk]
    dsimp only [TeBase]
    refine ⟨⟨hRes (by decide) (by decide) (by decide) (by rw [lk_set_ne _ _ (by decide)]; exact hden3),
      hRes (by decide) (by decide) (by decide) (by rw [lk_set_ne _ _ (by decide)]; exact hnum3),
      q0, q1, q2, q3, I + BitVec.ofNat 64 1, isZeroF q0 q1 q2 q3,
      hRes (by decide) (by decide) (by decide) (by rw [lk_set_ne _ _ (by decide)]; exact hacc3),
      hRes (by decide) (by decide) (by decide) (by rw [lk_set_ne _ _ (by decide)]; exact hi4),
      hRes (by decide) (by decide) (by decide) (lk_set_self _ _ _), rfl⟩,
      hp_lt,
      hRes (by decide) (by decide) (by decide) (by rw [lk_set_ne _ _ (by decide)]; exact hi4),
      q0, q1, q2, q3,
      hRes (by decide) (by decide) (by decide) (by rw [lk_set_ne _ _ (by decide)]; exact hacc3),
      hRes (by decide) (by decide) (by decide) (lk_set_self _ _ _), hSm, hBg⟩

/-! ## 4. Case 1 (`N ≥ 2^32`, `≤ 82` iters) & Case 2 (`N < 2^32`, `≤ 2^41 + 9` iters) -/

def Inv1 (N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  TeBase N s ∧ ∃ a0 a1 a2 a3 I : BitVec 64,
    s.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
    s.locals.lookup (nm "i") = some (.val (.word I)) ∧
    1 ≤ I.toNat ∧ I.toNat ≤ 81 ∧ minAcc I.toNat ≤ wn [a0, a1, a2, a3]

def mu1 (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => 82 - I.toNat
  | _ => 0

theorem te_while_case1 {N : BitVec 64} (hN : 2 ^ 32 ≤ N.toNat) :
    Inv.CostP σ guestCtx (Inv1 N) (.while teCond teLoopBody) ((81 + 1) * (teLoopBodyB + 1)) := by
  refine fun s0 hs0 hp0 hg0 => (?_ : Spec.CostP σ guestCtx (Inv1 N) (.while teCond teLoopBody) ((81 + 1) * (teLoopBodyB + 1))) s0 hs0 hp0 hg0 |>.1
  refine Spec.costP_while_inv (Inv1 N) mu1 81 teLoopBody_cost (fun _ h => ⟨h, rfl⟩)
    (fun s _ ⟨_, a0, a1, a2, a3, I, _, hi, hI1, hI81, _⟩ _ => by simp only [mu1, hi]; omega) ?_
  intro k s hs ⟨⟨hB, a0, a1, a2, a3, I, hacc, hi, hI1, hI81, hmin⟩, hc, hk⟩ hgood hcont
  have hr0 : (evaluateHOLFiniteState s teLoopBody).1 = none := by
    rcases hcont with h | h
    · exact h
    · have hnc : noContB teLoopBody = true := by decide_cbv
      exact absurd h (noContB_sound teLoopBody hnc s)
  have hst := teLoopBody_step N s hB hacc hi (by omega) s hs rfl (by rw [hr0]; simp [Good]) hr0
  obtain ⟨hB', hmul_lt, hi', q0, q1, q2, q3, hacc', _, hSm, _⟩ := hst
  have hI80 : I.toNat ≤ 80 := by
    by_contra h81
    have heq : I.toNat = 81 := by omega
    rw [heq] at hmin
    have := minAcc_81_overflow hN hmin
    omega
  have hId32 : I.toNat * D_BLOB < 2 ^ 32 := by unfold D_BLOB; omega
  have hqeq := hSm hId32 hI1
  have hIadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  refine ⟨⟨hB', q0, q1, q2, q3, I + BitVec.ofNat 64 1, hacc', hi', by omega, by omega,
    by rw [hIadd, hqeq]; exact minAcc_step hI1 hI80 hN hmin⟩, ?_⟩
  rw [← hk]; simp only [mu1, hi', hi, hIadd]; omega

def Inv2 (N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  TeBase N s ∧ ∃ a0 a1 a2 a3 I : BitVec 64,
    s.locals.lookup (nm "acc") = some (wv [a0, a1, a2, a3]) ∧
    s.locals.lookup (nm "i") = some (.val (.word I)) ∧
    1 ≤ I.toNat ∧ I.toNat ≤ T_THRESH + 8 ∧
    (T_THRESH ≤ I.toNat → wn [a0, a1, a2, a3] < 2 ^ (32 * (T_THRESH + 8 - I.toNat)))

def mu2 (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => T_THRESH + 8 - I.toNat
  | _ => 0

theorem te_while_case2 {N : BitVec 64} (hN : N.toNat < 2 ^ 32) :
    Inv.CostP σ guestCtx (Inv2 N) (.while teCond teLoopBody) ((T_THRESH + 8 + 1) * (teLoopBodyB + 1)) := by
  refine fun s0 hs0 hp0 hg0 => (?_ : Spec.CostP σ guestCtx (Inv2 N) (.while teCond teLoopBody) ((T_THRESH + 8 + 1) * (teLoopBodyB + 1))) s0 hs0 hp0 hg0 |>.1
  refine Spec.costP_while_inv (Inv2 N) mu2 (T_THRESH + 8) teLoopBody_cost (fun _ h => ⟨h, rfl⟩)
    (fun s _ ⟨_, _, _, _, _, I, _, hi, _, _, _⟩ _ => by simp only [mu2, hi]; omega) ?_
  intro k s hs ⟨⟨hB, a0, a1, a2, a3, I, hacc, hi, hI1, hImax, hdig⟩, hc, hk⟩ hgood hcont
  have hr0 : (evaluateHOLFiniteState s teLoopBody).1 = none := by
    rcases hcont with h | h
    · exact h
    · have hnc : noContB teLoopBody = true := by decide_cbv
      exact absurd h (noContB_sound teLoopBody hnc s)
  have hIlt : I.toNat < T_THRESH + 8 := by
    by_contra hge
    have heq : I.toNat = T_THRESH + 8 := by omega
    have hlt1 : wn [a0, a1, a2, a3] < 1 := by
      have h1 := hdig (by omega)
      rw [heq, show T_THRESH + 8 - (T_THRESH + 8) = 0 from rfl] at h1
      simpa using h1
    have hwn0 : wn [a0, a1, a2, a3] = 0 := by omega
    obtain ⟨_, _, a0', a1', a2', a3', I', NZ, ha', _, hnz', hnzEq⟩ := hB
    rw [hacc] at ha'; have ea := wv_inj (Option.some.inj ha')
    simp only [List.cons.injEq, and_true] at ea
    obtain ⟨rfl, rfl, rfl, rfl⟩ := ea
    have hNZ1 : NZ ≠ 0 := by
      rw [hnzEq]; intro h0; exact (isZeroF_eq_zero_iff a0 a1 a2 a3).mp h0 hwn0
    unfold teCond at hc
    obtain ⟨w, hw, hw0⟩ := hc
    change ev s (.cmp .equal (lv (nm "nz")) (cw 0)) = some (.val (.word w)) at hw
    rw [ev_cmp (ev_lw hnz') (ev_cw _ 0)] at hw; cases hw
    simp [wordCmpHOL] at hw0
    exact hNZ1 hw0
  have hTT : T_THRESH = 2 ^ 41 := rfl
  have hst := teLoopBody_step N s hB hacc hi (by omega) s hs rfl (by rw [hr0]; simp) hr0
  obtain ⟨hB', hmul_lt, hi', q0, q1, q2, q3, hacc', _, _, hBg⟩ := hst
  have hIadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  refine ⟨⟨hB', q0, q1, q2, q3, I + BitVec.ofNat 64 1, hacc', hi', by omega, by omega, ?_⟩, ?_⟩
  · intro hgeT
    rw [hIadd] at hgeT ⊢
    by_cases hIeq : I.toNat < T_THRESH
    · have hIeq' : I.toNat + 1 = T_THRESH := by omega
      rw [hIeq', show T_THRESH + 8 - T_THRESH = 8 from rfl, show 32 * 8 = 256 from rfl, wn_four, wn4]
      have := q0.isLt; have := q1.isLt; have := q2.isLt; have := q3.isLt
      have : 2 ^ 256 = 2 ^ 64 * 2 ^ 192 := by decide
      omega
    · have hge64 : 2 ^ 64 ≤ I.toNat * D_BLOB := by
        have h1 : 2 ^ 64 ≤ T_THRESH * D_BLOB := by
          have h23 : 2 ^ 23 ≤ D_BLOB := by decide
          calc 2 ^ 64 = 2 ^ 41 * 2 ^ 23 := by rw [← Nat.pow_add]
            _ = T_THRESH * 2 ^ 23 := rfl
            _ ≤ T_THRESH * D_BLOB := Nat.mul_le_mul_left T_THRESH h23
        exact le_trans h1 (Nat.mul_le_mul_right D_BLOB (by omega))
      set K := T_THRESH + 8 - I.toNat
      have hK1 : 1 ≤ K := by omega
      have hK8 : K ≤ 8 := by omega
      have hacc_lt : wn [a0, a1, a2, a3] < 2 ^ (32 * K) := hdig (by omega)
      by_cases hKeq8 : K = 8
      · have hqlt := hBg hge64 8 (le_refl _) (by simpa using hmul_lt)
        have : ¬(8 ≤ 2) := by decide
        rw [if_neg this] at hqlt
        have hpow : 2 ^ (32 * (8 - 2)) ≤ 2 ^ (32 * (T_THRESH + 8 - (I.toNat + 1))) :=
          Nat.pow_le_pow_right (by decide) (by omega)
        omega
      · have hmul_lt' : wn [a0, a1, a2, a3] * N.toNat < 2 ^ (32 * (K + 1)) := by
          have hp : 2 ^ (32 * (K + 1)) = 2 ^ (32 * K) * 2 ^ 32 := by rw [Nat.mul_add, Nat.mul_one, Nat.pow_add]
          rw [hp]; exact Nat.mul_lt_mul'' hacc_lt hN
        have hqlt := hBg hge64 (K + 1) (by omega) hmul_lt'
        by_cases hK1' : K = 1
        · rw [if_pos (by omega)] at hqlt
          have hz : T_THRESH + 8 - (I.toNat + 1) = 0 := by omega
          rw [hz]; simpa using hqlt
        · rw [if_neg (by omega)] at hqlt
          have heq' : T_THRESH + 8 - (I.toNat + 1) = K + 1 - 2 := by omega
          rw [heq']; exact hqlt
  · rw [← hk]; simp only [mu2, hi', hi, hIadd]; omega

/-! ## 5. Full `taylor_exponential`, `calculate_blob_gas_price`, and `op_blobbasefee` bounds -/

abbrev bTeWhile : Nat := (T_THRESH + 8 + 1) * (teLoopBodyB + 1)
abbrev bTaylorFast : Nat := 1 + 0 + (1 + 0 + (1 + 0 + (1 + 7 + (1 + 0 + (bTeWhile + (1 + 931 + 0))))))

theorem taylor_exp_costP :
    FourthConditionalCallCost.CalleeCostP σ guestCtx (nm "taylor_exponential")
      (fun vs _ => ∃ vN : ValueHOL 64, vs = [.val (.word 1), vN, .val (.word (BitVec.ofNat 64 D_BLOB))])
      bTaylorFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, _, _, rfl, _, hshN, _, hf0, hn0, hd0⟩ := Spec.lookupCode_three code_taylor_exp (by decide) (by decide) (by decide) hl
  obtain ⟨N0, rfl⟩ := val_of_shapeEq_one hshN
  rw [teBody_eq]
  unfold teFull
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
  -- Unpack preconditions
  refine Inv.CostP.pre (P := fun s => ∃ N : BitVec 64,
      s.locals.lookup (nm "factor") = some (.val (.word 1)) ∧
      s.locals.lookup (nm "numerator") = some (.val (.word N)) ∧
      s.locals.lookup (nm "denominator") = some (.val (.word (BitVec.ofNat 64 D_BLOB)))) ?_ ?_
  swap
  · rintro s _ ⟨hloc, vN, hvs⟩
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl, rfl⟩ := hvs
    exact ⟨N0, by rw [hloc]; exact hf0, by rw [hloc]; exact hn0, by rw [hloc]; exact hd0⟩
  -- 1. `den := u256_from_word(denominator)`
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUfwC)
    (fun _ _ _ _ _ _ => trivial) hUfwS fun s _ ⟨N, hf1, hn1, hd1⟩ avs havs _ vden _ hsp _ _ => ?_
  rw [evs_cons (ev_lw hd1) evs_nil] at havs; cases havs
  have hvden := hsp (BitVec.ofNat 64 D_BLOB) rfl (by simp [Good])
  simp only [PanSemResultExact.returned.injEq] at hvden; subst hvden
  -- 2. `num := u256_from_word(numerator)`
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUfwC)
    (fun _ _ _ _ _ _ => trivial) hUfwS fun s1 _ hs1 avs havs _ vnum _ hsp1 _ _ => ?_
  have hn2 : s1.locals.lookup (nm "numerator") = some (.val (.word N)) := by
    rw [hs1, lk_set_ne _ _ (by decide)]; exact hn1
  rw [evs_cons (ev_lw hn2) evs_nil] at havs; cases havs
  subst hs1
  have hvnum := hsp1 N rfl (by simp [Good])
  simp only [PanSemResultExact.returned.injEq] at hvnum; subst hvnum
  -- 3. `acc := u256_from_word(factor)`
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUfwC)
    (fun _ _ _ _ _ _ => trivial) hUfwS fun s2 _ hs2 avs havs _ vacc _ hsp2 _ _ => ?_
  have hf2 : s2.locals.lookup (nm "factor") = some (.val (.word 1)) := by
    rw [hs2, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hf1
  rw [evs_cons (ev_lw hf2) evs_nil] at havs; cases havs
  subst hs2
  have hvacc := hsp2 1 rfl (by simp [Good])
  simp only [PanSemResultExact.returned.injEq] at hvacc; subst hvacc
  -- 4. `acc := u256_mul(acc, den)` → `acc = [D_BLOB, 0, 0, 0]`!
  refine Inv.costP_seq (R := fun t =>
      t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) ∧
      t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) ∧
      t.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]))
    (Inv.costP_of_cost (Cost.mono (cost_call (Bh := 0) hUmulC (fun _ _ _ _ h => by cases h)) (by decide))) ?_ ?_
  · refine hoare_call_loc (funSpec_u256_mul1 guestCtx_code) fun s3 _ hs3 avs havs _ v _ hsp3 => ?_
    have hacc3 : s3.locals.lookup (nm "acc") = some (wv [1, 0, 0, 0]) := by rw [hs3]; exact lk_set_self _ _ _
    have hden3 : s3.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [hs3, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnum3 : s3.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by
      rw [hs3, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    rw [evs_cons (ev_lv_v hacc3) (evs_cons (ev_lv_v hden3) evs_nil)] at havs; cases havs
    obtain ⟨_, _, hretm⟩ := hsp3 1 (BitVec.ofNat 64 D_BLOB) rfl (by simp [Good])
    simp only [PanSemResultExact.returned.injEq] at hretm; subst hretm
    have heq1 : BitVec.ofNat 64 ((1 : BitVec 64).toNat * (BitVec.ofNat 64 D_BLOB).toNat) = BitVec.ofNat 64 D_BLOB := by decide
    have heq2 : BitVec.ofNat 64 ((1 : BitVec 64).toNat * (BitVec.ofNat 64 D_BLOB).toNat / 2 ^ 64) = 0 := by decide
    rw [heq1, heq2]
    exact fun _ => ⟨by rw [lk_set_ne _ _ (by decide)]; exact hden3,
      by rw [lk_set_ne _ _ (by decide)]; exact hnum3, lk_set_self _ _ _⟩
  -- 5. `dec out; dec i := 1; dec zero; decCall nz := u256_is_zero(acc)`
  refine Inv.costP_dec fun s4 _ ⟨hden4, hnum4, hacc4⟩ _ _ _ => ?_
  refine Inv.costP_dec fun s5 _ hs5 vi hvi _ => ?_
  subst hs5; rw [ev_cw] at hvi; cases hvi
  refine Inv.costP_dec fun s6 _ hs6 _ _ _ => ?_
  subst hs6
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hUzC)
    (fun _ _ _ _ _ _ => trivial) hUzS fun s7 _ hs7 avs havs _ vnz _ hsp4 _ _ => ?_
  have hacc7 : s7.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
    rw [hs7, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hacc4
  rw [evs_cons (ev_lv_v hacc7) evs_nil] at havs; cases havs
  subst hs7
  have hvnz := hsp4 (BitVec.ofNat 64 D_BLOB) 0 0 0 rfl (by simp [Good])
  simp only [PanSemResultExact.returned.injEq] at hvnz; subst hvnz
  -- 6. `while teCond teLoopBody; out := u256_div(out, den); return out`
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (Cost.mono (cost_call (Bh := 0) Blob6.u256_div_cost (fun _ _ _ _ h => by cases h)) (by decide)) (cost_return _)))
  -- Split into Case 1 (`2^32 ≤ N`) and Case 2 (`N < 2^32`)!
  by_cases hNbig : 2 ^ 32 ≤ N.toNat
  · refine Inv.CostP.mono (Inv.CostP.pre (te_while_case1 hNbig) ?_) (by decide)
    intro t _ ht
    have hden8 : t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hden4
    have hnum8 : t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnum4
    have hacc8 : t.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide)]; exact hacc7
    have hi8 : t.locals.lookup (nm "i") = some (.val (.word 1)) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnz8 : t.locals.lookup (nm "nz") =
        some (.val (.word (isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0))) := by rw [ht]; exact lk_set_self _ _ _
    refine ⟨⟨hden8, hnum8, BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0, hacc8, hi8, hnz8, rfl⟩,
      BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, hacc8, hi8, by decide, by decide, ?_⟩
    decide
  · refine Inv.CostP.pre (te_while_case2 (N := N) (by omega)) ?_
    intro t _ ht
    have hden8 : t.locals.lookup (nm "den") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hden4
    have hnum8 : t.locals.lookup (nm "num") = some (wv [N, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnum4
    have hacc8 : t.locals.lookup (nm "acc") = some (wv [BitVec.ofNat 64 D_BLOB, 0, 0, 0]) := by
      rw [ht, lk_set_ne _ _ (by decide)]; exact hacc7
    have hi8 : t.locals.lookup (nm "i") = some (.val (.word 1)) := by
      rw [ht, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnz8 : t.locals.lookup (nm "nz") =
        some (.val (.word (isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0))) := by rw [ht]; exact lk_set_self _ _ _
    exact ⟨⟨hden8, hnum8, BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, isZeroF (BitVec.ofNat 64 D_BLOB) 0 0 0, hacc8, hi8, hnz8, rfl⟩,
      BitVec.ofNat 64 D_BLOB, 0, 0, 0, 1, hacc8, hi8, by decide, by decide, fun h => by simp [T_THRESH] at h⟩

/-! ## 6. Unconditional `calculate_blob_gas_price` and `op_blobbasefee` costs -/

abbrev bCalcBlobFast : Nat := 1 + bTaylorFast

theorem code_calc_blob :
    guestCode (nm "calculate_blob_gas_price") =
      some ([(nm "excess_blob_gas", .one)],
        .decCall (nm "r") (shK 4) (nm "taylor_exponential") [cw 1, lv (nm "excess_blob_gas"), cw D_BLOB]
          (.return (lv (nm "r"))), shK 4) := by
  have h : fnEntry Guest.Software.guestFn_calculate_blob_gas_price =
      (nm "calculate_blob_gas_price", [(nm "excess_blob_gas", .one)],
        .decCall (nm "r") (shK 4) (nm "taylor_exponential") [cw 1, lv (nm "excess_blob_gas"), cw D_BLOB]
          (.return (lv (nm "r"))), shK 4) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 233) (by decide)) ⟨_, rfl⟩ h

theorem calc_blob_cost_fast : CalleeCost σ guestCtx (nm "calculate_blob_gas_price") bCalcBlobFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, rfl, -, -⟩ := lookupCode_one code_calc_blob hl
  refine Inv.cost_of_costP_true ?_
  refine FourthConditionalCallCost.costP_decCall taylor_exp_costP ?_ (funSpec_true _)
    fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_return _)
  intro s _ _ avs havs _
  obtain ⟨v1, r1, rfl, hv1, hr1⟩ := evs_cons_inv havs
  obtain ⟨v2, r2, rfl, _, hr2⟩ := evs_cons_inv hr1
  obtain ⟨v3, r3, rfl, hv3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  rw [ev_cw] at hv1; cases hv1
  rw [ev_cw] at hv3; cases hv3
  exact ⟨v2, rfl⟩

private def opBlobTbl : TblState :=
  ([(nm "stack_push", 73786976294838206472), (nm "pc_add", 0), (nm "charge_gas", 0),
    (nm "calculate_blob_gas_price", bCalcBlobFast), (nm "block_env", 0)], [], [])

private theorem opBlobTbl_sound : StateSound σ guestCtx opBlobTbl :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "block_env") (B := 0) (by decide_cbv)))
    calc_blob_cost_fast)
    (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "pc_add") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "stack_push") (B := 73786976294838206472) (by decide_cbv))

abbrev bOpBlobbasefeeFast : Nat := 73786976294838206472 + bCalcBlobFast + 5

theorem op_blobbasefee_cost_fast : CalleeCost σ guestCtx (nm "op_blobbasefee") bOpBlobbasefeeFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_op_blobbasefee) opBlobTbl_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 553) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#eval bCalcBlobFast
#eval bOpBlobbasefeeFast
#print axioms calc_blob_cost_fast
#print axioms op_blobbasefee_cost_fast

end InitECandidate.Solver.Divm.BlobFast
