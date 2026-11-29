import InitECandidate.Solver.CallLd.Rule
import InitECandidate.Solver.Spec.P256Fold
import InitECandidate.Solver.SourceCost.LoopExtra.Arith.GuestPure
import InitECandidate.Solver.SourceCost.Shards.All

/-!
# A structural cost walk with the strided-call loop rule

`costS tb p`: sequences add, binders pass through, `var x = f(…)` adds `1 + tb f`, a loop whose body is
`f(lds 1 (base + i·k), …); rest` (with `1 ≤ k ≤ 4096`, `i` stepped by one, `base` kept) costs
`(2 ^ 35 + 9)·(costS body + 1)` (`CallLd.cost_while_callld`), and every other statement is priced by
the table analyzer over `tb`. Sound for every sound table `tb` (`costS_sound`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-- The analyzer over a table `tb`, with the accepted effect sets. -/
def costG (tb : MlS → Option Nat) (p : ProgHOL 64) : Option Nat :=
  costA tb (fun g => Shards.finalState.2.1.contains g)
    (fun g => (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g)) p

theorem costG_sound {tb : MlS → Option Nat} (htb : TblSound σ guestCtx tb) {p : ProgHOL 64} {B : Nat}
    (h : costG tb p = some B) : Cost σ guestCtx p B := by
  obtain ⟨-, hef, hefz⟩ := Shards.finalState_sound_guest (σ := σ)
  have hefz' : ∀ g, (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costA_sound htb hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

/-- Recognize `f(lds 1 (base + i * w), …); tail`. -/
def callLd? : ProgHOL 64 → Option (MlS × MlS × MlS × BitVec 64 × List (ExpHOL 64) × ProgHOL 64)
  | .seq (.call (some (none, none)) f
      (.load .one (.op .add [.var .local base, .panop .mul [.var .local i, .const w]]) :: rest)) tail =>
      some (f, base, i, w, rest, tail)
  | _ => none

theorem callLd?_eq {b : ProgHOL 64} {f base i : MlS} {w : BitVec 64} {rest : List (ExpHOL 64)}
    {tail : ProgHOL 64} (h : callLd? b = some (f, base, i, w, rest, tail)) :
    b = cBody f base i w.toNat rest tail := by
  unfold callLd? at h
  split at h
  · simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩ := h
    simp [cBody, cw]
  · cases h

def costS (tb : MlS → Option Nat) : ProgHOL 64 → Option Nat
  | .seq a b => (costS tb a).bind fun x => (costS tb b).map (x + ·)
  | .dec _ _ _ b => costS tb b
  | .decCall _ _ f _ k => (tb f).bind fun bf => (costS tb k).map (1 + bf + ·)
  | .while c body =>
      match callLd? body with
      | some (_, base, i, w, _, _) =>
          if 1 ≤ w.toNat ∧ w.toNat ≤ 4096 ∧ stepsB i true body = true ∧ keepsB base body = true then
            (costS tb body).map fun b => (2 ^ 35 + 9) * (b + 1)
          else costG tb (.while c body)
      | none => costG tb (.while c body)
  | p => costG tb p

theorem costS_sound {tb : MlS → Option Nat} (htb : TblSound σ guestCtx tb) :
    ∀ (p : ProgHOL 64) (B : Nat), costS tb p = some B → Cost σ guestCtx p B
  | .seq a b, B, h => by
      simp only [costS, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
      obtain ⟨x, hx, y, hy, rfl⟩ := h
      exact cost_seq (costS_sound htb a x hx) (costS_sound htb b y hy)
  | .dec _ _ _ b, B, h => by
      simp only [costS] at h
      exact cost_dec (costS_sound htb b B h)
  | .decCall _ _ f _ k, B, h => by
      simp only [costS, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
      obtain ⟨bf, hf, y, hy, rfl⟩ := h
      exact cost_decCall (htb f bf hf) (costS_sound htb k y hy)
  | .while c body, B, h => by
      simp only [costS] at h
      split at h
      · rename_i f base i w rest tail hm
        split at h
        · rename_i hcond
          obtain ⟨h1, h2, h3, h4⟩ := hcond
          simp only [Option.map_eq_some_iff] at h
          obtain ⟨b, hb, rfl⟩ := h
          have hbody := costS_sound htb body b hb
          have e := callLd?_eq hm
          rw [e] at hbody h3 h4 ⊢
          exact cost_while_callld h1 h2 hbody h3 h4
        · exact costG_sound htb h
      · exact costG_sound htb h
  | .skip, B, h => costG_sound htb h
  | .assign _ _ _, B, h => costG_sound htb h
  | .primitive _ _ _, B, h => costG_sound htb h
  | .store _ _, B, h => costG_sound htb h
  | .store32 _ _, B, h => costG_sound htb h
  | .storeByte _ _, B, h => costG_sound htb h
  | .ite _ _ _, B, h => costG_sound htb h
  | .break, B, h => costG_sound htb h
  | .continue, B, h => costG_sound htb h
  | .call _ _ _, B, h => costG_sound htb h
  | .extCall _ _ _ _ _, B, h => costG_sound htb h
  | .raise _ _, B, h => costG_sound htb h
  | .return _, B, h => costG_sound htb h
  | .shMemLoad _ _ _ _, B, h => costG_sound htb h
  | .shMemStore _ _ _, B, h => costG_sound htb h
  | .tick, B, h => costG_sound htb h
  | .annot _ _, B, h => costG_sound htb h

#print axioms costS_sound

end InitECandidate.Solver.CallLd
