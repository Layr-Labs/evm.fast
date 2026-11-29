import InitECandidate.Solver.Bnm.Dec

/-!
# Point loops whose body starts with a decoder call on a strided chunk

`while c { var d = base + i·K; ok = f(d, …); … }` with `f` a decoder whose returning calls read their first
argument (`DecHit`): a completed iteration read `base + i·K` (`dl_hits`), so with `i` stepped by one and
`base` kept the loop runs at most `2 ^ 35 + 9` times (`Bnm.cost_while_hit`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def dlBody (d base i : MlS) (K : Nat) (ok f : MlS) (args : List (ExpHOL 64)) (k : ProgHOL 64) : ProgHOL 64 :=
  .dec d .one (.op .add [.var .local base, .panop .mul [.var .local i, cw K]])
    (.decCall ok .one f (.var .local d :: args) k)

theorem dl_hits {d base i : MlS} {K : Nat} {ok f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    (hf : FunSpec σ guestCtx f (fun vs _ r _ => ∀ v, r = .returned v → DecHit guestCtx vs))
    (hdb : d ≠ base) (hdi : d ≠ i) :
    HitsAt (σ := σ) base i K (dlBody d base i K ok f args k) := by
  intro t ht hc
  unfold dlBody at hc
  obtain ⟨u, hu, hc'⟩ := InitECandidate.Solver.TxAl.dec_completes hc
  obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hu
  obtain ⟨B, I, hB, hI, hW⟩ := stride_inv hu
  refine ⟨B, I, hB, hI, ?_⟩
  have H : Hoare σ guestCtx (fun s => s = setVarHOLFinite d (.val (.word (x + y))) t)
      (.decCall ok .one f (.var .local d :: args) k)
      (fun _ _ => Hit guestCtx.memaddrs (B + I * BitVec.ofNat 64 K)) := by
    refine hoare_decCallS hf ?_
    intro s _ hst vs hvs callee v st hR _ _
    subst hst
    obtain ⟨a, rest, rfl, ha, -⟩ := evs_cons_inv hvs
    have hd : ev (setVarHOLFinite d (.val (.word (x + y))) t) (.var .local d) =
        some (.val (.word (x + y))) := lk_set_self _ _ _
    rw [hd] at ha
    cases ha
    have hit := hR v rfl (x + y) rfl
    rw [hW] at hit
    exact InitECandidate.Solver.Pair.hoare_const fun _ _ => hit
  have htr : Tracked (evaluateHOLFiniteState (setVarHOLFinite d (.val (.word (x + y))) t)
      (.decCall ok .one f (.var .local d :: args) k)).1 := by
    rcases hc' with h | h <;> rw [h] <;> trivial
  exact H (setVarHOLFinite d (.val (.word (x + y))) t) ht rfl htr

theorem cost_while_dl {c : ExpHOL 64} {d base i : MlS} {K : Nat} {ok f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {B : Nat}
    (hf : FunSpec σ guestCtx f (fun vs _ r _ => ∀ v, r = .returned v → DecHit guestCtx vs))
    (hdb : d ≠ base) (hdi : d ≠ i) (hk1 : 1 ≤ K) (hk2 : K ≤ 4096)
    (hb : Cost σ guestCtx (dlBody d base i K ok f args k) B)
    (hsteps : stepsB i true (dlBody d base i K ok f args k) = true)
    (hkeeps : keepsB base (dlBody d base i K ok f args k) = true) :
    Cost σ guestCtx (.while c (dlBody d base i K ok f args k)) ((2 ^ 35 + 9) * (B + 1)) :=
  cost_while_hit hk1 hk2 hb (dl_hits hf hdb hdi) hsteps hkeeps

#print axioms cost_while_dl

end InitECandidate.Solver.Bnm
