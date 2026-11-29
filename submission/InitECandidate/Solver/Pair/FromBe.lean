import InitECandidate.Solver.Vbal.Item
import InitECandidate.Solver.SourceCost.LoopExtra.AddrLoop
import InitECandidate.Solver.Spec.CostInv

/-!
# `u256_from_be`: a returning call with length `≥ 1` read its first byte

Both paths of `u256_from_be(p, n)` read `p` first: the aligned 32-byte path loads the word at `p`,
the byte loop's first iteration loads the byte `p + 0` (it runs since `n ≥ 1`). So a returning call
hit `p` (`Hit`: the word or its byte-aligned base is mapped).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

def fbBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.op .and [ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .equal (ExpHOL.var .local (nm "n")) ((cw 32))), ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .equal (ExpHOL.op .and [ExpHOL.var .local (nm "p"), (cw 7)]) ((cw 0)))]) (ProgHOL.dec (nm "w") .one (ExpHOL.load .one (ExpHOL.var .local (nm "p"))) (ProgHOL.decCall (nm "l3") .one (nm "bswap64") [ExpHOL.var .local (nm "w")] (ProgHOL.seq (ProgHOL.assign .local (nm "w") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 8)]))) (ProgHOL.decCall (nm "l2") .one (nm "bswap64") [ExpHOL.var .local (nm "w")] (ProgHOL.seq (ProgHOL.assign .local (nm "w") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 16)]))) (ProgHOL.decCall (nm "l1") .one (nm "bswap64") [ExpHOL.var .local (nm "w")] (ProgHOL.seq (ProgHOL.assign .local (nm "w") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 24)]))) (ProgHOL.decCall (nm "l0") .one (nm "bswap64") [ExpHOL.var .local (nm "w")] (ProgHOL.return (ExpHOL.rstruct [ExpHOL.var .local (nm "l0"), ExpHOL.var .local (nm "l1"), ExpHOL.var .local (nm "l2"), ExpHOL.var .local (nm "l3")])))))))))) (ProgHOL.skip)) (ProgHOL.dec (nm "l0") .one ((cw 0)) (ProgHOL.dec (nm "l1") .one ((cw 0)) (ProgHOL.dec (nm "l2") .one ((cw 0)) (ProgHOL.dec (nm "l3") .one ((cw 0)) (ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "n"))) (ProgHOL.dec (nm "pos") .one (ExpHOL.op .sub [ExpHOL.op .sub [ExpHOL.var .local (nm "n"), (cw 1)], ExpHOL.var .local (nm "i")]) (ProgHOL.dec (nm "byte") .one (ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "i")])) (ExpHOL.panop .mul [ExpHOL.op .and [ExpHOL.var .local (nm "pos"), (cw 7)], (cw 8)])) (ProgHOL.dec (nm "w") .one (ExpHOL.shift .lsr (ExpHOL.var .local (nm "pos")) ((cw 3))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "w")) ((cw 0))) (ProgHOL.assign .local (nm "l0") (ExpHOL.op .or [ExpHOL.var .local (nm "l0"), ExpHOL.var .local (nm "byte")])) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "w")) ((cw 1))) (ProgHOL.assign .local (nm "l1") (ExpHOL.op .or [ExpHOL.var .local (nm "l1"), ExpHOL.var .local (nm "byte")])) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "w")) ((cw 2))) (ProgHOL.assign .local (nm "l2") (ExpHOL.op .or [ExpHOL.var .local (nm "l2"), ExpHOL.var .local (nm "byte")])) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "w")) ((cw 3))) (ProgHOL.assign .local (nm "l3") (ExpHOL.op .or [ExpHOL.var .local (nm "l3"), ExpHOL.var .local (nm "byte")])) (ProgHOL.skip)) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))))))))) (ProgHOL.return (ExpHOL.rstruct [ExpHOL.var .local (nm "l0"), ExpHOL.var .local (nm "l1"), ExpHOL.var .local (nm "l2"), ExpHOL.var .local (nm "l3")]))))))))

def fbParams : List (MlS × ShapeHOL) := [((nm "p"), ShapeHOL.one), ((nm "n"), ShapeHOL.one)]

