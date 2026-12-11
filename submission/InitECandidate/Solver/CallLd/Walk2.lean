import InitECandidate.Solver.CallLd.Walk
import InitECandidate.Solver.CallLd.FrameHit
import InitECandidate.Solver.Bnm.StrideHit

/-!
# Stride-aware cost walk for payload hashing

`costS2 tb p` recognizes the existing strided call-argument loads and loops
whose first call writes a withdrawal root. A completed iteration hits its
mapped input or output slot. The bound divides the memory span by the stride.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-- Recognize `htr_withdrawal(a, base + i * w); tail`. -/
def wdHit? : ProgHOL 64 → Option (MlS × MlS × BitVec 64)
  | .seq (.call (some (none, none)) f [_, .op .add [.var .local base, .panop .mul [.var .local i, .const w]]]) _ =>
      if f = nm "htr_withdrawal" then some (base, i, w) else none
  | _ => none

private def strideBudget (width : BitVec 64) (bodyCost : Nat) : Nat :=
  ((2 ^ 35 + 8 + (width.toNat - 1)) / width.toNat + 1) * (bodyCost + 1)

def costS2 (tb : MlS → Option Nat) : ProgHOL 64 → Option Nat
  | .seq a b => (costS2 tb a).bind fun x => (costS2 tb b).map (x + ·)
  | .dec _ _ _ b => costS2 tb b
  | .decCall _ _ f _ k => (tb f).bind fun bf => (costS2 tb k).map (1 + bf + ·)
  | .while c body =>
      match wdHit? body with
      | some (base, i, w) =>
          if 1 ≤ w.toNat ∧ w.toNat ≤ 4096 ∧ stepsB i true body = true ∧ keepsB base body = true then
            (costS2 tb body).map (strideBudget w)
          else costS tb (.while c body)
      | none =>
          match callLd? body with
          | some (_, base, i, w, _, _) =>
              if 1 ≤ w.toNat ∧ w.toNat ≤ 4096 ∧ stepsB i true body = true ∧ keepsB base body = true then
                (costS2 tb body).map (strideBudget w)
              else costS tb (.while c body)
          | none => costS tb (.while c body)
  | p => costS tb p

theorem wd_hits {a : ExpHOL 64} {base i : MlS} {w : BitVec 64} {tail : ProgHOL 64} :
    Bnm.HitsAt (σ := σ) base i w.toNat
      (.seq (.call (some (none, none)) (nm "htr_withdrawal")
        [a, .op .add [.var .local base, .panop .mul [.var .local i, .const w]]]) tail) := by
  intro t ht hc
  let G : Prop := ∃ R I : BitVec 64, t.locals.lookup base = some (.val (.word R)) ∧
      t.locals.lookup i = some (.val (.word I)) ∧ Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 w.toNat)
  have H : Hoare σ guestCtx (fun s => s = t)
      (.seq (.call (some (none, none)) (nm "htr_withdrawal")
        [a, .op .add [.var .local base, .panop .mul [.var .local i, .const w]]]) tail)
      (fun r _ => r = none ∨ r = some .continue → G) := by
    refine hoare_seq (R := fun r _ => r = none ∧ G) ?_ (fun _ _ _ hr _ h => absurd h.1 hr)
      (fun _ _ hp _ _ => hp.2)
    refine hoare_callD (FrameHit.frame_spec MemSafe.Aw.code_htr_withdrawal (by decide)) ?_
    intro s _ hs vs hvs _ v _ hR _
    subst hs
    refine ⟨rfl, ?_⟩
    obtain ⟨v1, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
    obtain ⟨v2, vs2, rfl, h2, -⟩ := Spec.evs_cons_inv h1
    obtain ⟨x, y, hx, hy, rfl⟩ := Spec.Inv.ev_add2_inv h2
    obtain ⟨p, q, hp, hq, hpq⟩ := Spec.Inv.ev_mul2_inv hy
    have hq' : q = w := by
      have : ev s (.const w) = some (.val (.word w)) := rfl
      rw [this] at hq
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hq
      exact hq.symm
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hpq
    subst hq' hpq
    refine ⟨x, p, hx, hp, ?_⟩
    rw [BitVec.ofNat_toNat, BitVec.setWidth_eq]
    exact hR v rfl _ rfl
  exact H t ht rfl (by rcases hc with h | h <;> rw [h] <;> trivial) hc

theorem wdHit?_eq {b : ProgHOL 64} {base i : MlS} {w : BitVec 64} (h : wdHit? b = some (base, i, w)) :
    ∃ a tail, b = .seq (.call (some (none, none)) (nm "htr_withdrawal")
      [a, .op .add [.var .local base, .panop .mul [.var .local i, .const w]]]) tail := by
  unfold wdHit? at h
  split at h
  · rename_i f a base' i' w' tail
    split at h
    · rename_i hf
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl, rfl⟩ := h
      subst hf
      exact ⟨a, tail, rfl⟩
    · cases h
  · cases h

theorem costS2_sound {tb : MlS → Option Nat} (htb : TblSound σ guestCtx tb) :
    ∀ (p : ProgHOL 64) (B : Nat), costS2 tb p = some B → Cost σ guestCtx p B
  | .seq a b, B, h => by
      simp only [costS2, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
      obtain ⟨x, hx, y, hy, rfl⟩ := h
      exact cost_seq (costS2_sound htb a x hx) (costS2_sound htb b y hy)
  | .dec _ _ _ b, B, h => by
      simp only [costS2] at h
      exact cost_dec (costS2_sound htb b B h)
  | .decCall _ _ f _ k, B, h => by
      simp only [costS2, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
      obtain ⟨bf, hf, y, hy, rfl⟩ := h
      exact cost_decCall (htb f bf hf) (costS2_sound htb k y hy)
  | .while c body, B, h => by
      simp only [costS2] at h
      split at h
      · rename_i base i w hm
        split at h
        · rename_i hcond
          obtain ⟨h1, h2, h3, h4⟩ := hcond
          simp only [Option.map_eq_some_iff] at h
          obtain ⟨b, hb, rfl⟩ := h
          have hbody := costS2_sound htb body b hb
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
            have hbody := costS2_sound htb body b hb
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

#print axioms InitECandidate.Solver.CallLd.costS2_sound
