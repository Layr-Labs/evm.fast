import InitECandidate.Solver.HtFd.Cost

/-!
# Loops whose body starts with a call with a strided word-load argument

`while c { f(lds 1 (base + i * k), …); rest }` where the body steps `i` by one and keeps `base`: a
completed call evaluated its arguments, so the mapped address `base + i * k` was loaded, and it moves
by `k` per iteration. With `1 ≤ k ≤ 4096` the loop runs at most `2 ^ 35 + 9` iterations.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-- A normally completed call evaluated its argument list. -/
theorem call_args {t : PanSemStateFiniteExact 64 σ} {f : MlS} {args : List (ExpHOL 64)}
    (h : (evaluateHOLFiniteState t (.call (some (none, none)) f args)).1 = none) :
    ∃ vs, evs t args = some vs := by
  revert h
  rw [evaluateHOLFiniteState_eq_evaluate_def t (.call _ f _)]
  dsimp only
  split
  · intro h; simp at h
  · rename_i values hvals
    intro _
    exact ⟨values, hvals⟩

def cBody (f base i : MlS) (k : Nat) (rest : List (ExpHOL 64)) (tail : ProgHOL 64) : ProgHOL 64 :=
  .seq (.call (some (none, none)) f
    (.load .one (.op .add [.var .local base, .panop .mul [.var .local i, cw k]]) :: rest)) tail

def strideAddr (base i : MlS) (k : Nat) (t : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal t base, wordLocal t i with
  | some R, some I => some (R + I * BitVec.ofNat 64 k)
  | _, _ => none

theorem cBody_hit {t : PanSemStateFiniteExact 64 σ} {f base i : MlS} {k : Nat}
    {rest : List (ExpHOL 64)} {tail : ProgHOL 64} (hc : Completes t (cBody f base i k rest tail)) :
    ∃ R I : BitVec 64, t.locals.lookup base = some (.val (.word R)) ∧
      t.locals.lookup i = some (.val (.word I)) ∧ t.memaddrs (R + I * BitVec.ofNat 64 k) := by
  unfold cBody at hc
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc
  obtain ⟨vs, hvs⟩ := call_args h1
  obtain ⟨v1, vs1, rfl, hv1, -⟩ := evs_cons_inv hvs
  simp only [ev, evalHOLExact] at hv1
  split at hv1
  · split at hv1
    · rename_i w hw
      have hw' : ev t (.op .add [.var .local base, .panop .mul [.var .local i, cw k]]) =
          some (.val (.word w)) := hw
      obtain ⟨x0, y0, hx, hy, hxy⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw'
      obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
      rw [ev_cw] at hb
      cases hb
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab hxy
      subst hab
      refine ⟨x0, a, hx, ha, ?_⟩
      rw [memLoadHOLExact] at hv1
      split at hv1
      · rename_i hd
        rw [hxy] at hd
        exact hd
      · simp at hv1
    · simp at hv1
  · simp at hv1

theorem cost_while_callld {c : ExpHOL 64} {f base i : MlS} {k : Nat} {rest : List (ExpHOL 64)}
    {tail : ProgHOL 64} {B : Nat} (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx (cBody f base i k rest tail) B)
    (hsteps : stepsB i true (cBody f base i k rest tail) = true)
    (hkeeps : keepsB base (cBody f base i k rest tail) = true) :
    Cost σ guestCtx (.while c (cBody f base i k rest tail)) ((2 ^ 35 + 9) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  refine Cost.mono (cost_while_addr (strideAddr base i k) lo (L + alignSlack 64) k
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := cBody_hit hc
    have hw : strideAddr base i k t = some (R + I * BitVec.ofNat 64 k) := by
      unfold strideAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * BitVec.ofNat 64 k, hw, hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm)),
      BitVec.ofNat 64 k, by omega, by omega, ?_⟩
    have hI' := stepsB_sound (σ := σ) i true _ hsteps t I hI hc
    have hR' := keepsB_sound (σ := σ) base _ hkeeps t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
    simp
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

#print axioms cost_while_callld

end InitECandidate.Solver.CallLd
