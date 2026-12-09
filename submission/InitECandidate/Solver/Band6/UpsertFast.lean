import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Walk.HP23B
import InitECandidate.Solver.Walk.HtabSet3
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Fast bound for `lst_upsert_idx(l, 40, idx)` and `add_storage_write`

In `lst_upsert_idx(l, esz, idx)`, every completed iteration of
`while i < n { if lds 1 (p + i * esz) == idx { return ... }; i = i + 1 }`
loaded the mapped word `p + i * esz`. When `esz = 40` (as passed by `add_storage_write`),
`Bnm.cost_while_hit_div` bounds the loop to `(2^35 + 8) / 40 + 2 = 858,993,461` iterations
instead of `2^64 + 1`, cutting `add_storage_write` from `1.845 × 10^19` to `~4.59 × 10^11`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.TxAl
open InitECandidate.Solver.Bnm

variable {σ : Type}

/-! ## `lst_upsert_idx` -/

def upsertLoopBody : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (.load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), lv (nm "esz")]]))
      (lv (nm "idx")))
      (.return (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), lv (nm "esz")]])) .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

def upsertCond : ExpHOL 64 := .cmp .less (lv (nm "i")) (lv (nm "n"))

def upsertBody : ProgHOL 64 :=
  .dec (nm "n") .one (.load .one (.op .add [lv (nm "l"), cw 8]))
    (.dec (nm "p") .one (.load .one (.op .add [lv (nm "l"), cw 0]))
      (.dec (nm "i") .one (cw 0)
        (.seq (.while upsertCond upsertLoopBody)
          (.decCall (nm "e") .one (nm "lst_push") [lv (nm "l"), lv (nm "esz")]
            (.seq (.store (lv (nm "e")) (lv (nm "idx"))) (.return (lv (nm "e"))))))))

def params_upsert : List (MlS × ShapeHOL) :=
  [(nm "l", .one), (nm "esz", .one), (nm "idx", .one)]

theorem entry_upsert : fnEntry Guest.Software.guestFn_lst_upsert_idx =
    (nm "lst_upsert_idx", params_upsert, upsertBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_upsert : guestCode (nm "lst_upsert_idx") = some (params_upsert, upsertBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 413) (by decide)) ⟨_, rfl⟩
    entry_upsert

/-- If `esz = k` is invariant in `t`, every completed iteration of `upsertLoopBody` loaded `p + i * k`. -/
private theorem upsert_loop_hit {k : Nat} {t : PanSemStateFiniteExact 64 σ}
    (ht : InCtx t guestCtx) (hesz : t.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 k))))
    (hc : Completes t upsertLoopBody) :
    ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 k) := by
  unfold upsertLoopBody at hc
  have h1 : (evaluateHOLFiniteState t
      (.ite (.cmp .equal (.load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), lv (nm "esz")]]))
        (lv (nm "idx")))
        (.return (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), lv (nm "esz")]])) .skip)).1 = none := by
    have hnc : NoCont σ (.ite (.cmp .equal (.load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), lv (nm "esz")]]))
        (lv (nm "idx")))
        (.return (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), lv (nm "esz")]])) .skip) :=
      noCont_ite (noCont_return _) noCont_skip
    exact seq_completes hnc hc
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h1
  dsimp only at h1
  split at h1
  · rename_i w hce
    obtain ⟨w1, -, hw1, -, -⟩ := ev_cmp_inv hce
    obtain ⟨w0, hw, hm, -⟩ := ev_load_one hw1
    obtain ⟨R, y, hR, hy, hRy⟩ := Spec.Inv.ev_add2_inv hw
    cases hRy
    obtain ⟨I, E, hI, hE, hIE⟩ := Spec.Inv.ev_mul2_inv hy
    cases hIE
    rw [ev_lv, hesz] at hE; cases hE
    exact ⟨R, I, hR, hI, Or.inl (ht.2.1 ▸ hm)⟩
  · simp at h1

