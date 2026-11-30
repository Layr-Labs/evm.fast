import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.Pair.Rule
import InitECandidate.Solver.Bnm.CopySrc

/-!
# BLS point decoders read their input

`is_zero_bytes(p, n)` with `n ≥ 1` byte-loads `p + 0` in its first loop test, so a returning call read `p`
(`izb_spec`). `bls_fp_decode64(p, out)` starts with `is_zero_bytes(p, 16)` (`fpd_spec`), and `g1_decode` /
`g2_decode(data, r)` start with `bls_fp_decode64(data, r)` (`g1d_spec`, `g2d_spec`): every returning call read
its first argument (`DecHit`).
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

def izbBody : ProgHOL 64 :=
  ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "n"))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "i")])) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))) (ProgHOL.return ((cw 1))))

def fpdBody : ProgHOL 64 :=
  ProgHOL.decCall (nm "z") .one (nm "is_zero_bytes") [ExpHOL.var .local (nm "p"), (cw 16)] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "z")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.decCall (nm "c") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "bls_fp_from_be48") [ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 16)]] (ProgHOL.decCall (nm "lt") .one (nm "bls_fp_lt_raw") [ExpHOL.var .local (nm "c"), ExpHOL.rstruct [(cw 13402431016077863595), (cw 2210141511517208575), (cw 7435674573564081700), (cw 7239337960414712511), (cw 5412103778470702295), (cw 1873798617647539866)]] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "lt")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.decCall (nm "m") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "bls_fp_to_mont") [ExpHOL.var .local (nm "c")] (ProgHOL.seq (ProgHOL.store (ExpHOL.var .local (nm "out")) (ExpHOL.var .local (nm "m"))) (ProgHOL.return ((cw 1)))))))))

def g1dBody : ProgHOL 64 :=
  ProgHOL.decCall (nm "okx") .one (nm "bls_fp_decode64") [ExpHOL.var .local (nm "data"), ExpHOL.var .local (nm "r")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "okx")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.decCall (nm "oky") .one (nm "bls_fp_decode64") [ExpHOL.op .add [ExpHOL.var .local (nm "data"), (cw 64)], ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 48)]] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "oky")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.dec (nm "x") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (ExpHOL.load (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (ExpHOL.var .local (nm "r"))) (ProgHOL.dec (nm "y") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (ExpHOL.load (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 48)])) (ProgHOL.decCall (nm "xz") .one (nm "bls_fp_is_zero") [ExpHOL.var .local (nm "x")] (ProgHOL.decCall (nm "yz") .one (nm "bls_fp_is_zero") [ExpHOL.var .local (nm "y")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.op .and [ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .equal (ExpHOL.var .local (nm "xz")) ((cw 1))), ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .equal (ExpHOL.var .local (nm "yz")) ((cw 1)))]) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 96)]) (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0), (cw 0), (cw 0)])) (ProgHOL.return ((cw 1)))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 96)]) (ExpHOL.rstruct [(cw 8505329371266088957), (cw 17002214543764226050), (cw 6865905132761471162), (cw 8632934651105793861), (cw 6631298214892334189), (cw 1582556514881692819)])) (ProgHOL.call none (nm "g1_on_curve") [ExpHOL.var .local (nm "x"), ExpHOL.var .local (nm "y")]))))))))))

def g2dBody : ProgHOL 64 :=
  ProgHOL.decCall (nm "ok") .one (nm "bls_fp_decode64") [ExpHOL.var .local (nm "data"), ExpHOL.var .local (nm "r")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "ok")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "ok")), none)) (nm "bls_fp_decode64") [ExpHOL.op .add [ExpHOL.var .local (nm "data"), (cw 64)], ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 48)]]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "ok")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "ok")), none)) (nm "bls_fp_decode64") [ExpHOL.op .add [ExpHOL.var .local (nm "data"), (cw 128)], ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 96)]]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "ok")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "ok")), none)) (nm "bls_fp_decode64") [ExpHOL.op .add [ExpHOL.var .local (nm "data"), (cw 192)], ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 96), (cw 48)]]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "ok")) ((cw 0))) (ProgHOL.return ((cw 0))) (ProgHOL.skip)) (ProgHOL.decCall (nm "xz") .one (nm "fp2_is_zero") [ExpHOL.var .local (nm "r")] (ProgHOL.decCall (nm "yz") .one (nm "fp2_is_zero") [ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 96)]] (ProgHOL.seq (ProgHOL.ite (ExpHOL.op .and [ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .equal (ExpHOL.var .local (nm "xz")) ((cw 1))), ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .equal (ExpHOL.var .local (nm "yz")) ((cw 1)))]) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fp2_set_zero") [ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 192)]]) (ProgHOL.return ((cw 1)))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "fp2_set_one") [ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 192)]]) (ProgHOL.call none (nm "g2_on_curve") [ExpHOL.var .local (nm "r"), ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 96)]]))))))))))))

