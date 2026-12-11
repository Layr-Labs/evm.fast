import InitECandidate.Solver.MemSafe.Ptx.PtCode
import InitECandidate.Solver.AddrDec.RuleK
import InitECandidate.Solver.Walk.HFind23

/-!
# Stride-8 memory-domain bound for `ptS157` (the log-append loop in `process_transaction`)

`ptS157` is `while i < nl { var slot = lst_push(lds 1 (bo + 40), 8); *slot = lds 1 (lp + i * 8); i = i + 1 }`.
Every completed iteration executes `lds 1 (lp + i * 8)` with `lp` and `i` untouched by `lst_push`
(call restores caller's locals), so `lp + i * 8` is mapped in `guestCtx.memaddrs`, `lp` is kept, and
`i` steps by `1`. `AddrDec.cost_while_addrM` (stride `8`) bounds the loop by
`(2 ^ 35 + 8 + 7) / 8 + 1 = 2 ^ 32 + 2` iterations instead of `2 ^ 64 + 1` (`4.3 billion×` drop),
cutting `ptS157` from `1.783 × 10^{29}` to `4.151 × 10^{19}`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Ptx
open InitECandidate.Solver.AddrDec

variable {σ : Type}

abbrev logPushBodyPrice : Nat := 1 + 9663676433 + 0
abbrev logPushLoopPrice : Nat := ((2 ^ 35 + 8 + (8 - 1)) / 8 + 1) * (logPushBodyPrice + 1)

private theorem ptS184_cost : Cost σ guestCtx ptS184 logPushBodyPrice := by
  unfold ptS184 ptS185 logPushBodyPrice
  have hlp : CalleeCost σ guestCtx (nm "lst_push") 9663676433 :=
    InitECandidate.Solver.Walk.hFind23_cost (B := 9663676433) (by decide_cbv)
  exact cost_decCall hlp (cost_seq (cost_store _ _) (cost_assign _ _ _))

private theorem ptS184_hit :
    ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t ptS184 →
      ∃ R I : BitVec 64, t.locals.lookup (nm "lp") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 8) := by
  intro t ht hc
  have htr : Tracked (evaluateHOLFiniteState t ptS184).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  let G : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "lp") = some (.val (.word R)) ∧
    t.locals.lookup (nm "i") = some (.val (.word I)) ∧
    Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 8)
  have H : Hoare σ guestCtx (fun s => s = t) ptS184 (fun r _ => r = none ∨ r = some .continue → G) := by
    unfold ptS184
    refine hoare_decCall (funRet_true _) ?_
    intro s hs hs_eq _ _ v st _
    subst hs_eq
    unfold ptS185
    refine Spec.hoare_seq (R := fun r _ => r = none ∧ G) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    swap
    · exact Spec.hoare_assign fun _ _ hp _ _ _ _ => hp.2
    refine Spec.hoare_store fun s1 hs1 hst w val mem _ hval _ => ⟨rfl, ?_⟩
    obtain ⟨addr, haddr, hmem, -⟩ := Spec.ev_load_one hval
    obtain ⟨R, Y, hR, hY, haddr'⟩ := Spec.Inv.ev_add2_inv haddr
    obtain ⟨I, C, hI, hC, hY'⟩ := Spec.Inv.ev_mul2_inv hY
    rw [ev_cw] at hC
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at haddr' hC hY'
    subst haddr' hC hY'
    have hlp : s.locals.lookup (nm "lp") = some (.val (.word R)) := by
      change s1.locals.lookup (nm "lp") = some (.val (.word R)) at hR
      rw [hst, lookup_update_ne _ _ (by decide)] at hR
      exact hR
    have hi : s.locals.lookup (nm "i") = some (.val (.word I)) := by
      change s1.locals.lookup (nm "i") = some (.val (.word I)) at hI
      rw [hst, lookup_update_ne _ _ (by decide)] at hI
      exact hI
    exact ⟨R, I, hlp, hi, Or.inl (hs1.2.1 ▸ hmem)⟩
  exact H t ht rfl htr hc

theorem c_ptS157 : Cost σ guestCtx ptS157 logPushLoopPrice := by
  unfold ptS157
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addrM (strideAddr (nm "lp") (nm "i") 8) lo (L + alignSlack 64) 8 8
    (by decide) (by unfold addrStepMax at hL; omega) ptS184_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := ptS184_hit t ht hc
    have hI' := stepsB_sound (σ := σ) (nm "i") true ptS184 (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "lp") ptS184 (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    refine ⟨R + I * BitVec.ofNat 64 8, by unfold strideAddr wordLocal; rw [hR, hI],
      hit_offset hdom hLs hm, BitVec.ofNat 64 8, by decide, by decide, ?_⟩
    unfold strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
  · rw [hsl]; unfold logPushLoopPrice
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

#eval ("logPushLoopPrice", logPushLoopPrice)
#print axioms c_ptS157

end InitECandidate.Solver.MemSafe.PtC
