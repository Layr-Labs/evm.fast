import InitECandidate.Solver.Divm.DD16
import InitECandidate.Solver.Divm.Blob
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# `u256_mulmod` over the 16-digit `digits_divmod` bound

`u256_mulmod(a, b, m)` reduces the exact 512-bit product with `digits_divmod(u, 16, m)` (or `digits_divmod(u, 4, m)` /
`u256_mod` for one-word operands). `Divm.B16.InitECandidate.Solver.Divm.B16.dd_callee` prices `digits_divmod` for any digit count `m ≤ 16`, so
`u256_mulmod` costs about `55 · 2^64` instead of the accepted `5.1 × 10^39`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MulmodB
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

private def modTable : TblState := ([(nm "u256_divmod", InitECandidate.Solver.Divm.udmPrice)],[],[])

private theorem modTable_sound : StateSound σ guestCtx modTable :=
  overrideCost_sound stateSound_empty InitECandidate.Solver.Divm.udm_cost

abbrev modP : Nat := 571849066422435054291

theorem mod_cost : CalleeCost σ guestCtx (nm "u256_mod") modP :=
  (CompactCostReplay.callee_cost (B := 176093660050) (p := declPair Guest.Software.guestFn_u256_mod) modTable_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 71) (by decide)) ⟨_,rfl⟩)
    (by decide_cbv)).mono' (by decide)

def mmBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 0 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "m"))]) ((cw 0))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0)])) (ProgHOL.skip)) (ProgHOL.dec (nm "u") .one (ExpHOL.op .add [ExpHOL.var .global (nm "u256_ws"), (cw 424)]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 1 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "b")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "b")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "b"))]) ((cw 0))) (ProgHOL.decCall (nm "p") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one]) (nm "mul64x64") [ExpHOL.rfield 0 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 0 (ExpHOL.var .local (nm "b"))] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.rfield 1 (ExpHOL.var .local (nm "p"))) ((cw 0))) (ProgHOL.call none (nm "u256_mod") [ExpHOL.rstruct [ExpHOL.rfield 0 (ExpHOL.var .local (nm "p")), (cw 0), (cw 0), (cw 0)], ExpHOL.var .local (nm "m")]) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "u256_to_digits") [ExpHOL.var .local (nm "u"), ExpHOL.rstruct [ExpHOL.rfield 0 (ExpHOL.var .local (nm "p")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "p")), (cw 0), (cw 0)]]) (ProgHOL.call none (nm "digits_divmod") [ExpHOL.var .local (nm "u"), (cw 4), ExpHOL.var .local (nm "m")])))) (ProgHOL.skip)) (ProgHOL.decCall (nm "f") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "u256_mul_full") [ExpHOL.var .local (nm "a"), ExpHOL.var .local (nm "b")] (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "u256_to_digits") [ExpHOL.var .local (nm "u"), ExpHOL.rstruct [ExpHOL.rfield 0 (ExpHOL.var .local (nm "f")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "f")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "f")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "f"))]]) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "u256_to_digits") [ExpHOL.op .add [ExpHOL.var .local (nm "u"), (cw 64)], ExpHOL.rstruct [ExpHOL.rfield 4 (ExpHOL.var .local (nm "f")), ExpHOL.rfield 5 (ExpHOL.var .local (nm "f")), ExpHOL.rfield 6 (ExpHOL.var .local (nm "f")), ExpHOL.rfield 7 (ExpHOL.var .local (nm "f"))]]) (ProgHOL.call none (nm "digits_divmod") [ExpHOL.var .local (nm "u"), (cw 16), ExpHOL.var .local (nm "m")]))))))

theorem code_mm : guestCode (nm "u256_mulmod") = some ([(nm "a", shK 4), (nm "b", shK 4), (nm "m", shK 4)], mmBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_u256_mulmod = (nm "u256_mulmod", [(nm "a", shK 4), (nm "b", shK 4), (nm "m", shK 4)], mmBody, shK 4) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 76) (by decide)) ⟨_, rfl⟩ h

theorem z_cost : CalleeCost σ guestCtx (nm "u256_to_digits") 0 := CompactCostReplay.accepted (by decide_cbv)
theorem m64_cost : CalleeCost σ guestCtx (nm "mul64x64") 0 := CompactCostReplay.accepted (by decide_cbv)
theorem mf_cost : CalleeCost σ guestCtx (nm "u256_mul_full") 16 := CompactCostReplay.accepted (by decide_cbv)