theorem code_fb : guestCode (nm "u256_from_be") = some (fbParams, fbBody, .comb [.one, .one, .one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_u256_from_be =
      (nm "u256_from_be", fbParams, fbBody, .comb [.one, .one, .one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩ h

theorem hoare_const {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    (h : ∀ r t, Q r t) : Hoare σ X P p Q := fun s _ _ _ => h _ _

theorem ev_shift_left {s : PanSemStateFiniteExact 64 σ} {o : Shift} {a b : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.shift o a b) = some v) : ∃ x, ev s a = some (.val (.word x)) := by
  simp only [ev, evalHOLExact] at h
  split at h
  · rename_i x y hx hy
    exact ⟨x, hx⟩
  · simp at h

theorem lk_set_ne {s : PanSemStateFiniteExact 64 σ} {n m : MlS} {v : ValueHOL 64} (h : m ≠ n) :
    (setVarHOLFinite n v s).locals.lookup m = s.locals.lookup m := by
  simp only [setVarHOLFinite, FUPDATE]
  exact lookup_update_ne _ _ (Ne.symm h)

theorem lk_set_self {s : PanSemStateFiniteExact 64 σ} {n : MlS} {v : ValueHOL 64} :
    (setVarHOLFinite n v s).locals.lookup n = some v := by
  simp only [setVarHOLFinite, FUPDATE]
  exact lookup_update_self _ _ _

def FbQ (X : Ctx 64) (P0 : BitVec 64) (r : Option (PanSemResultExact 64)) : Prop :=
  ∀ v, r = some (.returned v) → Hit X.memaddrs P0

/-- The byte loop: invariant "still at `i = 0` with `p = P0`, or `P0` already hit". -/
def LJ (X : Ctx 64) (P0 N0 : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  (t.locals.lookup (nm "i") = some (.val (.word 0)) ∧ t.locals.lookup (nm "p") = some (.val (.word P0)) ∧
    t.locals.lookup (nm "n") = some (.val (.word N0))) ∨ Hit X.memaddrs P0

theorem hoare_or {P1 P2 : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    (h1 : Hoare σ X P1 p Q) (h2 : Hoare σ X P2 p Q) : Hoare σ X (fun s => P1 s ∨ P2 s) p Q := by
  intro s hs hp ht
  rcases hp with h | h
  · exact h1 s hs h ht
  · exact h2 s hs h ht

def FbPre (X : Ctx 64) (P0 N0 : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  (t.locals.lookup (nm "p") = some (.val (.word P0)) ∧ t.locals.lookup (nm "n") = some (.val (.word N0))) ∨
    Hit X.memaddrs P0

theorem hoare_dec_keep {P0 N0 : BitVec 64} {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64}
    (h1 : nm "p" ≠ n) (h2 : nm "n" ≠ n)
    (hb : Hoare σ X (FbPre X P0 N0) b (fun r _ => FbQ X P0 r)) :
    Hoare σ X (FbPre X P0 N0) (.dec n sh e b) (fun r _ => FbQ X P0 r) := by
  refine hoare_dec fun s _ hs v _ _ => hoare_pre hb (fun t _ ht => ?_)
  subst ht
  rcases hs with ⟨hp, hn⟩ | hh
  · exact Or.inl ⟨by rw [lk_set_ne h1]; exact hp, by rw [lk_set_ne h2]; exact hn⟩
  · exact Or.inr hh

theorem fb_body (P0 N0 : BitVec 64) (hN : 1 ≤ N0.toNat) :
    Hoare σ X (fun s => s.locals.lookup (nm "p") = some (.val (.word P0)) ∧
      s.locals.lookup (nm "n") = some (.val (.word N0))) fbBody (fun r _ => FbQ X P0 r) := by
  unfold fbBody
  refine hoare_seq (R := fun r t => (r = none → FbPre X P0 N0 t) ∧ (r ≠ none → Hit X.memaddrs P0))
    ?_ ?_ ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_dec fun s hs ⟨⟨hp, _⟩, _⟩ v hv _ => ?_
      obtain ⟨w, hw, hm, -⟩ := ev_load_one hv
      change s.locals.lookup (nm "p") = _ at hw
      rw [hp] at hw
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      subst hw
      have hit : Hit X.memaddrs P0 := Or.inl (hs.2.1 ▸ hm)
      exact hoare_const fun _ _ => ⟨fun _ => Or.inr hit, fun _ => hit⟩
    · exact hoare_skip fun s _ ⟨⟨hp, hn⟩, _⟩ => ⟨fun _ => Or.inl ⟨hp, hn⟩, fun h => absurd rfl h⟩
  · intro r t _ hr _ hR v hv
    exact hR.2 hr
  · refine hoare_pre (P := FbPre X P0 N0) ?_ (fun s _ h => h.1 rfl)
    refine hoare_dec_keep (by decide) (by decide) ?_
    refine hoare_dec_keep (by decide) (by decide) ?_
    refine hoare_dec_keep (by decide) (by decide) ?_
    refine hoare_dec_keep (by decide) (by decide) ?_
    refine hoare_dec fun s _ hs v hv _ => ?_
    rw [ev_cw] at hv
    cases hv
    refine hoare_pre (P := LJ X P0 N0) ?_ (fun t _ ht => ?_)
    · refine hoare_seq (R := fun r t => FbQ X P0 r ∧ (r = none → Hit X.memaddrs P0)) ?_
        (fun r t _ _ _ hR => hR.1) ?_
      · refine hoare_while (fun s h => h) ?_ ?_
        · refine hoare_pre (P := fun t => (t.locals.lookup (nm "i") = some (.val (.word 0)) ∧
              t.locals.lookup (nm "p") = some (.val (.word P0)) ∧
              t.locals.lookup (nm "n") = some (.val (.word N0))) ∨ Hit X.memaddrs P0) ?_ (fun t _ h => h.1)
          refine hoare_or ?_ (fun _ _ hh _ => ?_)
          · refine hoare_dec fun t1 ht1 ⟨hi, hp, hn⟩ v1 _ _ => ?_
            refine hoare_dec fun t2 ht2 h2 v2 hv2 _ => ?_
            subst h2
            obtain ⟨x, hx⟩ := ev_shift_left hv2
            obtain ⟨w, hw, hhit⟩ := ev_loadByte_hit hx
            obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
            change (setVarHOLFinite (nm "pos") v1 t1).locals.lookup (nm "p") = _ at ha
            change (setVarHOLFinite (nm "pos") v1 t1).locals.lookup (nm "i") = _ at hb
            rw [lk_set_ne (by decide), hp] at ha
            rw [lk_set_ne (by decide), hi] at hb
            simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha hb hab
            subst ha hb
            have hw0 : w = P0 := by rw [hab]; exact BitVec.add_zero P0
            subst hw0
            have hit : Hit X.memaddrs w := by
              rw [← ht2.2.1]; exact hhit
            exact hoare_const fun _ _ => ⟨fun _ => Or.inr hit, fun _ => Or.inr hit,
              fun _ => ⟨fun _ h => (by cases h), fun _ => hit⟩, fun _ _ => ⟨fun _ _ => hit, fun _ => hit⟩⟩
          · exact ⟨fun _ => Or.inr hh, fun _ => Or.inr hh, fun _ => ⟨fun _ h => (by cases h), fun _ => hh⟩,
              fun _ _ => ⟨fun _ _ => hh, fun _ => hh⟩⟩
        · intro t _ hJ hc
          rcases hJ with ⟨hi, hp, hn⟩ | hh
          · exfalso
            obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hc
            change t.locals.lookup (nm "i") = _ at hx
            change t.locals.lookup (nm "n") = _ at hy
            rw [hi] at hx; rw [hn] at hy
            simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy hxy
            subst hx hy
            have h0 : (0 : BitVec 64) < N0 := by simp [BitVec.lt_def]; omega
            simp [wordCmpHOL, h0] at hxy
            subst hxy
            simp at hN
          · exact ⟨fun _ h => (by cases h), fun _ => hh⟩
      · exact hoare_return fun t _ hR v _ => fun _ _ => hR.2 rfl
    · subst ht
      rcases hs with ⟨hp, hn⟩ | hh
      · exact Or.inl ⟨lk_set_self, by rw [lk_set_ne (by decide)]; exact hp, by rw [lk_set_ne (by decide)]; exact hn⟩
      · exact Or.inr hh

#print axioms fb_body

/-- A returning `u256_from_be(p, n)` with `n ≥ 1` hit `p`. -/
def FbHit (X : Ctx 64) (vs : List (ValueHOL 64)) : Prop :=
  ∀ P N : BitVec 64, vs = [.val (.word P), .val (.word N)] → 1 ≤ N.toNat → Hit X.memaddrs P

theorem fb_spec (hCode : X.code.lookup = guestCode) :
    FunSpec σ X (nm "u256_from_be") (fun vs _ r _ => ∀ v, r = .returned v → FbHit X vs) := by
  intro vs body callee rs hl s hs hloc r hr v hrv P N hvs hN
  rw [hCode] at hl
  obtain ⟨rfl, -, A1, A2, rfl, -, -, h1, h2⟩ := lookupCode_two code_fb (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  exact fb_body (X := X) P N hN s hs ⟨by rw [hloc]; exact h1, by rw [hloc]; exact h2⟩
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

#print axioms fb_spec

end InitECandidate.Solver.Pair
