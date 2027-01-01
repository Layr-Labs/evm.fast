import InitECandidate.Solver.Tight2.StorageFront
import InitECandidate.Solver.Tight2.BuilderPruned
import InitECandidate.Solver.Improvements.MergeIncorporate

/-!
# Heap amortization for update_builder_from_tx and incorporate_tx_into_block

Retain the footprint of the account-write table while pricing storage.
The combined account and outer storage counts share their 128-byte
per-entry allowance, and three table headers occupy 264 bytes. The
maximum of the two loop prices at this combined count bounds their sum.
Where state initialization has been traced to the caller, the live journal
reserves 131072 further units of 128 bytes. These units constrain the layout
but do not count as loop iterations. Calls without that fact use zero reserve.
A terminating storage lookup also retains the weighted witness decoder's
exceptional bound, so only one exiting step is charged.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.MemSafe.Stor
open InitECandidate.Solver.Wit.WstAmort (IsNorm)
open InitECandidate.Solver.Band3
open InitECandidate.Solver.Band6
open InitECandidate.Solver.Band6.WgsAmort (IskAmortPre bMc32Fast isSuf_ne_none ne_none_decCall)
open InitECandidate.Solver.HpAm (hpOf hpOf_of PreGet hpMono_sumSpecA hpMono_csumm tracked_of_isNorm bEnsT ens_cost_typed EnsPreT)

variable {σ : Type}

/-! ## 3. Pure-heap amortized `ubLoop2` (AM-GM) → `update_builder_from_tx` → `incorporate_tx_into_block` -/

def bInnerNTight_XY (X Y : Nat) : Nat := 1 + bIskSplit + bIRTightN_XY X Y
def bInnerATight : Nat := max (1 + bIskExit) (1 + bIskSplit + bIRTightA)
def bL2INTight_XY (X Y : Nat) : Nat := 1 + 0 + bInnerNTight_XY X Y
def bL2IATight : Nat := max (1 + 0) (1 + 0 + bInnerATight)
def reserve (j : Bool) : Nat := if j then 131072 else 0

def Reserved (j : Bool) (Γ : Gam) : Prop :=
  reserve j = 0 ∨ ∃ x ∈ Γ, x.ty = tJOURNAL ∧ 128 * reserve j ≤ x.size

theorem Reserved.ext {j : Bool} {Γ Γ' : Gam} (h : Reserved j Γ) (he : Ext Γ Γ') :
    Reserved j Γ' := by
  rcases h with hz | ⟨x,hx,ht,hs⟩
  · exact Or.inl hz
  obtain ⟨y,hy,_,ht',hs'⟩ := he x hx
  exact Or.inr ⟨y,hy,ht'.trans ht,hs.trans hs'⟩

def netBudget (j : Bool) : Nat := jointBudget bL2AmGmBase - 128 * reserve j

def bL2NTight (j : Bool) : Nat :=
  3 * BuilderHeapCountFast.cap20 +
  netBudget j * netBudget j * netBudget j / (27 * 128 * 144 * 40)
def bL2ATight (j : Bool) : Nat := (bL2NTight j) + (bIterX bL2AmGmBase 0 + bL2IATight)

/-- Price the exact alternatives at the three record widths.
Balance changes store 40 bytes, nonce changes 16 and code changes 24. -/
def bEqTight : Nat :=
  max (1 + BuilderPruned.balanceCost + 0) (1 + BuilderPruned.removeCost 40 + 0) +
    (max (1 + BuilderPruned.nonceCost + 0) (1 + BuilderPruned.removeCost 16 + 0) +
      ((1 + Copy.Tiny.tinyCopy 32 + 0) +
        max (1 + BuilderPruned.bGcG32 + (1 + BuilderPruned.codeCost + 0))
            (1 + BuilderPruned.removeCost 24 + 0)))

def bL1Tight : Nat :=
  1 + 0 + ((1 + BuilderAccounts.bIsaG + (0 + (1 + 0 + bEqTight))) + 0)

def bAWTightN (j : Bool) : Nat := (bL2NTight j)
def bAWTightA (j : Bool) : Nat := (bL2ATight j)

def bIncTightN (j : Bool) : Nat := (1 + (bAWTightN j)) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge)
def bIncTightA (j : Bool) : Nat := max (1 + (bAWTightA j)) ((1 + (bAWTightN j)) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge))

private theorem bEnsAmN_le_bEnsT_b6 : bEnsAmN ≤ bEnsT := by decide +kernel

private theorem bInnerNTight_XY_le_A (X Y : Nat) : bInnerNTight_XY X Y ≤ bInnerATight := by
  have hcap := lst40CapXY_le X Y
  have hba := bEnsAmN_le_bEnsT_b6
  have hAsw : bAswAmN_XY X Y ≤ bAswAmA := by
    have h1 : bUpsert40AmNN (lst40CapXY X Y) ≤ bUpsert40G := by
      unfold bUpsert40AmNN bUpsert40G
      generalize bLpFast = k; generalize lst40CapXY X Y = m at hcap ⊢; generalize lst40MaxN = n at hcap ⊢
      omega
    unfold bAswAmN_XY
    change 1 + bEnsAmN + (1 + Htab.bGetFast + (0 + (1 + bUpsert40AmNN (lst40CapXY X Y) + 0))) ≤
      1 + bEnsT + (1 + Htab.bGetFast + (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0 + (1 + bUpsert40G + 0)))
    generalize bEnsAmN = a at hba ⊢; generalize bEnsT = b at hba ⊢
    generalize Htab.bGetFast = c; generalize Htab.bSetFast = d
    generalize bUpsert40AmNN (lst40CapXY X Y) = e at h1 ⊢; generalize bUpsert40G = f at h1 ⊢
    omega
  have hRsw := bRswTight_XY_le X Y
  unfold bInnerNTight_XY bInnerATight bIRTightN_XY bIRTightA
  generalize bAswAmN_XY X Y = a at hAsw ⊢; generalize bAswAmA = b at hAsw ⊢
  generalize bRswTight_XY X Y = c at hRsw ⊢; generalize bRswTight = d at hRsw ⊢
  generalize bIskSplit = e; generalize bIskExit = f
  omega

private theorem bL2INTight_XY_le (X Y : Nat) :
    bL2INTight_XY X Y + 1 ≤ bL2AmGmBase + lst40CapXY X Y := by
  unfold bL2INTight_XY bInnerNTight_XY bIRTightN_XY bAswAmN_XY bRswTight_XY
    bUpsert40AmNN bBlr40GN bL2AmGmBase bIRBase
  generalize bIskSplit = a; generalize bEnsAmN = b; generalize Htab.bGetFast = c
  generalize Htab.bDelFast = d; generalize bBlrExit40 = e; generalize lst40CapXY X Y = f
  omega

private theorem bIterX_mono (C X : Nat) : bIterX C X ≤ bIterX C 0 := by
  unfold bIterX
  have hR : jointBudget C - 128 * X ≤ jointBudget C - 128 * 0 := by omega
  exact Nat.add_le_add_left (Nat.div_le_div_right (Nat.mul_le_mul hR hR)) _

variable {j : Bool}

private theorem account_budget (j : Bool) :
    BuilderHeapCountFast.cap20 * (bL1Tight + 1) ≤ bL2NTight j := by
  cases j <;> decide +kernel

private theorem amgm_outer_reserved (j : Bool) (X : Nat)
    (hXcap : X ≤ BuilderHeapCountFast.cap20) :
    X * (bIterX bL2AmGmBase (reserve j + X) + 1) ≤ bL2NTight j := by
  by_cases hX : 128 * X ≤ netBudget j
  case neg =>
    have hz : jointBudget bL2AmGmBase - 128 * (reserve j + X) = 0 := by
      unfold netBudget at hX; omega
    unfold bIterX bL2NTight
    rw [hz]
    omega
  set W := netBudget j
  set R := W - 128 * X
  have hsum : 128 * X + R = W := by omega
  have hcub : X * ((R * R) / (4 * 144 * 40)) ≤ (W * W * W) / (27 * 128 * 144 * 40) := by
    refine (Nat.le_div_iff_mul_le (by omega)).mpr ?_
    have hdiv : (4 * 144 * 40) * ((R * R) / (4 * 144 * 40)) ≤ R * R := Nat.mul_div_le _ _
    have hmul : 4 * (X * ((R * R) / (4 * 144 * 40)) * (27 * 128 * 144 * 40)) =
        27 * (128 * X) * ((4 * 144 * 40) * ((R * R) / (4 * 144 * 40))) := by ring
    have hle1 : 27 * (128 * X) * ((4 * 144 * 40) * ((R * R) / (4 * 144 * 40))) ≤
        27 * (128 * X) * (R * R) := Nat.mul_le_mul_left _ hdiv
    have hle2 : 27 * (128 * X) * (R * R) = 27 * (128 * X) * R * R := by ring
    have hc := amgm_cubic_le (128 * X) R
    rw [hsum] at hc
    have hle3 : 4 * W * W * W = 4 * (W * W * W) := by ring
    omega
  have hexp : X * (bIterX bL2AmGmBase (reserve j + X) + 1) =
      3 * X + X * ((R * R) / (4 * 144 * 40)) := by
    have hR : jointBudget bL2AmGmBase - 128 * (reserve j + X) = R := by
      unfold R W netBudget; omega
    unfold bIterX; rw [hR]; ring
  rw [hexp]
  exact Nat.add_le_add (Nat.mul_le_mul_left 3 hXcap) hcub

/-- Both loops compete for the same heap. At fixed total count W+X,
replacing every iteration by the more expensive of the two prices bounds
their sum. The storage price uses the residual bytes after both tables. -/
private theorem amgm_joint_le (j : Bool) (W X : Nat) (hcap : W + X ≤ BuilderHeapCountFast.cap20) :
    W * (bL1Tight + 1) + X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) ≤ bL2NTight j := by
  by_cases h : bL1Tight + 1 ≤ bIterX bL2AmGmBase (reserve j + (W + X)) + 1
  · refine le_trans (Nat.add_le_add_right (Nat.mul_le_mul_left W h) _) ?_
    rw [← Nat.add_mul]
    exact amgm_outer_reserved j (W + X) hcap
  · refine le_trans (Nat.add_le_add_left (Nat.mul_le_mul_left X (show bIterX bL2AmGmBase (reserve j + (W + X)) + 1 ≤ bL1Tight + 1 by omega)) _) ?_
    rw [← Nat.add_mul]
    exact le_trans (Nat.mul_le_mul_right _ hcap)
      (account_budget j)

section ub_walk
variable {cs : List Cap} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

private theorem cdecE_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} (G : ValueHOL 64 → Prop) {Bn Ba : Nat}
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v)
    (hbody : ∀ v, G v → AmortHp σ guestCtx (PE cs Γ0 s0 p0 (E.set n v) F) body Bn Ba) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine (hbody v (hfact Γ s v ⟨hIV, hLL, hFF⟩ hv)).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, le_set ⟨hLL, hFF⟩ n v, hFF⟩

private theorem cdecEF_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} (G : ValueHOL 64 → Gam → Prop) {Bn Ba : Nat}
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v Γ)
    (hbody : ∀ v, AmortHp σ guestCtx (PE cs Γ0 s0 p0 (E.set n v) (fun Γ => F Γ ∧ G v Γ)) body Bn Ba) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  refine (hbody v).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, le_set ⟨hLL, hFF⟩ n v, hFF, hfact Γ s v ⟨hIV, hLL, hFF⟩ hv⟩