theorem code_izb : guestCode (nm "is_zero_bytes") = some ([(nm "p", .one), (nm "n", .one)], izbBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_is_zero_bytes = (nm "is_zero_bytes", [(nm "p", .one), (nm "n", .one)], izbBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩ h

theorem code_fpd : guestCode (nm "bls_fp_decode64") = some ([(nm "p", .one), (nm "out", .one)], fpdBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_bls_fp_decode64 = (nm "bls_fp_decode64", [(nm "p", .one), (nm "out", .one)], fpdBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 719) (by decide)) ⟨_, rfl⟩ h

theorem code_g1d : guestCode (nm "g1_decode") = some ([(nm "data", .one), (nm "r", .one)], g1dBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_g1_decode = (nm "g1_decode", [(nm "data", .one), (nm "r", .one)], g1dBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 767) (by decide)) ⟨_, rfl⟩ h

theorem code_g2d : guestCode (nm "g2_decode") = some ([(nm "data", .one), (nm "r", .one)], g2dBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_g2_decode = (nm "g2_decode", [(nm "data", .one), (nm "r", .one)], g2dBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 779) (by decide)) ⟨_, rfl⟩ h

/-- A returning call read its first (word) argument. -/
def DecHit (X : Ctx 64) (vs : List (ValueHOL 64)) : Prop :=
  ∀ D : BitVec 64, vs.head? = some (.val (.word D)) → Hit X.memaddrs D

def ZI (X : Ctx 64) (P N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  Hit X.memaddrs P ∨ (s.locals.lookup (nm "i") = some (.val (.word 0)) ∧
    s.locals.lookup (nm "p") = some (.val (.word P)) ∧ s.locals.lookup (nm "n") = some (.val (.word N)))

theorem zi_cond {P N : BitVec 64} {s : PanSemStateFiniteExact 64 σ} (hs : InCtx s X) (hz : ZI X P N s)
    {w : ValueHOL 64}
    (hw : ev s (ExpHOL.cmp .notEqual (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "p"),
      ExpHOL.var .local (nm "i")])) (cw 0)) = some w) : Hit X.memaddrs P := by
  rcases hz with hz | ⟨hi, hp, -⟩
  · exact hz
  obtain ⟨x, y, hx, -, -⟩ := ev_cmp_inv hw
  obtain ⟨a, ha, byte, hb, -⟩ := InitECandidate.Solver.Spec.Inv.ev_loadByte_inv hx
  rw [ev_add2 (show ev s (ExpHOL.var .local (nm "p")) = _ from hp) (show ev s (ExpHOL.var .local (nm "i")) = _ from hi)] at ha
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha
  subst ha
  have := SortAddr.kbyte_dom hb
  rw [hs.2.1] at this
  exact Or.inr (by simpa using this)

theorem izb_body (P N : BitVec 64) (hN : 1 ≤ N.toNat) :
    Hoare σ X (fun s => s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "n") = some (.val (.word N))) izbBody
      (fun r _ => ∀ v, r = some (.returned v) → Hit X.memaddrs P) := by
  unfold izbBody
  refine hoare_dec fun s _ ⟨hp, hn⟩ v hv _ => ?_
  rw [ev_cw] at hv
  cases hv
  refine hoare_pre (P := ZI X P N) ?_ (fun t _ ht => ?_)
  · refine hoare_seq (R := fun r _ => (r = none → Hit X.memaddrs P) ∧
        (∀ v, r = some (.returned v) → Hit X.memaddrs P)) ?_ (fun r _ _ hr _ h => h.2) ?_
    · refine hoare_while (I := ZI X P N) (fun s h => h) ?_ ?_
      · refine hoare_seq (R := fun r _ => Hit X.memaddrs P ∧ (r = none ∨ ∃ v, r = some (.returned v)))
          ?_ ?_ ?_
        · refine hoare_ite ?_ ?_
          · exact hoare_return fun s hs ⟨⟨hz, _⟩, w, hw, _⟩ v _ => ⟨zi_cond hs hz hw, Or.inr ⟨v, rfl⟩⟩
          · exact hoare_skip fun s hs ⟨⟨hz, _⟩, hw⟩ => ⟨zi_cond hs hz hw, Or.inl rfl⟩
        · intro r t _ hr _ h
          obtain ⟨hh, hr'⟩ := h
          rcases hr' with h0 | ⟨v, rfl⟩
          · exact absurd h0 hr
          · exact ⟨by simp, by simp, by simp, fun _ _ => ⟨fun _ => hh, fun _ _ => hh⟩⟩
        · exact InitECandidate.Solver.Spec.hoare_assign fun s _ h _ _ _ =>
            ⟨fun _ => Or.inl h.1, by simp, by simp, by simp⟩
      · intro s _ hz hc
        refine ⟨fun _ => ?_, fun _ h => by cases h⟩
        rcases hz with hz | ⟨hi, -, hn'⟩
        · exact hz
        · exfalso
          have e1 : ev s (ExpHOL.var .local (nm "i")) = some (.val (.word 0)) := hi
          have e2 : ev s (ExpHOL.var .local (nm "n")) = some (.val (.word N)) := hn'
          rw [ev_cmp e1 e2] at hc
          have h1 : wordCmpHOL .lower (0 : BitVec 64) N = true := by
            have h0 : (0 : BitVec 64).toNat = 0 := rfl
            simp only [wordCmpHOL, BitVec.lt_def, h0, decide_eq_true_eq]
            omega
          rw [h1] at hc
          simp at hc
    · exact hoare_return fun t _ h _ _ _ _ => h.1 rfl
  · subst ht
    right
    refine ⟨lk_set_self _ _ _, ?_, ?_⟩
    · rw [lk_set_ne _ _ (by decide)]; exact hp
    · rw [lk_set_ne _ _ (by decide)]; exact hn

