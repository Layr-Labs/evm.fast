import InitECandidate.Solver.Divm.BnModB

/-! `nf p`: `p` ends in `return` on every path through `seq` / `dec` / `decCall` / `ite`, so it never completes
normally (`nf_sound`). -/

set_option autoImplicit false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def nf : ProgHOL 64 → Bool
  | .return _ => true
  | .seq _ b => nf b
  | .dec _ _ _ b => nf b
  | .decCall _ _ _ _ k => nf k
  | .ite _ a b => nf a && nf b
  | _ => false

theorem nf_sound : ∀ (p : ProgHOL 64), nf p = true → ∀ s : PanSemStateFiniteExact 64 σ,
    (evaluateHOLFiniteState s p).1 ≠ none
  | .return e, _, s => InitECandidate.Solver.Divm.ret_ne_none s e
  | .seq a b, h, s => by
      intro hn
      exact nf_sound b h _ (InitECandidate.Solver.Divm.seq_none_right hn)
  | .dec x sh e b, h, s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e b)]
      dsimp only
      split
      · simp
      · split
        · intro hn
          exact nf_sound b h _ (by simpa using hn)
        · simp
  | .decCall rn sh f args k, h, s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
      dsimp only
      repeat' split
      all_goals first
        | (simp; done)
        | (intro hn; exact nf_sound k h _ (by simpa using hn))
        | skip
  | .ite c a b, h, s => by
      simp only [nf, Bool.and_eq_true] at h
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]
      dsimp only
      split
      · split
        · exact nf_sound b h.2 s
        · exact nf_sound a h.1 s
      · simp
  | .skip, h, _ | .break, h, _ | .continue, h, _ | .tick, h, _ | .annot _ _, h, _ | .assign _ _ _, h, _
  | .primitive _ _ _, h, _ | .store _ _, h, _ | .store32 _ _, h, _ | .storeByte _ _, h, _
  | .extCall _ _ _ _ _, h, _ | .raise _ _, h, _ | .shMemLoad _ _ _ _, h, _ | .shMemStore _ _ _, h, _
  | .while _ _, h, _ | .call _ _ _, h, _ => by simp [nf] at h

end InitECandidate.Solver.Fe