private theorem cdec_cap_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n : MlS} {e : ExpHOL 64} {body : ProgHOL 64} {E : Env} {F : Gam → Prop}
    {Bn Ba C : Nat} (hn : E n = none)
    (hload : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v →
      ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ C)
    (hbody : AmortHp σ guestCtx
      (fun s => PE cs Γ0 s0 p0 E F s ∧ BoundedInitializedLoop.LocalCap n C s) body Bn Ba) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n .one e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  obtain ⟨cw, rfl, hcw⟩ := hload Γ s v ⟨hIV, hLL, hFF⟩ hv
  refine hbody.pre fun t _ ht => ?_
  rcases ht.symm with rfl
  refine ⟨⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, ?_, hFF⟩, cw, lk_set_self _ _ _, hcw⟩
  intro y w hy
  have hne : n ≠ y := fun he => by rw [← he, hn] at hy; cases hy
  exact (lk_set_ne _ _ hne).trans (hLL y w hy)

private theorem cdecE_keep_cap_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    {n cap : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {E : Env} {F : Gam → Prop} {Bn Ba C : Nat} (G : ValueHOL 64 → Prop) (hne : n ≠ cap)
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v)
    (hbody : ∀ v, G v → AmortHp σ guestCtx
      (fun s => PE cs Γ0 s0 p0 (E.set n v) F s ∧ BoundedInitializedLoop.LocalCap cap C s) body Bn Ba) :
    AmortHp σ guestCtx
      (fun s => PE cs Γ0 s0 p0 E F s ∧ BoundedInitializedLoop.LocalCap cap C s) (.dec n sh e body) Bn Ba := by
  refine amhp_dec fun s _ hp v hv _ => ?_
  obtain ⟨⟨Γ, hIV, hLL, hFF⟩, cw, hc, hcw⟩ := hp
  refine (hbody v (hfact Γ s v ⟨hIV, hLL, hFF⟩ hv)).pre fun t _ ht => ?_
  rcases ht.symm with rfl
  exact ⟨⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩,
    le_set ⟨hLL, hFF⟩ n v, hFF⟩, cw, (lk_set_ne _ _ hne).trans hc, hcw⟩

private theorem citemE_amhp (hH : HooksLawful guestC (guestHooksR (σ := σ))) {rn : MlS} {k : ProgHOL 64}
    {tabv iv : MlS} {E : Env} {F : Gam → Prop} {th0 : Nat} {TW IW : BitVec 64} {Bkn Bka : Nat}
    (hth : hkOf th0 = .tab) (hhp : (guestC.ty th0).region = .heap)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0)
    (hF : MonoF F) (ht : E tabv = some (.val (.word TW))) (hi : E iv = some (.val (.word IW)))
    (hTab : ∀ Γ, F Γ → ∃ S ∈ Γ, S.base = TW ∧ S.ty = th0)
    (hk : ∀ v, AmortHp σ guestCtx (PE cs Γ0 s0 p0 (E.set rn v) (fun Γ => F Γ ∧ ItemG th0 v Γ)) k Bkn Bka) :
    AmortHp σ guestCtx (PE cs Γ0 s0 p0 E F)
      (.decCall rn (.comb [.one, .one, .one]) (nm "htab_item") [lv tabv, lv iv] k)
      (1 + 0 + Bkn) (max (1 + 0) (1 + 0 + Bka)) := by
  have hF' := Rec.foldOK_guestR (σ := σ)
  have hItemAm : AmortCalleeHp σ guestCtx (nm "htab_item")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p itemSg.params vs ∧ ItemPre vs s Γ) 0 0 :=
    amhpCallee_of_cost
      (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)))
      (fun _ _ _ => trivial)
      (FunSpec.mono (hpMono_sumSpecA (sumSpec_htab_item_src (σ := σ))) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  refine amhp_decCall hItemAm (fun s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee => by
      have hP : PI cs Γ0 s0 p0 (LE E F) Γ s := ⟨hIV, hLL, hFF⟩
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [le_ev hP.2 ht] at ha1; rw [le_ev hP.2 hi] at ha2; cases ha1; cases ha2
      obtain ⟨pT, hpT, -⟩ := id hP.1.1
      obtain ⟨S, hS0, hSb, hSt⟩ := hTab Γ hP.2.2
      exact ⟨Γ, pT, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
        (Frames.ptrsOf_congr rfl).trans hpT, argsOK_allAny (by simp [itemSg]) rfl,
        ⟨S, hS0, by rw [hSt]; exact hth, by rw [hSt]; exact hhp, IW, by rw [hSb]⟩⟩)
    (FunSpec.and (sumRel_fun (sumSpec_htab_item_src (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "htab_item") (by decide_cbv)))) ?_
  intro s hs ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ hsh
  have hP : PI cs Γ0 s0 p0 (LE E F) Γ s := ⟨hIV, hLL, hFF⟩
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [le_ev hP.2 ht] at ha1; rw [le_ev hP.2 hi] at ha2; cases ha1; cases ha2
  obtain ⟨pT, hpT, -⟩ := id hP.1.1
  obtain ⟨S, hS0, hSb, hSt⟩ := hTab Γ hP.2.2
  obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH hP.1.1 hord0 hL0 (sg := itemSg) (Pre := ItemPre)
    (PW' := fun _ _ _ _ => False) (Q := ItemPost) (vs := [.val (.word TW), .val (.word IW)])
    (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
    ⟨pT, hpT, argsOK_allAny (by simp [itemSg]) rfl⟩
    ⟨S, hS0, by rw [hSt]; exact hth, by rw [hSt]; exact hhp, IW, by rw [hSb]⟩
    (fun g _ => by simp [itemSg]) (fun a h => absurd h (argCells_noBuf (by simp [itemSg])))
    (fun y _ h => absurd h id) hd hbe
  refine (hk v).pre fun t _ ht' => ?_
  rcases ht'.symm with rfl
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b, c], _ =>
  have hx : Ext Γ Γ1 := hc.2.2.2.1
  obtain ⟨S', hS', hS'b, hS't, -⟩ := hx S hS0
  refine ⟨Γ1, ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩,
    ?_, hF Γ Γ1 hx hFF, a, b, c, rfl, fun ha => ?_⟩
  · intro y w hy
    by_cases hyx : y = rn
    · subst hyx; rw [env_set_self] at hy; cases hy; exact lk_set_self _ _ _
    · rw [env_set_ne E _ hyx] at hy; exact (lk_set_ne _ _ (Ne.symm hyx)).trans (hLL y w hy)
  · have hq' := hq (wv [a, b, c]) rfl a b c rfl ha S' hS' (by simp [hS'b, hSb])
      (by rw [hS't, hSt]; exact hth) (by rw [hS't, hSt]; exact hhp)
    rw [hS't, hSt] at hq'; exact hq'

theorem c_inner_amhp_XY (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop}
    {OW CIN a2 b2 c2 a3 b3 c3 IDX : BitVec 64} {X Y : Nat}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2]))
    (he : E (nm "e") = some (wv [a3, b3, c3]))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20 ∧ SrcKey Γ b3 32 tHTl32 ∧ HasTripleFP OW CIN X Y Γ) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E F) ubInner (bInnerNTight_XY X Y) bInnerATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  rw [ubInner_eq]
  refine AmortHp.mono (Bn := 1 + bIskSplit + bIRTightN_XY X Y)
    (Ba := max (1 + bIskExit) (1 + bIskSplit + bIRTightA)) ?_
    le_rfl le_rfl
  refine amhp_decCall (isk_amhp (σ := σ)) ?_ (Bal.sumSpec_idx_start_storage hgs) ?_
  · intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee
    obtain rfl := evs_det hvs (evs_cons_mk (le_rf (i := 1) (ws := [a2, b2, c2]) ⟨hLL, hFF⟩ hs2 (by simp))
      (evs_cons_mk (le_rf (i := 1) (ws := [a3, b3, c3]) ⟨hLL, hFF⟩ he (by simp)) evs_nil))
    obtain ⟨p, hp, -⟩ := id hIV.1
    have hF' := ub_facts Ent hIV
    obtain ⟨KB, hKBg, oK, hoK, hKb, hKt⟩ := hF'.kb
    obtain ⟨IS, hISg, oI, hoI, hIb, hIt⟩ := hF'.is
    exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (Frames.ptrsOf_congr rfl).trans hp, b2, b3, rfl,
      hF'.bsNN, (hk Γ hFF).1, ⟨KB, hKBg, oK, hoK, hKb, hKt⟩, ⟨IS, hISg, oI, hoI, hIb, hIt⟩⟩
  · intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st hSpec _
    obtain rfl := evs_det hvs (evs_cons_mk (le_rf (i := 1) (ws := [a2, b2, c2]) ⟨hLL, hFF⟩ hs2 (by simp))
      (evs_cons_mk (le_rf (i := 1) (ws := [a3, b3, c3]) ⟨hLL, hFF⟩ he (by simp)) evs_nil))
    obtain ⟨p, hp, -⟩ := id hIV.1
    have hF' := ub_facts Ent hIV
    have hG := Struct.trk_G hIV.1
    obtain ⟨Γ1, q1, p1, hc, hpost⟩ := hSpec (by simp [Good]) (by simp [Abortive]) Γ
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl hG)
      ⟨p, (Frames.ptrsOf_congr rfl).trans hp, argsOK_allAny (by simp [storWgsSig]) rfl⟩
      (isPre_of hF' (hk Γ hFF).1)
    have hgw := hpost v rfl
    have hG1 : G guestC (guestHooksR (σ := σ)) Γ1 st := hc.2.2.2.2.2.1
    have hp1 : ptrsOf st = some p1 := hc.2.1
    have hBal1 : BalNN st Γ1 := by
      obtain ⟨T0, hT0, hT0t, hbal⟩ := hF'.balNN
      obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := hc.2.2.2.1 T0 hT0
      refine ⟨T1, hT1, hT1t.trans hT0t, ?_⟩
      unfold gword at hbal ⊢
      change (match st.globals.lookup (nm "bal_accounts") with | some (.val (.word w)) => some w | _ => none) = _
      rw [hgw _ (by decide), hT1b]; exact hbal
    refine (ir_amhp_XY (OW := OW) (CIN := CIN) (X := X) (Y := Y)
      (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3) (IDX := IDX)).pre fun u _ hu => ?_
    rcases hu.symm with rfl
    exact ⟨(lk_set_ne _ _ (by decide)).trans (hLL _ _ hs2),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ he),
      (lk_set_ne _ _ (by decide)).trans (hLL _ _ hidx),
      Γ1, p1, Struct.G_congr (s := st) hH rfl rfl rfl rfl hG1,
      (Frames.ptrsOf_congr rfl).trans hp1, hBal1,
      srcKey_ext hc.2.2.2.1 (hk Γ hFF).2.1, srcKey_ext hc.2.2.2.1 (hk Γ hFF).2.2.1,
      hasTripleFP_ext hc.2.2.2.1 (hk Γ hFF).2.2.2⟩