private theorem upsert_while_cost {k : Nat} (hk1 : 1 ≤ k) (hk2 : k ≤ 4096) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 k))))
      (.while upsertCond upsertLoopBody) (((2 ^ 35 + 8) / k + 2) * (0 + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  let Lw := L + alignSlack 64
  let addr := AddrDec.strideAddr (σ := σ) (nm "p") (nm "i") k
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (Lw - 1 - (w - lo).toNat) / k + 1 else 0
    | none => 0
  have hkp : 0 < k := by omega
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
  have hBody : Cost σ guestCtx upsertLoopBody 0 := by
    unfold upsertLoopBody
    exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by omega)
  have hKeepEsz : keepsB (nm "esz") upsertLoopBody = true := by decide_cbv
  have hKeepP : keepsB (nm "p") upsertLoopBody = true := by decide_cbv
  have hStepI : stepsB (nm "i") true upsertLoopBody = true := by decide_cbv
  refine Inv.CostP.mono (Inv.costP_while μ ((2 ^ 35 + 8) / k + 1) (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hBody) ?_ ?_ ?_) (le_refl _)
  · intro s _ ⟨hesz, _⟩ _ hcomp
    rw [keepsB_sound (σ := σ) (nm "esz") upsertLoopBody hKeepEsz s
      (by rcases hcomp with h | h <;> simp [LoopExit, h])]
    exact hesz
  · intro s _ _ _
    simp only [μ]; split
    · rename_i w _; split
      · rename_i hlt
        have : (Lw - 1 - (w - lo).toNat) / k ≤ (2 ^ 35 + 8) / k := Nat.div_le_div_right (by omega)
        omega
      · exact Nat.zero_le _
    · exact Nat.zero_le _
  · intro m s hs ⟨hesz, _, hm⟩ _ hcomp
    obtain ⟨R, I, hR, hI, hhit⟩ := upsert_loop_hit hs hesz hcomp
    have hw0 : addr s = some (R + I * BitVec.ofNat 64 k) := by
      unfold addr AddrDec.strideAddr wordLocal; rw [hR, hI]
    have hoff := hit_offset hdom hLs hhit
    have hI' := stepsB_sound (σ := σ) (nm "i") true upsertLoopBody hStepI s I hI hcomp
    have hR' := keepsB_sound (σ := σ) (nm "p") upsertLoopBody hKeepP s
      (by rcases hcomp with h | h <;> simp [LoopExit, h])
    have hw1 : addr (evaluateHOLFiniteState s upsertLoopBody).2 =
        some ((R + I * BitVec.ofNat 64 k) + BitVec.ofNat 64 k) := by
      unfold addr AddrDec.strideAddr wordLocal
      rw [hR', hR, hI']; simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; congr 2; simp
    rw [← hm]; simp only [μ, hw0, hw1]; rw [if_pos hoff]
    set w := R + I * BitVec.ofNat 64 k
    have e : w + BitVec.ofNat 64 k - lo = (w - lo) + BitVec.ofNat 64 k := by bv_omega
    have hadd_lt : (w - lo).toNat + k < 2 ^ 64 := by unfold addrStepMax at hL; omega
    have htoNat : (w + BitVec.ofNat 64 k - lo).toNat = (w - lo).toNat + k := by
      rw [e, BitVec.toNat_add, hkN, Nat.mod_eq_of_lt hadd_lt]
    split
    · rename_i hlt
      rw [htoNat] at hlt ⊢
      have hge : k ≤ Lw - 1 - (w - lo).toNat := by omega
      have hsub : Lw - 1 - ((w - lo).toNat + k) = (Lw - 1 - (w - lo).toNat) - k := by omega
      rw [hsub]
      have h1 : ((Lw - 1 - (w - lo).toNat) - k + k) / k =
          ((Lw - 1 - (w - lo).toNat) - k) / k + 1 := Nat.add_div_right _ hkp
      rw [Nat.sub_add_cancel hge] at h1
      omega
    · exact Nat.succ_pos _

abbrev bLstPush : Nat := 9663676433
abbrev bUpsert40 : Nat := ((2 ^ 35 + 8) / 40 + 2) * (0 + 1) + (1 + bLstPush + 0)

def UpsertPre40 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  vs[1]? = some (.val (.word (BitVec.ofNat 64 40)))

theorem upsert40_callee :
    Inv.CalleeCostP σ guestCtx (nm "lst_upsert_idx") UpsertPre40 bUpsert40 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    lookupCode_three code_upsert (by decide) (by decide) (by decide) hl
  unfold upsertBody bUpsert40
  have cPush : CalleeCost σ guestCtx (nm "lst_push") bLstPush :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  refine Inv.costP_dec fun s _ ⟨hloc, hpre⟩ _ _ _ => ?_
  simp only [UpsertPre40, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpre
  subst hpre
  refine Inv.costP_dec fun s1 _ hs1 _ _ _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 _ _ _ => ?_
  subst hs2
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_decCall cPush (cost_seq (cost_store _ _) (cost_return _))))
  refine Inv.CostP.pre (upsert_while_cost (k := 40) (by decide) (by decide)) ?_
  rintro t _ rfl
  rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]
  exact hB

