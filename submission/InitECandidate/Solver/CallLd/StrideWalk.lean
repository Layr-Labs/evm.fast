import InitECandidate.Solver.CallLd.Walk2
import InitECandidate.Solver.Bnm.StrideHit

/-! Charge mapped read and write slots by their full stride during SSZ hashing. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

private def strideBudget (width : BitVec 64) (bodyCost : Nat) : Nat :=
  ((2 ^ 35 + 8 + (width.toNat - 1)) / width.toNat + 1) * (bodyCost + 1)

def strideCost (tb : MlS → Option Nat) : ProgHOL 64 → Option Nat
  | .seq a b => (strideCost tb a).bind fun x => (strideCost tb b).map (x + ·)
  | .dec _ _ _ b => strideCost tb b
  | .decCall _ _ f _ k => (tb f).bind fun bf => (strideCost tb k).map (1 + bf + ·)
  | .while c body =>
      match wdHit? body with
      | some (base, i, w) =>
          if 1 ≤ w.toNat ∧ w.toNat ≤ 4096 ∧ stepsB i true body = true ∧ keepsB base body = true then
            (strideCost tb body).map (strideBudget w)
          else costS tb (.while c body)
      | none =>
          match callLd? body with
          | some (_, base, i, w, _, _) =>
              if 1 ≤ w.toNat ∧ w.toNat ≤ 4096 ∧ stepsB i true body = true ∧ keepsB base body = true then
                (strideCost tb body).map (strideBudget w)
              else costS tb (.while c body)
          | none => costS tb (.while c body)
  | p => costS tb p

theorem strideCost_sound {tb : MlS → Option Nat} (htb : TblSound σ guestCtx tb) :
    ∀ (p : ProgHOL 64) (B : Nat), strideCost tb p = some B → Cost σ guestCtx p B
  | .seq a b, B, h => by
      simp only [strideCost, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
      obtain ⟨x, hx, y, hy, rfl⟩ := h
      exact cost_seq (strideCost_sound htb a x hx) (strideCost_sound htb b y hy)
  | .dec _ _ _ b, B, h => by
      simp only [strideCost] at h
      exact cost_dec (strideCost_sound htb b B h)
  | .decCall _ _ f _ k, B, h => by
      simp only [strideCost, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
      obtain ⟨bf, hf, y, hy, rfl⟩ := h
      exact cost_decCall (htb f bf hf) (strideCost_sound htb k y hy)
  | .while c body, B, h => by
      simp only [strideCost] at h
      split at h
      · rename_i base i w hm
        split at h
        · rename_i hcond
          obtain ⟨h1, h2, h3, h4⟩ := hcond
          simp only [Option.map_eq_some_iff] at h
          obtain ⟨b, hb, rfl⟩ := h
          have hbody := strideCost_sound htb body b hb
          obtain ⟨a, tail, rfl⟩ := wdHit?_eq hm
          exact Bnm.cost_while_hitK h1 h2 hbody wd_hits h3 h4
        · exact costS_sound htb _ _ h
      · split at h
        · rename_i f base i w rest tail hm
          split at h
          · rename_i hcond
            obtain ⟨h1, h2, h3, h4⟩ := hcond
            simp only [Option.map_eq_some_iff] at h
            obtain ⟨b, hb, rfl⟩ := h
            have hbody := strideCost_sound htb body b hb
            rw [callLd?_eq hm] at hbody h3 h4 ⊢
            refine Bnm.cost_while_hitK h1 h2 hbody (σ := σ) ?_ h3 h4
            intro t ht hc
            obtain ⟨r, n, hr, hn, hmem⟩ := cBody_hit hc
            exact ⟨r, n, hr, hn, Or.inl (ht.2.1 ▸ hmem)⟩
          · exact costS_sound htb _ _ h
        · exact costS_sound htb _ _ h
  | .skip, B, h => costS_sound htb _ _ h
  | .assign _ _ _, B, h => costS_sound htb _ _ h
  | .primitive _ _ _, B, h => costS_sound htb _ _ h
  | .store _ _, B, h => costS_sound htb _ _ h
  | .store32 _ _, B, h => costS_sound htb _ _ h
  | .storeByte _ _, B, h => costS_sound htb _ _ h
  | .ite _ _ _, B, h => costS_sound htb _ _ h
  | .break, B, h => costS_sound htb _ _ h
  | .continue, B, h => costS_sound htb _ _ h
  | .call _ _ _, B, h => costS_sound htb _ _ h
  | .extCall _ _ _ _ _, B, h => costS_sound htb _ _ h
  | .raise _ _, B, h => costS_sound htb _ _ h
  | .return _, B, h => costS_sound htb _ _ h
  | .shMemLoad _ _ _ _, B, h => costS_sound htb _ _ h
  | .shMemStore _ _ _, B, h => costS_sound htb _ _ h
  | .tick, B, h => costS_sound htb _ _ h
  | .annot _ _, B, h => costS_sound htb _ _ h

end InitECandidate.Solver.CallLd

#print axioms InitECandidate.Solver.CallLd.strideCost_sound
