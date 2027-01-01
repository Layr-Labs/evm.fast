import InitECandidate.Solver.Tight2.Band6ListFast
import InitECandidate.Solver.Band6.UbCost

/-!
# Typed balance, code and nonce change lists

The postcondition of bal_ensure_account gives a typed account descriptor.
Its fields at offsets 16, 24 and 32 are the balance, nonce and code lists,
respectively. The builder can therefore charge a typed list growth on
a miss, using the allocated backing array for the scan bound.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.ChangeLists
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.Band6.KeepStCnt
open InitECandidate.Solver.Band6
open InitECandidate.Solver.HpAm

variable {σ : Type}

/-! Extend the 40-byte list proof to code changes with 24-byte elements. -/

abbrev lst24MaxN : Nat := heapSpanBytes / 24

def Lst24PreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (L : Obj) (idx : BitVec 64),
    G guestC (guestHooksR (σ := σ)) Γ s ∧ L ∈ Γ ∧ L.ty = tLSTk ∧
    vs = [.val (.word L.base), .val (.word (BitVec.ofNat 64 24)), .val (.word idx)]

private theorem lst_obj_size_le {p : Ptrs} {Γ : Gam} {x : Obj}
    (hord : p.Ordered) (hL : Layout guestC p Γ) (hx : x ∈ Γ) : x.size ≤ heapSpanBytes := by
  have hlive := (hL.1 x hx).2.2.2.2
  rcases hord with ⟨h1, h2, h3, h4, h5, -⟩
  cases hreg : (guestC.ty x.ty).region <;> rw [hreg] at hlive <;>
    simp only [Region.Live, heapSpanBytes, MemSafe.heapBase, MemSafe.heapEnd, MemSafe.scratchEnd] at hlive h1 h2 h3 h4 h5 ⊢ <;> omega

theorem lst24_len_le {Γ : Gam} {L : Obj} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hLΓ : L ∈ Γ) (hLt : L.ty = tLSTk) :
    (lN s.memory L).toNat ≤ lst24MaxN := by
  obtain ⟨p, -, hord, hLay, -, -, -, hW⟩ := id hG
  have hLt' : L.ty ∈ lstTys := by rw [hLt]; decide
  have hlw : lstW Γ s L := lstHooks_guestR.get Γ s L hLt' (hW L hLΓ)
  obtain ⟨-, -, -, hNleC, _, x, hx, -, -, hsz⟩ := hlw
  have hxspan : x.size ≤ heapSpanBytes := lst_obj_size_le hord hLay hx
  have hE24 : lstE L.ty = 24 := by rw [hLt]; decide
  rw [hE24] at hsz
  have : 24 * (lN s.memory L).toNat ≤ heapSpanBytes := by
    have := Nat.mul_le_mul_left 24 hNleC; omega
  unfold lst24MaxN; omega

abbrev bUpsert24G : Nat := (lst24MaxN + 1) * (0 + 1) + (1 + bLpFast + 0)

private theorem upsertLoopBody_pure (s : State σ) :
    (evaluateHOLFiniteState s upsertLoopBody).2.memory = s.memory ∧
    (evaluateHOLFiniteState s upsertLoopBody).2.globals = s.globals ∧
    (evaluateHOLFiniteState s upsertLoopBody).2.memaddrs = s.memaddrs ∧
    (evaluateHOLFiniteState s upsertLoopBody).2.be = s.be := by
  unfold upsertLoopBody
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  cases h1 : evaluateHOLFiniteState s (.ite _ (.return _) .skip) with
  | mk r1 t1 =>
    have hp1 : t1.memory = s.memory ∧ t1.globals = s.globals ∧ t1.memaddrs = s.memaddrs ∧ t1.be = s.be := by
      rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
      split at h1
      · split at h1
        · rw [evaluateHOLFiniteState_skip] at h1; cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
        · rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
          split at h1
          · cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
          · split at h1 <;> (cases h1; exact ⟨rfl, rfl, rfl, rfl⟩)
      · cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
    cases r1 with
    | none =>
      dsimp only; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · exact hp1
      · split <;> exact hp1
    | some _ => exact hp1

