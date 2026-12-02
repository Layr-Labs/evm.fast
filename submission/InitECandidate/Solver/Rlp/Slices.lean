import InitECandidate.Solver.Rlp.Tw
import InitECandidate.Solver.Walk.HFind10
import InitECandidate.Solver.Bnm.Rule

/-!
# `rlp_list_to_slices`: the slice loop is bounded by its strided stores

`while i <+ count { total = rlp_item_total_unchecked(p + off); st arr + i·16, p + off; …; i = i + 1 }`: the count
comes from `rlp_list_count` and is not bounded here, but every completed iteration stored at `arr + i·16` (a mapped
address moving by `16`), so the loop makes at most `2^35 + 9` iterations (`Bnm.cost_while_hit`) instead of `2^64`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def lsBody : ProgHOL 64 :=
  ProgHOL.decCall (nm "count") .one (nm "rlp_list_count") [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "len")] (ProgHOL.decCall (nm "arr") .one (nm "alloc") [ExpHOL.panop .mul [ExpHOL.var .local (nm "count"), (cw 16)]] (ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.dec (nm "off") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "count"))) (ProgHOL.decCall (nm "total") .one (nm "rlp_item_total_unchecked") [ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "off")]] (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "arr"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 16)]]) (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "off")])) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "arr"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 16)], (cw 8)]) (ExpHOL.var .local (nm "total"))) (ProgHOL.seq (ProgHOL.assign .local (nm "off") (ExpHOL.op .add [ExpHOL.var .local (nm "off"), ExpHOL.var .local (nm "total")])) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))))))) (ProgHOL.return (ExpHOL.rstruct [ExpHOL.var .local (nm "arr"), ExpHOL.var .local (nm "count")]))))))

def lsLB : ProgHOL 64 :=
  match lsBody with | .decCall _ _ _ _ (.decCall _ _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _)))) => b | p => p
def lsK : ProgHOL 64 := match lsLB with | .decCall _ _ _ _ k => k | p => p
def lsRest : ProgHOL 64 := match lsK with | .seq _ r => r | p => p
def lsC : ExpHOL 64 := .cmp .lower (.var .local (nm "i")) (.var .local (nm "count"))
def lsTail : ProgHOL 64 := .return (.rstruct [.var .local (nm "arr"), .var .local (nm "count")])

theorem e_ls : lsBody = .decCall (nm "count") .one (nm "rlp_list_count") [.var .local (nm "p"), .var .local (nm "len")]
    (.decCall (nm "arr") .one (nm "alloc") [.panop .mul [.var .local (nm "count"), cw 16]]
      (.dec (nm "i") .one (cw 0) (.dec (nm "off") .one (cw 0) (.seq (.while lsC lsLB) lsTail)))) := rfl

theorem e_lb : lsLB = .decCall (nm "total") .one (nm "rlp_item_total_unchecked")
    [.op .add [.var .local (nm "p"), .var .local (nm "off")]] lsK := rfl

theorem e_k : lsK = Bnm.stBody (nm "arr") (nm "i") 16 (.op .add [.var .local (nm "p"), .var .local (nm "off")]) lsRest := rfl

theorem lb_hits : Bnm.HitsAt (σ := σ) (nm "arr") (nm "i") 16 lsLB := by
  intro t ht hc
  have H : Hoare σ guestCtx (fun s => s = t) lsLB (fun r _ => (r = none ∨ r = some .continue) →
      ∃ R I : BitVec 64, t.locals.lookup (nm "arr") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 16)) := by
    rw [e_lb]
    refine hoare_decCallS (funSpec_true _) ?_
    intro s _ hst vs _ callee v st _ hst' _
    subst hst
    intro u hu hu' htr hr
    subst hu'
    have hc' : Completes (setVarHOLFinite (nm "total") v { st with locals := s.locals }) lsK := hr
    rw [e_k] at hc'
    obtain ⟨R, I, hR, hI, hm⟩ := Bnm.stBody_hits (σ := σ) (base := nm "arr") (i := nm "i") (k := 16)
      (v := .op .add [.var .local (nm "p"), .var .local (nm "off")]) (rest := lsRest)
      (fun t x h => by
        obtain ⟨_, _, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv h
        exact ⟨_, rfl⟩) _ hu hc'
    rw [TxAl.lk_setVar_ne (by decide)] at hR hI
    exact ⟨R, I, hR, hI, hm⟩
  have htr : Tracked (evaluateHOLFiniteState t lsLB).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  exact H t ht rfl htr hc

abbrev lsLBP : Nat := 68719476759
abbrev lsP : Nat := 1 + 87363779980229997500626 + (1 + 2 + ((2 ^ 35 + 9) * (lsLBP + 1) + 0))

theorem ls_cost : Cost σ guestCtx lsBody lsP := by
  rw [e_ls]
  refine cost_decCall (InitECandidate.Solver.Walk.W10.hFind_cost (f := nm "rlp_list_count") (B := 87363779980229997500626) (by decide_cbv))
    (cost_decCall (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "alloc") (B := 2) (by rfl))
      (cost_dec (cost_dec (cost_seq ?_ (cost_return _)))))
  exact Bnm.cost_while_hit (by decide) (by decide)
    (InitECandidate.Solver.Walk.W10.cost_guest_costAH (p := lsLB) (by decide_cbv)) lb_hits
    (by decide_cbv) (by decide_cbv)

theorem code_ls : guestCode (nm "rlp_list_to_slices") =
    some ([(nm "p", .one), (nm "len", .one)], lsBody, .comb [.one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_rlp_list_to_slices =
      (nm "rlp_list_to_slices", [(nm "p", .one), (nm "len", .one)], lsBody, .comb [.one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 115) (by decide)) ⟨_, rfl⟩ h

theorem ls_callee : CalleeCost σ guestCtx (nm "rlp_list_to_slices") lsP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_ls] at h
  have : actual = lsBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact ls_cost

end InitECandidate.Solver.Rlp
