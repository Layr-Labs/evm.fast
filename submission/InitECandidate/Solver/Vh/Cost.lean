import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.Improvements.FourthCapturedSignedLoop
import InitECandidate.Solver.Spec.Mpt.Fill.Cost
import InitECandidate.Solver.CallLd.Walk
import InitECandidate.Solver.Tight.KeccakFast

/-!
# `validate_headers`: both loops bounded by the guarded count

`validate_headers(arr, n)` throws unless `n ≤ 256` (`if n >+ 256 { throw BlockErr 1 }`); `n` is a parameter that
neither loop body writes (`keepsB`), and both loops step `i` by one (`stepsB`). So both loops run at most
`256` times (`FourthCapturedSignedLoop.cost_while`) instead of the accepted `2^64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Vh
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private def v (s : String) : ExpHOL 64 := lv (nm s)
private def arrAt (k : Nat) : ExpHOL 64 :=
  .load .one (.op .add [v "arr", .panop .mul [v "i", cw 16], cw k])

def body1 : ProgHOL 64 :=
  .decCall (nm "h") .one (nm "decode_header")
    [.load .one (.op .add [v "arr", .panop .mul [v "i", cw 16]]), arrAt 8]
    (.seq (.store (.op .add [v "hs", .panop .mul [v "i", cw 8]]) (v "h"))
      (.seq (.call (some (none, none)) (nm "keccak256")
          [.load .one (.op .add [v "arr", .panop .mul [v "i", cw 16]]), arrAt 8,
            .op .add [v "hashes", .panop .mul [v "i", cw 32]]])
        (.assign .local (nm "i") (.op .add [v "i", cw 1]))))

def body2 : ProgHOL 64 :=
  .decCall (nm "eq") .one (nm "memeq")
    [.load .one (.op .add [.load .one (.op .add [v "hs", .panop .mul [v "i", cw 8]]), cw 8]),
      .op .add [v "hashes", .panop .mul [.op .sub [v "i", cw 1], cw 32]], cw 32]
    (.seq (.ite (.cmp .equal (v "eq") (cw 0)) (.raise (nm "BlockErr") (cw 2)) .skip)
      (.assign .local (nm "i") (.op .add [v "i", cw 1])))

def loop1 : ProgHOL 64 := .while (.cmp .less (v "i") (v "n")) body1
def loop2 : ProgHOL 64 := .while (.cmp .less (v "i") (v "n")) body2
def guard : ProgHOL 64 := .ite (.cmp .lower (cw 256) (v "n")) (.raise (nm "BlockErr") (cw 1)) .skip
def rest : ProgHOL 64 :=
  .seq loop1 (.seq (.assign .local (nm "i") (cw 1)) (.seq loop2 (.return (.rstruct [v "hs", v "hashes"]))))
def vhBody : ProgHOL 64 :=
  .seq guard
    (.decCall (nm "hs") .one (nm "alloc") [.op .add [.panop .mul [v "n", cw 8], cw 8]]
      (.decCall (nm "hashes") .one (nm "alloc") [.op .add [.panop .mul [v "n", cw 32], cw 32]]
        (.dec (nm "i") .one (cw 0) rest)))

theorem code_vh : guestCode (nm "validate_headers") =
    some ([(nm "arr", .one), (nm "n", .one)], vhBody, .comb [.one, .one]) := by
  have hm : Guest.Software.guestFn_validate_headers ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 231) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

variable {σ : Type}

theorem toInv {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} {B : Nat}
    (h : AcceptedLoopRules.CostP σ guestCtx P p B) : Inv.CostP σ guestCtx P p B := h

theorem hcA : CalleeCost σ guestCtx (nm "alloc") 2 :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)

private def b1Tbl : TblState :=
  ([(nm "decode_header", 129127945772873206481),
    (nm "keccak256", InitECandidate.Solver.Tight.KeccakFast.bKeccakFast)], [], [])

private theorem b1Tbl_sound : StateSound σ guestCtx b1Tbl :=
  overrideCost_sound (overrideCost_sound stateSound_empty
    InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast)
    (InitECandidate.Solver.Walk.hFind23_cost
      (f := nm "decode_header") (B := 129127945772873206481) (by decide_cbv))

abbrev B1 : Nat := 129127945823718089573
abbrev B2 : Nat := 9663676430

theorem hb1 : Cost σ guestCtx body1 B1 :=
  CompactCostReplay.program_cost b1Tbl_sound (by decide_cbv)
theorem hb2 : Cost σ guestCtx body2 B2 := InitECandidate.Solver.Walk.cost_guest_costAH23 (by decide_cbv)

theorem keep1 : ∀ s : PanSemStateFiniteExact 64 σ, LoopExit (evaluateHOLFiniteState s body1).1 →
    ev (evaluateHOLFiniteState s body1).2 (v "n") = ev s (v "n") :=
  fun s h => keepsB_sound (nm "n") body1 (by decide) s h
theorem keep2 : ∀ s : PanSemStateFiniteExact 64 σ, LoopExit (evaluateHOLFiniteState s body2).1 →
    ev (evaluateHOLFiniteState s body2).2 (v "n") = ev s (v "n") :=
  fun s h => keepsB_sound (nm "n") body2 (by decide) s h

abbrev vhPrice : Nat := 0 + (1 + 2 + (1 + 2 + (256 * (B1 + 1) + (0 + (256 * (B2 + 1) + 0)))))

theorem rest_costP {N : BitVec 64} (hN : N.toNat ≤ 256) :
    Inv.CostP σ guestCtx (fun t => ev t (v "n") = some (.val (.word N)) ∧
        t.locals.lookup (nm "i") = some (.val (.word 0))) rest
      (256 * (B1 + 1) + (0 + (256 * (B2 + 1) + 0))) := by
  unfold rest
  refine Inv.costP_seq (R := fun t => ev t (v "n") = some (.val (.word N)))
    (Inv.CostP.pre (toInv (FourthCapturedSignedLoop.cost_while (i := nm "i") (E := v "n") (C := N) (M := 256)
      (by decide) (fun _ => hN) hb1 (stepsB_sound (nm "i") true body1 (by decide)) (fun _ => rfl) keep1))
      (fun t _ ⟨h1, h2⟩ => ⟨h1, 0, h2, by decide⟩)) ?_ ?_
  · intro s _ ⟨h1, _⟩ _ hr
    have := keepsB_sound (σ := σ) (nm "n") loop1 (by decide) s (Or.inl hr)
    exact this.trans h1
  refine Inv.costP_seq (R := fun t => ev t (v "n") = some (.val (.word N)) ∧
      t.locals.lookup (nm "i") = some (.val (.word 1)))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun t _ h1 w hw _ => ?_
    rw [ev_cw] at hw
    cases hw
    intro _
    exact ⟨by unfold v; rw [ev_lv, lk_set_ne _ _ (by decide)]; exact h1, lk_set_self _ _ _⟩
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.CostP.pre (toInv (FourthCapturedSignedLoop.cost_while (i := nm "i") (E := v "n") (C := N) (M := 256)
      (by decide) (fun _ => hN) hb2 (stepsB_sound (nm "i") true body2 (by decide)) (fun _ => rfl) keep2))
      (fun t _ ⟨h1, h2⟩ => ⟨h1, 1, h2, by decide⟩)) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))

theorem vh_body_cost : Cost σ guestCtx vhBody vhPrice := by
  apply Inv.cost_of_costP_true
  unfold vhBody
  refine Inv.costP_seq (R := fun t => ∃ N : BitVec 64, t.locals.lookup (nm "n") = some (.val (.word N)) ∧
      N.toNat ≤ 256) (Inv.costP_of_cost (B := 0) (CallLd.costG_sound (Shards.finalState_sound_guest (σ := σ)).1
        (by decide_cbv))) ?_ ?_
  · unfold guard
    refine hoare_ite ?_ ?_
    · exact hoare_raise
    · refine hoare_skip fun s _ ⟨_, hc⟩ _ => ?_
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_cw] at hx
      cases hx
      unfold v at hy
      rw [ev_lv] at hy
      refine ⟨y, hy, ?_⟩
      by_contra hlt
      have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower (BitVec.ofNat 64 256) y = true := by
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def]; omega
      rw [this] at hxy
      exact absurd hxy (by decide)
  refine Inv.costP_exists fun N => ?_
  refine Spec.Mpt.costP_decCall hcA (funSpec_true _) fun s1 _ ⟨hn1, hN⟩ vs1 _ c1 v1 st1 _ _ => ?_
  refine Spec.Mpt.costP_decCall hcA (funSpec_true _) fun s2 _ hs2 vs2 _ c2 v2 st2 _ _ => ?_
  subst s2
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3
  cases hv3
  refine Inv.CostP.pre (rest_costP hN) (fun t _ ht => ?_)
  subst ht
  refine ⟨?_, lk_set_self _ _ _⟩
  unfold v
  rw [ev_lv]
  simp (config := { decide := true }) only [setVarHOLFinite, lookup_update_ne, ne_eq, not_false_eq_true]
  exact hn1

theorem vh_cost : CalleeCost σ guestCtx (nm "validate_headers") vhPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_vh] at hc
  have : actual = vhBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  exact vh_body_cost

#print axioms vh_cost

end InitECandidate.Solver.Vh