theorem upsert24_cost_G :
    Inv.CalleeCostP σ guestCtx (nm "lst_upsert_idx") Lst24PreG bUpsert24G := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hKeepN : keepsB (nm "n") upsertLoopBody = true := by decide_cbv
  have hKeepL : keepsB (nm "l") upsertLoopBody = true := by decide_cbv
  have hKeepEsz : keepsB (nm "esz") upsertLoopBody = true := by decide_cbv
  have hStepI : stepsB (nm "i") true upsertLoopBody = true := by decide_cbv
  have hBody0 : Cost σ guestCtx upsertLoopBody 0 := by
    unfold upsertLoopBody
    exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by omega)
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_upsert (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, Γ, L, idx, hG0, hLΓ, hLt, hvs⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 24))) := by rw [hloc]; exact hB
  have hNle : (lN s0.memory L).toNat ≤ lst24MaxN := lst24_len_le hG0 hLΓ hLt
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) upsertBody bUpsert24G from H s0 hs0 rfl hg0
  unfold upsertBody bUpsert24G
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1' : v1 = .val (.word (lN s0.memory L)) := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw s0 8)) hv1
  subst hv1'
  refine Inv.costP_dec fun s2 _ hs2 vp _ _ => ?_
  subst s2
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3; cases hv3
  let InvU : State σ → Prop := fun u =>
    u.memory = s0.memory ∧ u.globals = s0.globals ∧ u.memaddrs = s0.memaddrs ∧ u.be = s0.be ∧
    u.locals.lookup (nm "l") = some (.val (.word L.base)) ∧
    u.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 24))) ∧
    u.locals.lookup (nm "n") = some (.val (.word (lN s0.memory L))) ∧
    ∃ iv : BitVec 64, iv.toNat ≤ (lN s0.memory L).toNat ∧ u.locals.lookup (nm "i") = some (.val (.word iv))
  let μU : State σ → Nat := fun u =>
    match u.locals.lookup (nm "i") with
    | some (.val (.word iv)) => (lN s0.memory L).toNat - iv.toNat
    | _ => 0
  have hInit : InvU (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "p") vp (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L))) s0))) := by
    refine ⟨rfl, rfl, rfl, rfl, ?_, ?_, ?_, 0#64, Nat.zero_le _, lk_set_self _ _ _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hl0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hStepInv : ∀ u, InCtx u guestCtx → InvU u ∧ CondTrue u upsertCond →
      Completes u upsertLoopBody →
      InvU (evaluateHOLFiniteState u upsertLoopBody).2 := by
    intro u _ ⟨⟨hm, hgl, hma, hbe, hl, hesz, hn, iv, hiv, hi⟩, hc⟩ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    rw [ev_lw hi] at ha; rw [ev_lw hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold lst24MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega)
        (by unfold lst24MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega) hab
    have hp := upsertLoopBody_pure u
    have hex : LoopExit (evaluateHOLFiniteState u upsertLoopBody).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hi' := stepsB_sound (nm "i") true upsertLoopBody hStepI u iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold lst24MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega
    refine ⟨hp.1.trans hm, hp.2.1.trans hgl, hp.2.2.1.trans hma, hp.2.2.2.trans hbe,
      (keepsB_sound (nm "l") upsertLoopBody hKeepL u hex).trans hl,
      (keepsB_sound (nm "esz") upsertLoopBody hKeepEsz u hex).trans hesz,
      (keepsB_sound (nm "n") upsertLoopBody hKeepN u hex).trans hn,
      iv + 1, by omega, by simpa [stepFun] using hi'⟩
  refine Inv.costP_seq (R := InvU) ?_ ?_ ?_
  · refine (Inv.costP_while (I := InvU) μU lst24MaxN (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost hBody0) ?_ ?_ ?_).pre (fun t _ ht => ht ▸ hInit)
    · intro u hu h _ hcomp; exact hStepInv u hu h hcomp
    · intro u _ ⟨_, _, _, _, _, _, _, iv, _, hi⟩ _
      simp only [μU, hi]; omega
    · intro k u _ ⟨⟨_, _, _, _, _, _, hn, iv, hiv, hi⟩, hc, hk⟩ _ hcomp
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
      rw [ev_lw hi] at ha; rw [ev_lw hn] at hb; cases ha; cases hb
      have hlt : iv.toNat < (lN s0.memory L).toNat :=
        hSlt iv (lN s0.memory L) (by unfold lst24MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega)
          (by unfold lst24MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega) hab
      have hi' := stepsB_sound (nm "i") true upsertLoopBody hStepI u iv hi hcomp
      have hadd : (iv + 1).toNat = iv.toNat + 1 := by
        have h1 : (1 : BitVec 64).toNat = 1 := rfl
        rw [BitVec.toNat_add, h1]; unfold lst24MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle; omega
      simp only [μU, hi] at hk
      simp only [μU, hi', stepFun, if_true, hadd]; omega
  · refine hoare_pre (hoare_while (I := InvU) (fun _ h => h) ?_ (fun _ _ h _ _ => h))
      (fun t _ ht => ht ▸ hInit)
    intro u hu ⟨hI, hc⟩ ht
    refine ⟨fun hr => hStepInv u hu ⟨hI, hc⟩ (Or.inl hr),
      fun hr => hStepInv u hu ⟨hI, hc⟩ (Or.inr hr),
      fun hr => by
        exfalso
        have : (evaluateHOLFiniteState u upsertLoopBody).1 ≠ some .break := by
          unfold upsertLoopBody
          rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
          cases h1 : evaluateHOLFiniteState u (.ite _ (.return _) .skip) with
          | mk r1 t1 =>
            have hnb1 : r1 ≠ some .break := by
              rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
              split at h1
              · split at h1
                · rw [evaluateHOLFiniteState_skip] at h1; cases h1; simp
                · rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
                  split at h1
                  · cases h1; simp
                  · split at h1 <;> (cases h1; simp)
              · cases h1; simp
            cases r1 with
            | none =>
              dsimp only; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
              split
              · simp
              · split <;> simp
            | some rv => simpa using hnb1
        exact this hr,
      fun _ hreq h => by rw [hreq] at h; cases h⟩
  · refine Band.costP_decCall (lst_push_cost_G (σ := σ)) ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
    intro u _ ⟨hm, hgl, hma, hbe, hl, hesz, _⟩ vs' hvs' cal'
    rw [evs_cons (lp_ev_lv hl) (evs_cons (lp_ev_lv hesz) evs_nil)] at hvs'; cases hvs'
    refine ⟨Γ, L, Struct.G_congr (s := s0) hH hm hgl hma hbe hG0, hLΓ, by rw [hLt]; decide, ?_⟩
    have hE24 : lstE L.ty = 24 := by rw [hLt]; decide
    rw [hE24]

/-- Only the first argument has a precondition. -/
def EnsArg0 (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ ADDR : BitVec 64, vs[0]? = some (.val (.word ADDR)) ∧ EnsPreT [.val (.word ADDR)] s

private theorem cost_ad {P : State σ → Prop} {body : ProgHOL 64} {B j ty : Nat}
    (hj : j < 5) (ht : adTy.slot j = .ptr ty)
    (hpre : ∀ s, P s → ∃ ADDR IDX : BitVec 64,
      s.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      s.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧ EnsPreT [.val (.word ADDR)] s)
    (hk : ∀ (u : State σ) (Γ : Gam) (L : Obj) (IDX : BitVec 64),
      G guestC (guestHooksR (σ := σ)) Γ u → L ∈ Γ → L.ty = ty →
      u.locals.lookup (nm "idx") = some (.val (.word IDX)) →
      (∀ w, ev u (adLd (8*j)) = some w → w = .val (.word L.base)) →
      Inv.CostP σ guestCtx (fun t => t = u) body B) :
    Inv.CostP σ guestCtx P (.decCall (nm "ad") .one (nm "bal_ensure_account")
      [lv (nm "addr")] body) (1 + bEnsT + B) := by
  have hH := guestHooksR_lawful (σ := σ)
  have hcall : ∀ s, P s → ∀ vs, evs s [lv (nm "addr")] = some vs →
      ∀ cal, EnsPreT vs (callEntryStateHOLFinite s cal) := by
    intro s hs vs hvs cal
    obtain ⟨ADDR, -, ha, -, Γ, p, hG, hp, hEa⟩ := hpre s hs
    rw [evs_cons (lp_ev_lv ha) evs_nil] at hvs; cases hvs
    exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
      hEa⟩
  refine Band.costP_decCall (ens_cost_typed (σ := σ)) (fun s _ => hcall s)
    (sumRel_fun (sumSpec_bal_ensure_account (σ := σ))) ?_
  intro s _ hs vs hvs cal v st hrel _ hsh
  obtain ⟨ADDR, IDX, ha, hi, -⟩ := hpre s hs
  obtain ⟨Γ, p, hG, hp, hEa⟩ := hcall s hs vs hvs cal
  rw [evs_cons (lp_ev_lv ha) evs_nil] at hvs; cases hvs
  obtain ⟨Γ', _, _, hc, hpost⟩ := hrel (by simp [Good]) (by simp [Abortive]) Γ hG
    ⟨p, hp, argsOK_any1⟩ hEa
  obtain ⟨-, AD, rfl, o, ho, hob, hot⟩ := hpost v rfl
  let u := setVarHOLFinite (nm "ad") (.val (.word AD)) { st with locals := s.locals }
  have hGu : G guestC (guestHooksR (σ := σ)) Γ' u :=
    Struct.G_congr (s := st) hH rfl rfl rfl rfl hc.2.2.2.2.2.1
  obtain ⟨_, _, _, hLay, hFl, -⟩ := id hGu
  have hsz : 8 * j + 8 ≤ o.size := by
    have := (hLay.1 o ho).2.2.2.1; rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit := hFl o ho j hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl, ht] at hfit
  obtain ⟨L, hL, hLb, hLt⟩ := hfit
  have hcell : o.cell j = AD + BitVec.ofNat 64 (8*j) := by unfold Obj.cell; rw [hob]
  rw [hcell] at hLb
  refine hk u Γ' L IDX hGu hL hLt ((lk_set_ne _ _ (by decide)).trans hi) ?_
  intro w hw
  have hlad : u.locals.lookup (nm "ad") = some (.val (.word AD)) := lk_set_self _ _ _
  have hv := lp_ev_ld (ev_add2 (lp_ev_lv hlad) (ev_cw _ (8*j))) hw
  rw [← hLb] at hv
  exact hv

def balanceCost : Nat := 1 + bEnsT + (1 + bUpsert40G + 0)
def codeCost : Nat := 1 + bEnsT + (1 + bUpsert24G + 0)

theorem abc_cost : Inv.CalleeCostP σ guestCtx (nm "add_balance_change") EnsArg0 balanceCost := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, sb, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_add_balance_change (by decide) (by decide) (by decide) hl
  obtain ⟨I, rfl⟩ := val_of_shapeEq_one sb
  unfold bcBody balanceCost
  refine cost_ad (j := 2) (ty := tLSTc) (by decide) (by decide) ?_ ?_
  · rintro s ⟨hloc, ADDR, h0, hEa⟩
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    exact ⟨ADDR, I, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hEa⟩
  intro u Γ L IDX hG hL hLt hi hld
  refine Band.costP_decCall (upsert40_cost_G (σ := σ)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  rintro t _ rfl vs' hvs' cal
  obtain ⟨a, r, rfl, ha, hr⟩ := evs_cons_inv hvs'
  rw [evs_cons (ev_cw _ 40) (evs_cons (lp_ev_lv hi) evs_nil)] at hr; cases hr
  exact ⟨Γ, L, IDX, Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hG, hL, hLt,
    by rw [hld a ha]⟩

theorem acc_cost : Inv.CalleeCostP σ guestCtx (nm "add_code_change") EnsArg0 codeCost := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, sb, -, -, hA, hB, -, -⟩ :=
    Bn.lookupCode_four code_add_code_change (by decide) hl
  obtain ⟨I, rfl⟩ := val_of_shapeEq_one sb
  unfold ccBody codeCost
  refine cost_ad (j := 4) (ty := tLSTk) (by decide) (by decide) ?_ ?_
  · rintro s ⟨hloc, ADDR, h0, hEa⟩
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    exact ⟨ADDR, I, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hEa⟩
  intro u Γ L IDX hG hL hLt hi hld
  refine Band.costP_decCall (upsert24_cost_G (σ := σ)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _))))
  rintro t _ rfl vs' hvs' cal
  obtain ⟨a, r, rfl, ha, hr⟩ := evs_cons_inv hvs'
  rw [evs_cons (ev_cw _ 24) (evs_cons (lp_ev_lv hi) evs_nil)] at hr; cases hr
  exact ⟨Γ, L, IDX, Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hG, hL, hLt,
    by rw [hld a ha]⟩

