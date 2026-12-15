import InitECandidate.Solver.Improvements.RetReplay
import InitECandidate.Solver.Spec.RlpValidate

/-!
# `priceX`: `RetReplay.priceR` with return-or-skip guards and exclusive `if x == k` chains

Two refinements of `RetReplay.priceR` (which prices `if c { …; return }; q` as `max` of the branch and `q`):

* **return-or-skip guards** (`rs`): `if c1 { if c2 { …; return } }` either returns or completes normally from the
  unchanged entry state, so `p; q` with such a `p` is priced as `max` of the two as well (`cost_seq_rs`);
* **exclusive chains** (`isChain4`): `if x == k1 { a1 }; if x == k2 { a2 }; if x == k3 { a3 }; if x == k4 { a4 }; r`
  with pairwise distinct constants and branches that keep the local `x`: at most one branch runs, so the chain is
  priced as `max a1 a2 a3 a4 + r` instead of the sum (`cost_chain4`).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.TxAl.PriceX
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. Return-or-skip guards -/

/-- `p` is `if c { a }` with `a` always returning or itself such a guard. -/
def rs : ProgHOL 64 → Bool
  | .ite _ a b => (match b with | .skip => true | _ => false) && (InitECandidate.Solver.Fe.nf a || rs a)
  | _ => false

theorem rs_none : ∀ (p : ProgHOL 64), rs p = true → ∀ s : PanSemStateFiniteExact 64 σ,
    (evaluateHOLFiniteState s p).1 = none → (evaluateHOLFiniteState s p).2 = s
  | .ite c a b, h, s => by
      cases b <;> simp only [rs, Bool.false_and, Bool.false_eq_true] at h
      simp only [Bool.true_and] at h
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)]
      dsimp only
      split
      · split
        · intro _; rw [evaluateHOLFiniteState_skip]
        · intro hn
          rcases Bool.or_eq_true_iff.mp h with h | h
          · exact absurd hn (InitECandidate.Solver.Fe.nf_sound a h s)
          · exact rs_none a h s hn
      · intro hn; simp at hn
  | .seq .., h, _ | .dec .., h, _ | .decCall .., h, _ | .skip, h, _ | .assign .., h, _
  | .primitive .., h, _ | .store .., h, _ | .store32 .., h, _ | .storeByte .., h, _ | .while .., h, _
  | .break, h, _ | .continue, h, _ | .call .., h, _ | .extCall .., h, _ | .raise .., h, _
  | .return .., h, _ | .shMemLoad .., h, _ | .shMemStore .., h, _ | .tick, h, _ | .annot .., h, _ => by
      simp [rs] at h

/-- `p; q` with `p` a return-or-skip guard: the cost of `p` or of `q`, not both. -/
theorem cost_seq_rs {p q : ProgHOL 64} {Bp Bq : Nat}
    (hp : Cost σ guestCtx p Bp) (hr : rs p = true) (hq : Cost σ guestCtx q Bq) :
    Cost σ guestCtx (.seq p q) (max Bp Bq) := by
  intro s hs hto
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p q)] at hto ⊢
  dsimp only at hto ⊢
  cases h1 : (evaluateHOLFiniteState s p).1 with
  | none =>
      simp only [h1] at hto ⊢
      have he := rs_none p hr s h1
      rw [he] at hto ⊢
      obtain ⟨h2, h3⟩ := hq s hs hto
      exact ⟨by omega, h3⟩
  | some r =>
      simp only [h1] at hto ⊢
      obtain ⟨h2, h3⟩ := hp s hs (by rw [h1]; exact hto)
      exact ⟨by omega, h3⟩

/-! ## 2. Exclusive `if x == k` chains -/