theorem izb_spec (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "is_zero_bytes") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ P N : BitVec 64, vs = [.val (.word P), .val (.word N)] → 1 ≤ N.toNat → Hit X.memaddrs P) := by
  intro vs body callee rs hl s hs hloc r hr v hrv P N hvs hN
  rw [hC] at hl
  obtain ⟨rfl, -, A1, A2, rfl, -, -, h1, h2⟩ := lookupCode_two code_izb (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  exact izb_body (X := X) P N hN s hs ⟨by rw [hloc]; exact h1, by rw [hloc]; exact h2⟩
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

#print axioms izb_spec

theorem fpd_body (hC : X.code.lookup = guestCode) (D : BitVec 64) :
    Hoare σ X (fun s => s.locals.lookup (nm "p") = some (.val (.word D))) fpdBody
      (fun r _ => ∀ v, r = some (.returned v) → Hit X.memaddrs D) := by
  unfold fpdBody
  refine hoare_decCallS (izb_spec (X := X) hC) ?_
  intro s hs hD vs hvs callee v st hR _ _
  obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Inv.evs_two_inv hvs
  change s.locals.lookup (nm "p") = _ at ha
  rw [hD] at ha; rw [ev_cw] at hb
  cases ha; cases hb
  have hit := hR v rfl D (BitVec.ofNat 64 16) rfl (by decide)
  exact InitECandidate.Solver.Pair.hoare_const fun _ _ _ _ => hit

theorem fpd_spec (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "bls_fp_decode64") (fun vs _ r _ => ∀ v, r = .returned v → DecHit X vs) := by
  intro vs body callee rs hl s hs hloc r hr v hrv D hvs
  rw [hC] at hl
  obtain ⟨rfl, -, A1, A2, rfl, -, -, h1, -⟩ := lookupCode_two code_fpd (by decide) hl
  simp only [List.head?_cons, Option.some.injEq] at hvs
  subst hvs
  exact fpd_body (X := X) hC D s hs (by show s.locals.lookup _ = _; rw [hloc]; exact h1)
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

theorem gd_body (hC : X.code.lookup = guestCode) (D : BitVec 64) {body : ProgHOL 64}
    (hb : ∃ ok k, body = .decCall ok .one (nm "bls_fp_decode64")
      [ExpHOL.var .local (nm "data"), ExpHOL.var .local (nm "r")] k) :
    Hoare σ X (fun s => s.locals.lookup (nm "data") = some (.val (.word D))) body
      (fun r _ => ∀ v, r = some (.returned v) → Hit X.memaddrs D) := by
  obtain ⟨ok, k, rfl⟩ := hb
  refine hoare_decCallS (fpd_spec (X := X) hC) ?_
  intro s hs hD vs hvs callee v st hR _ _
  obtain ⟨va, vb, rfl, ha, -⟩ := InitECandidate.Solver.Spec.Inv.evs_two_inv hvs
  change s.locals.lookup (nm "data") = _ at ha
  rw [hD] at ha
  cases ha
  have hit := hR v rfl D rfl
  exact InitECandidate.Solver.Pair.hoare_const fun _ _ _ _ => hit

theorem g1d_spec (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "g1_decode") (fun vs _ r _ => ∀ v, r = .returned v → DecHit X vs) := by
  intro vs body callee rs hl s hs hloc r hr v hrv D hvs
  rw [hC] at hl
  obtain ⟨rfl, -, A1, A2, rfl, -, -, h1, -⟩ := lookupCode_two code_g1d (by decide) hl
  simp only [List.head?_cons, Option.some.injEq] at hvs
  subst hvs
  exact gd_body (X := X) (body := g1dBody) hC D ⟨_, _, rfl⟩ s hs (by show s.locals.lookup _ = _; rw [hloc]; exact h1)
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

theorem g2d_spec (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "g2_decode") (fun vs _ r _ => ∀ v, r = .returned v → DecHit X vs) := by
  intro vs body callee rs hl s hs hloc r hr v hrv D hvs
  rw [hC] at hl
  obtain ⟨rfl, -, A1, A2, rfl, -, -, h1, -⟩ := lookupCode_two code_g2d (by decide) hl
  simp only [List.head?_cons, Option.some.injEq] at hvs
  subst hvs
  exact gd_body (X := X) (body := g2dBody) hC D ⟨_, _, rfl⟩ s hs (by show s.locals.lookup _ = _; rw [hloc]; exact h1)
    (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

#print axioms g1d_spec
#print axioms g2d_spec

end InitECandidate.Solver.Bnm
