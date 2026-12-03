import InitECandidate.Solver.Dst.Clear
import InitECandidate.Solver.MemSafe.Ptx.PtT27
import InitECandidate.Solver.MemSafe.Ptx.PtTab2

/-!
# The account-deletion loop body at the transaction walk's invariant

`s = htab_item(del, i); if s.0 != 0 { clear_account_preserving_balance(s.1) }; i = i + 1`: the walk's
invariant (`PAg (TL …)`) gives `G`, the key buffer argument and the capabilities at the call, so
`clear_account_preserving_balance` is priced by its conditional cost `cl_cost` instead of the analyzer's
unconditional `7.37e30`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj}

def bDelBody : Nat := 1 + 0 + (max (1 + bCL + 0) 0 + 0)

theorem csOK_cl : CsOK clCaps := ⟨by decide, by decide⟩

theorem del_body_costP {En : Env} {d x : BitVec 64} (hF : DelPreF K d)
    (hxc : x.toNat < Inv.CNT K.E.s0.memory d)
    (hdel : En (nm "del") = some (.val (.word d))) (hs : En (nm "s") = none) :
    Inv.CostP σ guestCtx (PAg (TL K.A ref Z O) (En.set (nm "i") (.val (.word x)))) ptS179 bDelBody := by
  have hB := bloc_tl K.A ref Z (O := O)
  have hdel1 : (En.set (nm "i") (.val (.word x))) (nm "del") = some (.val (.word d)) := by
    rw [env_set_ne _ _ (by decide)]; exact hdel
  have hi1 : (En.set (nm "i") (.val (.word x))) (nm "i") = some (.val (.word x)) := env_set_self _ _ _
  unfold ptS179 bDelBody
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (HtabEntries.funSpec_item_j guestCtx_code) ?_
  intro s hs' hpa vs hvs callee v st hR hst hsh
  obtain ⟨⟨Γ, p, hr⟩, hlk⟩ := hpa
  obtain ⟨hm, hg, hd', hb', hRet⟩ := hR
  obtain ⟨x1, x2, rfl, hx1, hx2⟩ := evs2 hvs
  have hx1' : x1 = .val (.word d) := evI_lv (hlk _ _ hdel1) x1 hx1
  have hx2' : x2 = .val (.word x) := evI_lv (hlk _ _ hi1) x2 hx2
  subst hx1' hx2'
  obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh
  obtain ⟨a, b, c, rfl⟩ : ∃ a b c, ws = [a, b, c] := by
    match ws, hlen with
    | [a, b, c], _ => exact ⟨a, b, c, rfl⟩
  have hHi := hRet _ rfl d x rfl
  have hre : TlS K.A ref Z O (callEntryStateHOLFinite s callee) Γ p := tl_loc hr callee (s.clock - 1)
  have hst1 : TlS K.A ref Z O st Γ p := tl_same hre hm (AllocImpl.hfm_ext (funext hg)) hd' hb'
  have hfacts := del_item_facts hF hre hxc
  have hab : a ≠ 0 → b = Inv.keyPtr K.E.s0.memory d (Inv.ORD K.E.s0.memory d x) := fun hne => by
    obtain ⟨-, hbb, -⟩ := hHi a b c rfl hne
    rw [hbb]
    exact hfacts.2
  have hpa0 : PAg (TL K.A ref Z O) ((En.set (nm "i") (.val (.word x))).set (nm "s") (wv [a, b, c]))
      (setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals }) :=
    ⟨⟨Γ, p, tl_set (tl_loc hst1 s.locals st.clock) _ _⟩, lke_set (lke_restore hlk) _ _⟩
  have hsA : ((En.set (nm "i") (.val (.word x))).set (nm "s") (wv [a, b, c])) (nm "s") = some (wv [a, b, c]) :=
    env_set_self _ _ _
  refine Inv.CostP.pre ?_ (fun t _ ht => ht ▸ hpa0)
  unfold ptS180 ptS181
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_ite ?_ ((Inv.costP_of_cost (price_cost (by decide_cbv))).pre (fun _ _ h => h.1)))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (price_cost (by decide_cbv)))
  refine Inv.costP_callD cl_cost ?_
  rintro u hu ⟨hpa, hpc⟩ vs hvs callee'
  obtain ⟨⟨Γ1, p1, hr1⟩, hlk1⟩ := hpa
  refine ⟨Γ1, p1, (G_locFree Hooks.guestHooksR_lawful u _ _).mpr hr1.hG, hr1.hp, ?_, preT csOK_cl hr1 callee'⟩
  have hA : EvI u (.rfield 0 (lv (nm "s"))) (.val (.word a)) := by
    have := evI_rf (evI_lv (hlk1 _ _ hsA)) (i := 0) (by simp)
    simpa using this
  have hne : a ≠ 0 := cond_ne_gen hA (evI_cw u 0) hpc
  obtain ⟨y1, rfl, hy1⟩ := evs_single hvs
  have hB1 : EvI u (.rfield 1 (lv (nm "s"))) (.val (.word b)) := by
    have := evI_rf (evI_lv (hlk1 _ _ hsA)) (i := 1) (by simp)
    simpa using this
  have hy1' := hB1 _ hy1
  subst hy1'
  have hbuf := hF.keyBuf x.toNat hxc
  rw [ofNat_toNat_self] at hbuf
  refine WaveHelpers.argsOK_1 ⟨b, rfl, ?_⟩
  rw [hab hne]
  exact tl_bufOK hr1 hbuf


end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.del_body_costP