open Classical in
/-- `if x == k { a }` from a state where `x ↦ v`: the branch only runs when `v = k`. -/
theorem costP_iteEq {x : MlS} {k : BitVec 64} {a : ProgHOL 64} {B : Nat} (v : Option (ValueHOL 64))
    (ha : Cost σ guestCtx a B) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup x = v)
      (.ite (.cmp .equal (.var .local x) (.const k)) a .skip)
      (if v = some (.val (.word k)) then B else 0) := by
  have hmax := Inv.costP_ite (σ := σ) (P := fun s => s.locals.lookup x = v) (X := guestCtx)
    (c := .cmp .equal (.var .local x) (.const k)) (a := a) (b := .skip)
    (Ba := if v = some (.val (.word k)) then B else 0) (Bb := 0) ?_
    (Inv.costP_of_cost (σ := σ) cost_skip)
  · simpa using hmax
  · intro s hs ⟨hv, w, hw, hw0⟩ hg
    obtain ⟨xx, yy, hx, hy, hxy⟩ := cmp_true hw hw0
    have hk : ev s (.const k : ExpHOL 64) = some (.val (.word k)) := rfl
    rw [hk] at hy
    cases hy
    have hxe : xx = k := equal_true hxy
    subst hxe
    have hx' : s.locals.lookup x = some (.val (.word xx)) := hx
    rw [hv] at hx'
    rw [if_pos hx']
    exact (Inv.costP_of_cost (P := fun _ => True) ha) s hs trivial hg

theorem hoare_keeps {x : MlS} {p : ProgHOL 64} (v : Option (ValueHOL 64)) (hk : Keeps σ x p) :
    Hoare σ guestCtx (fun s => s.locals.lookup x = v) p (fun r t => r = none → t.locals.lookup x = v) := by
  intro s _ hv _ hn
  rw [hk s (Or.inl hn), hv]

open Classical in
/-- The exclusive chain. -/
theorem cost_chain4 {x : MlS} {k1 k2 k3 k4 : BitVec 64} {a1 a2 a3 a4 r : ProgHOL 64}
    {B1 B2 B3 B4 Br : Nat}
    (h1 : Cost σ guestCtx a1 B1) (h2 : Cost σ guestCtx a2 B2) (h3 : Cost σ guestCtx a3 B3)
    (h4 : Cost σ guestCtx a4 B4) (hr : Cost σ guestCtx r Br)
    (n12 : k1 ≠ k2) (n13 : k1 ≠ k3) (n14 : k1 ≠ k4) (n23 : k2 ≠ k3) (n24 : k2 ≠ k4) (n34 : k3 ≠ k4)
    (c1 : keepsB x a1 = true) (c2 : keepsB x a2 = true) (c3 : keepsB x a3 = true) (c4 : keepsB x a4 = true) :
    Cost σ guestCtx
      (.seq (.ite (.cmp .equal (.var .local x) (.const k1)) a1 .skip)
        (.seq (.ite (.cmp .equal (.var .local x) (.const k2)) a2 .skip)
          (.seq (.ite (.cmp .equal (.var .local x) (.const k3)) a3 .skip)
            (.seq (.ite (.cmp .equal (.var .local x) (.const k4)) a4 .skip) r))))
      (max B1 (max B2 (max B3 B4)) + Br) := by
  apply Inv.cost_of_costP_true
  refine Inv.CostP.pre (P := fun s => ∃ v, s.locals.lookup x = v) ?_ (fun s _ _ => ⟨_, rfl⟩)
  refine Inv.costP_exists fun v => ?_
  have k1' : Keeps σ x (.ite (.cmp .equal (.var .local x) (.const k1)) a1 .skip) :=
    keepsB_sound x _ (by simp [keepsB, c1])
  have k2' : Keeps σ x (.ite (.cmp .equal (.var .local x) (.const k2)) a2 .skip) :=
    keepsB_sound x _ (by simp [keepsB, c2])
  have k3' : Keeps σ x (.ite (.cmp .equal (.var .local x) (.const k3)) a3 .skip) :=
    keepsB_sound x _ (by simp [keepsB, c3])
  have k4' : Keeps σ x (.ite (.cmp .equal (.var .local x) (.const k4)) a4 .skip) :=
    keepsB_sound x _ (by simp [keepsB, c4])
  have hc := Inv.costP_seq (costP_iteEq v h1) (hoare_keeps v k1')
    (Inv.costP_seq (costP_iteEq v h2) (hoare_keeps v k2')
      (Inv.costP_seq (costP_iteEq v h3) (hoare_keeps v k3')
        (Inv.costP_seq (costP_iteEq v h4) (hoare_keeps v k4')
          (Inv.costP_of_cost (P := fun s => s.locals.lookup x = v) hr))))
  refine hc.mono ?_
  by_cases e1 : v = some (.val (.word k1))
  · have e2 : ¬ v = some (.val (.word k2)) := by rw [e1]; simpa using n12
    have e3 : ¬ v = some (.val (.word k3)) := by rw [e1]; simpa using n13
    have e4 : ¬ v = some (.val (.word k4)) := by rw [e1]; simpa using n14
    simp only [if_pos e1, if_neg e2, if_neg e3, if_neg e4]; omega
  · by_cases e2 : v = some (.val (.word k2))
    · have e3 : ¬ v = some (.val (.word k3)) := by rw [e2]; simpa using n23
      have e4 : ¬ v = some (.val (.word k4)) := by rw [e2]; simpa using n24
      simp only [if_neg e1, if_pos e2, if_neg e3, if_neg e4]; omega
    · by_cases e3 : v = some (.val (.word k3))
      · have e4 : ¬ v = some (.val (.word k4)) := by rw [e3]; simpa using n34
        simp only [if_neg e1, if_neg e2, if_pos e3, if_neg e4]; omega
      · simp only [if_neg e1, if_neg e2, if_neg e3]
        split <;> omega

/-- Recognizes `if x == k1 { a1 }; if x == k2 { a2 }; if x == k3 { a3 }; if x == k4 { a4 }; r` (as `a`, `b`). -/
def isChain4 : ProgHOL 64 → ProgHOL 64 → Bool
  | .ite (.cmp .equal (.var .local x1) (.const k1)) a1 .skip,
    .seq (.ite (.cmp .equal (.var .local x2) (.const k2)) a2 .skip)
      (.seq (.ite (.cmp .equal (.var .local x3) (.const k3)) a3 .skip)
        (.seq (.ite (.cmp .equal (.var .local x4) (.const k4)) a4 .skip) _)) =>
    decide (x2 = x1) && decide (x3 = x1) && decide (x4 = x1) &&
      decide (k1 ≠ k2) && decide (k1 ≠ k3) && decide (k1 ≠ k4) && decide (k2 ≠ k3) && decide (k2 ≠ k4) &&
      decide (k3 ≠ k4) && keepsB x1 a1 && keepsB x1 a2 && keepsB x1 a3 && keepsB x1 a4
  | _, _ => false

theorem isChain4_spec {a b : ProgHOL 64} (h : isChain4 a b = true) :
    ∃ x k1 k2 k3 k4 a1 a2 a3 a4 r,
      a = .ite (.cmp .equal (.var .local x) (.const k1)) a1 .skip ∧
      b = .seq (.ite (.cmp .equal (.var .local x) (.const k2)) a2 .skip)
        (.seq (.ite (.cmp .equal (.var .local x) (.const k3)) a3 .skip)
          (.seq (.ite (.cmp .equal (.var .local x) (.const k4)) a4 .skip) r)) ∧
      k1 ≠ k2 ∧ k1 ≠ k3 ∧ k1 ≠ k4 ∧ k2 ≠ k3 ∧ k2 ≠ k4 ∧ k3 ≠ k4 ∧
      keepsB x a1 = true ∧ keepsB x a2 = true ∧ keepsB x a3 = true ∧ keepsB x a4 = true := by
  unfold isChain4 at h
  split at h
  · simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨rfl, rfl⟩, rfl⟩, n12⟩, n13⟩, n14⟩, n23⟩, n24⟩, n34⟩, c1⟩, c2⟩, c3⟩, c4⟩ := h
    exact ⟨_, _, _, _, _, _, _, _, _, _, rfl, rfl, n12, n13, n14, n23, n24, n34, c1, c2, c3, c4⟩
  · simp at h

/-- The chain's price over `RetReplay.priceR` (branches and tail). -/
def chainPrice (st : TblState) : ProgHOL 64 → ProgHOL 64 → Option Nat
  | .ite _ a1 _, .seq (.ite _ a2 _) (.seq (.ite _ a3 _) (.seq (.ite _ a4 _) r)) =>
    match RetReplay.priceR st a1, RetReplay.priceR st a2, RetReplay.priceR st a3, RetReplay.priceR st a4,
      RetReplay.priceR st r with
    | some b1, some b2, some b3, some b4, some br => some (max b1 (max b2 (max b3 b4)) + br)
    | _, _, _, _, _ => none
  | _, _ => none

/-! ## 3. The analyzer -/

def priceX (st : TblState) : ProgHOL 64 → Option Nat
  | .seq a b =>
      if isChain4 a b then chainPrice st a b else
      match priceX st a, priceX st b with
      | some x, some y => some (if rs a then max x y else x + y)
      | _, _ => none
  | .ite c a b =>
      match priceX st a, priceX st b with
      | some x, some y => some (max x y)
      | _, _ => none
  | .dec _ _ _ b => priceX st b
  | .decCall _ _ f _ k =>
      match st.1.lookup f, priceX st k with
      | some bf, some y => some (1 + bf + y)
      | _, _ => none
  | .skip => RetReplay.priceR st .skip
  | .assign k n e => RetReplay.priceR st (.assign k n e)
  | .primitive n o a => RetReplay.priceR st (.primitive n o a)
  | .store a v => RetReplay.priceR st (.store a v)
  | .store32 a v => RetReplay.priceR st (.store32 a v)
  | .storeByte a v => RetReplay.priceR st (.storeByte a v)
  | .while c b => RetReplay.priceR st (.while c b)
  | .break => RetReplay.priceR st .break
  | .continue => RetReplay.priceR st .continue
  | .call i f a => RetReplay.priceR st (.call i f a)
  | .extCall f a b c d => RetReplay.priceR st (.extCall f a b c d)
  | .raise e v => RetReplay.priceR st (.raise e v)
  | .return v => RetReplay.priceR st (.return v)
  | .shMemLoad o k n a => RetReplay.priceR st (.shMemLoad o k n a)
  | .shMemStore o a v => RetReplay.priceR st (.shMemStore o a v)
  | .tick => RetReplay.priceR st .tick
  | .annot t x => RetReplay.priceR st (.annot t x)

theorem chainPrice_sound {st : TblState} (hs : StateSound σ guestCtx st) {a b : ProgHOL 64} {B : Nat}
    (hc : isChain4 a b = true) (h : chainPrice st a b = some B) : Cost σ guestCtx (.seq a b) B := by
  obtain ⟨x, k1, k2, k3, k4, a1, a2, a3, a4, r, rfl, rfl, n12, n13, n14, n23, n24, n34, c1, c2, c3, c4⟩ :=
    isChain4_spec hc
  simp only [chainPrice] at h
  rcases e1 : RetReplay.priceR st a1 with _ | b1 <;> rcases e2 : RetReplay.priceR st a2 with _ | b2 <;>
    rcases e3 : RetReplay.priceR st a3 with _ | b3 <;> rcases e4 : RetReplay.priceR st a4 with _ | b4 <;>
    rcases er : RetReplay.priceR st r with _ | br <;> simp only [e1, e2, e3, e4, er, reduceCtorEq] at h
  simp only [Option.some.injEq] at h
  subst h
  exact cost_chain4 (RetReplay.priceR_sound hs _ _ e1) (RetReplay.priceR_sound hs _ _ e2)
    (RetReplay.priceR_sound hs _ _ e3) (RetReplay.priceR_sound hs _ _ e4) (RetReplay.priceR_sound hs _ _ er)
    n12 n13 n14 n23 n24 n34 c1 c2 c3 c4

theorem priceX_sound {st : TblState} (hs : StateSound σ guestCtx st) :
    ∀ (p : ProgHOL 64) (B : Nat), priceX st p = some B → Cost σ guestCtx p B
  | .seq a b, B, h => by
      by_cases hc : isChain4 a b = true
      · simp only [priceX, if_pos hc] at h
        exact chainPrice_sound hs hc h
      · simp only [priceX, hc, Bool.false_eq_true, if_false] at h
        rcases ha : priceX st a with _ | x <;> rcases hb : priceX st b with _ | y <;>
          simp only [ha, hb, reduceCtorEq] at h
        simp only [Option.some.injEq] at h
        subst h
        have hA := priceX_sound hs a x ha
        have hB := priceX_sound hs b y hb
        by_cases hr : rs a = true
        · rw [if_pos hr]
          exact cost_seq_rs hA hr hB
        · rw [if_neg hr]
          exact cost_seq hA hB
  | .ite c a b, B, h => by
      simp only [priceX] at h
      rcases ha : priceX st a with _ | x <;> rcases hb : priceX st b with _ | y <;>
        simp only [ha, hb, reduceCtorEq] at h
      simp only [Option.some.injEq] at h
      subst h
      exact cost_ite (priceX_sound hs a x ha) (priceX_sound hs b y hb)
  | .dec _ _ _ b, B, h => by
      simp only [priceX] at h
      exact cost_dec (priceX_sound hs b B h)
  | .decCall _ _ f _ k, B, h => by
      simp only [priceX] at h
      rcases hf : st.1.lookup f with _ | bf <;> rcases hk : priceX st k with _ | y <;>
        simp only [hf, hk, reduceCtorEq] at h
      simp only [Option.some.injEq] at h
      subst h
      exact cost_decCall (calleeCost_of_tbl hs.1 hf) (priceX_sound hs k y hk)
  | .skip, B, h | .assign _ _ _, B, h | .primitive _ _ _, B, h | .store _ _, B, h
  | .store32 _ _, B, h | .storeByte _ _, B, h | .while _ _, B, h | .break, B, h
  | .continue, B, h | .call _ _ _, B, h | .extCall _ _ _ _ _, B, h | .raise _ _, B, h
  | .return _, B, h | .shMemLoad _ _ _ _, B, h | .shMemStore _ _ _, B, h | .tick, B, h
  | .annot _ _, B, h => RetReplay.priceR_sound hs _ B (by simpa only [priceX] using h)

theorem callee_costX {st : TblState} {p : Entry} {B : Nat}
    (hs : StateSound σ guestCtx st) (hi : Installed p) (hp : priceX st p.2.2 = some B) :
    CalleeCost σ guestCtx p.1 B := by
  intro vs body callee shape hLookup
  obtain ⟨params, hCode⟩ := lookupCode_some hLookup
  obtain ⟨ret, hi⟩ := hi
  rw [guestCtx_code, hi] at hCode
  have he : body = p.2.2 := (congrArg (fun row => row.2.1) (Option.some.inj hCode)).symm
  rw [he]
  exact priceX_sound hs _ _ hp

end InitECandidate.Solver.TxAl.PriceX

#print axioms InitECandidate.Solver.TxAl.PriceX.callee_costX
