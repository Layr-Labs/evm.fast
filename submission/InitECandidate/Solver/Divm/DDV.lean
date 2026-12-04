import InitECandidate.Solver.Divm.VTop
import InitECandidate.Solver.Divm.BoundedDD5

/-!
# Memory facts for `digits_divmod`'s call of `divmnu`

* `u2d_val`: `u256_to_digits(p, a)` leaves digit `k` of `a` at `p + 8k` (no address-range side condition);
* `dl_nz`: a nonzero `digits_len(p, n)` result `n'` has a nonzero word at `p + 8(n'-1)`;
* `ddZero_frame`: the zeroing loops keep a word they do not address.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Divm.DDV
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.Divm
open InitECandidate.Solver.Divm.VTop
open InitECandidate.Solver.MemSafe.Helpers (digit u2dBody code_u256_to_digits ev_digit_even ev_digit_odd dlBody
  code_digits_len dlAddr ev_dlAddr ddZero)
open InitECandidate.Solver.Spec.Inv (rd Mem upd rd_upd store_word)

variable {σ : Type}

theorem ofNat_ne {P : BitVec 64} {j k : Nat} (hj : j < 8) (hk : k < 8) (h : j ≠ k) :
    P + BitVec.ofNat 64 (8 * j) ≠ P + BitVec.ofNat 64 (8 * k) :=
  add_ne_add (by simp only [BitVec.toNat_ofNat]; rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; omega)

def U2V (L : HolFiniteMapExact MlS (ValueHOL 64)) (P : BitVec 64) (as : List (BitVec 64)) (k : Nat)
    (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals = L ∧ ∀ j, j < k → rd t.memory (P + BitVec.ofNat 64 (8 * j)) = digit as j

theorem u2v_step {L : HolFiniteMapExact MlS (ValueHOL 64)} {P : BitVec 64} {as : List (BitVec 64)} {k : Nat}
    (hk : k < 8) (hp : L.lookup (nm "p") = some (.val (.word P))) {e : ExpHOL 64} {rest : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    (he : ∀ t : PanSemStateFiniteExact 64 σ, t.locals = L → ev t e = some (.val (.word (digit as k))))
    (hr : Hoare σ guestCtx (U2V L P as (k + 1)) rest Q) :
    Hoare σ guestCtx (U2V L P as k)
      (.seq (.store (InitECandidate.Solver.MemSafe.Helpers.offP (nm "p") (8 * k)) e) rest) Q := by
  refine hoare_seq (R := fun r t => r = none ∧ U2V L P as (k + 1) t) ?_ (fun _ _ _ hr' _ h => absurd h.1 hr')
    (hoare_pre hr fun _ _ h => h.2)
  refine hoare_store fun s _ ⟨hloc, hd⟩ w v mem ha hv hst => ?_
  rw [he s hloc] at hv; cases hv
  rw [InitECandidate.Solver.MemSafe.Helpers.ev_offP (by rw [hloc]; exact hp)] at ha
  cases ha
  rw [store_word hst]
  refine ⟨rfl, hloc, fun j hj => ?_⟩
  show rd (upd s.memory _ _) _ = _
  rw [rd_upd]
  by_cases hjk : j = k
  · subst hjk; rw [if_pos rfl]
  · rw [if_neg (ofNat_ne (by omega) hk hjk)]; exact hd j (by omega)

theorem u2d_val : FunSpec σ guestCtx (nm "u256_to_digits") (fun vs _ r t => ∀ v, r = .returned v →
    ∀ (P : BitVec 64) (as : List (BitVec 64)), vs = [.val (.word P), wv as] → as.length = 4 →
      ∀ k, k < 8 → rd t.memory (P + BitVec.ofNat 64 (8 * k)) = digit as k) := by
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
    ⟨ev_digit_even (by omega) (by rw [h']; exact ha), ev_digit_odd (by omega) (by rw [h']; exact ha)⟩
  have hfin : Hoare σ guestCtx (U2V s.locals P as 0) u2dBody (fun r t => ∀ v, r = some (.returned v) →
      ∀ k, k < 8 → rd t.memory (P + BitVec.ofNat 64 (8 * k)) = digit as k) := by
    unfold u2dBody
    refine u2v_step (k := 0) (by decide) hp (fun t' h => (hev 0 (by decide) t' h).1) ?_
    refine u2v_step (k := 1) (by decide) hp (fun t' h => (hev 0 (by decide) t' h).2) ?_
    refine u2v_step (k := 2) (by decide) hp (fun t' h => (hev 1 (by decide) t' h).1) ?_
    refine u2v_step (k := 3) (by decide) hp (fun t' h => (hev 1 (by decide) t' h).2) ?_
    refine u2v_step (k := 4) (by decide) hp (fun t' h => (hev 2 (by decide) t' h).1) ?_
    refine u2v_step (k := 5) (by decide) hp (fun t' h => (hev 2 (by decide) t' h).2) ?_
    refine u2v_step (k := 6) (by decide) hp (fun t' h => (hev 3 (by decide) t' h).1) ?_
    refine u2v_step (k := 7) (by decide) hp (fun t' h => (hev 3 (by decide) t' h).2) ?_
    exact hoare_return fun t' _ h _ _ _ _ k hk => h.2 k hk
  exact hfin s hs ⟨rfl, fun j hj => absurd hj (by omega)⟩ (by rw [hr]; trivial) _ hr