/-- `return digits_divmod(u, k, m)` with `k ≤ 16` and `u` a word. -/
theorem ddCall (k : Nat) (hk : k ≤ 16) :
    Inv.CostP σ guestCtx (InitECandidate.Solver.Divm.B16.Wd (nm "u"))
      (.call none (nm "digits_divmod") [ExpHOL.var .local (nm "u"), cw k, ExpHOL.var .local (nm "m")])
      (1 + InitECandidate.Solver.Divm.B16.ddPrice + 0) := by
  refine Inv.costP_call InitECandidate.Solver.Divm.B16.dd_callee ?_ (fun _ _ _ _ h => by cases h)
  rintro s _ ⟨U, hu⟩ vs hvs callee
  obtain ⟨a, r1, rfl, ha, h1⟩ := evs_cons_inv hvs
  obtain ⟨b, r2, rfl, hb, -⟩ := evs_cons_inv h1
  have hu' : ev s (ExpHOL.var .local (nm "u")) = some (.val (.word U)) := hu
  rw [hu'] at ha; rw [ev_cw] at hb
  cases ha; cases hb
  refine ⟨U, BitVec.ofNat 64 k, rfl, rfl, ?_⟩
  simp only [BitVec.toNat_ofNat]
  omega

theorem callKeep {f : MlS} {args : List (ExpHOL 64)} {B : Nat} (h : CalleeCost σ guestCtx f B) :
    Inv.CostP σ guestCtx (InitECandidate.Solver.Divm.B16.Wd (nm "u")) (.call (some (none, none)) f args) (1 + B + 0) :=
  Inv.costP_of_cost (cost_call (Bh := 0) h (by intro _ _ _ _ h; cases h))

theorem seqKeep {p q : ProgHOL 64} {b c : Nat} (hp : Inv.CostP σ guestCtx (InitECandidate.Solver.Divm.B16.Wd (nm "u")) p b)
    (hk : keepsB (nm "u") p = true) (hq : Inv.CostP σ guestCtx (InitECandidate.Solver.Divm.B16.Wd (nm "u")) q c) :
    Inv.CostP σ guestCtx (InitECandidate.Solver.Divm.B16.Wd (nm "u")) (.seq p q) (b + c) :=
  Inv.costP_seq hp (fun _ _ h _ hn => InitECandidate.Solver.Divm.B16.wd_keep hk hn h) hq

theorem decCallKeep {x f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {q : ProgHOL 64} {b c : Nat}
    (hx : x ≠ nm "u") (hf : CalleeCost σ guestCtx f b) (hq : Inv.CostP σ guestCtx (InitECandidate.Solver.Divm.B16.Wd (nm "u")) q c) :
    Inv.CostP σ guestCtx (InitECandidate.Solver.Divm.B16.Wd (nm "u")) (.decCall x sh f args q) (1 + b + c) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ h vs hvs cl v st hR hst hsh
  apply Inv.CostP.pre hq
  rintro t _ rfl
  obtain ⟨U, hU⟩ := h
  exact InitECandidate.Solver.Divm.B16.wd_set hx ⟨U, hU⟩

abbrev DP : Nat := InitECandidate.Solver.Divm.B16.ddPrice
abbrev mmB : Nat := max 0 0 + (max (1 + 0 + (max (1 + modP + 0) 0 + ((1 + 0 + 0) + (1 + DP + 0)))) 0 +
  (1 + 16 + ((1 + 0 + 0) + ((1 + 0 + 0) + (1 + DP + 0)))))

theorem mm_body : Inv.CostP σ guestCtx (fun _ => True) mmBody mmB := by
  unfold mmBody
  have h0 : Cost σ guestCtx (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 0 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "m"))]) ((cw 0))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0)])) (ProgHOL.skip)) (max 0 0) :=
    cost_ite (cost_return _) cost_skip
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost h0) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun s _ _ val hval _ => Inv.CostP.pre (P := InitECandidate.Solver.Divm.B16.Wd (nm "u")) ?_ ?_
  · refine seqKeep (Inv.costP_ite (Inv.CostP.pre ?_ (fun _ _ h => h.1)) (Inv.CostP.pre (Inv.costP_of_cost cost_skip) (fun _ _ _ => trivial))) (by decide_cbv) ?_
    · refine decCallKeep (by decide) m64_cost ?_
      refine seqKeep (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) mod_cost (by intro _ _ _ _ h; cases h)) cost_skip)) (by decide_cbv) ?_
      exact seqKeep (callKeep z_cost) (by decide_cbv) (ddCall 4 (by decide))
    · refine decCallKeep (by decide) mf_cost ?_
      exact seqKeep (callKeep z_cost) (by decide_cbv) (seqKeep (callKeep z_cost) (by decide_cbv) (ddCall 16 (by decide)))
  · rintro t _ rfl
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hval
    exact ⟨_, lk_set_self _ _ _⟩

theorem mm_cost : InitECandidate.Solver.Spec.Inv.CalleeCostP σ guestCtx (nm "u256_mulmod") (fun _ _ => True) mmB := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  rw [code_mm] at h
  have : body = mmBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact Inv.CostP.pre mm_body (fun _ _ _ => trivial)

theorem mm_callee : CalleeCost σ guestCtx (nm "u256_mulmod") mmB := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  rw [code_mm] at h
  have : body = mmBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact Inv.cost_of_costP_true mm_body

end InitECandidate.Solver.MulmodB

#print axioms InitECandidate.Solver.MulmodB.mm_callee