/-! ## `add_storage_write` -/

def aswBody : ProgHOL 64 :=
  .decCall (nm "ad") .one (nm "bal_ensure_account") [lv (nm "addr")]
    (.dec (nm "t") .one (.load .one (.op .add [lv (nm "ad"), cw 0]))
      (.decCall (nm "m") (.comb [.one, .one]) (nm "htab_get") [lv (nm "t"), lv (nm "slot")]
        (.dec (nm "l") .one (cw 0)
          (.seq (.ite (.cmp .equal (.rfield 0 (lv (nm "m"))) (cw 0))
              (.seq (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2])
                (callD (nm "htab_set") [lv (nm "t"), lv (nm "slot"), lv (nm "l")]))
              (.assign .local (nm "l") (.rfield 1 (lv (nm "m")))))
            (.decCall (nm "e") .one (nm "lst_upsert_idx") [lv (nm "l"), cw 40, lv (nm "idx")]
              (.seq (.store (.op .add [lv (nm "e"), cw 8]) (lv (nm "new_value")))
                (.return (cw 0))))))))

def params_asw : List (MlS × ShapeHOL) :=
  [(nm "addr", .one), (nm "slot", .one), (nm "idx", .one), (nm "new_value", .comb [.one, .one, .one, .one])]

theorem entry_asw : fnEntry Guest.Software.guestFn_add_storage_write =
    (nm "add_storage_write", params_asw, aswBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_asw : guestCode (nm "add_storage_write") = some (params_asw, aswBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 414) (by decide)) ⟨_, rfl⟩
    entry_asw

abbrev bBalEnsure : Nat := 224412041538
abbrev bHtabGet23 : Nat := 44023414832
abbrev bHtabSet23 : Nat := Walk.hsP3
abbrev bAswFast : Nat :=
  1 + bBalEnsure + (1 + bHtabGet23 + (max ((1 + 6 + 0) + (1 + bHtabSet23 + 0)) 0 + (1 + bUpsert40 + 0)))

theorem asw_cost_fast : CalleeCost σ guestCtx (nm "add_storage_write") bAswFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen code_asw hl
  refine Inv.cost_of_costP_true ?_
  unfold aswBody bAswFast
  have cEnsure : CalleeCost σ guestCtx (nm "bal_ensure_account") bBalEnsure :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  have cGet : CalleeCost σ guestCtx (nm "htab_get") bHtabGet23 :=
    calleeCost_of_tbl (Walk.HChunk.hd23B_sound (σ := σ)).1 rfl
  have cNew : CalleeCost σ guestCtx (nm "lst_new") 6 := CompactCostReplay.accepted (by decide_cbv)
  have cSet : CalleeCost σ guestCtx (nm "htab_set") bHtabSet23 := Walk.hs_cost3
  refine Band.costP_decCallT cEnsure fun _ _ _ _ _ => ?_
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Band.costP_decCallT cGet fun _ _ _ _ _ => ?_
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (cost_ite
      (cost_seq (cost_call (Bh := 0) cNew (by intro _ _ _ _ h; cases h))
        (cost_call (Bh := 0) cSet (by intro _ _ _ _ h; cases h)))
      (cost_assign _ _ _)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Band.costP_decCall upsert40_callee ?_ (funSpec_true _) ?_
  · intro s _ _ vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2
    rfl
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _))

#eval ("bUpsert40", bUpsert40)
#eval ("bAswFast", bAswFast)

end InitECandidate.Solver.Band6

#print axioms InitECandidate.Solver.Band6.asw_cost_fast
