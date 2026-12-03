import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Fe.Nf

/-!
# `priceR`: the replay analyzer with returning branches priced as alternatives

`CompactCostReplay.price` (the table analyzer `costA`) prices `if c { …; return … }; q` as the sum of the branch and
of `q`, although a run that takes the branch never reaches `q`. `priceR` walks the `seq` / `dec` / `decCall` / `ite`
spine of a body and prices such a statement as `max` of the branch and the rest (`cost_seq_iteRet'`); every other
statement is priced by `CompactCostReplay.price` over the same table, and a `decCall` by its table row.
-/

set_option autoImplicit false

namespace RetReplay
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

theorem ite_ret_none {c : ExpHOL 64} {a : ProgHOL 64} (ha : InitECandidate.Solver.Fe.nf a = true)
    {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s (.ite c a .skip)).1 = none) :
    (evaluateHOLFiniteState s (.ite c a .skip)).2 = s := by
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)]
  dsimp only
  split
  · split
    · intro _; rw [evaluateHOLFiniteState_skip]
    · intro hn; exact absurd hn (InitECandidate.Solver.Fe.nf_sound a ha s)
  · intro hn; simp at hn

/-- `if c { a }; q` with `a` always returning: the cost of the `ite` or of `q`, not both. -/
theorem cost_seq_iteRet' {c : ExpHOL 64} {a q : ProgHOL 64} {Ba Bq : Nat}
    (hi : Cost σ guestCtx (.ite c a .skip) Ba) (hnf : InitECandidate.Solver.Fe.nf a = true)
    (hq : Cost σ guestCtx q Bq) :
    Cost σ guestCtx (.seq (.ite c a .skip) q) (max Ba Bq) := by
  intro s hs hto
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c a .skip) q)] at hto ⊢
  dsimp only at hto ⊢
  cases h1 : (evaluateHOLFiniteState s (.ite c a .skip)).1 with
  | none =>
      simp only [h1] at hto ⊢
      have he := ite_ret_none hnf h1
      rw [he] at hto ⊢
      obtain ⟨h2, h3⟩ := hq s hs hto
      exact ⟨by omega, h3⟩
  | some r =>
      simp only [h1] at hto ⊢
      obtain ⟨h2, h3⟩ := hi s hs (by rw [h1]; exact hto)
      exact ⟨by omega, h3⟩

/-- `p` is `if c { a }` with `a` always returning. -/
def retIte : ProgHOL 64 → Bool
  | .ite _ a .skip => InitECandidate.Solver.Fe.nf a
  | _ => false

theorem retIte_spec {p : ProgHOL 64} (h : retIte p = true) :
    ∃ c a, p = .ite c a .skip ∧ InitECandidate.Solver.Fe.nf a = true := by
  cases p with
  | ite c a b =>
      cases b <;> simp [retIte] at h
      exact ⟨c, a, rfl, h⟩
  | _ => simp [retIte] at h

def priceR (st : TblState) : ProgHOL 64 → Option Nat
  | .seq a b =>
      match priceR st a, priceR st b with
      | some x, some y => some (if retIte a then max x y else x + y)
      | _, _ => none
  | .ite c a b =>
      match priceR st a, priceR st b with
      | some x, some y => some (max x y)
      | _, _ => none
  | .dec _ _ _ b => priceR st b
  | .decCall _ _ f _ k =>
      match st.1.lookup f, priceR st k with
      | some bf, some y => some (1 + bf + y)
      | _, _ => none
  | .skip => CompactCostReplay.price st .skip
  | .assign k n e => CompactCostReplay.price st (.assign k n e)
  | .primitive n o a => CompactCostReplay.price st (.primitive n o a)
  | .store a v => CompactCostReplay.price st (.store a v)
  | .store32 a v => CompactCostReplay.price st (.store32 a v)
  | .storeByte a v => CompactCostReplay.price st (.storeByte a v)
  | .while c b => CompactCostReplay.price st (.while c b)
  | .break => CompactCostReplay.price st .break
  | .continue => CompactCostReplay.price st .continue
  | .call i f a => CompactCostReplay.price st (.call i f a)
  | .extCall f a b c d => CompactCostReplay.price st (.extCall f a b c d)
  | .raise e v => CompactCostReplay.price st (.raise e v)
  | .return v => CompactCostReplay.price st (.return v)
  | .shMemLoad o k n a => CompactCostReplay.price st (.shMemLoad o k n a)
  | .shMemStore o a v => CompactCostReplay.price st (.shMemStore o a v)
  | .tick => CompactCostReplay.price st .tick
  | .annot t x => CompactCostReplay.price st (.annot t x)

