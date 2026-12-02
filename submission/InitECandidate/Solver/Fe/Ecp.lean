import InitECandidate.Solver.Fe.Mul

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def sA : ProgHOL 64 := match b_fe_sqr with | .seq (.ite _ a _) _ => a | p => p
def sK : ProgHOL 64 := match b_fe_sqr with | .seq _ k => k | p => p

theorem e_sqr : b_fe_sqr = .seq (.ite (cEq 12) sA .skip) sK := rfl

theorem fld_eq_true {s : PanSemStateFiniteExact 64 σ} {F : BitVec 64} {k : Nat}
    (hF : s.locals.lookup fldN = some (.val (.word F))) {w : BitVec 64}
    (h : ev s (cEq k) = some (.val (.word w))) (hw : w ≠ 0) : F = BitVec.ofNat 64 k := by
  rw [cEq, ev_cmp (show ev s (ExpHOL.var .local fldN) = some (.val (.word F)) from hF) (ev_cw s k)] at h
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h
  by_contra hne
  have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .equal F (BitVec.ofNat 64 k) = false := by
    simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, hne]
  rw [this] at h
  exact hw (by rw [← h]; rfl)

abbrev mulP : Nat := max 3 0 + (max 21 0 + 0)

theorem fe_sqr_body : Inv.CostP σ guestCtx F12 b_fe_sqr (max 0 0 + ((1 + mulP + 0) + 0)) := by
  rw [e_sqr]
  refine Inv.costP_seq (R := F12) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
  · rintro s _ ⟨⟨F, hF, h1, h2⟩, w, hw, hw0⟩ _
    have := fld_eq_true hF hw hw0
    subst this
    exfalso
    have : (BitVec.ofNat 64 12).toNat = 12 := by decide
    omega
  · intro s _ h _ hn
    obtain ⟨-, hs⟩ := ite_ret_false (by decide_cbv) hn
    rw [hs]; exact h
  · refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD fe_mul_c ?_) (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    intro s _ h vs hvs callee
    exact fld_pre h hvs rfl

theorem fe_sqr_c : Inv.CalleeCostP σ guestCtx (nm "fe_sqr") PreF (max 0 0 + ((1 + mulP + 0) + 0)) :=
  callee_of code_fe_sqr ⟨by decide, rfl⟩ fe_sqr_body

def listF : List (MlS × Nat) :=
  [(nm "fe_add", (2 + 1) * (4 + 1) + 0), (nm "fe_sub", (2 + 1) * (4 + 1) + 0), (nm "fe_neg", (2 + 1) * (3 + 1) + 0),
   (nm "fe_mul_small", (2 + 1) * (578 + 1) + 0), (nm "fe_mul", mulP), (nm "fe_sqr", max 0 0 + ((1 + mulP + 0) + 0))]

theorem lookup_mem1 {f : MlS} {B : Nat} : ∀ {l : List (MlS × Nat)}, l.lookup f = some B → (f, B) ∈ l
  | [], h => by simp at h
  | (a, b) :: t, h => by
    simp only [List.lookup] at h
    split at h
    · rename_i hab
      simp only [Option.some.injEq] at h
      subst h
      have : f = a := by simpa using hab
      subst this
      exact List.mem_cons_self
    · exact List.mem_cons_of_mem _ (lookup_mem1 h)

def ListOk (σ : Type) (l : List (MlS × Nat)) : Prop := ∀ p ∈ l, Inv.CalleeCostP σ guestCtx p.1 PreF p.2

theorem lookup_ok {l : List (MlS × Nat)} (hl : ListOk σ l) :
    ∀ f B, l.lookup f = some B → Inv.CalleeCostP σ guestCtx f PreF B :=
  fun f B h => hl (f, B) (lookup_mem1 h)

theorem listF_ok : ListOk σ listF := by
  intro p hp
  simp only [listF, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl | rfl | rfl
  · exact fe_add_c
  · exact fe_sub_c
  · exact fe_neg_c
  · exact fe_mul_small_c
  · exact fe_mul_c
  · exact fe_sqr_c

def tC1 (g : MlS) : Option Nat := listF.lookup g

theorem tC1_sound : ∀ f B, tC1 f = some B → Inv.CalleeCostP σ guestCtx f PreF B := lookup_ok listF_ok

end InitECandidate.Solver.Fe