theorem c_l2_inner_body_amhp_XY (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (_hfe : E (nm "e") = none) {OW a2 b2 c2 IDX CIN : BitVec 64} {X Y : Nat}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ (∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32) ∧ HasTripleFP OW CIN X Y Γ)
    (JW : BitVec 64) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EJ E CIN JW) F) ubL2Inner (bL2INTight_XY X Y) bL2IATight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hNA := bInnerNTight_XY_le_A X Y
  unfold ubL2Inner
  refine AmortHp.mono (Bn := 1 + 0 + (bInnerNTight_XY X Y + 0))
    (Ba := max (1 + 0) (1 + 0 + max bInnerATight (bInnerNTight_XY X Y + 0))) ?_
    (by unfold bL2INTight_XY; omega) (by unfold bL2IATight; omega)
  refine citemE_amhp hH (rn := nm "e") (tabv := nm "inner") (iv := nm "j") (th0 := tHTh32) (TW := CIN) (IW := JW)
    (by decide) (by decide) Ent.hord Ent.hL hF ?_ ?_ (fun Γ h => (hk Γ h).2.1) ?_
  · simp (config := {decide := true}) [EJ, Env.set]
  · simp (config := {decide := true}) [EJ, Env.set]
  intro v
  refine AmortHp.mono (Bn := max (bInnerNTight_XY X Y) 0 + 0)
    (Ba := max (max bInnerATight 0) (max (bInnerNTight_XY X Y) 0 + 0)) ?_
    (by omega) (by omega)
  refine amhp_seq (R := fun _ => True) (amhp_ite ?_ ?_) (fun _ _ _ _ _ => trivial) amhp_assign_local
  · intro s' hs' ⟨⟨Γ, hIV, hLL, hFF⟩, hc⟩ hg
    obtain ⟨a3, b3, c3, hv, hItem⟩ := hFF.2
    subst hv
    have heE : ((EJ E CIN JW).set (nm "e") (wv [a3, b3, c3])) (nm "e") = some (wv [a3, b3, c3]) := env_set_self _ _ _
    have ha : a3 ≠ 0 := rf0_ne (hLL _ _ heE) hc
    have hI := hItem ha
    have k3 := hI.2 32 tHTl32 (by decide) (by decide)
    have T := c_inner_amhp_XY Ent hgs (E := (EJ E CIN JW).set (nm "e") (wv [a3, b3, c3]))
      (F := fun Γ => (F Γ ∧ ItemG tHTh32 (wv [a3, b3, c3]) Γ) ∧ SrcKey Γ b3 32 tHTl32)
      (OW := OW) (CIN := CIN) (X := X) (Y := Y)
      (a2 := a2) (b2 := b2) (c2 := c2) (a3 := a3) (b3 := b3) (c3 := c3) (IDX := IDX)
      (by simp (config := {decide := true}) [EJ, Env.set, hs2]) heE
      (by simp (config := {decide := true}) [EJ, Env.set, hidx])
      (fun Γ' h => ⟨(hk Γ' h.1.1).1.1, (hk Γ' h.1.1).1.2, h.2, (hk Γ' h.1.1).2.2⟩)
    exact T s' hs' ⟨Γ, hIV, hLL, ⟨hFF, k3⟩⟩ hg
  · exact amhp_skip

private theorem noBrk_dec_b6 {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    (hk : InitECandidate.Solver.Copy.NoBrk (σ := σ) k) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.dec x sh e k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
  split
  · simp
  · split
    · exact hk _
    · simp

private theorem noBrk_decCall_b6 {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} (hk : InitECandidate.Solver.Copy.NoBrk (σ := σ) k) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.decCall x sh f args k) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]; dsimp only
  split
  · simp
  · split
    · simp
    · split
      · simp
      · cases h : evaluateHOLFiniteState (_ : State σ) _ with
        | mk r1 t1 =>
          cases r1 with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ => dsimp only; split; exact hk _; simp
            | _ => simp

private theorem noBrk_callD_b6 {f : MlS} {args : List (ExpHOL 64)} :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (callD f args) := by
  intro s
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, none)) f args)]; dsimp only
  split
  · simp
  · split
    · simp
    · split
      · simp
      · cases h : evaluateHOLFiniteState (_ : State σ) _ with
        | mk r1 t1 =>
          cases r1 with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ => dsimp only; split <;> simp
            | _ => simp

private theorem noBrk_while_b6 {c : ExpHOL 64} {body : ProgHOL 64} :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.while c body) := by
  intro s
  induction hclk : s.clock using Nat.strong_induction_on generalizing s with
  | h k ih =>
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]; dsimp only
    split
    · split
      · split
        · simp
        · rename_i h0
          cases hb : evaluateHOLFiniteState (decClockHOLFinite s) body with
          | mk r1 t1 =>
            have hle : t1.clock ≤ (decClockHOLFinite s).clock := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body; rw [hb] at this; exact this
            have hlt : t1.clock < k := by simp [decClockHOLFinite] at hle; omega
            cases r1 with
            | none => exact ih t1.clock hlt t1 rfl
            | some rv =>
              cases rv with
              | «continue» => exact ih t1.clock hlt t1 rfl
              | «break» => simp
              | _ => simp
      · simp
    · simp

private theorem noBrk_ubL2Inner_b6 : InitECandidate.Solver.Copy.NoBrk (σ := σ) ubL2Inner := by
  unfold ubL2Inner ubInner
  exact noBrk_decCall_b6 (CopyS.noBrk_seq
    (CopyS.noBrk_ite
      (noBrk_decCall_b6 (noBrk_dec_b6 (noBrk_decCall_b6
        (CopyS.noBrk_ite noBrk_callD_b6 noBrk_callD_b6))))
      CopyS.noBrk_skip)
    (CopyS.noBrk_assign _ _))

private theorem noBrk_ubL2Body_b6 : InitECandidate.Solver.Copy.NoBrk (σ := σ) ubL2Body := by
  unfold ubL2Body ubThen2
  exact noBrk_decCall_b6 (CopyS.noBrk_seq
    (CopyS.noBrk_ite (noBrk_dec_b6 (noBrk_dec_b6 (noBrk_dec_b6 noBrk_while_b6))) CopyS.noBrk_skip)
    (CopyS.noBrk_assign _ _))

