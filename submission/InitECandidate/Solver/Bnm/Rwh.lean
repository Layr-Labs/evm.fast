import InitECandidate.Solver.Bnm.Reb

/-!
# Short RLP headers: `rlp_write_header` and `rlp_encode_bytes` return their length and write `dst`

`rlp_write_header(dst, base, n)` with `n ≤ 55` stores the header byte at `dst` and returns `1` (`rwh_spec`);
`rlp_encode_bytes(dst, src, n)` with `2 ≤ n ≤ 55` writes that header and copies `n` bytes, returning `1 + n`
(`reb_spec2`). A loop `w = rlp_encode_bytes(t, …, 32); t = t + w` therefore advances `t` by exactly 33 per
iteration while writing the mapped byte at `t`.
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

def rwhBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 55)) (ExpHOL.var .local (nm "n"))) (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.var .local (nm "dst")) (ExpHOL.op .add [ExpHOL.var .local (nm "base"), ExpHOL.var .local (nm "n")])) (ProgHOL.return ((cw 1)))) (ProgHOL.skip)) (ProgHOL.decCall (nm "ll") .one (nm "rlp_be_len") [ExpHOL.var .local (nm "n")] (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.var .local (nm "dst")) (ExpHOL.op .add [ExpHOL.var .local (nm "base"), (cw 55), ExpHOL.var .local (nm "ll")])) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "rlp_put_be") [ExpHOL.op .add [ExpHOL.var .local (nm "dst"), (cw 1)], ExpHOL.var .local (nm "n"), ExpHOL.var .local (nm "ll")]) (ProgHOL.return (ExpHOL.op .add [(cw 1), ExpHOL.var .local (nm "ll")])))))

def rwhParams : List (MlS × ShapeHOL) := [(nm "dst", .one), (nm "base", .one), (nm "n", .one)]

theorem code_rwh : guestCode (nm "rlp_write_header") = some (rwhParams, rwhBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_write_header = (nm "rlp_write_header", rwhParams, rwhBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 120) (by decide)) ⟨_, rfl⟩ h

