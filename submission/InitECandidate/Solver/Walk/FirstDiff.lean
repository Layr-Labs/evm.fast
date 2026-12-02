import InitECandidate.Solver.Walk.HtabSet2
import InitECandidate.Solver.Copy.Memeq

/-!
# `htab_first_diff`: the bit search is charged once

```
while i <+ key_len { var x = ld8(a + i) ^ ld8(b + i);
  if x != 0 { var j = 0; while j < 8 { if ((x >>> (7 - j)) & 1) != 0 { return i * 8 + j; } j = j + 1; } }
  i = i + 1; }
```
The bit search returns whenever it is entered (`0 < x < 256`, `jl_never`), so a completed outer iteration costs no
ticks and only the last (returning) iteration pays for it: `cost_while2` (completed iterations at `Bn`, the exiting
one at `Bx`) with the address bound of `ld8(a + i)` gives `(L + 1) + 10` instead of `(L + 1) · 10`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-! ## The two-tier loop rule -/

theorem cost_while2_aux {c : ExpHOL 64} {body : ProgHOL 64} {Bn Bx : Nat}
    (μ : PanSemStateFiniteExact 64 σ → Nat)
    (hn : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      s.clock ≤ (evaluateHOLFiniteState s body).2.clock + Bn ∧ InCtx (evaluateHOLFiniteState s body).2 guestCtx)
    (hx : Cost σ guestCtx body Bx)
    (hdec : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → CondTrue s c → 0 < s.clock →
      ((evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none ∨
        (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = some .continue) →
      μ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 < μ s) :
    ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s guestCtx → (CondTrue s c → μ s < n) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + (n * (Bn + 1) + (Bx + 1)) ∧
        InCtx (evaluateHOLFiniteState s (.while c body)).2 guestCtx := by
  intro n
  induction n with
  | zero =>
      intro s hs hμ hto
      revert hto
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          exact absurd (hμ ⟨w, hw, hne⟩) (Nat.not_lt_zero _)
        · intro _; exact ⟨by (try dsimp only); omega, hs⟩
      · intro _; exact ⟨by (try dsimp only); omega, hs⟩
  | succ n ih =>
      intro s hs hμ hto
      revert hto
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          have hcond : CondTrue s c := ⟨w, hw, hne⟩
          split
          · intro hto; exact absurd rfl hto.1
          · rename_i hclock
            have hpos : 0 < s.clock := Nat.pos_of_ne_zero hclock
            have hdecs : InCtx (decClockHOLFinite s) guestCtx := hs
            have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
              simp [decClockHOLFinite]; omega
            have hμs : μ s < n + 1 := hμ hcond
            cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
            | none =>
              simp only []
              intro hto
              obtain ⟨b1, b2⟩ := hn _ hdecs (Or.inl ho)
              have hlt := hdec s hs hcond hpos (Or.inl ho)
              obtain ⟨r1, r2⟩ := ih _ b2 (fun _ => by omega) hto
              exact ⟨by rw [Nat.succ_mul]; omega, r2⟩
            | some r =>
              cases r with
              | «continue» =>
                simp only []
                intro hto
                obtain ⟨b1, b2⟩ := hn _ hdecs (Or.inr ho)
                have hlt := hdec s hs hcond hpos (Or.inr ho)
                obtain ⟨r1, r2⟩ := ih _ b2 (fun _ => by omega) hto
                exact ⟨by rw [Nat.succ_mul]; omega, r2⟩
              | «break» =>
                simp only []
                intro _
                obtain ⟨b1, b2⟩ := hx _ hdecs (by rw [ho]; simp [Good])
                exact ⟨by (try dsimp only); rw [Nat.succ_mul]; omega, b2⟩
              | _ =>
                simp only []
                intro hto
                obtain ⟨b1, b2⟩ := hx _ hdecs (by rw [ho]; exact hto)
                exact ⟨by (try dsimp only); rw [Nat.succ_mul]; omega, b2⟩
        · intro _; exact ⟨by (try dsimp only); omega, hs⟩
      · intro _; exact ⟨by (try dsimp only); omega, hs⟩

/-- An address-bounded loop whose completed iterations cost `Bn` and whose exiting iteration costs `Bx`. -/
theorem cost_while_addr2 {c : ExpHOL 64} {body : ProgHOL 64} {Bn Bx : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K : Nat) (hLK : L + K ≤ 2 ^ 64)
    (hn : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      s.clock ≤ (evaluateHOLFiniteState s body).2.clock + Bn ∧ InCtx (evaluateHOLFiniteState s body).2 guestCtx)
    (hx : Cost σ guestCtx body Bx)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t guestCtx → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, 1 ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Cost σ guestCtx (.while c body) ((L + 1) * (Bn + 1) + (Bx + 1)) := by
  intro s hs hto
  refine cost_while2_aux (fun s => match addr s with | some w => L - (w - lo).toNat | none => 0) hn hx ?_
    (L + 1) s hs (fun _ => by (try dsimp only); split <;> omega) hto
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  (try dsimp only)
  rw [hw, hw']
  have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
    rw [add_sub_comm', BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
  simp only [hsum]
  omega

/-! ## The body -/

def BITC : ExpHOL 64 :=
  .cmp .notEqual (.op .and [.shift .lsr (lv (nm "x")) (.op .sub [cw 7, lv (nm "j")]), cw 1]) (cw 0)
def JB : ProgHOL 64 :=
  .seq (.ite BITC (.return (.op .add [.panop .mul [lv (nm "i"), cw 8], lv (nm "j")])) .skip)
    (.assign .local (nm "j") (.op .add [lv (nm "j"), cw 1]))
def JW : ProgHOL 64 := .while (.cmp .less (lv (nm "j")) (cw 8)) JB
def JL : ProgHOL 64 := .dec (nm "j") .one (cw 0) JW
def XE : ExpHOL 64 := .op .xor [.loadByte (.op .add [lv (nm "a"), lv (nm "i")]), .loadByte (.op .add [lv (nm "b"), lv (nm "i")])]
def OR : ProgHOL 64 := .seq (.ite (.cmp .notEqual (lv (nm "x")) (cw 0)) JL .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))
def OB : ProgHOL 64 := .dec (nm "x") .one XE OR
def OW : ProgHOL 64 := .while (.cmp .lower (lv (nm "i")) (lv (nm "key_len"))) OB
def fdBody : ProgHOL 64 :=
  .dec (nm "i") .one (cw 0) (.seq OW (.return (.panop .mul [lv (nm "key_len"), cw 8])))

theorem code_fd : guestCode (nm "htab_first_diff") =
    some ([(nm "a", .one), (nm "b", .one), (nm "key_len", .one)], fdBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_htab_first_diff =
      (nm "htab_first_diff", [(nm "a", .one), (nm "b", .one), (nm "key_len", .one)], fdBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 130) (by decide)) ⟨_, rfl⟩ h

/-! ## The bit search returns -/

def bitZ (X : BitVec 64) (k : Nat) : Prop := (X >>> (7 - k)) &&& 1#64 = 0#64

theorem bit_of_bitZ {X : BitVec 64} {i : Nat} (hi : i < 8) (h : bitZ X (7 - i)) : X.toNat.testBit i = false := by
  unfold bitZ at h
  rw [show 7 - (7 - i) = i by omega] at h
  have h2 := congrArg BitVec.toNat h
  rw [BitVec.toNat_and, BitVec.toNat_ushiftRight] at h2
  have h3 : 1 &&& X.toNat >>> i = 0 := by simpa using h2
  rw [Nat.testBit]
  simp [h3]

theorem byte_zero {X : BitVec 64} (h256 : X.toNat < 256) (h : ∀ k, k < 8 → bitZ X k) : X = 0 := by
  apply BitVec.eq_of_toNat_eq
  show X.toNat = 0
  apply Nat.eq_of_testBit_eq
  intro i
  rw [Nat.zero_testBit]
  by_cases hi : i < 8
  · exact bit_of_bitZ hi (h (7 - i) (by omega))
  · exact Nat.testBit_lt_two_pow (Nat.lt_of_lt_of_le h256 (by
      calc 256 = 2 ^ 8 := by norm_num
        _ ≤ 2 ^ i := Nat.pow_le_pow_right (by norm_num) (by omega)))

theorem slt_iff {J : BitVec 64} (hJ : J.toNat ≤ 8) :
    wordCmpHOL .less J (BitVec.ofNat 64 8) = decide (J.toNat < 8) := by
  simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess]
  have h1 : J.toNat < 2 ^ (64 - 1) := by omega
  have h2 : (BitVec.ofNat 64 8).toNat < 2 ^ (64 - 1) := by decide
  rw [if_pos h1, if_pos h2]
  simp

/-- The value of the bit test at `j = J`. -/
theorem ev_bitc {s : PanSemStateFiniteExact 64 σ} {X J : BitVec 64}
    (hx : s.locals.lookup (nm "x") = some (.val (.word X))) (hj : s.locals.lookup (nm "j") = some (.val (.word J)))
    (hJ : J.toNat < 8) (h : ev s BITC = some (.val (.word 0))) : bitZ X J.toNat := by
  obtain ⟨p, q, hp, hq, hpq⟩ := cmp_false h
  rw [ev_cw] at hq; cases hq
  obtain ⟨a1, b1, ha1, hb1, he1⟩ := InitECandidate.Solver.Spec.Inv.ev_and2_inv hp
  rw [ev_cw] at hb1; cases hb1
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at he1
  obtain ⟨x2, y2, hx2, hy2, z, hz, hze⟩ := InitECandidate.Solver.Spec.Inv.ev_shift_inv ha1
  rw [ev_lv, hx] at hx2; cases hx2
  rw [ev_sub2 (ev_cw s 7) (by rw [ev_lv]; exact hj)] at hy2
  cases hy2
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hze
  have h7 : (BitVec.ofNat 64 7 - J).toNat = 7 - J.toNat := by
    rw [BitVec.toNat_sub, BitVec.toNat_ofNat]; omega
  rw [h7] at hz
  simp only [wordShiftHOL] at hz
  rw [if_neg (by omega)] at hz
  cases hz
  have : p = 0#64 := by
    simp only [wordCmpHOL, Bool.not_eq_false', beq_iff_eq] at hpq
    simpa using hpq
  unfold bitZ
  rw [← hze, ← he1, this]

def JI (X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "x") = some (.val (.word X)) ∧ ∃ J : BitVec 64,
    t.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ 8 ∧ ∀ k, k < J.toNat → bitZ X k

def JM (X : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "x") = some (.val (.word X)) ∧ ∃ J : BitVec 64,
    t.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat < 8 ∧ ∀ k, k ≤ J.toNat → bitZ X k

def JQ (r : Option (PanSemResultExact 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  r ≠ none ∧ r ≠ some .continue

theorem jw_hoare {X : BitVec 64} (h0 : X ≠ 0) (h256 : X.toNat < 256) :
    Hoare σ guestCtx (JI X) JW JQ := by
  refine hoare_while (fun s h => h) ?_ ?_
  · -- the body
    refine hoare_seq (R := fun r t => (r = none → JM X t) ∧ (r = some .continue → False) ∧ (r = some .break → False))
      (hoare_ite (hoare_return fun _ _ _ v _ => ⟨by simp, by simp, by simp⟩) (hoare_skip ?_)) ?_
      (hoare_assign ?_)
    · rintro t _ ⟨⟨⟨hx, J, hj, hJ8, hbits⟩, ⟨w, hw, hw0⟩⟩, hc0⟩
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hj] at hx1; cases hx1
      rw [ev_cw] at hy1; cases hy1
      rw [slt_iff hJ8] at hxy
      have hJ : J.toNat < 8 := by simpa using hxy
      refine ⟨fun _ => ⟨hx, J, hj, hJ, fun k hk => ?_⟩, (fun h => by cases h), (fun h => by cases h)⟩
      rcases Nat.lt_or_eq_of_le hk with hk | hk
      · exact hbits k hk
      · subst hk; exact ev_bitc hx hj hJ hc0
    · intro r t _ hr _ ⟨_, hc, hb⟩
      refine ⟨(fun h => absurd h hr), (fun h => (hc h).elim), (fun h => (hb h).elim), (fun v h => ?_)⟩
      subst h; exact ⟨by simp, by simp⟩
    · rintro t _ ⟨hm, -, -⟩ v hv _
      obtain ⟨hx, J, hj, hJ, hbits⟩ := hm rfl
      rw [ev_add2 (by rw [ev_lv]; exact hj) (ev_cw t 1)] at hv
      cases hv
      refine ⟨fun _ => ⟨?_, J + BitVec.ofNat 64 1, ?_, ?_, fun k hk => ?_⟩, (fun h => by cases h),
        (fun h => by cases h), (fun v h => by cases h)⟩
      · rw [setVar_lookup_ne (by decide)]; exact hx
      · simp [setVarHOLFinite, FUPDATE]
      · rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
      · rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at hk
        exact hbits k (by omega)
  · rintro t _ ⟨hx, J, hj, hJ8, hbits⟩ hc
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_false hc
    rw [ev_lv, hj] at hx1; cases hx1
    rw [ev_cw] at hy1; cases hy1
    rw [slt_iff hJ8] at hxy
    have hJ : J.toNat = 8 := by simp at hxy; omega
    exact absurd (byte_zero h256 (fun k hk => hbits k (by omega))) h0

theorem jl_never {s : PanSemStateFiniteExact 64 σ} (hs : InCtx s guestCtx) {X : BitVec 64}
    (hx : s.locals.lookup (nm "x") = some (.val (.word X))) (h0 : X ≠ 0) (h256 : X.toNat < 256) :
    (evaluateHOLFiniteState s JL).1 ≠ none ∧ (evaluateHOLFiniteState s JL).1 ≠ some .continue := by
  have H : Hoare σ guestCtx (fun t => t.locals.lookup (nm "x") = some (.val (.word X))) JL JQ := by
    refine hoare_dec fun t _ hxt v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine hoare_post (hoare_conseq (jw_hoare h0 h256) ?_ (fun _ _ _ _ h => h)) (fun r t _ _ h => h)
    rintro u _ rfl
    refine ⟨by rw [setVar_lookup_ne (by decide)]; exact hxt, BitVec.ofNat 64 0, by simp [setVarHOLFinite, FUPDATE],
      by decide, fun k hk => by simp at hk⟩
  cases hr : (evaluateHOLFiniteState s JL).1 with
  | none => exact absurd (H s hs hx (by rw [hr]; trivial)) (by rw [hr]; simp [JQ])
  | some r =>
    cases r with
    | «continue» => exact absurd (H s hs hx (by rw [hr]; trivial)) (by rw [hr]; simp [JQ])
    | _ => simp

/-! ## A completed outer iteration costs nothing -/

theorem xor_lt {x y : BitVec 64} (hx : x.toNat < 256) (hy : y.toNat < 256) : (x ^^^ y).toNat < 256 := by
  rw [BitVec.toNat_xor]
  exact Nat.xor_lt_two_pow (n := 8) hx hy

theorem ev_xe {s : PanSemStateFiniteExact 64 σ} {v : ValueHOL 64} (h : ev s XE = some v) :
    ∃ X : BitVec 64, v = .val (.word X) ∧ X.toNat < 256 := by
  obtain ⟨x, y, hx, hy, he⟩ := InitECandidate.Solver.Spec.Inv.ev_op2_inv h
  obtain ⟨x', hx', hxl⟩ := ev_loadByte_word hx
  obtain ⟨y', hy', hyl⟩ := ev_loadByte_word hy
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hx' hy'
  subst hx' hy'
  unfold XE at h
  rw [h] at he
  have hw : wordOpHOL .xor [x, y] = some (x ^^^ y) := by
    simp only [wordOpHOL, wordOp, List.foldr]
    congr 1
    show x ^^^ (y ^^^ 0#64) = x ^^^ y
    rw [BitVec.xor_zero]
  rw [hw] at he
  simp only [Option.map_some, Option.some.injEq] at he
  exact ⟨_, he, xor_lt hxl hyl⟩

def ITEO : ProgHOL 64 := .ite (.cmp .notEqual (lv (nm "x")) (cw 0)) JL .skip

theorem itCases {s : PanSemStateFiniteExact 64 σ} (hs : InCtx s guestCtx) {X : BitVec 64}
    (hx : s.locals.lookup (nm "x") = some (.val (.word X))) (h256 : X.toNat < 256)
    (h : (evaluateHOLFiniteState s ITEO).1 = none ∨ (evaluateHOLFiniteState s ITEO).1 = some .continue) :
    (evaluateHOLFiniteState s ITEO).1 = none ∧ (evaluateHOLFiniteState s ITEO).2 = s := by
  revert h
  unfold ITEO
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite _ JL .skip)]
  dsimp only
  split
  · rename_i w hw
    split
    · intro _; rw [evaluateHOLFiniteState_skip]; exact ⟨rfl, rfl⟩
    · rename_i hne
      intro h
      exfalso
      have hX0 : X ≠ 0 := by
        intro hX; subst hX
        have := ev_cmp (o := .notEqual) (show ev s (lv (nm "x")) = some (.val (.word 0)) by rw [ev_lv]; exact hx) (ev_cw s 0)
        have e : ev s (.cmp .notEqual (lv (nm "x")) (cw 0)) = some (.val (.word w)) := hw
        rw [this] at e
        simp [wordCmpHOL] at e
        exact hne e.symm
      obtain ⟨h1, h2⟩ := jl_never hs hx hX0 h256
      rcases h with h | h
      · exact h1 h
      · exact h2 h
  · intro h; rcases h with h | h <;> simp at h

theorem or_costN {s : PanSemStateFiniteExact 64 σ} (hs : InCtx s guestCtx) {X : BitVec 64}
    (hx : s.locals.lookup (nm "x") = some (.val (.word X))) (h256 : X.toNat < 256)
    (h : (evaluateHOLFiniteState s OR).1 = none ∨ (evaluateHOLFiniteState s OR).1 = some .continue) :
    s.clock ≤ (evaluateHOLFiniteState s OR).2.clock := by
  revert h
  unfold OR
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  cases h1 : (evaluateHOLFiniteState s ITEO).1 with
  | none =>
      have hst : (evaluateHOLFiniteState s ITEO).2 = s := (itCases hs hx h256 (Or.inl h1)).2
      have e1 : (evaluateHOLFiniteState s (.ite (.cmp .notEqual (lv (nm "x")) (cw 0)) JL .skip)).1 = none := h1
      have e2 : (evaluateHOLFiniteState s (.ite (.cmp .notEqual (lv (nm "x")) (cw 0)) JL .skip)).2 = s := hst
      simp only [e1, e2]
      intro h
      have := (cost_assign (σ := σ) (X := guestCtx) .local (nm "i") (.op .add [lv (nm "i"), cw 1])) s hs
        (by rcases h with h | h <;> rw [h] <;> simp [Good])
      omega
  | some r =>
      have e1 : (evaluateHOLFiniteState s (.ite (.cmp .notEqual (lv (nm "x")) (cw 0)) JL .skip)).1 = some r := h1
      simp only [e1]
      intro h
      have := (itCases hs hx h256 (by rw [h1]; rcases h with h | h <;> simp_all)).1
      rw [h1] at this; cases this

theorem ob_costN : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
    ((evaluateHOLFiniteState s OB).1 = none ∨ (evaluateHOLFiniteState s OB).1 = some .continue) →
    s.clock ≤ (evaluateHOLFiniteState s OB).2.clock + 0 ∧ InCtx (evaluateHOLFiniteState s OB).2 guestCtx := by
  intro s hs hto
  refine ⟨?_, inCtx_eval hs OB⟩
  revert hto
  unfold OB
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec _ _ _ _)]
  dsimp only
  split
  · intro h; rcases h with h | h <;> simp at h
  · rename_i v hv
    split
    · intro hto
      obtain ⟨X, rfl, h256⟩ := ev_xe hv
      have hx : (setVarHOLFinite (nm "x") (.val (.word X)) s).locals.lookup (nm "x") = some (.val (.word X)) := by
        simp [setVarHOLFinite, FUPDATE]
      have := or_costN (s := setVarHOLFinite (nm "x") (.val (.word X)) s) hs hx h256 (by simpa using hto)
      simpa [setVarHOLFinite] using this
    · intro h; rcases h with h | h <;> simp at h

/-! ## The exiting iteration: the bit search makes at most 8 iterations -/

def JJ (t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ J : BitVec 64, t.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ 8

def jμ (t : PanSemStateFiniteExact 64 σ) : Nat :=
  match t.locals.lookup (nm "j") with
  | some (.val (.word J)) => 8 - J.toNat
  | _ => 0

theorem jb_steps : Steps σ (nm "j") (· + BitVec.ofNat 64 1) JB :=
  InitECandidate.Solver.CopyS.stepsKB_sound _ _ _ (by decide)

theorem jw_cond {t : PanSemStateFiniteExact 64 σ} {J : BitVec 64}
    (hj : t.locals.lookup (nm "j") = some (.val (.word J))) (hJ8 : J.toNat ≤ 8)
    (hc : CondTrue t (.cmp .less (lv (nm "j")) (cw 8))) : J.toNat < 8 := by
  obtain ⟨w, hw, hw0⟩ := hc
  obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
  rw [ev_lv, hj] at hx1; cases hx1
  rw [ev_cw] at hy1; cases hy1
  rw [slt_iff hJ8] at hxy
  simpa using hxy

theorem jw_cost : Inv.CostP σ guestCtx JJ JW (8 * (0 + 1)) := by
  have hJB : Cost σ guestCtx JB 0 :=
    (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by simp)
  refine AcceptedExactWhileCost.costP_while_exact jμ 8 (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost hJB) ?_ ?_ ?_ ?_
  · intro s _ ⟨⟨J, hj, hJ8⟩, hc⟩ _ hexit
    have hlt := jw_cond hj hJ8 hc
    have hst := jb_steps (σ := σ) s J hj (by rcases hexit with h | h <;> simp [h])
    refine ⟨J + BitVec.ofNat 64 1, hst, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  · intro s _ ⟨J, hj, hJ8⟩ _
    simp only [jμ, hj]; omega
  · intro s _ ⟨J, hj, hJ8⟩ hc
    have hlt := jw_cond hj hJ8 hc
    simp only [jμ, hj]; omega
  · intro k s _ ⟨⟨J, hj, hJ8⟩, hc, hk⟩ _ hexit
    have hlt := jw_cond hj hJ8 hc
    have hst := jb_steps (σ := σ) s J hj (by rcases hexit with h | h <;> simp [h])
    simp only [jμ, hj] at hk
    simp only [jμ, hst]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]
    omega

theorem jl_cost : Cost σ guestCtx JL 8 := by
  refine Inv.cost_of_costP_true (Inv.costP_dec fun s _ _ v hv _ => ?_)
  rw [ev_cw] at hv; cases hv
  refine (jw_cost.pre ?_).mono (by decide)
  rintro t _ rfl
  exact ⟨BitVec.ofNat 64 0, by simp [setVarHOLFinite, FUPDATE], by decide⟩

theorem ob_cost : Cost σ guestCtx OB 8 :=
  cost_dec ((cost_seq (cost_ite jl_cost cost_skip) (cost_assign _ _ _)).mono (by simp))

/-! ## The outer loop and `htab_first_diff` -/

theorem ob_steps : Steps σ (nm "i") (· + BitVec.ofNat 64 1) OB :=
  steps_dec (by decide) (steps_seq_right (keepsB_sound _ ITEO (by decide)) (noContB_sound ITEO (by decide))
    (InitECandidate.Solver.CopyS.steps_addK (nm "i") 1))

theorem ow_cost : Cost σ guestCtx OW ((InitECandidate.Solver.CopyS.Lw + 1) * (0 + 1) + (8 + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hSize⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by omega
  refine Cost.mono (cost_while_addr2 (addrOf (lv (nm "a")) (nm "i")) lo (L + alignSlack 64) 1
    (by rw [alignSlack_64] at hLs ⊢; omega) ob_costN ob_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨v, hv, -⟩ := InitECandidate.Solver.HtFd.dec_completes hc
    obtain ⟨x, y, hx, -, -⟩ := InitECandidate.Solver.Spec.Inv.ev_op2_inv hv
    obtain ⟨w, hw, hhit⟩ := ev_loadByte_hit hx
    have haddr := eval_addr _ (by decide : isBase (nm "i") (lv (nm "a") : ExpHOL 64) = true) hw
    refine ⟨w, haddr, hit_offset hdom hLs (ht.2.1 ▸ hhit), BitVec.ofNat 64 1, by decide, by decide, ?_⟩
    have hv' := haddr
    unfold addrOf at hv'
    cases hidx : wordLocal t (nm "i") with
    | none => rw [hidx] at hv'; split at hv' <;> simp_all
    | some v =>
      have hlocal := wordLocal_some hidx
      have hn := ob_steps (σ := σ) t v hlocal hc
      exact addrOf_step haddr hlocal hn (baseKept (by decide) hc)
  · unfold InitECandidate.Solver.CopyS.Lw
    rw [alignSlack_64] at hLs ⊢
    omega

abbrev fdP : Nat := (InitECandidate.Solver.CopyS.Lw + 1) * (0 + 1) + (8 + 1) + 0

theorem fdP_eq : fdP = 34359738386 := by decide

theorem fd_cost : CalleeCost σ guestCtx (nm "htab_first_diff") fdP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_fd] at h
  have : actual = fdBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact cost_dec (cost_seq ow_cost (cost_return _))

end InitECandidate.Solver.Walk

#print axioms InitECandidate.Solver.Walk.fd_cost
