import InitECandidate.Solver.Fe.Defs

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

theorem code_fe_add : guestCode (nm "fe_add") = some ([(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "b", .one)], b_fe_add, .one) := by
  have h : fnEntry Guest.Software.guestFn_fe_add = (nm "fe_add", [(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "b", .one)], b_fe_add, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩ h

theorem code_fe_sub : guestCode (nm "fe_sub") = some ([(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "b", .one)], b_fe_sub, .one) := by
  have h : fnEntry Guest.Software.guestFn_fe_sub = (nm "fe_sub", [(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "b", .one)], b_fe_sub, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩ h

theorem code_fe_neg : guestCode (nm "fe_neg") = some ([(nm "fld", .one), (nm "d", .one), (nm "a", .one)], b_fe_neg, .one) := by
  have h : fnEntry Guest.Software.guestFn_fe_neg = (nm "fe_neg", [(nm "fld", .one), (nm "d", .one), (nm "a", .one)], b_fe_neg, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩ h

theorem code_fe_mul_small : guestCode (nm "fe_mul_small") = some ([(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "k", .one)], b_fe_mul_small, .one) := by
  have h : fnEntry Guest.Software.guestFn_fe_mul_small = (nm "fe_mul_small", [(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "k", .one)], b_fe_mul_small, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩ h

theorem code_fe_mul : guestCode (nm "fe_mul") = some ([(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "b", .one)], b_fe_mul, .one) := by
  have h : fnEntry Guest.Software.guestFn_fe_mul = (nm "fe_mul", [(nm "fld", .one), (nm "d", .one), (nm "a", .one), (nm "b", .one)], b_fe_mul, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 661) (by decide)) ⟨_, rfl⟩ h

theorem code_fe_sqr : guestCode (nm "fe_sqr") = some ([(nm "fld", .one), (nm "d", .one), (nm "a", .one)], b_fe_sqr, .one) := by
  have h : fnEntry Guest.Software.guestFn_fe_sqr = (nm "fe_sqr", [(nm "fld", .one), (nm "d", .one), (nm "a", .one)], b_fe_sqr, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 662) (by decide)) ⟨_, rfl⟩ h

theorem code_ecp_add : guestCode (nm "ecp_add") = some ([(nm "fld", .one), (nm "out", .one), (nm "p1", .one), (nm "p2", .one)], b_ecp_add, .one) := by
  have h : fnEntry Guest.Software.guestFn_ecp_add = (nm "ecp_add", [(nm "fld", .one), (nm "out", .one), (nm "p1", .one), (nm "p2", .one)], b_ecp_add, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩ h

theorem code_ecp_double : guestCode (nm "ecp_double") = some ([(nm "fld", .one), (nm "out", .one), (nm "pt", .one)], b_ecp_double, .one) := by
  have h : fnEntry Guest.Software.guestFn_ecp_double = (nm "ecp_double", [(nm "fld", .one), (nm "out", .one), (nm "pt", .one)], b_ecp_double, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩ h

theorem code_ecp_mul : guestCode (nm "ecp_mul") = some ([(nm "fld", .one), (nm "out", .one), (nm "pt", .one), (nm "n", .comb [.one, .one, .one, .one])], b_ecp_mul, .one) := by
  have h : fnEntry Guest.Software.guestFn_ecp_mul = (nm "ecp_mul", [(nm "fld", .one), (nm "out", .one), (nm "pt", .one), (nm "n", .comb [.one, .one, .one, .one])], b_ecp_mul, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 675) (by decide)) ⟨_, rfl⟩ h

theorem callee_of {f : MlS} {ps : List (MlS × ShapeHOL)} {bd : ProgHOL 64} {rs : ShapeHOL} {B : Nat}
    (hc : guestCode f = some (ps, bd, rs)) (hps : ∃ h : 0 < ps.length, ps[0].1 = fldN)
    (hb : Inv.CostP σ guestCtx F12 bd B) : Inv.CalleeCostP σ guestCtx f PreF B := by
  intro vs body callee rs' hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen hc hl
  refine Inv.CostP.pre hb ?_
  rintro s _ ⟨hloc, F, hF, h1, h2⟩
  obtain ⟨h0, hp0⟩ := hps
  have hv0 : 0 < vs.length := by omega
  have hb0 := (hbind 0 h0 hv0).1
  rw [List.getElem?_eq_getElem hv0] at hF
  simp only [Option.some.injEq] at hF
  refine ⟨F, ?_, h1, h2⟩
  rw [hloc, ← hp0, hb0, hF]

end InitECandidate.Solver.Fe