/-! A nonce scan writes only on a hit, which returns immediately.
The miss path preserves the typed list for the following push. -/

private def NSafe (Γ : Gam) (L : Obj) (s : State σ) : Prop :=
  G guestC (guestHooksR (σ := σ)) Γ s ∧ s.locals.lookup (nm "l") = some (.val (.word L.base))

private theorem nonce_scan {Γ : Gam} {L : Obj} :
    Hoare σ guestCtx (NSafe Γ L) ncLoop (fun r t => r = none → NSafe Γ L t) := by
  unfold ncLoop
  refine hoare_while (I := NSafe Γ L) (fun s h => h) ?_ (fun _ _ h _ _ => h)
  refine hoare_seq (R := fun r t => (r = none ∧ NSafe Γ L t) ∨ ∃ v, r = some (.returned v)) ?_ ?_ ?_
  · refine hoare_ite ?_ (hoare_skip fun t _ h => Or.inl ⟨rfl, h.1.1⟩)
    refine hoare_seq (R := fun r _ => r = none) ?_ (fun _ _ _ hr _ h => absurd h hr) ?_
    · exact hoare_ite (hoare_store fun _ _ _ _ _ _ _ _ _ => rfl) (hoare_skip fun _ _ _ => rfl)
    · exact hoare_return fun _ _ _ v _ => Or.inr ⟨v, rfl⟩
  · intro r t _ hr _ h
    rcases h with ⟨h, -⟩ | ⟨v, rfl⟩
    · exact absurd h hr
    · exact ⟨by simp, by simp, by simp, by simp⟩
  · refine hoare_assign fun t _ h w hw _ => ?_
    rcases h with ⟨-, hG, hl⟩ | ⟨_, hv⟩
    · exact ⟨fun _ => ⟨Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hG,
          (lk_set_ne _ _ (by decide)).trans hl⟩, by simp, by simp, by simp⟩
    · cases hv