theorem priceR_sound {st : TblState} (hs : StateSound σ guestCtx st) :
    ∀ (p : ProgHOL 64) (B : Nat), priceR st p = some B → Cost σ guestCtx p B
  | .seq a b, B, h => by
      simp only [priceR] at h
      rcases ha : priceR st a with _ | x <;> rcases hb : priceR st b with _ | y <;>
        simp only [ha, hb] at h
      · cases h
      · cases h
      · cases h
      · simp only [Option.some.injEq] at h
        subst h
        have hA := priceR_sound hs a x ha
        have hB := priceR_sound hs b y hb
        by_cases hr : retIte a = true
        · rw [if_pos hr]
          obtain ⟨c, a1, rfl, hnf⟩ := retIte_spec hr
          exact cost_seq_iteRet' hA hnf hB
        · rw [if_neg hr]
          exact cost_seq hA hB
  | .ite c a b, B, h => by
      simp only [priceR] at h
      rcases ha : priceR st a with _ | x <;> rcases hb : priceR st b with _ | y <;>
        simp only [ha, hb] at h
      · cases h
      · cases h
      · cases h
      · simp only [Option.some.injEq] at h
        subst h
        exact cost_ite (priceR_sound hs a x ha) (priceR_sound hs b y hb)
  | .dec _ _ _ b, B, h => by
      simp only [priceR] at h
      exact cost_dec (priceR_sound hs b B h)
  | .decCall _ _ f _ k, B, h => by
      simp only [priceR] at h
      rcases hf : st.1.lookup f with _ | bf <;> rcases hk : priceR st k with _ | y <;>
        simp only [hf, hk] at h
      · cases h
      · cases h
      · cases h
      · simp only [Option.some.injEq] at h
        subst h
        exact cost_decCall (calleeCost_of_tbl hs.1 hf) (priceR_sound hs k y hk)
  | .skip, B, h | .assign _ _ _, B, h | .primitive _ _ _, B, h | .store _ _, B, h
  | .store32 _ _, B, h | .storeByte _ _, B, h | .while _ _, B, h | .break, B, h
  | .continue, B, h | .call _ _ _, B, h | .extCall _ _ _ _ _, B, h | .raise _ _, B, h
  | .return _, B, h | .shMemLoad _ _ _ _, B, h | .shMemStore _ _ _, B, h | .tick, B, h
  | .annot _ _, B, h => CompactCostReplay.program_cost hs h

theorem callee_costR {st : TblState} {p : Entry} {B : Nat}
    (hs : StateSound σ guestCtx st) (hi : Installed p) (hp : priceR st p.2.2 = some B) :
    CalleeCost σ guestCtx p.1 B := by
  intro vs body callee shape hLookup
  obtain ⟨params, hCode⟩ := lookupCode_some hLookup
  obtain ⟨ret, hi⟩ := hi
  rw [guestCtx_code, hi] at hCode
  have he : body = p.2.2 := (congrArg (fun row => row.2.1) (Option.some.inj hCode)).symm
  rw [he]
  exact priceR_sound hs _ _ hp

end RetReplay

#print axioms RetReplay.callee_costR
