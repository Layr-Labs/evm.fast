import InitECandidate.Solver.Walk.FindLeaf
import InitECandidate.Solver.Tight.Find

/-!
# `htab_find_leaf` and `htab_set` with the node walks bounded by the memory domain

`htab_set`'s insertion walk (`while n != 0 { b = ld(nodes + n·32 + 24); if b >=+ d { break }; p = n; n = … }`)
has the same shape as `htab_find_leaf`'s, so `cost_while_walkS` bounds both by `walkK + 1 ≈ 2^40` iterations.
Every other piece of `htab_set` is priced by the tight analyzer (`costFinT`) or the tight table.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev flP : Nat := (walkK + 1) * (0 + 1) + 0

theorem eFl : flBody = .dec (nm "keybits") .one (.panop .mul [.load .one (.op .add [.var .local (nm "t"), cw 0]), cw 8])
    (.dec (nm "nodes") .one (.load .one (.op .add [.var .local (nm "t"), cw 40]))
      (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "t"), cw 56]))
        (.seq (.while flCond flLoopB) (.return (.var .local (nm "n")))))) := rfl

theorem code_fl : guestCode (nm "htab_find_leaf") = some ([(nm "t", .one), (nm "key", .one)], flBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_htab_find_leaf = (nm "htab_find_leaf", [(nm "t", .one), (nm "key", .one)], flBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩ h

theorem fl_cost : CalleeCost σ guestCtx (nm "htab_find_leaf") flP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_fl] at h
  have : actual = flBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this, eFl]
  exact cost_dec (cost_dec (cost_dec (cost_seq loop_cost (cost_return _))))

def hsBody : ProgHOL 64 :=
  ProgHOL.dec (nm "klen") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 0)])) (ProgHOL.dec (nm "stride") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 8)])) (ProgHOL.decCall (nm "leaf") .one (nm "htab_find_leaf") [ExpHOL.var .local (nm "t"), ExpHOL.var .local (nm "key")] (ProgHOL.dec (nm "keys") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 32)])) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "leaf")) ((cw 0))) (ProgHOL.decCall (nm "nl") .one (nm "htab_new_leaf") [ExpHOL.var .local (nm "t"), ExpHOL.var .local (nm "key"), ExpHOL.var .local (nm "value")] (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 56)]) (ExpHOL.var .local (nm "nl"))) (ProgHOL.return ((cw 0))))) (ProgHOL.skip)) (ProgHOL.decCall (nm "eq") .one (nm "memeq") [ExpHOL.op .add [ExpHOL.var .local (nm "keys"), ExpHOL.panop .mul [ExpHOL.var .local (nm "leaf"), ExpHOL.var .local (nm "stride")]], ExpHOL.var .local (nm "key"), ExpHOL.var .local (nm "klen")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.var .local (nm "eq")) ((cw 0))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 40)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "leaf"), (cw 32)], (cw 8)]) (ExpHOL.var .local (nm "value"))) (ProgHOL.return ((cw 0)))) (ProgHOL.skip)) (ProgHOL.decCall (nm "d") .one (nm "htab_first_diff") [ExpHOL.var .local (nm "key"), ExpHOL.op .add [ExpHOL.var .local (nm "keys"), ExpHOL.panop .mul [ExpHOL.var .local (nm "leaf"), ExpHOL.var .local (nm "stride")]], ExpHOL.var .local (nm "klen")] (ProgHOL.dec (nm "nodes") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 40)])) (ProgHOL.dec (nm "p") .one ((cw 0)) (ProgHOL.dec (nm "n") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 56)])) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .notEqual (ExpHOL.var .local (nm "n")) ((cw 0))) (ProgHOL.dec (nm "b") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "n"), (cw 32)], (cw 24)])) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower (ExpHOL.var .local (nm "b")) (ExpHOL.var .local (nm "d"))) (ProgHOL.break) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.assign .local (nm "p") (ExpHOL.var .local (nm "n"))) (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "key"), ExpHOL.shift .lsr (ExpHOL.var .local (nm "b")) ((cw 3))])) (ExpHOL.op .sub [(cw 7), ExpHOL.op .and [ExpHOL.var .local (nm "b"), (cw 7)]]), (cw 1)]) ((cw 0))) (ProgHOL.assign .local (nm "n") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "n"), (cw 32)], (cw 8)]))) (ProgHOL.assign .local (nm "n") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "n"), (cw 32)], (cw 16)])))))))) (ProgHOL.decCall (nm "nl") .one (nm "htab_new_leaf") [ExpHOL.var .local (nm "t"), ExpHOL.var .local (nm "key"), ExpHOL.var .local (nm "value")] (ProgHOL.decCall (nm "ni") .one (nm "htab_new_internal") [ExpHOL.var .local (nm "t"), ExpHOL.var .local (nm "d")] (ProgHOL.seq (ProgHOL.assign .local (nm "nodes") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 40)]))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "ni"), (cw 32)], (cw 0)]) (ExpHOL.var .local (nm "p"))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "nl"), (cw 32)], (cw 0)]) (ExpHOL.var .local (nm "ni"))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "n"), (cw 32)], (cw 0)]) (ExpHOL.var .local (nm "ni"))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "key"), ExpHOL.shift .lsr (ExpHOL.var .local (nm "d")) ((cw 3))])) (ExpHOL.op .sub [(cw 7), ExpHOL.op .and [ExpHOL.var .local (nm "d"), (cw 7)]]), (cw 1)]) ((cw 0))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "ni"), (cw 32)], (cw 8)]) (ExpHOL.var .local (nm "nl"))) (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "ni"), (cw 32)], (cw 16)]) (ExpHOL.var .local (nm "n")))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "ni"), (cw 32)], (cw 8)]) (ExpHOL.var .local (nm "n"))) (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "ni"), (cw 32)], (cw 16)]) (ExpHOL.var .local (nm "nl"))))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "p")) ((cw 0))) (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 56)]) (ExpHOL.var .local (nm "ni"))) (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "p"), (cw 32)], (cw 8)])) (ExpHOL.var .local (nm "n"))) (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "p"), (cw 32)], (cw 8)]) (ExpHOL.var .local (nm "ni"))) (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "p"), (cw 32)], (cw 16)]) (ExpHOL.var .local (nm "ni"))))) (ProgHOL.return ((cw 0)))))))))))))))))))))) 