def nonceCost : Nat :=
  1 + bEnsT + (((2 ^ 35 + 8) / 16 + 2) * (0 + 1) + (1 + bLpFast + 0))

theorem anc_cost (hloop : Cost σ guestCtx ncLoop (((2 ^ 35 + 8) / 16 + 2) * (0 + 1))) :
    Inv.CalleeCostP σ guestCtx (nm "add_nonce_change") EnsArg0 nonceCost := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, sb, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_add_nonce_change (by decide) (by decide) (by decide) hl
  obtain ⟨I, rfl⟩ := val_of_shapeEq_one sb
  unfold ncBody nonceCost
  refine cost_ad (j := 3) (ty := tLSTn) (by decide) (by decide) ?_ ?_
  · rintro s ⟨hloc, ADDR, h0, hEa⟩
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    exact ⟨ADDR, I, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hEa⟩
  intro u Γ L IDX hG hL hLt hi hld
  unfold ncRest ncTail
  refine Inv.costP_dec fun t _ ht v hv _ => ?_
  subst t
  have hv' := hld v hv; subst hv'
  refine Inv.costP_dec fun s1 _ hs1 vn _ _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 vp _ _ => ?_
  subst hs2
  refine Inv.costP_dec fun s3 _ hs3 vi _ _ => ?_
  subst hs3
  refine Inv.costP_seq (R := NSafe Γ L) (Inv.costP_of_cost hloop) (hoare_pre nonce_scan ?_) ?_
  · rintro t _ ht
    subst ht
    refine ⟨Struct.G_congr (s := u) guestHooksR_lawful rfl rfl rfl rfl hG, ?_⟩
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
  · refine Band.costP_decCall (lst_push_cost_G (σ := σ)) ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _))))
    rintro t _ ⟨hGt, hlt⟩ vs' hvs' cal
    rw [evs_cons (lp_ev_lv hlt) (evs_cons (ev_cw _ 16) evs_nil)] at hvs'; cases hvs'
    exact ⟨Γ, L, Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hGt, hL,
      by rw [hLt]; decide, by rw [hLt]; rfl⟩