theorem rwh_body (D N : BitVec 64) (hN : N.toNat ≤ 55) :
    Hoare σ X (fun s => s.locals.lookup (nm "dst") = some (.val (.word D)) ∧
      s.locals.lookup (nm "n") = some (.val (.word N))) rwhBody
      (fun r _ => ∀ v, r = some (.returned v) → v = .val (.word 1) ∧ Hit X.memaddrs D) := by
  unfold rwhBody
  refine hoare_seq (R := fun r _ => r ≠ none ∧ ∀ v, r = some (.returned v) → v = .val (.word 1) ∧ Hit X.memaddrs D)
    ?_ (fun r _ _ _ _ h => h.2) ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_seq (R := fun r _ => r = none ∧ Hit X.memaddrs D) ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
      · refine SortAddr.hoare_storeByte_hit fun s hs ⟨⟨hd, _⟩, _⟩ w hw hm m => ⟨rfl, ?_⟩
        have hd' : ev s (ExpHOL.var .local (nm "dst")) = some (.val (.word D)) := hd
        rw [hd'] at hw; cases hw
        exact Or.inr (hs.2.1 ▸ hm)
      · exact hoare_return fun s _ h v hv => ⟨by simp, fun v' hv' => by
          cases hv'; rw [ev_cw] at hv; cases hv; exact ⟨rfl, h.2⟩⟩
    · intro s _ ⟨⟨_, hn⟩, hc⟩ _
      exfalso
      obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hc
      rw [ev_cw] at hx
      have hn' : ev s (ExpHOL.var .local (nm "n")) = some (.val (.word N)) := hn
      rw [hn'] at hy
      cases hx; cases hy
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
      have : wordCmpHOL .notLower (BitVec.ofNat 64 55) N = true := by
        simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat]; simp; omega
      rw [this] at hxy
      simp at hxy
  · intro s _ h
    exact absurd rfl h.1

theorem rwh_spec (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "rlp_write_header") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ D B N : BitVec 64, vs = [.val (.word D), .val (.word B), .val (.word N)] → N.toNat ≤ 55 →
        v = .val (.word 1) ∧ Hit X.memaddrs D) := by
  intro vs body callee rs hl s hs hloc r hr v hrv D B N hvs hN
  rw [hC] at hl
  obtain ⟨rfl, -, A, B', C, rfl, -, -, -, hA, -, hCc⟩ :=
    lookupCode_three code_rwh (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  exact rwh_body (X := X) D N hN s hs ⟨by rw [hloc]; exact hA, by rw [hloc]; exact hCc⟩
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

#print axioms rwh_spec

theorem reb_body2 (hC : X.code.lookup = guestCode) (D N : BitVec 64) (hN : 2 ≤ N.toNat) (hN' : N.toNat ≤ 55) :
    Hoare σ X (fun s => s.locals.lookup (nm "dst") = some (.val (.word D)) ∧
      s.locals.lookup (nm "n") = some (.val (.word N))) rebBody
      (fun r _ => ∀ v, r = some (.returned v) → v = .val (.word (1 + N)) ∧ Hit X.memaddrs D) := by
  unfold rebBody
  refine hoare_seq (R := fun r t => r = none ∧ t.locals.lookup (nm "dst") = some (.val (.word D)) ∧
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
  · refine hoare_decCallS (rwh_spec (X := X) hC) ?_
    rintro s _ ⟨-, hd, hn⟩ vs hvs callee v st hR _ _
    obtain ⟨a, r1, rfl, ha, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, h2⟩ := evs_cons_inv h1
    obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    rw [show ev s (ExpHOL.var .local (nm "dst")) = _ from hd] at ha
    rw [ev_cw] at hb
    rw [show ev s (ExpHOL.var .local (nm "n")) = _ from hn] at hc
    cases ha; cases hb; cases hc
    obtain ⟨rfl, hit⟩ := hR v rfl D _ N rfl hN'
    refine hoare_seq (R := fun r t => r = none ∧ t.locals.lookup (nm "h") = some (.val (.word 1)) ∧
        t.locals.lookup (nm "n") = some (.val (.word N))) ?_ (fun r _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callD (funSpec_true (σ := σ) (X := X) _) ?_
      rintro t _ rfl vs' _ callee' v' st' _ _
      refine ⟨rfl, ?_, ?_⟩
      · exact lk_set_self _ _ _
      · show (setVarHOLFinite (nm "h") _ { st with locals := s.locals }).locals.lookup _ = _
        rw [lk_set_ne _ _ (by decide)]; exact hn
    · refine hoare_return fun t _ ⟨_, hh, hn2⟩ v hv => ?_
      intro v' hv'
      cases hv'
      have e1 : ev t (ExpHOL.var .local (nm "h")) = some (.val (.word 1)) := hh
      have e2 : ev t (ExpHOL.var .local (nm "n")) = some (.val (.word N)) := hn2
      rw [ev_add2 e1 e2] at hv
      cases hv
      exact ⟨rfl, hit⟩

theorem reb_spec2 (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "rlp_encode_bytes") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ D S N : BitVec 64, vs = [.val (.word D), .val (.word S), .val (.word N)] → 2 ≤ N.toNat → N.toNat ≤ 55 →
        v = .val (.word (1 + N)) ∧ Hit X.memaddrs D) := by
  intro vs body callee rs hl s hs hloc r hr v hrv D S N hvs hN hN'
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, -, hCc⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  exact reb_body2 (X := X) hC D N hN hN' s hs ⟨by rw [hloc]; exact hA, by rw [hloc]; exact hCc⟩
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

#print axioms reb_spec2

theorem reb_spec3 (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "rlp_encode_bytes") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ N : BitVec 64, vs[2]? = some (.val (.word N)) → 2 ≤ N.toNat → N.toNat ≤ 55 →
        ∃ D : BitVec 64, vs[0]? = some (.val (.word D)) ∧ v = .val (.word (1 + N)) ∧ Hit X.memaddrs D) := by
  intro vs body callee rs hl s hs hloc r hr v hrv N hN2 hN hN'
  have hl' := hl
  rw [hC] at hl'
  obtain ⟨-, -, A, B, C, rfl, hA, hB, -, -, -, -⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl'
  obtain ⟨D, rfl⟩ := val_of_shapeEq_one hA
  obtain ⟨S, rfl⟩ := val_of_shapeEq_one hB
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero] at hN2
  cases hN2
  obtain ⟨h1, h2⟩ := reb_spec2 (X := X) hC _ body callee rs hl s hs hloc r hr v hrv D S N rfl hN hN'
  exact ⟨D, rfl, h1, h2⟩

#print axioms reb_spec3

end InitECandidate.Solver.Bnm