theorem c_inner_loop_amhp_XY (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {OW a2 b2 c2 IDX CIN : BitVec 64} {X Y : Nat} (hYlt : Y < 2 ^ 63)
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ (∃ S ∈ Γ, S.base = CIN ∧ S.ty = tHTh32) ∧ HasTripleFP OW CIN X Y Γ) :
    AmortHp σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EJ E CIN (BitVec.ofNat 64 0)) F s ∧
      BoundedInitializedLoop.LocalCap (nm "icap") Y s)
      (.while (.cmp .less (lvv "j") (lvv "icap")) ubL2Inner)
      (Y * (bL2INTight_XY X Y + 1)) (Y * (bL2INTight_XY X Y + 1) + bL2IATight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hfe : E (nm "e") = none := hfr _ (by simp [ubNames3])
  refine (amhp_while_local_cap (I := fun s => ∃ JW, PE ubc Γ0 s0 p0 (EJ E CIN JW) F s)
    (i := nm "j") (cap := nm "icap") (C := Y) (body := ubL2Inner)
    hYlt
    (fun s ⟨JW, h⟩ => ⟨JW, pe_clk hH h⟩)
    (fun s hs ⟨⟨JW, hpe⟩, hc⟩ hg => c_l2_inner_body_amhp_XY Ent hgs hF hfe hs2 hidx hk JW s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) noBrk_ubL2Inner_b6
    (stepsB_sound (nm "j") true _ (by decide_cbv))
    (keepsB_sound (nm "icap") _ (by decide_cbv))).pre ?_
  · intro s hs ⟨⟨JW, hpe⟩, hc⟩ ht hr
    rcases hr with hr | hr
    · exact ⟨_, Band6.inv_of_hoareG (ub_l2_inner_body Ent hgs hF hfr hs2 hidx (fun Γ h => ⟨(hk Γ h).1, (hk Γ h).2.1⟩) JW) s hs hpe ht hr⟩
    · exact absurd hr (noContB_sound _ (by decide_cbv) s)
  · intro s _ h
    refine ⟨⟨_, h.1⟩, ⟨0, ?_, by decide⟩, h.2⟩
    obtain ⟨Γ, hIV, hLL, hFF⟩ := h.1
    exact hLL (nm "j") _ (by simp [EJ, Env.set])

theorem c_then2_amhp_X (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    (hfr : ∀ x ∈ ubNames3, E x = none) {OW a2 b2 c2 IDX : BitVec 64} {X : Nat}
    (hs2 : E (nm "s2") = some (wv [a2, b2, c2])) (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hk : ∀ Γ, F Γ → (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2)
    (hFP_O : ∀ Γ, F Γ → (∃ O ∈ Γ, O.base = OW ∧ O.ty = tHTt20) ∧ DualFP OW X Γ) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E F) ubThen2
      (bIterX bL2AmGmBase X - 2) (bIterX bL2AmGmBase X - 2 + bL2IATight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubThen2
  refine cdecE_amhp hH (G := fun v => v = .val (.word c2)) ?_ ?_
  · intro Γ s' v hP hv
    have h1 : ev s' (.rfield 2 (lvv "s2")) = some (.val (.word c2)) :=
      ev_rfield_wv (ws := [a2, b2, c2]) (le_ev' hP.2 hs2) (i := 2) (by simp)
    rw [h1] at hv; exact (Option.some.inj hv).symm
  intro v hv; subst hv
  refine amhp_dec fun s_in _ ⟨Γ_in, hIV_in, hLL_in, hFF_in⟩ v_cap hv_cap _ => ?_
  have hinner_ev : ev s_in (lvv "inner") = some (.val (.word c2)) :=
    le_ev ⟨hLL_in, hFF_in⟩ (env_set_self _ _ _)
  have hv_eq : v_cap = .val (.word (MemSafe.rd s_in.memory (c2 + BitVec.ofNat 64 24))) :=
    lp_ev_ld (ev_add2 hinner_ev (ev_cw _ 24)) hv_cap
  subst hv_eq
  obtain ⟨I, hI, hIb, hIt⟩ := (hk Γ_in hFF_in).2
  set cw := MemSafe.rd s_in.memory (c2 + BitVec.ofNat 64 24) with hcw_def
  set Y := cw.toNat with hY_def
  have hY_cnt : Inv.CNT s_in.memory I.base = Y := by
    rw [hIb]; rfl
  have hIFP : OwnedFootprint tHTh32 c2 (88 + 144 * Y) Γ_in := by
    have h := ownedFootprint_32 (Struct.trk_G hIV_in.1) hI hIt
    rw [hY_cnt, hIb] at h; exact h
  have hFP : HasTripleFP OW c2 X Y Γ_in :=
    ⟨(hFP_O Γ_in hFF_in).1, ⟨I, hI, hIb, hIt⟩, (hFP_O Γ_in hFF_in).2, hIFP⟩
  have hXY : 128 * X + 144 * Y ≤ tripleBudget := triple_disj (Struct.trk_G hIV_in.1) hFP
  have hYlt : Y < 2 ^ 63 := by
    unfold tripleBudget heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hXY; omega
  have hBn_le : Y * (bL2INTight_XY X Y + 1) ≤ bIterX bL2AmGmBase X - 2 := by
    have h1 := bL2INTight_XY_le X Y
    have h2 := amgm_inner_le bL2AmGmBase X Y hXY
    have h3 := Nat.mul_le_mul_left Y h1
    omega
  have hF_FP : MonoF (fun Γ => F Γ ∧ HasTripleFP OW c2 X Y Γ) :=
    fun _ _ hx ⟨hf1, hf2⟩ => ⟨hF _ _ hx hf1, hasTripleFP_ext hx hf2⟩
  refine ((cdecE_keep_cap_amhp hH (cap := nm "icap") (C := Y)
    (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) (by decide)
    (fun _ _ _ _ hv => by rw [ev_cw] at hv; exact (Option.some.inj hv).symm)
    (fun _ hv => by
      subst hv
      exact c_inner_loop_amhp_XY Ent hgs hF_FP (E := E) hfr hYlt hs2 hidx (OW := OW) (CIN := c2)
        (fun Γ h => ⟨(hk Γ h.1).1, (hk Γ h.1).2, h.2⟩))).mono hBn_le (by omega)).pre ?_
  intro t _ ht; rcases ht.symm with rfl
  refine ⟨⟨Γ_in, ⟨Struct.trk_congr hH hIV_in.1 rfl rfl rfl rfl, hIV_in.2⟩, ?_, hFF_in, hFP⟩,
    cw, lk_set_self _ _ _, le_rfl⟩
  intro y w hy
  have hne : nm "icap" ≠ y := fun he => by
    rw [← he] at hy
    have hnic : (E.set (nm "inner") (.val (.word c2))) (nm "icap") = none := by
      simp (config := {decide := true}) [Env.set]; exact hfr _ (by simp [ubNames3])
    rw [hnic] at hy; cases hy
  exact (lk_set_ne _ _ hne).trans (hLL_in y w hy)

theorem c_l2_body_amhp_X (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW IW : BitVec 64) {X : Nat}
    (hOFP : DualFP OW X Γ0) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW)) ubL2Body
      (bIterX bL2AmGmBase X) (bIterX bL2AmGmBase X + bL2IATight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hIter2 : 2 ≤ bIterX bL2AmGmBase X := by unfold bIterX; omega
  unfold ubL2Body
  refine AmortHp.mono (Bn := 1 + 0 + ((bIterX bL2AmGmBase X - 2) + 0))
    (Ba := max (1 + 0) (1 + 0 + max (bIterX bL2AmGmBase X - 2 + bL2IATight) ((bIterX bL2AmGmBase X - 2) + 0))) ?_
    (by omega) (by omega)
  refine citemE_amhp hH (rn := nm "s2") (tabv := nm "outer") (iv := nm "i") (th0 := tHTt20) (TW := OW) (IW := IW)
    (by decide) (by decide) Ent.hord Ent.hL (fl2_mono OW) ?_ ?_ (fun Γ h => h) ?_
  · simp (config := {decide := true}) [EL2, Env.set]
  · simp (config := {decide := true}) [EL2, Env.set]
  intro v
  refine AmortHp.mono (Bn := max (bIterX bL2AmGmBase X - 2) 0 + 0)
    (Ba := max (max (bIterX bL2AmGmBase X - 2 + bL2IATight) 0) (max (bIterX bL2AmGmBase X - 2) 0 + 0)) ?_
    (by omega) (by omega)
  refine amhp_seq (R := fun _ => True) (amhp_ite ?_ ?_) (fun _ _ _ _ _ => trivial) amhp_assign_local
  · intro s' hs' ⟨⟨Γ, hIV, hLL, hFF⟩, hc⟩ hg
    obtain ⟨a2, b2, c2, hv, hItem⟩ := hFF.2
    subst hv
    have hsE : ((EL2 E OW IW).set (nm "s2") (wv [a2, b2, c2])) (nm "s2") = some (wv [a2, b2, c2]) := env_set_self _ _ _
    have ha : a2 ≠ 0 := rf0_ne (hLL _ _ hsE) hc
    have hI := hItem ha
    have k1 := hI.2 20 tHTb20 (by decide) (by decide)
    have k2 := hI.2 20 tHTd20 (by decide) (by decide)
    have hfit : Fits Γ (.ptr tHTh32) c2 := by
      have hv : valK tHTt20 = .ptr tHTh32 := by decide
      have := hI.1; rw [hv] at this; exact this
    have hOFP_Γ : DualFP OW X Γ :=
      dualFP_ext (Struct.trk_ext hIV.1) hOFP
    have hF' : MonoF (fun Γ => (FL2 OW Γ ∧ ItemG tHTt20 (wv [a2, b2, c2]) Γ) ∧
        (SrcKey Γ b2 20 tHTb20 ∧ SrcKey Γ b2 20 tHTd20) ∧ Fits Γ (.ptr tHTh32) c2 ∧
        DualFP OW X Γ) :=
      fun Γ Γ1 hx ⟨h1, h2, h3, h4⟩ => ⟨⟨fl2_mono OW Γ Γ1 hx h1.1, itemG_mono _ _ Γ Γ1 hx h1.2⟩,
        ⟨srcKey_ext hx h2.1, srcKey_ext hx h2.2⟩, fits_ext hx h3, dualFP_ext hx h4⟩
    have T := c_then2_amhp_X Ent hgs hF' (E := (EL2 E OW IW).set (nm "s2") (wv [a2, b2, c2])) ?_
      (OW := OW) (a2 := a2) (b2 := b2) (c2 := c2) (IDX := IDX) (X := X) hsE ?_
      (fun Γ h => ⟨h.2.1, h.2.2.1⟩) (fun Γ h => ⟨h.1.1, h.2.2.2⟩)
    · exact T s' hs' ⟨Γ, hIV, hLL, ⟨hFF, ⟨k1, k2⟩, hfit, hOFP_Γ⟩⟩ hg
    · intro x hx
      simp only [ubNames3, List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
        simp (config := {decide := true}) [EL2, Env.set] <;> exact hfr _ (by simp [ubNames4, ubNames3])
    · simp (config := {decide := true}) [EL2, Env.set, hidx]
  · exact amhp_skip

theorem c_loop2_amhp_X (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {E : Env} (hfr : ∀ x ∈ ubNames4, E x = none)
    {IDX : BitVec 64} (hidx : E (nm "idx") = some (.val (.word IDX))) (OW : BitVec 64) {X N : Nat}
    (hXlt : X < 2 ^ 63) (hOFP : DualFP OW N Γ0) :
    AmortHp σ guestCtx (fun s => PE ubc Γ0 s0 p0 (EL2 E OW (BitVec.ofNat 64 0)) (FL2 OW) s ∧
      BoundedInitializedLoop.LocalCap (nm "cap") X s)
      ubLoop2 (X * (bIterX bL2AmGmBase N + 1))
      (X * (bIterX bL2AmGmBase N + 1) + (bIterX bL2AmGmBase N + bL2IATight)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubLoop2
  refine (amhp_while_local_cap (I := fun s => ∃ IW, PE ubc Γ0 s0 p0 (EL2 E OW IW) (FL2 OW) s)
    (i := nm "i") (cap := nm "cap") (C := X) (body := ubL2Body)
    hXlt
    (fun s ⟨IW, h⟩ => ⟨IW, pe_clk hH h⟩)
    (fun s hs ⟨⟨IW, hpe⟩, hc⟩ hg => c_l2_body_amhp_X Ent hgs hfr hidx OW IW hOFP s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) noBrk_ubL2Body_b6
    (stepsB_sound (nm "i") true _ (by decide_cbv))
    (keepsB_sound (nm "cap") _ (by decide_cbv))).pre ?_
  · intro s hs ⟨⟨IW, hpe⟩, hc⟩ ht hr
    rcases hr with hr | hr
    · exact ⟨_, Band6.inv_of_hoareG (ub_l2_body Ent hgs hfr hidx OW IW) s hs hpe ht hr⟩
    · exact absurd hr (noContB_sound _ (by decide_cbv) s)
  · intro s _ h
    refine ⟨⟨_, h.1⟩, ⟨0, ?_, by decide⟩, h.2⟩
    obtain ⟨Γ, hIV, hLL, hFF⟩ := h.1
    exact hLL (nm "i") _ (by simp [EL2, Env.set])

theorem c_rest_body_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) {IDX : BitVec 64} (O : BitVec 64)
    {W : Nat} (ha : AccountFP (reserve j + W) Γ0) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
      (.seq (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
        (.seq (.assign .local (nm "i") (cw 0)) (.seq ubLoop2 (.return (cw 0)))))
        ((bL2NTight j) - W * (bL1Tight + 1)) ((bL2ATight j) - W * (bL1Tight + 1)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  intro s_s hs_s ⟨Γ_s, hIV_s, hLL_s, hO_s⟩ hg_s
  obtain ⟨p_s, hp_s, -⟩ := id hIV_s.1
  have hG_s := Struct.trk_G hIV_s.1
  have hF_s := ub_facts Ent hIV_s
  obtain ⟨q_s, hq_s, hord_s, hL_s, -⟩ := id hG_s
  rw [hp_s] at hq_s; cases hq_s
  have Ent_s : UbEnt Γ_s s_s p_s :=
    ⟨hord_s, hL_s, hF_s.bs, hF_s.ts, hF_s.ba, hF_s.kb, hF_s.ia, hF_s.is, hF_s.sk⟩
  obtain ⟨S_s, hS_s, hSb_s, hSt_s⟩ := hO_s
  set X := Inv.CNT s_s.memory O with hX_def
  have hXcap : X ≤ BuilderHeapCountFast.cap20 := by
    have h := BuilderHeapCountFast.g_table_count_heap20 (htabHooks_guestR (σ := σ)) hG_s hS_s
      (by rw [hSt_s]; decide) (by rw [hSt_s]; decide) (by rw [hSt_s]; decide)
    rw [hSb_s] at h; exact h
  have hXlt : X < 2 ^ 63 := by unfold BuilderHeapCountFast.cap20 at hXcap; omega
  have hOFP_s : OwnedFootprint tHTt20 O (88 + 128 * X) Γ_s := by
    have h := ownedFootprint_20 hG_s hS_s hSt_s
    rw [hSb_s] at h; exact h
  have hDual : DualFP O (reserve j + (W + X)) Γ_s :=
    ⟨reserve j + W, X, (Nat.add_assoc (reserve j) W X).symm, accountFP_ext (Struct.trk_ext hIV_s.1) ha, hOFP_s⟩
  have hCap := dual_count hG_s ⟨S_s, hS_s, hSb_s, hSt_s⟩ hDual
  have hJoint := amgm_joint_le j W X (le_trans (Nat.le_add_left _ _) hCap)
  have hBn_le : X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) ≤ (bL2NTight j) - W * (bL1Tight + 1) := by
    omega
  have hBa_le : X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) +
      (bIterX bL2AmGmBase (reserve j + (W + X)) + bL2IATight) ≤ (bL2ATight j) - W * (bL1Tight + 1) := by
    have h1 := bIterX_mono bL2AmGmBase (reserve j + (W + X))
    unfold bL2ATight
    omega
  have hcapPost : Hoare σ guestCtx
      (fun s => s = s_s ∧ PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) s)
      (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
      (fun r t => r = none → BoundedInitializedLoop.LocalCap (nm "cap") X t) := by
    refine BuilderTableLocalFacts.assign_local_cap ?_
    intro s' _ ⟨hs', hP⟩ v hv
    rcases hs'.symm with rfl
    have houter_ev : ev s_s (lvv "outer") = some (.val (.word O)) := by
      unfold lvv; rw [ev_lv]; exact hLL_s _ _ (env_set_self _ _ _)
    have hv_eq : v = .val (.word (MemSafe.rd s_s.memory (O + BitVec.ofNat 64 24))) :=
      lp_ev_ld (ev_add2 houter_ev (ev_cw _ 24)) hv
    exact ⟨MemSafe.rd s_s.memory (O + BitVec.ofNat 64 24), hv_eq, le_rfl⟩
  have hmain : AmortHp σ guestCtx
      (fun s => s = s_s ∧ PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) s)
      (.seq (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
        (.seq (.assign .local (nm "i") (cw 0)) (.seq ubLoop2 (.return (cw 0)))))
        ((bL2NTight j) - W * (bL1Tight + 1)) ((bL2ATight j) - W * (bL1Tight + 1)) := by
    have hBn_m : 0 + (0 + (X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) + 0)) ≤ (bL2NTight j) - W * (bL1Tight + 1) := by
      simpa only [Nat.zero_add, Nat.add_zero] using hBn_le
    have hBa_m : max 0 (0 + max 0 (0 + max (X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) + (bIterX bL2AmGmBase (reserve j + (W + X)) + bL2IATight))
        (X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) + 0))) ≤ (bL2ATight j) - W * (bL1Tight + 1) := by
      generalize X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) = a at hBa_le ⊢
      generalize bIterX bL2AmGmBase (reserve j + (W + X)) + bL2IATight = b at hBa_le ⊢
      generalize (bL2ATight j) - W * (bL1Tight + 1) = c at hBa_le ⊢
      omega
    refine AmortHp.mono (Bn := 0 + (0 + (X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) + 0)))
      (Ba := max 0 (0 + max 0 (0 + max (X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) + (bIterX bL2AmGmBase (reserve j + (W + X)) + bL2IATight))
        (X * (bIterX bL2AmGmBase (reserve j + (W + X)) + 1) + 0)))) ?_ hBn_m hBa_m
    refine amhp_seq (R := fun s =>
      PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) s ∧
        BoundedInitializedLoop.LocalCap (nm "cap") X s)
      amhp_assign_local ?_ ?_
    · have hset : Hoare σ guestCtx
          (PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
          (.assign .local (nm "cap") (ld1 (add2 (lvv "outer") 24)))
          (fun r t => r = none →
            PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O) t) :=
        Band6.inv_of_hoareG (hassignU hH (by simp (config := {decide := true}) [Eb, E0, Env.set]))
      intro s' hs' hP ht hr; exact ⟨hset s' hs' hP.2 ht hr, hcapPost s' hs' hP ht hr⟩
    have hA2 : HoareG σ guestCtx (PE ubc Γ_s s_s p_s ((Eb IDX).set (nm "outer") (.val (.word O))) (FL2 O))
        (.assign .local (nm "i") (cw 0))
        (RR ubc Γ_s s_s p_s (LE (EL2 (Eb IDX) O (BitVec.ofNat 64 0)) (FL2 O))) := by
      refine hoareG_conseq (hassignT hH (fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_)
        (fun _ _ h => h) (fun r t _ _ hq => rr_mono (fun Γ t ⟨v', hv', hl⟩ => by subst hv'; exact hl) hq)
      intro Γ s' v hP hv; rw [ev_cw] at hv; exact (Option.some.inj hv).symm
    refine amhp_seq (R := fun s =>
      PE ubc Γ_s s_s p_s (EL2 (Eb IDX) O (BitVec.ofNat 64 0)) (FL2 O) s ∧
        BoundedInitializedLoop.LocalCap (nm "cap") X s)
      amhp_assign_local ?_ ?_
    · intro s' hs' hP ht hr
      exact ⟨Band6.inv_of_hoareG hA2 s' hs' hP.1 ht hr,
        BuilderTableLocalFacts.local_cap_kept (keeps_assign .local _ (Or.inr (by decide))) hP.2 (Or.inl hr)⟩
    refine amhp_seq (R := fun _ => True)
      (c_loop2_amhp_X Ent_s hgs (IDX := IDX) (E := Eb IDX) ?_ ?_ O hXlt hDual)
      (fun s _ _ _ _ => trivial) amhp_return
    · intro x hx
      simp only [ubNames4, ubNames3, List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
        simp (config := {decide := true}) [Eb, E0, Env.set]
    · simp (config := {decide := true}) [Eb, Env.set]
  exact hmain s_s hs_s ⟨rfl, Γ_s, ⟨Struct.trk_refl hG_s hp_s, fun _ _ => rfl⟩, hLL_s, ⟨S_s, hS_s, hSb_s, hSt_s⟩⟩ hg_s

theorem c_rest_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) (IDX : BitVec 64)
    {W : Nat} (ha : AccountFP (reserve j + W) Γ0) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (Eb IDX) (fun _ => True)) ubRest
        ((bL2NTight j) - W * (bL1Tight + 1)) ((bL2ATight j) - W * (bL1Tight + 1)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubRest
  refine cdecEF_amhp hH (G := fun v Γ => ∃ O : BitVec 64, v = .val (.word O) ∧ FL2 O Γ) ?_ ?_
  · intro Γ s' v hP hv
    exact ts_slot Ent hP.1 (k := 4) (j := 32) (th := tHTt20) rfl (by decide) (by decide) hv
  · intro v s hs ⟨Γ, hIV, hLL, hFF⟩ hg
    obtain ⟨O, rfl, hO⟩ := hFF.2
    exact c_rest_body_amhp (j := j) Ent hgs O ha s hs ⟨Γ, hIV, hLL, hO⟩ hg

private theorem reqGcM6 {Γ : Gam} {t : State σ} (F : UbF Γ t) :
    ReqOK M6.GetAcctG.gcCaps t Γ := by
  have hga : ∀ c ∈ M6.GetAcctG.gaCaps, c.g = anyG := by decide
  intro c hc hne
  rcases List.mem_cons.mp hc with rfl | hrest
  · obtain ⟨o, ho, hty, hg⟩ := nn_of_gf F.sk
    exact ⟨o, ho, hty, hg⟩
  · exact absurd (hga c hrest) hne

private theorem c_ub_eq_tight (Ent : UbEnt Γ0 s0 p0) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    {b IDX A B C D N w0 : BitVec 64}
    (hadr : E (nm "addr") = some (.val (.word b)))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hpb : E (nm "post_bal") = some (wv [A, B, C, D]))
    (hpn : E (nm "post_nonce") = some (.val (.word N)))
    (heq : E (nm "eq") = some (.val (.word w0)))
    (hk : ∀ Γ, F Γ → SrcKey Γ b 20 tHTd20) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E F) ubEq bEqTight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold ubEq bEqTight
  -- 1. balance branch
  refine Inv.costP_seq (R := PE ubc Γ0 s0 p0 E F) ?_
    (inv_of_hoareG (ub_bal Ent hF (envLe_refl E) (fun _ h => h) hadr hidx hpb hk)) ?_
  · refine Inv.costP_ite (Ba := 1 + BuilderPruned.balanceCost + 0) (Bb := 1 + BuilderPruned.removeCost 40 + 0) ?_ ?_
    · refine Inv.costP_callD (BuilderPruned.abc_cost (σ := σ)) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx)
        (evs_cons_mk (le_ev' ⟨hLL, hFF⟩ hpb) evs_nil)))
      subst hvs'
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      have hG1 := Struct.trk_G hIV.1
      exact ⟨b, rfl, Γ, p1, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG1,
        (Frames.ptrsOf_congr rfl).trans hp1, b, rfl, (ub_facts Ent hIV).balNN, hk Γ hFF⟩
    · refine Inv.costP_callD (BuilderPruned.brc_cost (σ := σ) 40) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (ev_cw _ 16)
        (evs_cons_mk (ev_cw _ 40) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx) evs_nil))))
      subst hvs'
      exact ⟨Γ, b, IDX, 2, tLSTc, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
        (ub_facts Ent hIV).balNN, by decide, by decide, by decide, by decide, by decide, by decide, rfl⟩
  -- 2. nonce branch
  refine Inv.costP_seq (R := PE ubc Γ0 s0 p0 E F) ?_
    (inv_of_hoareG (ub_nonce Ent hF (envLe_refl E) (fun _ h => h) hadr hidx hpn hk)) ?_
  · refine Inv.costP_ite (Ba := 1 + BuilderPruned.nonceCost + 0) (Bb := 1 + BuilderPruned.removeCost 16 + 0) ?_ ?_
    · refine Inv.costP_callD (BuilderPruned.anc_cost (σ := σ)) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx)
        (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hpn) evs_nil)))
      subst hvs'
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      have hG1 := Struct.trk_G hIV.1
      exact ⟨b, rfl, Γ, p1, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG1,
        (Frames.ptrsOf_congr rfl).trans hp1, b, rfl, (ub_facts Ent hIV).balNN, hk Γ hFF⟩
    · refine Inv.costP_callD (BuilderPruned.brc_cost (σ := σ) 16) ?_
      rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr) (evs_cons_mk (ev_cw _ 24)
        (evs_cons_mk (ev_cw _ 16) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx) evs_nil))))
      subst hvs'
      exact ⟨Γ, b, IDX, 3, tLSTn, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
        (ub_facts Ent hIV).balNN, by decide, by decide, by decide, by decide, by decide, by decide, rfl⟩
  -- 3. memeq(..., 32)
  refine Inv.costP_seq (R := PE ubc Γ0 s0 p0 (E.erase (nm "eq")) F) ?_
    (inv_of_hoareG (ub_memeq Ent hF heq)) ?_
  · refine Inv.costP_call (Copy.Tiny.memeq_tiny (M := 32) (by decide)) ?_ (fun _ _ _ _ h => by cases h)
    intro s _ _ vs hvs _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, h4⟩ := evs_cons_inv h2
    rw [evs_nil] at h4; cases h4
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  -- 4. code branch
  have hadr' : (E.erase (nm "eq")) (nm "addr") = some (.val (.word b)) := by
    rw [env_erase_ne _ (by decide)]; exact hadr
  have hidx' : (E.erase (nm "eq")) (nm "idx") = some (.val (.word IDX)) := by
    rw [env_erase_ne _ (by decide)]; exact hidx
  refine Inv.costP_ite (Ba := 1 + BuilderPruned.bGcG32 + (1 + BuilderPruned.codeCost + 0)) (Bb := 1 + BuilderPruned.removeCost 24 + 0) ?_ ?_
  · unfold ubCode
    refine Band.costP_decCall (BuilderPruned.get_code_cost_G32 (σ := σ)) ?_
      (FunSpec.and (sumRel_fun (sa_of_cs (gc_cs (σ := σ)))) (FunSpec.and (Frames.funSpec_dom _)
        (funSpec_bal_gw4 hF'.hX (f := nm "get_code") (by decide_cbv)))) ?_
    · rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
      obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      have hG1 := Struct.trk_G hIV.1
      exact ⟨Γ, p1, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG1,
        (Frames.ptrsOf_congr rfl).trans hp1, argsOK_allAny (by simp [M6.GetAcctG.gcSig]) rfl,
        reqGcM6 (ub_facts Ent hIV)⟩
    · rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hsh
      obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      obtain ⟨p1, hp1, -⟩ := id hIV.1
      obtain ⟨Γ1, pp, pp', hc, -, hT2⟩ := call_cs hH hIV.1 Ent.hord Ent.hL (sg := Bal.gcSig)
        (Pre := fun _ s Γ => ReqOK Bal.gcCaps s Γ) (PW' := fun _ s Γ a => CapPW Bal.gcCaps s Γ a)
        (Q := fun _ _ _ _ _ _ => True) (vs := [a1, a2]) (r := .returned v) (callee := cal) (st := st)
        hS (by simp [Good]) (by simp [Abortive]) ⟨p1, hp1, argsOK_allAny (by simp [Bal.gcSig]) rfl⟩
        (ub_facts Ent hIV).reqGc (fun g _ => by simp [Bal.gcSig])
        (fun a h => absurd h (argCells_noBuf (by simp [Bal.gcSig])))
        (cpw_sub ubc_sub_gc hIV.1 Ent.hord Ent.hL) hd hbe
      have hIV1 : IV ubc Γ0 s0 p0 Γ1 (setVarHOLFinite (nm "code") v { st with locals := s.locals }) :=
        ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩
      have hFF1 : F Γ1 := hF Γ Γ1 hc.2.2.2.1 hFF
      have hA1 : (setVarHOLFinite (nm "code") v { st with locals := s.locals }).locals.lookup (nm "addr") =
          some (.val (.word b)) := (lk_set_ne _ _ (by decide)).trans (hLL _ _ hadr')
      refine Inv.costP_callD (BuilderPruned.acc_cost (σ := σ)) ?_
      rintro u _ rfl vs' hvs' cal'
      obtain ⟨x1, rx, rfl, hx1, -⟩ := evs_cons_inv hvs'
      rw [show ev _ (lvv "addr") = some (.val (.word b)) from by unfold lvv; rw [ev_lv]; exact hA1] at hx1
      cases hx1
      obtain ⟨p2, hp2, -⟩ := id hIV1.1
      exact ⟨b, rfl, Γ1, p2, Struct.G_congr hH rfl rfl rfl rfl (Struct.trk_G hIV1.1),
        (Frames.ptrsOf_congr rfl).trans hp2, b, rfl, (ub_facts Ent hIV1).balNN, hk Γ1 hFF1⟩
  · refine Inv.costP_callD (BuilderPruned.brc_cost (σ := σ) 24) ?_
    rintro s _ ⟨⟨Γ, hIV, hLL, hFF⟩, -⟩ vs hvs cal
    have hvs' := evs_det hvs (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hadr') (evs_cons_mk (ev_cw _ 32)
      (evs_cons_mk (ev_cw _ 24) (evs_cons_mk (le_ev ⟨hLL, hFF⟩ hidx') evs_nil))))
    subst hvs'
    exact ⟨Γ, b, IDX, 4, tLSTk, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (ub_facts Ent hIV).balNN, by decide, by decide, by decide, by decide, by decide, by decide, rfl⟩

private theorem c_ub_post_tight (Ent : UbEnt Γ0 s0 p0) {E : Env} {F : Gam → Prop} (hF : MonoF F)
    {b IDX A B C D N : BitVec 64}
    (hadr : E (nm "addr") = some (.val (.word b)))
    (hidx : E (nm "idx") = some (.val (.word IDX)))
    (hpb : E (nm "post_bal") = some (wv [A, B, C, D]))
    (hpn : E (nm "post_nonce") = some (.val (.word N)))
    (hpch : E (nm "post_ch") = none)
    (heqN : E (nm "eq") = none)
    (hk : ∀ Γ, F Γ → SrcKey Γ b 20 tHTd20) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E F) ubPost (0 + (1 + 0 + bEqTight)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold ubPost
  refine Inv.costP_seq (R := fun t => ∃ Γ, PI ubc Γ0 s0 p0 (fun Γ t => ∃ x, LE (Emid E x) F Γ t) Γ t)
    (Inv.CostP.mono (Inv.costP_of_cost (cost_ite (by unfold ubAssigns; exact cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) cost_skip)) (by omega)) ?_ ?_
  · refine inv_of_hoareG (hoareG_ite (hoareG_pre (ub_assigns hF hpch) (fun s _ h => h.1)) (hoareG_pre ?_ (fun s _ h => h.1)))
    refine hoareG_skip fun t _ ⟨Γ, hIV, hl⟩ => Or.inl ⟨rfl, Γ, hIV, (A, B, C, D, N), ?_⟩
    have : Emid E (A, B, C, D, N) = E := env_reset (by decide) hpb hpn
    rw [this]; exact hl
  · intro s hs ⟨Γ, hIV, ⟨A', B', C', D', N'⟩, hLL, hFF⟩ hg
    let E1 := Emid E (A', B', C', D', N')
    suffices H : Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E1 F)
        (.decCall (nm "eq") .one (nm "u256_eq") [lvv "pre_bal", lvv "post_bal"] ubEq) (1 + 0 + bEqTight) from
      H s hs ⟨Γ, hIV, hLL, hFF⟩ hg
    refine Band.costP_decCall (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "u256_eq") (B := 0) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial)
      (FunSpec.and (sumRel_fun (sa_of_cs (u256_cs (σ := σ)))) (FunSpec.and (Frames.funSpec_dom _)
        (funSpec_bal_gw4 hF'.hX (f := nm "u256_eq") (by decide_cbv)))) ?_
    intro s1 _ ⟨Γ1, hIV1, hLL1, hFF1⟩ vs1 hvs1 cal1 v1 st1 ⟨hS1, ⟨hd1, hbe1⟩, hgw1⟩ _ hsh1
    obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    obtain ⟨p1, hp1, -⟩ := id hIV1.1
    obtain ⟨Γ2, pp, pp', hc2, -, hT2⟩ := call_cs hH hIV1.1 Ent.hord Ent.hL (sg := u256Sg)
      (Pre := fun _ s Γ => ReqOK ([] : List Cap) s Γ) (PW' := fun _ s Γ a => CapPW ([] : List Cap) s Γ a)
      (Q := fun _ _ _ _ _ _ => True) (vs := [a1, a2]) (r := .returned v1) (callee := cal1) (st := st1)
      hS1 (by simp [Good]) (by simp [Abortive]) ⟨p1, hp1, argsOK_allAny (by simp [u256Sg]) rfl⟩
      reqNil (fun g _ => by simp [u256Sg]) (fun a h => absurd h (argCells_noBuf (by simp [u256Sg])))
      (cpw_sub (cs' := []) (by simp) hIV1.1 Ent.hord Ent.hL) hd1 hbe1
    obtain ⟨w0, rfl⟩ := val_of_shapeEq_one' hsh1
    have hIV2 : IV ubc Γ0 s0 p0 Γ2 (setVarHOLFinite (nm "eq") (.val (.word w0)) { st1 with locals := s1.locals }) :=
      ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw1 g hg).trans (hIV1.2 g hg)⟩
    have hLL2 : ∀ x w, (E1.set (nm "eq") (.val (.word w0))) x = some w →
        (setVarHOLFinite (nm "eq") (.val (.word w0)) { st1 with locals := s1.locals }).locals.lookup x = some w := by
      intro x w hx
      by_cases hxe : x = nm "eq"
      · subst hxe; simp only [Env.set, beq_self_eq_true, ↓reduceIte, Option.some.injEq] at hx
        subst hx; exact lk_set_self _ _ _
      · rw [env_set_ne _ _ hxe] at hx
        exact (lk_set_ne _ _ (Ne.symm hxe)).trans (hLL1 x w hx)
    refine (c_ub_eq_tight Ent hF (E := E1.set (nm "eq") (.val (.word w0)))
      (b := b) (IDX := IDX) (A := A') (B := B') (C := C') (D := D') (N := N') (w0 := w0)
      ?_ ?_ ?_ ?_ ?_ hk).pre (fun t _ ht => by subst ht; exact ⟨Γ2, hIV2, hLL2, hF Γ1 Γ2 hc2.2.2.2.1 hFF1⟩)
    all_goals simp (config := {decide := true}) [E1, Emid, Env.set, hadr, hidx]

private theorem c_l1_body_tight (Ent : UbEnt Γ0 s0 p0) (IDX AW CW IW : BitVec 64) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX AW CW IW) (FL AW)) ubL1Body bL1Tight := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hF' := Rec.foldOK_guestR (σ := σ)
  unfold ubL1Body bL1Tight
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (sumRel_fun (sumSpec_htab_item_src (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "htab_item") (by decide_cbv)))) ?_
  intro s _ ⟨Γ, hIV, hLL, hFF⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ _ hsh
  have hP : PI ubc Γ0 s0 p0 (LE (EL IDX AW CW IW) (FL AW)) Γ s := ⟨hIV, hLL, hFF⟩
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have htw : (EL IDX AW CW IW) (nm "aw") = some (.val (.word AW)) := by simp (config := {decide := true}) [EL, Env.set]
  have hiw : (EL IDX AW CW IW) (nm "i") = some (.val (.word IW)) := by simp (config := {decide := true}) [EL, Env.set]
  unfold lvv at ha1 ha2
  rw [le_ev hP.2 htw] at ha1; rw [le_ev hP.2 hiw] at ha2; cases ha1; cases ha2
  obtain ⟨pT, hpT, -⟩ := id hP.1.1
  obtain ⟨S, hS0, hSb, hSt⟩ := hFF
  obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH hP.1.1 Ent.hord Ent.hL (sg := itemSg) (Pre := ItemPre)
    (PW' := fun _ _ _ _ => False) (Q := ItemPost) (vs := [.val (.word AW), .val (.word IW)])
    (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
    ⟨pT, hpT, argsOK_allAny (by simp [itemSg]) rfl⟩
    ⟨S, hS0, by rw [hSt]; decide, by rw [hSt]; decide, IW, by rw [hSb]⟩
    (fun g _ => by simp [itemSg]) (fun a h => absurd h (argCells_noBuf (by simp [itemSg])))
    (fun y _ h => absurd h id) hd hbe
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b, c], _ =>
  have hx : Ext Γ Γ1 := hc.2.2.2.1
  obtain ⟨S', hS', hS'b, hS't, -⟩ := hx S hS0
  set u1 := setVarHOLFinite (nm "s") (wv [a, b, c]) { st with locals := s.locals }
  have hIV1 : IV ubc Γ0 s0 p0 Γ1 u1 :=
    ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hIV.2 g hg)⟩
  have hLL1 : ∀ x w, ((EL IDX AW CW IW).set (nm "s") (wv [a, b, c])) x = some w → u1.locals.lookup x = some w := by
    intro x w hxw
    by_cases hxs : x = nm "s"
    · subst hxs; simp only [Env.set, beq_self_eq_true, ↓reduceIte, Option.some.injEq] at hxw
      subst hxw; exact lk_set_self _ _ _
    · rw [env_set_ne _ _ hxs] at hxw
      exact (lk_set_ne _ _ (Ne.symm hxs)).trans (hLL x w hxw)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.CostP.mono (Inv.costP_ite (Ba := 1 + BuilderAccounts.bIsaG + (0 + (1 + 0 + bEqTight))) (Bb := 0) ?_ (Inv.costP_of_cost cost_skip)) (by omega)
  intro u hu ⟨hueq, hcnd⟩ hg
  subst hueq
  have hs_lk : u1.locals.lookup (nm "s") = some (wv [a, b, c]) := lk_set_self _ _ _
  have ha : a ≠ 0 := rf0_ne hs_lk hcnd
  have hq' := hq (wv [a, b, c]) rfl a b c rfl ha S' hS' (by simp [hS'b, hSb])
    (by rw [hS't, hSt]; decide) (by rw [hS't, hSt]; decide)
  rw [hS't, hSt] at hq'
  have hk1 : SrcKey Γ1 b 20 tHTd20 := hq'.2 20 tHTd20 (by decide) (by decide)
  have hk2 : SrcKey Γ1 b 20 tHTb20 := hq'.2 20 tHTb20 (by decide) (by decide)
  let E0 := (EL IDX AW CW IW).set (nm "s") (wv [a, b, c])
  let F1 : Gam → Prop := fun Γ' => SrcKey Γ' b 20 tHTd20 ∧ SrcKey Γ' b 20 tHTb20
  have hMF1 : MonoF F1 := fun _ _ hx' ⟨h1, h2⟩ => ⟨srcKey_ext hx' h1, srcKey_ext hx' h2⟩
  suffices H : Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 E0 F1) ubThen
      (1 + BuilderAccounts.bIsaG + (0 + (1 + 0 + bEqTight))) from
    H u1 hu ⟨Γ1, hIV1, hLL1, hk1, hk2⟩ hg
  unfold ubThen
  refine cdecE hH (G := fun v => v = .val (.word b)) ?_ ?_
  · intro Γ' s' v' hP' hv'
    have hs' : E0 (nm "s") = some (wv [a, b, c]) := env_set_self _ _ _
    have h1 : ev s' (.rfield 1 (lvv "s")) = some (.val (.word b)) :=
      ev_rfield_wv (ws := [a, b, c]) (le_ev' hP'.2 hs') (i := 1) (by simp)
    rw [h1] at hv'; exact (Option.some.inj hv').symm
  rintro _ rfl
  refine cdecU hH (by simp (config := {decide := true}) [E0, EL, Env.set]) ?_
  -- pre = idx_start_account(addr)
  refine Band.costP_decCall (BuilderAccounts.idx_start_account_cost_G (σ := σ)) ?_
    (FunSpec.and (sumRel_fun (sumSpec_idx_start_account (σ := σ))) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw4 hF'.hX (f := nm "idx_start_account") (by decide_cbv)))) ?_
  · intro t3 _ ⟨Γ3, hIV3, hLL3, hFF3⟩ vs3 hvs3 cal3
    have haddr3 : t3.locals.lookup (nm "addr") = some (.val (.word b)) := hLL3 _ _ (env_set_self _ _ _)
    rw [evs_cons (by unfold lvv; rw [ev_lv]; exact haddr3) evs_nil] at hvs3; cases hvs3
    have hF3 := ub_facts Ent hIV3
    obtain ⟨p3, hp3, -⟩ := id hIV3.1
    exact ⟨Γ3, p3, Struct.G_congr (s := t3) hH rfl rfl rfl rfl (Struct.trk_G hIV3.1),
      (Frames.ptrsOf_congr rfl).trans hp3, argsOK_allAny (by simp [Bal.rprSig]) rfl,
      b, rfl, hF3.bsNN, hFF3.2, hF3.kb, hF3.ia⟩
  · intro t3 _ ⟨Γ3, hIV3, hLL3, hFF3⟩ vs3 hvs3 cal3 v3 st3 ⟨hS3, ⟨hd3, hbe3⟩, hgw3⟩ _ _
    have haddr3 : t3.locals.lookup (nm "addr") = some (.val (.word b)) := hLL3 _ _ (env_set_self _ _ _)
    rw [evs_cons (by unfold lvv; rw [ev_lv]; exact haddr3) evs_nil] at hvs3; cases hvs3
    obtain ⟨p3, hp3, -⟩ := id hIV3.1
    obtain ⟨Γ4, pp, pp', hc4, -, hT4⟩ := call_cs hH hIV3.1 Ent.hord Ent.hL (sg := Bal.rprSig)
      (Pre := Bal.IaPre) (PW' := fun _ s Γ a => CapPW Bal.idc s Γ a)
      (Q := Bal.B4Post) (vs := [.val (.word b)]) (r := .returned v3) (callee := cal3) (st := st3)
      hS3 (by simp [Good]) (by simp [Abortive]) ⟨p3, hp3, argsOK_allAny (by simp [Bal.rprSig]) rfl⟩
      (iaPre_of (ub_facts Ent hIV3) hFF3.2) (fun g _ => by simp [Bal.rprSig])
      (fun a h => absurd h (argCells_noBuf (by simp [Bal.rprSig])))
      (cpw_sub (fun c hc => ubc_sub_idc c hc) hIV3.1 Ent.hord Ent.hL) hd3 hbe3
    let E2 := E0.set (nm "addr") (.val (.word b))
    have hIV4 : IV ubc Γ0 s0 p0 Γ4 (setVarHOLFinite (nm "pre") v3 { st3 with locals := t3.locals }) :=
      ⟨Struct.trk_congr hH hT4 rfl rfl rfl rfl, fun g hg => (hgw3 g hg).trans (hIV3.2 g hg)⟩
    have hLL4 : ∀ x w, E2 x = some w → (setVarHOLFinite (nm "pre") v3 { st3 with locals := t3.locals }).locals.lookup x = some w := by
      intro x w hxw
      have hne : x ≠ nm "pre" := by rintro rfl; simp (config := {decide := true}) [E2, E0, EL, Bal.E0, Env.set] at hxw
      exact (lk_set_ne _ _ (Ne.symm hne)).trans (hLL3 x w hxw)
    refine Inv.CostP.pre (P := PE ubc Γ0 s0 p0 E2 F1) ?_
      (fun t _ ht => by subst ht; exact ⟨Γ4, hIV4, hLL4, hMF1 Γ3 Γ4 hc4.2.2.2.1 hFF3⟩)
    -- pre_bal, pre_nonce, pre_ch
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    -- post_bal = {0,0,0,0}
    refine cdecE hH (G := fun v => v = wv [BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 0, BitVec.ofNat 64 0]) ?_ ?_
    · intro _ s' v' _ hv'
      obtain ⟨vs', rfl, hvs'⟩ := ev_rstruct_inv hv'
      obtain rfl := evs_det hvs' (evs_cons_mk (ev_cw _ 0) (evs_cons_mk (ev_cw _ 0)
        (evs_cons_mk (ev_cw _ 0) (evs_cons_mk (ev_cw _ 0) evs_nil))))
      rfl
    rintro _ rfl
    -- post_nonce = 0
    refine cdecE hH (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_ ?_
    · intro _ _ v' _ hv'
      rw [ev_cw] at hv'; exact (Option.some.inj hv').symm
    rintro _ rfl
    -- post_ch
    refine cdecU hH (by simp (config := {decide := true}) [E2, E0, EL, Env.set]) ?_
    refine c_ub_post_tight Ent hMF1 (b := b) (IDX := IDX)
      (A := BitVec.ofNat 64 0) (B := BitVec.ofNat 64 0) (C := BitVec.ofNat 64 0)
      (D := BitVec.ofNat 64 0) (N := BitVec.ofNat 64 0) ?_ ?_ ?_ ?_ ?_ ?_ (fun _ h => h.1)
    all_goals simp (config := {decide := true}) [E2, E0, EL, Env.set]

private theorem c_loop1_tight (Ent : UbEnt Γ0 s0 p0) (IDX AW CW : BitVec 64) :
    Inv.CostP σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX AW CW (BitVec.ofNat 64 0)) (FL AW)) ubLoop1
      (CW.toNat * (bL1Tight + 1)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubLoop1
  refine Inv.CostP.pre (BoundedInitializedLoop.costP_while_local_cap
    (I := fun s => ∃ IW, PE ubc Γ0 s0 p0 (EL IDX AW CW IW) (FL AW) s)
    (i := nm "i") (cap := nm "cap") (C := CW.toNat) (body := ubL1Body)
    (fun s ⟨IW, h⟩ => ⟨IW, pe_clk hH h⟩)
    (fun s hs ⟨⟨IW, hpe⟩, _⟩ hg => c_l1_body_tight Ent IDX AW CW IW s hs hpe hg) ?_
    (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "i") true _ (by decide_cbv))
    (keepsB_sound (nm "cap") _ (by decide_cbv))) ?_
  · intro s hs ⟨⟨IW, hpe⟩, hc⟩ ht hr
    exact ⟨_, Band6.inv_of_hoareG (ub_l1_body Ent IDX AW CW IW) s hs hpe ht hr⟩
  · intro s _ h
    refine ⟨⟨_, h⟩, ⟨0, ?_, by decide⟩, ⟨CW, ?_, le_rfl⟩⟩
    · obtain ⟨Γ, hIV, hLL, hFF⟩ := h
      exact hLL (nm "i") _ (by simp (config := {decide := true}) [EL, Env.set])
    · obtain ⟨Γ, hIV, hLL, hFF⟩ := h
      exact hLL (nm "cap") _ (by simp (config := {decide := true}) [EL, Env.set])

private theorem c_aw_seq (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) (IDX A CW : BitVec 64)
    (hCW : CW.toNat ≤ BuilderHeapCountFast.cap20) (hA : AccountFP (reserve j + CW.toNat) Γ0) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX A CW (BitVec.ofNat 64 0)) (FL A))
      (.seq ubLoop1 ubRest) (bAWTightN j) (bAWTightA j) := by
  have hLoop1Am : AmortHp σ guestCtx (PE ubc Γ0 s0 p0 (EL IDX A CW (BitVec.ofNat 64 0)) (FL A))
      ubLoop1 (CW.toNat * (bL1Tight + 1)) (CW.toNat * (bL1Tight + 1)) := by
    refine amhp_of_cost (c_loop1_tight Ent IDX A CW) fun s hs hpe hg hN => ?_
    obtain ⟨Γ, hIV, hLL, hFF⟩ := hpe
    obtain ⟨p1, hp1, -⟩ := id hIV.1
    have Ent_s : UbEnt Γ s p1 := by
      have F := ub_facts Ent hIV
      obtain ⟨q1, hq1, hord1, hL1, -⟩ := id (Struct.trk_G hIV.1)
      rw [hp1] at hq1; cases hq1
      exact ⟨hord1, hL1, F.bs, F.ts, F.ba, F.kb, F.ia, F.is, F.sk⟩
    have hres_s := ub_loop1 Ent_s IDX A CW s hs
      ⟨Γ, ⟨Struct.trk_refl (Struct.trk_G hIV.1) hp1, fun _ _ => rfl⟩, hLL, hFF⟩ hg
    rcases hN with hnone | ⟨vret, hvret⟩
    · rcases hres_s with ⟨-, Γs, hIVs, -⟩ | ⟨hne, -⟩
      · obtain ⟨ps, hps, hms, -⟩ := id hIVs.1
        rw [hpOf_of hp1, hpOf_of hps]; exact hms.1
      · exact absurd hnone hne
    · rcases hres_s with ⟨hnone, -⟩ | ⟨-, hq⟩
      · rw [hvret] at hnone; cases hnone
      · obtain ⟨-, Γs, hTrk⟩ := hq (.returned vret) hvret (by simp [Abortive])
        obtain ⟨ps, hps, hms, -⟩ := id hTrk
        rw [hpOf_of hp1, hpOf_of hps]; exact hms.1
  have hle : CW.toNat * (bL1Tight + 1) ≤ (bL2NTight j) :=
    le_trans (Nat.mul_le_mul_right _ hCW)
      (account_budget j)
  refine AmortHp.mono
    (amhp_seq (R := fun t => ∃ IW, PE ubc Γ0 s0 p0 (EL IDX A CW IW) (FL A) t)
      (B2n := (bL2NTight j) - CW.toNat * (bL1Tight + 1))
      (B2a := (bL2ATight j) - CW.toNat * (bL1Tight + 1)) hLoop1Am ?_ ?_)
    (by unfold bAWTightN; omega) (by unfold bAWTightA bL2ATight; omega)
  · intro s hs hp ht hr
    obtain ⟨Γ, hIV, IW, hl⟩ := Band6.inv_of_hoareG (ub_loop1 Ent IDX A CW) s hs hp ht hr
    exact ⟨IW, Γ, hIV, hl⟩
  · refine AmortHp.pre (c_rest_amhp (j := j) Ent hgs IDX hA) (fun s _ ⟨IW, Γ, hIV, hl⟩ => ⟨Γ, hIV, ?_⟩)
    refine le_mono ?_ (fun _ _ => trivial) hl
    intro x w h
    by_cases hx : x = nm "idx"
    · subst hx
      simp (config := {decide := true}) [Eb, Env.set] at h; subst h
      simp (config := {decide := true}) [EL, Env.set]
    · simp (config := {decide := true}) [Eb, E0, Env.set, hx] at h

theorem c_aw_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) (IDX A : BitVec 64)
    (hj : Reserved j Γ0) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 ((Eb IDX).set (nm "aw") (.val (.word A))) (FL A))
      (.dec (nm "cap") .one (ld1 (add2 (lvv "aw") 24))
        (.dec (nm "i") .one (cw 0) (.seq ubLoop1 ubRest))) (bAWTightN j) (bAWTightA j) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  refine cdecEF_amhp hH (G := fun v Γ => ∃ w : BitVec 64,
    v = .val (.word w) ∧ w.toNat ≤ BuilderHeapCountFast.cap20 ∧ AccountFP (reserve j + w.toNat) Γ) ?_ ?_
  · intro Γ s' v hP hv
    obtain ⟨S, hS, hSb, hSt⟩ := hP.2.2
    have hG := Struct.trk_G hP.1.1
    have hcnt := BuilderHeapCountFast.g_table_count_heap20 (htabHooks_guestR (σ := σ)) hG hS
      (by rw [hSt]; decide) (by rw [hSt]; decide) (by rw [hSt]; decide)
    have hval : v = .val (.word (MemSafe.rd s'.memory (S.base + BitVec.ofNat 64 24))) := by
      rw [hSb]
      exact lp_ev_ld (ev_add2 (le_ev hP.2 (env_set_self _ _ _)) (ev_cw _ 24)) hv
    refine ⟨_, hval, hcnt, S, hS, hSt, reserve j, Nat.le_add_right _ _,
      hj.ext (Struct.trk_ext hP.1.1), ?_⟩
    rw [Nat.add_sub_cancel_left]
    exact ownedFootprint_account hG hS hSt
  intro cap
  refine cdecE_amhp hH (G := fun v => v = .val (.word (BitVec.ofNat 64 0))) ?_ ?_
  · intro Γ s' v hP hv; rw [ev_cw] at hv; exact (Option.some.inj hv).symm
  intro v hv; subst hv
  intro s hs ⟨Γ,hIV,hLL,hFL,CW,hcap,hCW,hA⟩ hg
  subst hcap
  obtain ⟨p, hp, -⟩ := id hIV.1
  have hG := Struct.trk_G hIV.1
  have Ent_s : UbEnt Γ s p := by
    have F := ub_facts Ent hIV
    obtain ⟨q, hq, hord, hL, -⟩ := id hG
    rw [hp] at hq; cases hq
    exact ⟨hord, hL, F.bs, F.ts, F.ba, F.kb, F.ia, F.is, F.sk⟩
  exact c_aw_seq (j := j) Ent_s hgs IDX A CW hCW hA s hs
    ⟨Γ, ⟨Struct.trk_refl hG hp, fun _ _ => rfl⟩, hLL, hFL⟩ hg

theorem c_main_amhp (Ent : UbEnt Γ0 s0 p0) (hgs : HGS σ) (hj : Reserved j Γ0) :
    AmortHp σ guestCtx (PE ubc Γ0 s0 p0 E0 (fun _ => True)) ubBody (bAWTightN j) (bAWTightA j) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold ubBody
  refine cdecE_amhp hH (G := fun v => ∃ w : BitVec 64, v = .val (.word w)) ?_ ?_
  · intro Γ s' v hP hv; exact ev_gscalar (Struct.trk_G hP.1.1) (by decide) hv
  rintro v ⟨IDX, rfl⟩
  refine cdecEF_amhp hH (G := fun v Γ => ∃ A : BitVec 64, v = .val (.word A) ∧ FL A Γ) ?_ ?_
  · intro Γ s' v hP hv
    exact ts_slot Ent hP.1 (k := 2) (j := 16) (th := tHTh20) rfl (by decide) (by decide) hv
  · intro v s hs ⟨Γ, hIV, hLL, hFF⟩ hg
    obtain ⟨A, rfl, hA⟩ := hFF.2
    exact c_aw_amhp Ent hgs IDX A hj s hs ⟨Γ, hIV, hLL, hA⟩ hg

end ub_walk

/-- Precondition of `update_builder_from_tx` and `incorporate_tx_into_block` in `AmortCalleeHp` form. -/
def UbPreHp (j : Bool) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    ArgsOK guestC Γ p biSig.params vs ∧ Reserved j Γ ∧ UbPre vs s Γ

/-- Pure-heap amortized `update_builder_from_tx`. -/
theorem ub_amhp :
    AmortCalleeHp σ guestCtx (nm "update_builder_from_tx") (UbPreHp j) (bAWTightN j) (bAWTightA j) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, rfl⟩ := Band.lookupCode_nil code_update_builder_from_tx hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, hj, hpre⟩, _⟩ hg
  obtain ⟨-, hbs, hts, hba, hkb, hia, his, hsk⟩ := hpre
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG
  rw [hp] at hq0; cases hq0
  have Ent : UbEnt Γ s p := ⟨hord0, hL0, hbs, hts, hba, hkb, hia, his, hsk⟩
  exact c_main_amhp Ent Band6.hgs_R hj s hs
    ⟨Γ, ⟨Struct.trk_refl hG hp, fun g _ => rfl⟩, fun x w h => absurd h (by simp [E0]), trivial⟩ hg

/-- Pure-heap amortized `incorporate_tx_into_block`. -/
theorem incorp_amhp :
    AmortCalleeHp σ guestCtx (nm "incorporate_tx_into_block") (UbPreHp j) (bIncTightN j) (bIncTightA j) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hMergeAm : AmortCalleeHp σ guestCtx (nm "merge_tx_into_block")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p biSig.params vs ∧ MgPre vs s Γ)
      InitECandidate.Solver.Dst.MergeCost.bMerge InitECandidate.Solver.Dst.MergeCost.bMerge :=
    amhpCallee_of_cost (InitECandidate.Solver.Dst.MergeCost.callee_cost (σ := σ)) (fun _ _ h => h)
      (FunSpec.mono (hpMono_sumSpecA sumSpec_merge_tx_into_block) fun _ _ _ _ h hpre v hv => (h hpre v hv).1)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := Struct.lookupCode_zero code_incorporate_tx_into_block hl
  rintro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, hargs, hj, -, hbs, hts, hba, hkb, hia, his, hsk⟩, _⟩ hg
  obtain ⟨q, hq, hord, hL, -⟩ := id hG0
  rw [hp0] at hq; cases hq
  have Ent : UbEnt Γ0 s0 p0 := ⟨hord, hL, hbs, hts, hba, hkb, hia, his, hsk⟩
  let P : State σ → Prop := PE icc Γ0 s0 p0 E0 (fun _ => True)
  have hU : HoareG σ guestCtx P (callD (nm "update_builder_from_tx") [])
      (RR icc Γ0 s0 p0 (LE E0 (fun _ => True))) := by
    refine gstepE hH (sumSpec_update_builder_from_tx Band6.hgs_R) (by decide_cbv)
      (fun g _ => by simp [biSig]) Ent.hord Ent.hL (fun _ _ _ h => h) ?_
    intro Γ s hP vs hvs callee
    obtain rfl : vs = [] := by rw [evs_nil] at hvs; exact (Option.some.inj hvs).symm
    have F := ub_facts Ent hP.1
    exact hdata_any (sg := biSig) (Pre := UbPre) (PW' := fun _ s Γ a => UbPW s Γ a)
      (by simp [biSig]) rfl hP.1 ⟨rfl, F.bs, F.ts, F.ba, F.kb, F.ia, F.is, F.sk⟩
      (fun y hpc hy => cpw_ub_g icc_ks icc_ub hP.1.1 Ent.hord Ent.hL y hpc hy)
  have cu : AmortHp σ guestCtx P (callD (nm "update_builder_from_tx") []) (1 + (bAWTightN j)) (1 + (bAWTightA j)) := by
    refine amhp_callD (ub_amhp (j := j) (σ := σ)) ?_
    intro s hs ⟨Γ, hIV, hLE⟩ vs hvs callee
    rw [evs_nil] at hvs; cases hvs
    obtain ⟨p, hp, _⟩ := id hIV.1
    have F := ub_facts Ent hIV
    refine ⟨Γ, p, MemSafe.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (Frames.ptrsOf_congr rfl).trans hp, ⟨rfl, fun i pt v hpt => by simp [biSig] at hpt⟩,
      hj.ext (Struct.trk_ext hIV.1), ⟨rfl, F.bs, F.ts, F.ba, F.kb, F.ia, F.is, F.sk⟩⟩
  have cm : AmortHp σ guestCtx P (callD (nm "merge_tx_into_block") [])
      (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) := by
    refine amhp_callD hMergeAm ?_
    intro s hs ⟨Γ, hIV, hLE⟩ vs hvs callee
    rw [evs_nil] at hvs; cases hvs
    obtain ⟨p, hp, _⟩ := id hIV.1
    have F := ub_facts Ent hIV
    exact ⟨Γ, p, MemSafe.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hIV.1),
      (Frames.ptrsOf_congr rfl).trans hp, ⟨rfl, fun i pt v hpt => by simp [biSig] at hpt⟩,
      ⟨rfl, F.bsNN, F.tsNN⟩⟩
  unfold icBody bIncTightN bIncTightA
  have hBnI : (1 + (bAWTightN j)) + ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0) ≤
      (1 + (bAWTightN j)) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) := by
    generalize (bAWTightN j) = a; generalize InitECandidate.Solver.Dst.MergeCost.bMerge = b; omega
  have hBaI : max (1 + (bAWTightA j)) ((1 + (bAWTightN j)) +
      max (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0)) ≤
      max (1 + (bAWTightA j)) ((1 + (bAWTightN j)) + (1 + InitECandidate.Solver.Dst.MergeCost.bMerge)) := by
    generalize (bAWTightN j) = a; generalize (bAWTightA j) = b; generalize InitECandidate.Solver.Dst.MergeCost.bMerge = c; omega
  refine (AmortHp.mono
    (Bn := (1 + (bAWTightN j)) + ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0))
    (Ba := max (1 + (bAWTightA j)) ((1 + (bAWTightN j)) +
      max (1 + InitECandidate.Solver.Dst.MergeCost.bMerge) ((1 + InitECandidate.Solver.Dst.MergeCost.bMerge) + 0)))
    (amhp_seq cu (Band6.inv_of_hoareG hU) (amhp_seq (R := fun _ => True) cm (fun _ _ _ _ _ => trivial) amhp_return))
    hBnI hBaI) s0 hs0
    ⟨Γ0, ⟨Struct.trk_refl hG0 hp0, fun _ _ => rfl⟩, fun x v h => by simp [E0] at h, trivial⟩ hg

def bIncTight : Nat := bIncTightA false
def bIncJournal : Nat := bIncTightA true

theorem incorp_amhp_journal :
    AmortCalleeHp σ guestCtx (nm "incorporate_tx_into_block") (UbPreHp true) bIncJournal bIncJournal := by
  intro vs body callee rs hl
  exact (incorp_amhp (j := true) vs body callee rs hl).mono (Nat.le_max_right _ _) le_rfl

theorem incorp_amhp_symm :
    AmortCalleeHp σ guestCtx (nm "incorporate_tx_into_block")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p biSig.params vs ∧ UbPre vs s Γ) bIncTight bIncTight := by
  intro vs body callee rs hl
  refine AmortHp.pre ((incorp_amhp (j := false) vs body callee rs hl).mono (Nat.le_max_right _ _) le_rfl) ?_
  rintro s _ ⟨hloc, ⟨Γ,p,hG,hp,ha,hpre⟩,hne⟩
  exact ⟨hloc, ⟨Γ,p,hG,hp,ha,Or.inl rfl,hpre⟩,hne⟩

end InitECandidate.Solver.Tight2
