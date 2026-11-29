import InitECandidate.Solver.Pair.ParseG1
import InitECandidate.Solver.HtFd.Cost

/-!
# The pairing pair loop is bounded by the memory domain

`while i <+ n_pairs { var chunk = pairs + i * 192; e1 = bn254_parse_g1(chunk, g1); … }`: a completed
iteration's `bn254_parse_g1` call returned, so it read `chunk = pairs + 192 i` (`Pair.pg_spec`), a
mapped address moving by 192 per iteration (`cost_while_addr`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def plBody (k : ProgHOL 64) : ProgHOL 64 :=
  .dec (nm "chunk") .one (.op .add [.var .local (nm "pairs"), .panop .mul [.var .local (nm "i"), cw 192]])
    (.decCall (nm "e1") .one (nm "bn254_parse_g1") [.var .local (nm "chunk"), .var .local (nm "g1")] k)

theorem pl_hit (k : ProgHOL 64) (B I : BitVec 64) :
    Hoare σ guestCtx (fun t => t.locals.lookup (nm "pairs") = some (.val (.word B)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I))) (plBody k)
      (fun _ _ => Hit guestCtx.memaddrs (B + I * BitVec.ofNat 64 192)) := by
  unfold plBody
  refine hoare_dec fun t _ ⟨hB, hI⟩ v hv _ => ?_
  have he := ev_add2 (show ev t (.var .local (nm "pairs")) = _ from hB)
    (ev_mul2 (show ev t (.var .local (nm "i")) = _ from hI) (ev_cw t 192))
  rw [he] at hv
  cases hv
  refine hoare_decCallS (pg_spec guestCtx_code) ?_
  intro s _ hs vs hvs callee v' st hR _ _
  subst hs
  obtain ⟨va, vb, rfl, ha, -⟩ := InitECandidate.Solver.Spec.Inv.evs_two_inv hvs
  change (setVarHOLFinite (nm "chunk") _ t).locals.lookup (nm "chunk") = _ at ha
  rw [lk_set_self] at ha
  cases ha
  have hit := hR v' rfl (B + I * BitVec.ofNat 64 192) rfl
  exact hoare_const fun _ _ => hit

def plAddr (t : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal t (nm "pairs"), wordLocal t (nm "i") with
  | some R, some I => some (R + I * BitVec.ofNat 64 192)
  | _, _ => none

theorem cost_while_pl {c : ExpHOL 64} {k : ProgHOL 64} {B : Nat}
    (hb : Cost σ guestCtx (plBody k) B)
    (hsteps : stepsB (nm "i") true (plBody k) = true)
    (hkeeps : keepsB (nm "pairs") (plBody k) = true) :
    Cost σ guestCtx (.while c (plBody k)) ((2 ^ 35 + 9) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addr plAddr lo (L + alignSlack 64) 192
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hR0 : ∃ R, t.locals.lookup (nm "pairs") = some (.val (.word R)) := by
      unfold plBody Completes at hc
      revert hc
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.dec _ _ _ _)]
      dsimp only
      split
      · intro h; rcases h with h | h <;> simp at h
      · rename_i v hv
        intro _
        obtain ⟨x, y, hx, -, -⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hv
        exact ⟨x, hx⟩
    have hI0 : ∃ I, t.locals.lookup (nm "i") = some (.val (.word I)) := by
      unfold plBody Completes at hc
      revert hc
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.dec _ _ _ _)]
      dsimp only
      split
      · intro h; rcases h with h | h <;> simp at h
      · rename_i v hv
        intro _
        obtain ⟨x, y, -, hy, -⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hv
        obtain ⟨a, b, ha, -, -⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
        exact ⟨a, ha⟩
    obtain ⟨R, hR⟩ := hR0
    obtain ⟨I, hI⟩ := hI0
    have htr : Tracked (evaluateHOLFiniteState t (plBody k)).1 := by
      rcases hc with h | h <;> rw [h] <;> trivial
    have hm := pl_hit (σ := σ) k R I t ht ⟨hR, hI⟩ htr
    have hw : plAddr t = some (R + I * BitVec.ofNat 64 192) := by
      unfold plAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * BitVec.ofNat 64 192, hw, hit_offset hdom hLs hm,
      BitVec.ofNat 64 192, by decide, by decide, ?_⟩
    have hI' := stepsB_sound (σ := σ) (nm "i") true _ hsteps t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "pairs") _ hkeeps t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold plAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

#print axioms cost_while_pl

end InitECandidate.Solver.Pair