/-! ## `digits_len` -/

def DI (P : BitVec 64) (M0 : Mem) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "p") = some (.val (.word P)) ∧ t.memory = M0 ∧
    ∃ NN : BitVec 64, t.locals.lookup (nm "n") = some (.val (.word NN))

def GoodR (P : BitVec 64) (M0 : Mem) (r : Option (PanSemResultExact 64)) : Prop :=
  ∀ v, r = some (.returned v) → ∀ N' : BitVec 64, v = .val (.word N') → 1 ≤ N'.toNat →
    rd M0 (P + BitVec.ofNat 64 (8 * (N'.toNat - 1))) ≠ 0

theorem dl_body (P : BitVec 64) (M0 : Mem) :
    Hoare σ guestCtx (DI P M0) dlBody (fun r _ => GoodR P M0 r) := by
  unfold dlBody
  refine hoare_seq (R := fun r _ => GoodR P M0 r) ?_ (fun _ _ _ _ _ h => h) ?_
  · refine hoare_while (fun s h => h) ?_ (fun _ _ _ _ v h => nomatch h)
    refine hoare_seq (R := fun r t => (r = none ∧ DI P M0 t) ∨ (∃ v, r = some (.returned v) ∧ GoodR P M0 r))
      ?_ ?_ ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_return fun t _ ⟨⟨⟨hp, hm, NN, hn⟩, hc⟩, w, hw, hw0⟩ v hv => Or.inr ⟨v, rfl, ?_⟩
        intro v' hv' N' hN' h1
        simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'
        subst hv'
        rw [ev_lw hn] at hv; cases hv
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hN'
        subst hN'
        obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
        obtain ⟨a, ha, -, hxv⟩ := ev_load_one hx
        rw [ev_dlAddr hp hn h1] at ha
        cases ha
        rw [ev_cw] at hy; cases hy
        intro hz
        apply hw0
        have hx0 : x = 0 := by
          rw [mem_word' t.memory, hm] at hxv
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxv
          rw [hxv]; exact hz
        subst hx0
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
        rw [hxy]; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL]
      · exact hoare_skip fun t _ ⟨⟨h, _⟩, _⟩ => Or.inl ⟨rfl, h⟩
    · rintro r t _ hr _ (⟨h, _⟩ | ⟨v, rfl, hg⟩)
      · exact absurd h hr
      · refine ⟨?_, ?_, ?_, fun _ _ => hg⟩ <;> simp
    · refine hoare_assign fun t _ h v hv _ => ?_
      rcases h with ⟨_, hp, hm, NN, hn⟩ | ⟨_, h, _⟩
      · rw [ev_sub2 (ev_lw hn) (ev_cw _ 1)] at hv
        cases hv
        refine ⟨fun _ => ⟨by rw [TxAl.lk_setVar_ne (by decide)]; exact hp, hm, _, lk_set_self _ _ _⟩, ?_, ?_, ?_⟩ <;> simp
      · exact nomatch h
  · refine hoare_return fun t _ _ v hv => ?_
    intro v' hv' N' hN' h1
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'
    subst hv'
    rw [ev_cw] at hv; cases hv
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hN'
    subst hN'
    exact absurd h1 (by decide)

theorem dl_nz : FunSpec σ guestCtx (nm "digits_len") (fun vs s r _ => ∀ v, r = .returned v →
    ∀ P N : BitVec 64, vs = [.val (.word P), .val (.word N)] → ∀ N' : BitVec 64, v = .val (.word N') →
      1 ≤ N'.toNat → rd s.memory (P + BitVec.ofNat 64 (8 * (N'.toNat - 1))) ≠ 0) := by
  intro vs body callee rs hl s hs hloc r hr v hv P N hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hla, hlb⟩ := lookupCode_two code_digits_len (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  subst hv
  exact dl_body P s.memory s hs ⟨by rw [hloc]; exact hla, rfl, N, by rw [hloc]; exact hlb⟩
    (by rw [hr]; trivial) _ hr


/-! ## The zeroing loops -/

def ZF (b : String) (B A X : BitVec 64) (Pl : PanSemStateFiniteExact 64 σ → Prop) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  Pl t ∧ t.locals.lookup (nm b) = some (.val (.word B)) ∧ rd t.memory A = X

theorem ddZero_frame {b : String} {K : Nat} {B A X : BitVec 64} {Pl : PanSemStateFiniteExact 64 σ → Prop}
    (hbi : nm "i" ≠ nm b)
    (hA : ∀ I : BitVec 64, I.toNat < (BitVec.ofNat 64 K).toNat → A ≠ B + I * BitVec.ofNat 64 8)
    (hPl : ∀ s v, Pl s → Pl (setVarHOLFinite (nm "i") v s))
    (hPm : ∀ s (m : Mem), Pl s → Pl { s with memory := m })
    (hPc : ∀ s, Pl s → Pl (decClockHOLFinite s)) :
    Hoare σ guestCtx (ZF b B A X Pl) (ddZero b K) (fun r t => r = none → ZF b B A X Pl t) := by
  unfold ddZero
  refine hoare_while (fun s h => ⟨hPc s h.1, h.2⟩) ?_ (fun s _ h _ _ => h)
  refine hoare_seq (R := fun r t => r = none ∧ ZF b B A X Pl t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_store fun s _ ⟨⟨hp, hb, hx⟩, hc⟩ w v mem ha hv hst => ?_
    obtain ⟨I, hI, hlt⟩ := cond_var_const hc
    have hlt' := lower_true hlt
    rw [ev_cw] at hv; cases hv
    unfold InitECandidate.Solver.MemSafe.Helpers.ixA at ha
    rw [ev_add2 (ev_lw hb) (ev_mul2 (ev_lw hI) (ev_cw _ 8))] at ha
    cases ha
    rw [store_word hst]
    refine ⟨rfl, hPm s _ hp, hb, ?_⟩
    show rd (upd s.memory _ _) A = X
    rw [rd_upd, if_neg (hA I hlt')]
    exact hx
  · refine hoare_assign fun s _ ⟨_, hp, hb, hx⟩ v hv _ => ?_
    refine ⟨fun _ => ⟨hPl s v hp, by rw [TxAl.lk_setVar_ne hbi]; exact hb, hx⟩, ?_, ?_, ?_⟩ <;> simp

end InitECandidate.Solver.Divm.DDV
#print axioms InitECandidate.Solver.Divm.DDV.u2d_val
