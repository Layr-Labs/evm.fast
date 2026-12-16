import InitECandidate.Solver.Bnm.HitDiv
import InitECandidate.Solver.SortAddr.Hit
import InitECandidate.Solver.MemSafe.PtC.K2
import InitECandidate.Solver.MemSafe.Ptx.PtL15
import InitECandidate.Solver.KeyL.Ins
import InitECandidate.Solver.Copy.Tiny

/-!
# `process_transaction`: the access-list key copy loop is bounded by the memory domain

The inner body is priced with the exact literal-length `Copy.Tiny.memcpy_split` bounds for its
two `memcpy` lengths (`20` and `32`).

`while i < nal { var acc2 = …; var ns = …; var j = 0; while j < ns { memcpy(al_keys + 52 k, …, 20);
memcpy(…, 32); k = k + 1; j = j + 1 } … }`: a completed inner iteration's first `memcpy` (length `20`)
returned, so it wrote `al_keys + 52 k` (`SortAddr.memcpy_spec`), a mapped address moving by 52
(`Bnm.cost_while_hit`). The outer loop keeps the counter rule (`cost_while_inc_less`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

theorem al_hits : InitECandidate.Solver.Bnm.HitsAt (σ := σ) (nm "al_keys") (nm "k") 52 ptS213 := by
  intro t ht hc
  unfold ptS213 at hc
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc
  have H : Hoare σ guestCtx (fun s => s = t) ptS215
      (fun r _ => r = none → ∃ R I : BitVec 64, t.locals.lookup (nm "al_keys") = some (.val (.word R)) ∧
        t.locals.lookup (nm "k") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 52)) := by
    unfold ptS215 callD
    refine hoare_callD (InitECandidate.Solver.SortAddr.memcpy_spec guestCtx_code) ?_
    intro s _ hst vs hvs callee v st hR _
    subst hst
    intro _
    obtain ⟨a, r1, rfl, ha, h2⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, -, h3⟩ := evs_cons_inv h2
    obtain ⟨c, r3, rfl, hc', h4⟩ := evs_cons_inv h3
    rw [evs_nil] at h4
    cases h4
    rw [ev_cw] at hc'
    cases hc'
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv ha
    obtain ⟨R, I, hR', hI', hW⟩ := InitECandidate.Solver.Bnm.stride_inv ha
    refine ⟨R, I, hR', hI', ?_⟩
    rw [← hW]
    exact hR v rfl (x + y) (BitVec.ofNat 64 20) rfl rfl (by decide)
  have h1' : (evaluateHOLFiniteState t ptS215).1 = none := h1
  exact H t ht rfl (by rw [h1']; trivial) h1'

/-- The first inner-body call `memcpy(al_keys + 52 k, …, 20)` priced with the exact
length-20 `Copy.Tiny.splitCopy` bound (13). -/
theorem c215 : Cost σ guestCtx ptS215 (1 + Copy.Tiny.splitCopy 20 + 0) := by
  unfold ptS215 callD
  refine Inv.cost_of_costP_true (Inv.costP_callD
    (Copy.Tiny.memcpy_split (σ := σ) (X := guestCtx) (M := 20) (by decide) guestCtx_code) ?_)
  intro s _ _ vs' hvs' _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨a2, r2, rfl, e2, -⟩ := evs_cons_inv h2
  rw [ev_cw] at e2; cases e2
  exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩

/-- The second inner-body call `memcpy(…, …, 32)` priced with the exact length-32
`Copy.Tiny.splitCopy` bound (15). -/
theorem c217 : Cost σ guestCtx ptS217 (1 + Copy.Tiny.splitCopy 32 + 0) := by
  unfold ptS217 callD
  refine Inv.cost_of_costP_true (Inv.costP_callD
    (Copy.Tiny.memcpy_split (σ := σ) (X := guestCtx) (M := 32) (by decide) guestCtx_code) ?_)
  intro s _ _ vs' hvs' _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨a2, r2, rfl, e2, -⟩ := evs_cons_inv h2
  rw [ev_cw] at e2; cases e2
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

/-- The inner body (`memcpy(al_keys + 52 k, …, 20); memcpy(…, 32); k = k + 1; j = j + 1`) with the
exact-length `Copy.Tiny.splitCopy` bounds for the two literal lengths (30; was `32778`). -/
theorem c213 : Cost σ guestCtx ptS213 30 := by
  have h : Cost σ guestCtx ptS213
      ((1 + Copy.Tiny.splitCopy 20 + 0) + ((1 + Copy.Tiny.splitCopy 32 + 0) + (0 + 0))) := by
    unfold ptS213 ptS214 ptS216
    exact cost_seq c215 (cost_seq c217 (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))
  exact h.mono (by decide)

theorem c212 : Cost σ guestCtx ptS212 (((2 ^ 35 + 8) / 52 + 2) * (30 + 1)) :=
  InitECandidate.Solver.Bnm.cost_while_hit_div (base := nm "al_keys") (i := nm "k") (k := 52)
    (by decide) (by decide) c213 al_hits (by decide_cbv) (by decide_cbv)

theorem c208 : Cost σ guestCtx ptS208 alBodyPrice :=
  cost_dec (cost_dec (cost_dec (cost_seq c212 (cost_assign _ _ _))))

theorem nalOK_le_cap {E : PtE σ} (hP : PtPre E) {nv : BitVec 64} (h : NalOK E nv) :
    nv.toNat ≤ 10485760 := by
  rcases h with rfl | rfl
  · simp
  · obtain ⟨o, ho, hb, ht, hw⟩ := txw_entry hP
    have hsub := hw.2.2.2.1
    have e27 : Hooks.txF E.s0.memory o 27 = cnt0 E := by unfold Hooks.txF cnt0 Obj.cell; rw [hb]
    rw [e27] at hsub
    rcases hsub with h0 | ⟨x, hx, -, hxt, hsz, -⟩
    · omega
    · obtain ⟨p, -, hord, hL, -⟩ := hP.hG
      have hl := (hL.1 x hx).2.2.2.2
      have hreg : (Types.guestC.ty x.ty).region = .heap := by rw [hxt]; decide
      rw [hreg] at hl
      have := hord.2.1
      have hhe : heapEnd = 2952790016 := rfl
      unfold Region.Live heapBase at hl
      omega

theorem alLoop_costP {E : PtE σ} {En0 : Env} {S : FS} {ak nv nkv w : BitVec 64} {rp rl : BitVec 64} {buf n : Nat}
    {CV : List (BitVec 64)} (hP : PtPreX E) (K : L2C E En0 S ak nv nkv w rp rl buf n CV) :
    Inv.CostP σ guestCtx (PA E (LE2 En0 0 0) S) ptS61 (cbd ptS61) := by
  rw [cbdAlLoop]
  unfold ptS61 alLoopPrice
  have hnv_le : nv.toNat ≤ 10485760 := nalOK_le_cap hP.toPtPre K.hnv
  have e_nal : ∀ iv kv : BitVec 64, LE2 En0 iv kv (nm "nal") = some (.val (.word nv)) := by
    intro iv kv; unfold LE2; simp (config := {decide := true}) [Env.set]; exact K.hnal
  have e_i : ∀ iv kv : BitVec 64, LE2 En0 iv kv (nm "i") = some (.val (.word iv)) := by
    intro iv kv; unfold LE2; simp (config := {decide := true}) [Env.set]
  have hs : Steps σ (nm "i") (· + 1) ptS208 := by
    have h := stepsB_sound (σ := σ) (nm "i") true ptS208 (by decide_cbv)
    simpa [stepFun] using h
  let mu : State σ → Nat := fun s => 10485760 -
    match s.locals.lookup (nm "i") with
    | some (.val (.word w)) => w.toNat
    | _ => 0
  refine Inv.CostP.pre (Inv.costP_while (I := I2 E En0 S nv) mu 10485760
    (fun s h => i2_clk s h) (fun _ => rfl) (Inv.costP_of_cost c208) ?_ ?_ ?_) ?_
  · intro s hs' ⟨⟨iv, kv, hle, hkv, hpa⟩, hc⟩ hgood _
    have hlt := cond_lt_true (hpa.2 _ _ (e_i iv kv)) (hpa.2 _ _ (e_nal iv kv)) (by omega) (by omega) hc
    exact (l2_outer_step hP K iv kv hlt hkv s hs' hpa hgood).2
  · intro _ _ _ _
    exact Nat.sub_le _ _
  · intro k s hs' ⟨⟨iv, kv, hle, hkv, hpa⟩, hc, hmu⟩ _ htr
    have hlt := cond_lt_true (hpa.2 _ _ (e_i iv kv)) (hpa.2 _ _ (e_nal iv kv)) (by omega) (by omega) hc
    have hi0 : s.locals.lookup (nm "i") = some (.val (.word iv)) := hpa.2 _ _ (e_i iv kv)
    have hi1 : (evaluateHOLFiniteState s ptS208).2.locals.lookup (nm "i") = some (.val (.word (iv + 1))) :=
      hs s iv hi0 htr
    have hip1 : (iv + 1).toNat = iv.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
    have hmu' : 10485760 - iv.toNat = k := by simpa only [mu, hi0] using hmu
    show 10485760 - (match (evaluateHOLFiniteState s ptS208).2.locals.lookup (nm "i") with
      | some (.val (.word w)) => w.toNat
      | _ => 0) < k
    rw [hi1]; dsimp only; rw [hip1]; omega
  · intro s _ hpa
    exact ⟨0, 0, by simp, by simp [nsS], hpa⟩

#print axioms alLoop_costP

end InitECandidate.Solver.MemSafe.PtC
