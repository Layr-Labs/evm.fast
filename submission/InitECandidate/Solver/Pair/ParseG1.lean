import InitECandidate.Solver.Pair.FromBe

/-! `bn254_parse_g1(data, out)`: a returning call read `data` (its first statement is
`u256_from_be(data, 32)`). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

def pgRest : ProgHOL 64 :=
  (ProgHOL.decCall (nm "y") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "u256_from_be") [ExpHOL.op .add [ExpHOL.var .local (nm "data"), (cw 32)], (cw 32)] (ProgHOL.decCall (nm "xl") .one (nm "u256_lt") [ExpHOL.var .local (nm "x"), ExpHOL.rstruct [(cw 4332616871279656263), (cw 10917124144477883021), (cw 13281191951274694749), (cw 3486998266802970665)]] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "xl")) ((cw 0))) (ProgHOL.return ((cw 1))) (ProgHOL.skip)) (ProgHOL.decCall (nm "yl") .one (nm "u256_lt") [ExpHOL.var .local (nm "y"), ExpHOL.rstruct [(cw 4332616871279656263), (cw 10917124144477883021), (cw 13281191951274694749), (cw 3486998266802970665)]] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "yl")) ((cw 0))) (ProgHOL.return ((cw 1))) (ProgHOL.skip)) (ProgHOL.decCall (nm "xz") .one (nm "u256_is_zero") [ExpHOL.var .local (nm "x")] (ProgHOL.decCall (nm "yz") .one (nm "u256_is_zero") [ExpHOL.var .local (nm "y")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .and [ExpHOL.var .local (nm "xz"), ExpHOL.var .local (nm "yz")]) ((cw 1))) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "ecp_set_inf") [(cw 1), ExpHOL.var .local (nm "out")]) (ProgHOL.return ((cw 0)))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "x")), none)) (nm "fq_to_mont") [ExpHOL.var .local (nm "x")]) (ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "y")), none)) (nm "fq_to_mont") [ExpHOL.var .local (nm "y")]) (ProgHOL.decCall (nm "l") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "fq_mul") [ExpHOL.var .local (nm "y"), ExpHOL.var .local (nm "y")] (ProgHOL.decCall (nm "r") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "fq_mul") [ExpHOL.var .local (nm "x"), ExpHOL.var .local (nm "x")] (ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "r")), none)) (nm "fq_mul") [ExpHOL.var .local (nm "r"), ExpHOL.var .local (nm "x")]) (ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "r")), none)) (nm "fq_add") [ExpHOL.var .local (nm "r"), ExpHOL.rstruct [(cw 8797723225643362519), (cw 2263834496217719225), (cw 3696305541684646532), (cw 3035258219084094862)]]) (ProgHOL.decCall (nm "eq") .one (nm "u256_eq") [ExpHOL.var .local (nm "l"), ExpHOL.var .local (nm "r")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "eq")) ((cw 0))) (ProgHOL.return ((cw 1))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.store (ExpHOL.var .local (nm "out")) (ExpHOL.var .local (nm "x"))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "out"), (cw 32)]) (ExpHOL.var .local (nm "y"))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "out"), (cw 64)]) (ExpHOL.rstruct [(cw 15230403791020821917), (cw 754611498739239741), (cw 7381016538464732716), (cw 1011752739694698287)])) (ProgHOL.return ((cw 0))))))))))))))))))))))

def pgBody : ProgHOL 64 :=
  .decCall (nm "x") (.comb [.one, .one, .one, .one]) (nm "u256_from_be") [.var .local (nm "data"), cw 32] pgRest

def pgParams : List (MlS × ShapeHOL) := [((nm "data"), ShapeHOL.one), ((nm "out"), ShapeHOL.one)]

theorem code_pg : guestCode (nm "bn254_parse_g1") = some (pgParams, pgBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_bn254_parse_g1 = (nm "bn254_parse_g1", pgParams, pgBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 686) (by decide)) ⟨_, rfl⟩ h

def PgHit (X : Ctx 64) (vs : List (ValueHOL 64)) : Prop :=
  ∀ D : BitVec 64, vs.head? = some (.val (.word D)) → Hit X.memaddrs D

theorem pg_body (hCode : X.code.lookup = guestCode) (D : BitVec 64) :
    Hoare σ X (fun s => s.locals.lookup (nm "data") = some (.val (.word D))) pgBody
      (fun r _ => ∀ v, r = some (.returned v) → Hit X.memaddrs D) := by
  unfold pgBody
  refine hoare_decCallS (fb_spec (X := X) hCode) ?_
  intro s hs hD vs hvs callee v st hR _ _
  obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Inv.evs_two_inv hvs
  change s.locals.lookup (nm "data") = _ at ha
  rw [hD] at ha; rw [ev_cw] at hb
  cases ha; cases hb
  have hit := hR v rfl D (BitVec.ofNat 64 32) rfl (by decide)
  exact hoare_const fun _ _ _ _ => hit

theorem pg_spec (hCode : X.code.lookup = guestCode) :
    FunSpec σ X (nm "bn254_parse_g1") (fun vs _ r _ => ∀ v, r = .returned v → PgHit X vs) := by
  intro vs body callee rs hl s hs hloc r hr v hrv D hvs
  rw [hCode] at hl
  obtain ⟨rfl, -, A1, A2, rfl, -, -, h1, -⟩ := lookupCode_two code_pg (by decide) hl
  simp only [List.head?_cons, Option.some.injEq] at hvs
  subst hvs
  exact pg_body (X := X) hCode D s hs (by show s.locals.lookup _ = _; rw [hloc]; exact h1) (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

#print axioms pg_spec

end InitECandidate.Solver.Pair