/-! The three removal sites use different record sizes. Charge the
stride bound for the width guaranteed at the corresponding call. -/

def removeCost (m : Nat) : Nat :=
  1 + Htab.bGetFast + (0 + ((1 + BalR.blrPKFast m + 0) + 0))

def BrcPreG (m : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (K E : BitVec 64),
    G guestC (guestHooksR (σ := σ)) Γ s ∧ BalNN s Γ ∧
    vs[0]? = some (.val (.word K)) ∧
    vs[2]? = some (.val (.word E)) ∧ m ≤ E.toNat ∧ E.toNat ≤ 4096

theorem brc_cost (m : Nat) (hm : 1 ≤ m) : Inv.CalleeCostP σ guestCtx (nm "bal_remove_change") (BrcPreG m) (removeCost m) := by
  have hH := guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, hA, -, hC, -⟩ :=
    InitECandidate.Solver.MemSafe.Bn.lookupCode_four code_bal_remove_change (by decide) hl
  unfold rcBody removeCost
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro s _ ⟨hloc, Γ, K, E, hG, ⟨T0, hT0, hT0t, hbal⟩, h0, h2, h1, h2'⟩ vs' hvs' cal'
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have hbal' : s.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
      AllocImpl.lookup_of_gword hbal
    change ev s (gv (nm "bal_accounts")) = some a1 at ha1
    rw [HtabEntries.ev_gv hbal'] at ha1; cases ha1
    have hA' : ev s (lv (nm "addr")) = some (.val (.word K)) := by rw [ev_lv, hloc]; exact hA
    rw [hA'] at ha2; cases ha2
    have hG' : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal') :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ)) hG' (by simpa using hT0) rfl
      (by rw [hT0t]; exact Hooks.hkOf_of_tab (by decide))
  · rintro s _ ⟨hloc, -, -, E, -, -, -, h2, h1, h2'⟩ _ _ _ v st _ _ _
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at h2; subst h2
    refine Inv.CostP.pre (P := fun t => ∃ E' : BitVec 64,
      t.locals.lookup (nm "esz") = some (.val (.word E')) ∧ m ≤ E'.toNat ∧ E'.toNat ≤ 4096) ?_ ?_
    · refine Inv.costP_seq (R := fun t => ∃ E' : BitVec 64,
        t.locals.lookup (nm "esz") = some (.val (.word E')) ∧ m ≤ E'.toNat ∧ E'.toNat ≤ 4096)
        (Inv.CostP.mono (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) (by omega)) ?_ ?_
      · intro t _ ⟨E', hE', ha, hb⟩ _ hn
        exact ⟨E', (keepsB_sound (σ := σ) (nm "esz") _ (by decide_cbv) t (Or.inl hn)).trans hE', ha, hb⟩
      · refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD (InitECandidate.Solver.BalR.blr_calleeK_fast m hm) ?_)
          (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
        rintro t _ ⟨E', hE', ha, hb⟩ vs' he _
        obtain ⟨va, vb, vc, rfl, _, hb', _⟩ := Mpt.Leaves.evs_three_inv' he
        have : ev t (lv (nm "esz")) = some (.val (.word E')) := hE'
        rw [this] at hb'; cases hb'
        exact ⟨E', rfl, ha, hb⟩
    · rintro t _ rfl
      exact ⟨E, by rw [lk_set_ne _ _ (by decide), hloc]; exact hC, h1, h2'⟩

end InitECandidate.Solver.Tight2.ChangeLists
