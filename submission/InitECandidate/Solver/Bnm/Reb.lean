import InitECandidate.Solver.Bnm.CopySrc
import InitECandidate.Solver.Bnm.Rule

/-!
# `rlp_encode_bytes`: a returning call with length `≥ 2` read its source

`rlp_encode_bytes(dst, src, n)` returns early only when `n = 1`; otherwise it writes the header and calls
`memcpy(dst + h, src, n)`, which read `src` (`SortAddr.memcpy_src_spec`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

def rebBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "n")) ((cw 1))) (ProgHOL.dec (nm "b") .one (ExpHOL.loadByte (ExpHOL.var .local (nm "src"))) (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "b")) ((cw 128))) (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.var .local (nm "dst")) (ExpHOL.var .local (nm "b"))) (ProgHOL.return ((cw 1)))) (ProgHOL.skip))) (ProgHOL.skip)) (ProgHOL.decCall (nm "h") .one (nm "rlp_write_header") [ExpHOL.var .local (nm "dst"), (cw 128), ExpHOL.var .local (nm "n")] (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "dst"), ExpHOL.var .local (nm "h")], ExpHOL.var .local (nm "src"), ExpHOL.var .local (nm "n")]) (ProgHOL.return (ExpHOL.op .add [ExpHOL.var .local (nm "h"), ExpHOL.var .local (nm "n")]))))

def rebParams : List (MlS × ShapeHOL) := [(nm "dst", .one), (nm "src", .one), (nm "n", .one)]

theorem code_reb : guestCode (nm "rlp_encode_bytes") = some (rebParams, rebBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_encode_bytes = (nm "rlp_encode_bytes", rebParams, rebBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 122) (by decide)) ⟨_, rfl⟩ h

def RebHit (X : Ctx 64) (vs : List (ValueHOL 64)) : Prop :=
  ∀ S N : BitVec 64, vs[1]? = some (.val (.word S)) → vs[2]? = some (.val (.word N)) →
    2 ≤ N.toNat → Hit X.memaddrs S

theorem reb_body (hC : X.code.lookup = guestCode) (S N : BitVec 64) (hN : 2 ≤ N.toNat) :
    Hoare σ X (fun s => s.locals.lookup (nm "src") = some (.val (.word S)) ∧
      s.locals.lookup (nm "n") = some (.val (.word N))) rebBody
      (fun r _ => ∀ v, r = some (.returned v) → Hit X.memaddrs S) := by
  unfold rebBody
  refine hoare_seq (R := fun r t => r = none ∧ t.locals.lookup (nm "src") = some (.val (.word S)) ∧
      t.locals.lookup (nm "n") = some (.val (.word N))) ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_ite ?_ ?_
    · rintro s hs ⟨⟨-, hn⟩, w, hw, hne⟩
      exfalso
      obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
      rw [show ev s (ExpHOL.var .local (nm "n")) = _ from hn] at hx
      rw [ev_cw] at hy
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy hxy
      subst hx hy
      apply hne
      rw [hxy]
      have : N ≠ BitVec.ofNat 64 1 := by
        intro e; rw [e] at hN; simp at hN
      simp [wordCmpHOL, this]
    · exact hoare_skip fun s _ ⟨h, _⟩ => ⟨rfl, h⟩
  · refine hoare_decCallS (funSpec_true (σ := σ) (X := X) _) ?_
    rintro s _ ⟨-, hs, hn⟩ vs _ callee v st _ _ _
    refine hoare_seq (R := fun r _ => r = none ∧ Hit X.memaddrs S) ?_
      (fun r _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callD (SortAddr.memcpy_src_spec hC) ?_
      intro t _ ht vs' hvs' callee' v' st' hR _
      obtain ⟨a, rest, rfl, -, hrest⟩ := evs_cons_inv hvs'
      obtain ⟨b, rest2, rfl, hb, hrest2⟩ := evs_cons_inv hrest
      obtain ⟨c, rest3, rfl, hc, hrest3⟩ := evs_cons_inv hrest2
      rw [evs_nil] at hrest3
      cases hrest3
      subst ht
      have hsrc : (setVarHOLFinite (nm "h") v { st with locals := s.locals }).locals.lookup (nm "src") =
          some (.val (.word S)) := by rw [lk_set_ne _ _ (by decide)]; exact hs
      have hnn : (setVarHOLFinite (nm "h") v { st with locals := s.locals }).locals.lookup (nm "n") =
          some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn
      have hb' : ev (setVarHOLFinite (nm "h") v { st with locals := s.locals })
          (ExpHOL.var .local (nm "src")) = some (.val (.word S)) := hsrc
      have hc' : ev (setVarHOLFinite (nm "h") v { st with locals := s.locals })
          (ExpHOL.var .local (nm "n")) = some (.val (.word N)) := hnn
      rw [hb'] at hb
      rw [hc'] at hc
      cases hb; cases hc
      exact ⟨rfl, hR v' rfl S N rfl rfl (by omega)⟩
    · exact hoare_return fun t _ h _ _ _ _ => h.2

theorem reb_spec (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "rlp_encode_bytes") (fun vs _ r _ => ∀ v, r = .returned v → RebHit X vs) := by
  intro vs body callee rs hl s hs hloc r hr v hrv S N h1 h2 hN
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, hCc⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at h1 h2
  subst h1 h2
  exact reb_body (σ := σ) (X := X) hC S N hN s hs ⟨by rw [hloc]; exact hB, by rw [hloc]; exact hCc⟩
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

#print axioms reb_spec

end InitECandidate.Solver.Bnm
