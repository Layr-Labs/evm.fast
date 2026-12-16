import InitECandidate.Solver.ModB.Modexp
import InitECandidate.Solver.MemSafe.Mod.PreCode
import InitECandidate.Solver.Improvements.TopBitFunction

/-!
# `pre_modexp` over the bounded `modexp`

The three guards `if len >+ 1024 { throw … }` leave `blen, elen, mlen ≤ 1024` (`guardA`), which is `ModB.MxPre` at the
`modexp` call; every other statement is priced by the walk table.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.ModB
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Mod ModexpLocalRules ModexpGuardedCost

variable {σ : Type}

theorem guardA {L : LF} {x : String} {k : ProgHOL 64} {K : Nat} (hx : (nm x, isW) ∈ L)
    (hq : Inv.CostP σ guestCtx (Hold ((nm x, smallNat 1024) :: L)) k K) :
    Inv.CostP σ guestCtx (Hold L) (pmGuard x k) (max 0 0 + K) := by
  unfold pmGuard
  refine Inv.costP_seq (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip))
    (hoare_ite hoare_raise (hoare_skip ?_)) hq
  rintro s _ ⟨h, hv⟩ _
  obtain ⟨a, y, ha, hy, hfalse⟩ := cmp_false hv
  rw [ev_cw] at ha
  cases ha
  have hL := lower_false hfalse
  refine hold_cons ⟨y, by simpa only [ev_lv] using hy, by simpa using hL⟩ h

theorem modexp_pre {L : LF} (hb : (nm "blen", smallNat 1024) ∈ L) (he : (nm "elen", smallNat 1024) ∈ L)
    (hm : (nm "mlen", smallNat 1024) ∈ L) :
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → Hold L s → ∀ vs,
      evs s [lv (nm "bp"), lv (nm "blen"), lv (nm "ep"), lv (nm "elen"), lv (nm "mp"), lv (nm "mlen"),
        lv (nm "out")] = some vs → ∀ callee, MxPre vs (callEntryStateHOLFinite s callee) := by
  intro s _ h vs hvs _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
  obtain ⟨a2, r2, rfl, -, h3⟩ := evs_cons_inv h2
  obtain ⟨a3, r3, rfl, e3, h4⟩ := evs_cons_inv h3
  obtain ⟨a4, r4, rfl, -, h5⟩ := evs_cons_inv h4
  obtain ⟨a5, r5, rfl, e5, -⟩ := evs_cons_inv h5
  rw [ev_lv] at e1 e3 e5
  refine ⟨?_, ?_, ?_⟩
  · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero]; rw [← e1]; exact lk_of_hold hb h
  · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero]; rw [← e3]; exact lk_of_hold he h
  · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero]; rw [← e5]; exact lk_of_hold hm h

theorem pre_body (hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn) :
    Inv.CostP σ guestCtx (Hold []) pmBody 39006776980007605 := by
  unfold pmBody pmHdr pmBl pmBlen pmEl pmElen pmMl pmMlen pmExp pmHlen pmHead pmCost pmCharge pmOut pmMk
    pmA1 pmA2 pmA3 pmC
  exact Inv.CostP.mono
    (decK (by decide_cbv)
    (decK (by decide_cbv)
    (decK (by decide_cbv)
    (decK (by decide_cbv)
    (seqK (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "buffer_read") (B := 19327352860) (by decide_cbv)) _) (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "sat_word") (B := 0) (by decide_cbv))
    (guardA (x := "blen") (by simp)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "sat_word") (B := 0) (by decide_cbv))
    (guardA (x := "elen") (by simp)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "sat_word") (B := 0) (by decide_cbv))
    (guardA (x := "mlen") (by simp)
    (decK (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "min") (B := 0) (by decide_cbv))
    (seqK (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "buffer_read") (B := 19327352860) (by decide_cbv)) _) (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "modexp_gas") (B := 6) (by decide_cbv))
    (seqK (callC (tc (f := nm "charge_gas") (B := 0) (by decide_cbv)) _) (by decide_cbv)
    (seqK (cost_ite (cost_decCall (tc (f := nm "alloc") (B := 2) (by decide_cbv)) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))) cost_skip) (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (seqK (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "buffer_read") (B := 19327352860) (by decide_cbv)) _) (by decide_cbv)
    (seqK (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "buffer_read") (B := 19327352860) (by decide_cbv)) _) (by decide_cbv)
    (seqK (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "buffer_read") (B := 19327352860) (by decide_cbv)) _) (by decide_cbv)
    (Inv.costP_seq (R := fun _ => True)
      (Inv.costP_callD (mx_callee hbit) (modexp_pre (by simp) (by simp) (by simp)))
      (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (callC (tc (f := nm "heap_release") (B := 0) (by decide_cbv)) _)
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))))))))))))))))))))))))))))))))))
    (by decide)

theorem pre_cost {σ : Type} : CalleeCost σ guestCtx (nm "pre_modexp") 39006776980007605 := by
  have hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn := by
    intro vs body cl sh hl s hs loc r hr p n args cap v hret
    obtain ⟨w,hw,how⟩ := TopBitFunction.funSpec_bounded (σ := σ) guestCtx_code vs body cl sh hl s hs loc r hr p n
      args cap v hret
    exact ⟨w, congrArg some hw, how⟩
  intro vs body lc rs hl
  obtain ⟨ps, hbody⟩ := lookupCode_some hl
  rw [guestCtx_code, code_pre_modexp] at hbody
  have he : body = pmBody := (congrArg (fun row => row.2.1) (Option.some.inj hbody)).symm
  rw [he]
  exact Inv.cost_of_costP_true ((pre_body hbit).pre (fun _ _ _ => fun p hp => by simp at hp))

#print axioms pre_cost

end InitECandidate.Solver.ModB