def decB : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ b => b | .decCall _ _ _ _ b => b | p => p
def fst : ProgHOL 64 → ProgHOL 64 | .seq a _ => a | p => p
def snd : ProgHOL 64 → ProgHOL 64 | .seq _ b => b | p => p
def wb : ProgHOL 64 → ProgHOL 64 | .while _ b => b | p => p
def HK := decB (decB (decB (decB hsBody)))
def ITE1 := fst HK
def HK2 := decB (snd HK)
def ITE2 := fst HK2
def HK3 := decB (decB (decB (decB (snd HK2))))
def LP2 := fst HK3
def LB2 := wb LP2
def REST := snd HK3

theorem eLP2 : LP2 = .while flCond LB2 := rfl

theorem hs_hit (t : PanSemStateFiniteExact 64 σ) (_ : InCtx t guestCtx)
    (hc : (evaluateHOLFiniteState t LB2).1 = none) :
    ∃ Nn V : BitVec 64, t.locals.lookup (nm "nodes") = some (.val (.word Nn)) ∧
      t.locals.lookup (nm "n") = some (.val (.word V)) ∧ t.memaddrs (Nn + V * 32 + 24) := by
  have e : LB2 = .dec (nm "b") .one (.load .one flAddr) (match LB2 with | .dec _ _ _ r => r | p => p) := rfl
  rw [e] at hc
  obtain ⟨v, hv, -⟩ := InitECandidate.Solver.HtFd.dec_completes (Or.inl hc)
  obtain ⟨w, hw, hm⟩ := load_hitE hv
  obtain ⟨x, y, z, hx, hy, hz, hxyz⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.ev_add3_inv' hw
  obtain ⟨p, q, hp, hq, hpq⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
  rw [ev_cw] at hq hz
  cases hq; cases hz
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxyz hpq
  refine ⟨x, p, hx, hp, ?_⟩
  rw [hxyz, hpq] at hm
  rw [BitVec.add_assoc]
  exact hm

theorem loop2_cost : Cost σ guestCtx LP2 ((walkK + 1) * (0 + 1)) := by
  rw [eLP2]
  have hok : loopOkWalk flCond LB2 = true := by decide_cbv
  unfold loopOkWalk at hok
  split at hok
  · rename_i n hn
    have hnn : n = nm "n" := by
      have : walkVar flCond = some (nm "n") := rfl
      rw [this] at hn; exact (Option.some.inj hn).symm
    subst hnn
    simp only [Bool.and_eq_true] at hok
    obtain ⟨⟨⟨⟨hokn, hcr⟩, hni⟩, has⟩, hnc⟩ := hok
    exact cost_while_walkS (InitECandidate.Solver.Tight.cost_guest_costAT (B := 0) (by decide_cbv))
      (niB_sound _ _ hni) (assignsB_sound _ _ has) (noContB_sound _ hnc) hokn hcr (walkVar_word hn)
      (nm "nodes") (by decide) 24 hs_hit
  · cases hok

abbrev hsP : Nat := 1 + flP + (549755814048 + (1 + 137438953508 + (0 + (1 + 343597383770 +
  ((walkK + 1) * (0 + 1) + 962072674587)))))

theorem hs_body : Cost σ guestCtx hsBody hsP := by
  have hK3 : Cost σ guestCtx HK3 ((walkK + 1) * (0 + 1) + 962072674587) :=
    cost_seq loop2_cost (InitECandidate.Solver.Tight.cost_guest_costAT (p := REST) (by decide_cbv))
  have hmeq : CalleeCost σ guestCtx (nm "memeq") 137438953508 := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
  have hfd : CalleeCost σ guestCtx (nm "htab_first_diff") 343597383770 := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
  unfold hsBody
  refine cost_dec (cost_dec (cost_decCall fl_cost (cost_dec (cost_seq
    (InitECandidate.Solver.Tight.cost_guest_costAT (p := ITE1) (by decide_cbv))
    (cost_decCall hmeq (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAT (p := ITE2) (by decide_cbv))
      (cost_decCall hfd (cost_dec (cost_dec (cost_dec hK3))))))))))

theorem code_hs : guestCode (nm "htab_set") = some ([(nm "t", .one), (nm "key", .one), (nm "value", .one)], hsBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_htab_set = (nm "htab_set", [(nm "t", .one), (nm "key", .one), (nm "value", .one)], hsBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 138) (by decide)) ⟨_, rfl⟩ h

theorem hs_cost : CalleeCost σ guestCtx (nm "htab_set") hsP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_hs] at h
  have : actual = hsBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact hs_body

end InitECandidate.Solver.Walk

#print axioms InitECandidate.Solver.Walk.hs_cost
#print axioms InitECandidate.Solver.Walk.fl_cost
