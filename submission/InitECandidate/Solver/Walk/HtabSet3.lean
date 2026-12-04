import InitECandidate.Solver.Walk.HP23A
import InitECandidate.Solver.Addr35.CostX
import InitECandidate.Solver.Fe.Nf

/-!
# `htab_set` over `hd23A` with returning branches priced as alternatives

`cost_seq_iteRet`: `if c { a } ; q` where `a` always returns costs `max Ba Bq` (not `Ba + Bq`). `htab_set`'s
`leaf == 0` and `eq != 0` branches return, so its price is `1 + fl + max(newLeaf, 1 + memeq + max(…, 1 + diff +
walk + rest))` with the callee prices of `hd23A` (strided `memcpy` / `memeq`, residue-class walks).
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

theorem ite_ret_none {c : ExpHOL 64} {a : ProgHOL 64} (ha : InitECandidate.Solver.Fe.nf a = true)
    {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s (.ite c a .skip)).1 = none) :
    (evaluateHOLFiniteState s (.ite c a .skip)).2 = s := by
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)]
  dsimp only
  split
  · split
    · intro _; rw [evaluateHOLFiniteState_skip]
    · intro hn; exact absurd hn (InitECandidate.Solver.Fe.nf_sound a ha s)
  · intro hn; simp at hn

theorem cost_seq_iteRet {c : ExpHOL 64} {a q : ProgHOL 64} {Ba Bq : Nat}
    (ha : Cost σ guestCtx a Ba) (hnf : InitECandidate.Solver.Fe.nf a = true) (hq : Cost σ guestCtx q Bq) :
    Cost σ guestCtx (.seq (.ite c a .skip) q) (max Ba Bq) := by
  intro s hs hto
  have hi := cost_ite (c := c) ha (cost_skip (σ := σ) (X := guestCtx))
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c a .skip) q)] at hto ⊢
  dsimp only at hto ⊢
  cases h1 : (evaluateHOLFiniteState s (.ite c a .skip)).1 with
  | none =>
      simp only [h1] at hto ⊢
      have he := ite_ret_none hnf h1
      rw [he] at hto ⊢
      obtain ⟨h2, h3⟩ := hq s hs hto
      exact ⟨by omega, h3⟩
  | some r =>
      simp only [h1] at hto ⊢
      obtain ⟨h2, h3⟩ := hi s hs (by rw [h1]; exact hto)
      exact ⟨by omega, h3⟩

def iteC : ProgHOL 64 → ExpHOL 64 | .ite c _ _ => c | _ => .const 0
def iteA : ProgHOL 64 → ProgHOL 64 | .ite _ a _ => a | p => p
theorem eITE1 : ITE1 = .ite (iteC ITE1) (iteA ITE1) .skip := rfl
theorem eITE2 : ITE2 = .ite (iteC ITE2) (iteA ITE2) .skip := rfl

theorem eHs : hsBody = .dec (nm "klen") .one (.load .one (.op .add [.var .local (nm "t"), cw 0]))
    (.dec (nm "stride") .one (.load .one (.op .add [.var .local (nm "t"), cw 8]))
      (.decCall (nm "leaf") .one (nm "htab_find_leaf") [.var .local (nm "t"), .var .local (nm "key")]
        (.dec (nm "keys") .one (.load .one (.op .add [.var .local (nm "t"), cw 32]))
          (.seq ITE1 (.decCall (nm "eq") .one (nm "memeq") [.op .add [.var .local (nm "keys"), .panop .mul [.var .local (nm "leaf"), .var .local (nm "stride")]], .var .local (nm "key"), .var .local (nm "klen")]
            (.seq ITE2 (.decCall (nm "d") .one (nm "htab_first_diff") [.var .local (nm "key"), .op .add [.var .local (nm "keys"), .panop .mul [.var .local (nm "leaf"), .var .local (nm "stride")]], .var .local (nm "klen")]
              (.dec (nm "nodes") .one (.load .one (.op .add [.var .local (nm "t"), cw 40]))
                (.dec (nm "p") .one (cw 0) (.dec (nm "n") .one (.load .one (.op .add [.var .local (nm "t"), cw 56])) HK3)))))))))) := rfl

def cA (p : ProgHOL 64) : Option Nat :=
  costAX (fun g => HChunk.hd23A.1.lookup g) (fun g => HChunk.hd23A.2.1.contains g)
    (fun g => HChunk.hd23A.2.1.contains g || HChunk.hd23A.2.2.contains g) p

def hsP3 : Nat :=
  1 + flP2 + (max 38654705732 (1 + 9663676429 + (max 0
    (1 + 34359738386 + ((walkK2 + 1) * (0 + 1) + 67645735034)))))

theorem hsP3_eq : hsP3 = 180388626654 := by unfold hsP3 flP2 walkK2; decide

theorem hs_body3 : Cost σ guestCtx hsBody hsP3 := by
  have cost_A : ∀ {p : ProgHOL 64} {B : Nat}, cA p = some B → Cost σ guestCtx p B :=
    fun h => InitECandidate.Solver.AddrX.cost_of_costAX HChunk.hd23A_sound h
  have hK3 : Cost σ guestCtx HK3 ((walkK2 + 1) * (0 + 1) + 67645735034) :=
    cost_seq loop2_cost2 (cost_A (p := REST) (B := 67645735034) (by decide_cbv))
  have hmeq : CalleeCost σ guestCtx (nm "memeq") 9663676429 :=
    calleeCost_of_tbl (HChunk.hd23A_sound (σ := σ)).1 (by decide_cbv)
  have hfd : CalleeCost σ guestCtx (nm "htab_first_diff") 34359738386 :=
    calleeCost_of_tbl (HChunk.hd23A_sound (σ := σ)).1 (by decide_cbv)
  have h1 : Cost σ guestCtx (iteA ITE1) 38654705732 := cost_A (by decide_cbv)
  have h2 : Cost σ guestCtx (iteA ITE2) 0 := cost_A (by decide_cbv)
  rw [eHs, eITE1, eITE2]
  unfold hsP3
  exact cost_dec (cost_dec (cost_decCall fl_cost2 (cost_dec (cost_seq_iteRet h1 (by decide_cbv)
    (cost_decCall hmeq (cost_seq_iteRet h2 (by decide_cbv)
      (cost_decCall hfd (cost_dec (cost_dec (cost_dec hK3))))))))))

theorem hs_cost3 : CalleeCost σ guestCtx (nm "htab_set") hsP3 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_hs] at h
  have : actual = hsBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact hs_body3


end InitECandidate.Solver.Walk

#print axioms InitECandidate.Solver.Walk.hs_cost3
