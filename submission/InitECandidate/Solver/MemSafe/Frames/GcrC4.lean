import InitECandidate.Solver.MemSafe.Frames.GcrC3

/-! # `generic_create` under `G`: the conditional cost entry -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 3200000
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types

variable {σ : Type} {X : Ctx 64}

/-- **`generic_create`'s price under `PreGCR`**, `increment_nonce` / `start_child` priced under
`G` at the calls the memory-safety walk reaches. -/
theorem gcr_condCost {H : Hooks σ} (hD : DrvCfg guestC H tEV tCK) (hFo : FoldOK σ X guestC H)
    (hK : Shards.GuestHooks H) (hMH : ∀ Γ (s : State σ) o, o.ty = tMSGs → H.wf Γ s o)
    {M : Nat} {gwS : List MlS} (hKc : GcrCallees σ X H M gwS) {Binc Bsc : Nat}
    (hCc : GcrCosts σ X H M gwS Binc Bsc) :
    CondCost σ X guestC H (nm "generic_create") (sgA 4 (nmEv :: nmCC :: gwS)) (PreGCR M)
      (bBodyG Binc Bsc) := by
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ, p, hG, hps0, _,
    ⟨en, ca, ms, mz, hvs, fs, e0, c0, rest, hch, hfs, hE0, hsp, hΦM, hJ0, hbuf⟩⟩
  subst hvs
  rw [hFo.hX] at hl
  obtain ⟨ps, hps, hlk⟩ := lookupCode_k hl
  rw [code_gcr] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨rfl, rfl, -⟩ := hps
  have L : ∀ (k : Nat) (x : MlS × ShapeHOL) (v : ValueHOL 64), gcrParams[k]? = some x →
      (gcrArgs en ca ms mz)[k]? = some v → s0.locals.lookup x.1 = some v :=
    fun k x v h1 h2 => by rw [hloc]; exact hlk k x v h1 h2
  have lca := L 1 _ _ rfl rfl
  have lmz := L 3 _ _ rfl rfl
  haveI : Fact (ChainOf s0 fs) := ⟨hch.chain⟩
  have hk0 : KG H (nmEv :: nmCC :: gwS) Γ s0 p fs e0 [ca] 0 s0 :=
    ⟨hJ0, Γ, p, runT_refl hG hps0, hch, hE0, by omega,
      fun b hb => by simp only [List.mem_singleton] at hb; subst hb; exact hbuf p hps0, rfl, rfl⟩
  exact (hc_body hD hFo hK hMH hKc hCc (gw := nmEv :: nmCC :: gwS) (fun g h => h) hfs hk0 lca lmz
    hsp hΦM).2 s0 hs0 rfl

end InitECandidate.Solver.MemSafe.Frames

#print axioms InitECandidate.Solver.MemSafe.Frames.gcr_condCost
