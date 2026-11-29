import InitECandidate.Solver.Bnm.Rwh

/-!
# Loops that append 32-byte strings with `rlp_encode_bytes`

`while c { w = rlp_encode_bytes(t, src, 32); t = t + w; j = j + 1 }`: a completed iteration's call returned, so
it wrote the mapped byte at `t` and returned `33` (`Bnm.reb_spec3`); `t` advances by exactly 33. The address `t`
therefore moves through the bounded memory domain, and the loop runs at most `2 ^ 35 + 9` times
(`cost_while_addr`), whatever `src` is.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def tlCall (src : ExpHOL 64) : ProgHOL 64 :=
  .call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes") [.var .local (nm "t"), src, cw 32]

def tlBody (src : ExpHOL 64) : ProgHOL 64 :=
  .seq (tlCall src) (.seq (.assign .local (nm "t") (.op .add [.var .local (nm "t"), .var .local (nm "w")]))
    (.assign .local (nm "j") (.op .add [.var .local (nm "j"), cw 1])))

theorem tl_post (src : ExpHOL 64) (t0 : PanSemStateFiniteExact 64 σ) :
    Hoare σ guestCtx (fun s => s = t0) (tlBody src)
      (fun r s' => r = none → ∃ T : BitVec 64, t0.locals.lookup (nm "t") = some (.val (.word T)) ∧
        Hit guestCtx.memaddrs T ∧ s'.locals.lookup (nm "t") = some (.val (.word (T + (1 + BitVec.ofNat 64 32))))) := by
  unfold tlBody
  refine hoare_seq (R := fun r s1 => r = none ∧ ∃ T : BitVec 64, t0.locals.lookup (nm "t") = some (.val (.word T)) ∧
      Hit guestCtx.memaddrs T ∧ s1.locals.lookup (nm "t") = some (.val (.word T)) ∧
      s1.locals.lookup (nm "w") = some (.val (.word (1 + BitVec.ofNat 64 32)))) ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
  · unfold tlCall
    refine hoare_callA (reb_spec3 guestCtx_code) ?_
    intro s _ hst vs hvs callee v st hR _ _
    subst hst
    obtain ⟨a, r1, rfl, ha, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3
    cases h3
    rw [ev_cw] at hc
    cases hc
    obtain ⟨D, hD, rfl, hit⟩ := hR v rfl (BitVec.ofNat 64 32) rfl (by decide) (by decide)
    simp only [List.getElem?_cons_zero, Option.some.injEq] at hD
    subst hD
    have ht0 : s.locals.lookup (nm "t") = some (.val (.word D)) := ha
    refine ⟨rfl, D, ht0, hit, ?_, ?_⟩
    · show (setVarHOLFinite (nm "w") _ { st with locals := s.locals }).locals.lookup _ = _
      rw [TxAl.lk_setVar_ne (by decide)]; exact ht0
    · show (setVarHOLFinite (nm "w") _ { st with locals := s.locals }).locals.lookup _ = _
      exact lk_set_self _ _ _
  · refine hoare_seq (R := fun r s2 => r = none ∧ ∃ T : BitVec 64, t0.locals.lookup (nm "t") = some (.val (.word T)) ∧
        Hit guestCtx.memaddrs T ∧ s2.locals.lookup (nm "t") = some (.val (.word (T + (1 + BitVec.ofNat 64 32))))) ?_
        (fun r _ _ hr _ h => absurd h.1 hr) ?_
    · refine InitECandidate.Solver.Spec.hoare_assign fun s _ ⟨_, T, h0, hit, hT, hW⟩ v hv _ => ⟨rfl, T, h0, hit, ?_⟩
      have e1 : ev s (ExpHOL.var .local (nm "t")) = some (.val (.word T)) := hT
      have e2 : ev s (ExpHOL.var .local (nm "w")) = some (.val (.word (1 + BitVec.ofNat 64 32))) := hW
      rw [ev_add2 e1 e2] at hv
      cases hv
      exact lk_set_self _ _ _
    · refine InitECandidate.Solver.Spec.hoare_assign fun s _ ⟨_, T, h0, hit, hT⟩ v _ _ => fun _ => ⟨T, h0, hit, ?_⟩
      rw [TxAl.lk_setVar_ne (by decide)]; exact hT

theorem cost_while_tl {c : ExpHOL 64} {src : ExpHOL 64} {B : Nat} (hb : Cost σ guestCtx (tlBody src) B) :
    Cost σ guestCtx (.while c (tlBody src)) ((2 ^ 35 + 9) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addr (fun s => wordLocal s (nm "t")) lo (L + alignSlack 64) 33
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hnc : NoCont σ (tlBody src) :=
      noCont_seq (noCont_call (fun _ _ _ _ h => by cases h))
        (noCont_seq (noCont_assign _ _ _) (noCont_assign _ _ _))
    have hn : (evaluateHOLFiniteState t (tlBody src)).1 = none := by
      rcases hc with h | h
      · exact h
      · exact absurd h (hnc t)
    obtain ⟨T, h0, hit, h1⟩ := tl_post (σ := σ) src t t ht rfl (by rw [hn]; trivial) hn
    refine ⟨T, by simp [wordLocal, h0], hit_offset hdom hLs hit, 1 + BitVec.ofNat 64 32, by decide, by decide, ?_⟩
    simp [wordLocal, h1]
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

#print axioms cost_while_tl

end InitECandidate.Solver.Bnm
