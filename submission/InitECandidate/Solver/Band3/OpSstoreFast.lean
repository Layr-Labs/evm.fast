import InitECandidate.Solver.Band3.OpSstore
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.Band3.GetStorageOriginalG
import InitECandidate.Solver.Band3.GetStorageG

/-!
# Fast `op_sstore` (`Band3/OpSstoreFast.lean`)

Reprices `set_storage` over `Band3.GetAcctFast.get_account_optional_cost` (`7.336 × 10^16`) and
`Walk.hFind23` (`htab_get`, `htab_new`, `jset`, `alloc`), cutting `ossSufB` from `6.171 × 10^23`
to `7.336 × 10^16` (**8.4 million×**) and `ossB` from `6.172 × 10^23` to `5.613 × 10^19`
(**11,000×**), which drops `DispG.bOpG` by **9.50×** (`6.172 × 10^23 → 6.496 × 10^22`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open AcceptedCostOverrideRules

variable {σ : Type}

private def ssH23Pairs : List (MlS × Nat) :=
  [(nm "htab_get", 44023414832),
   (nm "htab_new", 12),
   (nm "jset", 234075717922),
   (nm "alloc", 2),
   (nm "u256_eq", 0),
   (nm "u256_is_zero", 0),
   (nm "credit_state_gas_refund", 1),
   (nm "charge_gas", 0),
   (nm "charge_state_gas", 1),
   (nm "pc_add", 0)]

private theorem ssH23_all :
    ssH23Pairs.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem ssH23_cost {f : MlS} {B : Nat} (h : (f, B) ∈ ssH23Pairs) :
    CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp ssH23_all (f, B) h))

private def ssTbl : TblState :=
  ((nm "get_account_optional", GetAcctFast.pGetAcctOpt) :: ssH23Pairs, [], [])

private theorem lookup_mem {α β : Type} [BEq α] [LawfulBEq α] :
    ∀ {l : List (α × β)} {a : α} {b : β}, l.lookup a = some b → (a, b) ∈ l
  | [], _, _, h => by simp [List.lookup] at h
  | (k, v) :: t, a, b, h => by
    simp only [List.lookup] at h
    by_cases hk : a == k
    · simp only [hk, Option.some.injEq] at h
      have heq := eq_of_beq hk
      subst heq; subst h
      exact List.mem_cons_self
    · simp only [hk] at h
      exact List.mem_cons_of_mem _ (lookup_mem h)

private theorem ssTbl_sound : StateSound σ guestCtx ssTbl := by
  refine ⟨fun f B hf => ?_, fun _ h => by simp [ssTbl] at h, fun _ h => by simp [ssTbl] at h⟩
  have hmem : (f, B) ∈ (nm "get_account_optional", GetAcctFast.pGetAcctOpt) :: ssH23Pairs :=
    lookup_mem hf
  rcases List.mem_cons.mp hmem with h | h
  · obtain ⟨rfl, rfl⟩ := Prod.mk.inj h
    exact GetAcctFast.get_account_optional_cost
  · exact ssH23_cost h

private def ssReplay : TblState :=
  ThirdNamedCostReplay.replayNamed ["set_storage"] ssTbl

private theorem ssReplay_sound : StateSound σ guestCtx ssReplay :=
  ThirdNamedCostReplay.replayNamed_sound ["set_storage"] ssTbl_sound

def pSetStorage : Nat := 18690699439968

theorem set_storage_cost_fast : CalleeCost σ guestCtx (nm "set_storage") pSetStorage :=
  calleeCost_of_tbl (ssReplay_sound (σ := σ)).1 (by decide_cbv)

def ossSufBFast : Nat :=
  1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 +
    (max 0 0 + (max (max 0 0 + (max 0 0 + max 0 0)) 0 +
      (max 0 0 + (max (1 + 1 + 0) 0 + ((1 + 0 + 0) + ((1 + 1 + 0) +
        ((1 + pSetStorage + 0) + ((1 + 0 + 0) + 0)))))))))))))

theorem ossSuf_cost_fast : Cost σ guestCtx ossSuf ossSufBFast := by
  have hcEq : CalleeCost σ guestCtx (nm "u256_eq") 0 := ssH23_cost (by simp [ssH23Pairs])
  have hcZ : CalleeCost σ guestCtx (nm "u256_is_zero") 0 := ssH23_cost (by simp [ssH23Pairs])
  have hcCr : CalleeCost σ guestCtx (nm "credit_state_gas_refund") 1 := ssH23_cost (by simp [ssH23Pairs])
  have hcCg : CalleeCost σ guestCtx (nm "charge_gas") 0 := ssH23_cost (by simp [ssH23Pairs])
  have hcCs : CalleeCost σ guestCtx (nm "charge_state_gas") 1 := ssH23_cost (by simp [ssH23Pairs])
  have hcPc : CalleeCost σ guestCtx (nm "pc_add") 0 := ssH23_cost (by simp [ssH23Pairs])
  have hcD : ∀ {f : MlS} {B : Nat} (args : List (ExpHOL 64)),
      CalleeCost σ guestCtx f B → Cost σ guestCtx (callD f args) (1 + B + 0) :=
    fun _ h => cost_call h (by intro _ _ _ _ h; cases h)
  unfold ossSuf ossSufBFast
  exact cost_decCall hcEq (cost_decCall hcEq (cost_decCall hcEq
    (cost_decCall hcZ (cost_decCall hcZ (cost_decCall hcZ
      (cost_dec (cost_seq (cost_ite (cost_assign _ _ _) cost_skip)
        (cost_seq (cost_ite (cost_seq (cost_ite (cost_store _ _) cost_skip)
          (cost_seq (cost_ite (cost_store _ _) cost_skip) (cost_ite (cost_store _ _) cost_skip))) cost_skip)
          (cost_dec (cost_seq (cost_ite (cost_assign _ _ _) cost_skip)
            (cost_seq (cost_ite (hcD _ hcCr) cost_skip)
              (cost_seq (hcD _ hcCg) (cost_seq (hcD _ hcCs)
                (cost_seq (hcD _ set_storage_cost_fast)
                  (cost_seq (hcD _ hcPc) (cost_return _))))))))))))))))

def bIwFast : Nat := 63350767694
def bWskFast : Nat := 199715979516

private theorem iw_cost_fast : CalleeCost σ guestCtx (nm "is_warm_storage_key") bIwFast :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

private theorem wsk_cost_fast : CalleeCost σ guestCtx (nm "warm_storage_key") bWskFast :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

def ossBFast : Nat :=
  1 + 0 + 0 + (1 + 0 + (1 + 0 + (1 + bTb + 0 + (1 + bIwFast + (max 0 0 + (1 + 0 + (1 + 0 + 0 +
    (1 + 0 + 0 + (max (1 + bWskFast + 0) 0 + (1 + gsoBFast + (1 + gsBFast + ossSufBFast)))))))))))

set_option linter.unusedVariables false in
theorem oss_condCost_fast {M : Nat}
    (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) (hGSO : GsoSumm σ) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_sstore") (Frames.sg0 [])
      (Frames.PreOpX guestC tEV tCK Frames.GP Frames.GR M) ossBFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hGSO' : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage_original")
      gsoSig rpsrCaps := hGSO
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := lookupCode_gen code_oss hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, hpre⟩ hg
  have main : Inv.CostP σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [])) ossBody
      ossBFast := by
    unfold ossBody ossBFast
    refine costP_seq_callD_S hH (Aux' := AuxL []) (PreC := fun _ _ => True) cs_rns
      (Inv.calleeCostP_of_calleeCost
        (Wire.calleeCost_guest (f := nm "require_not_static") (B := 0) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee => ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine costP_decCall_S hH (Aux' := AuxL []) (PreC := fun _ _ => True) cs_pop
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "stack_pop") (B := 0) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_stop hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_stop (gw_nil rfl) hcore _ rfl rfl (by simp)) ?_
    refine costP_decCall_S hH (Aux' := AuxL []) (PreC := fun _ _ => True) cs_pop
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "stack_pop") (B := 0) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_stop hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_stop (gw_nil rfl) hcore _ rfl rfl (by simp)) ?_
    refine costP_dec_G hH (Aux' := AuxL [(nm "key", 32)]) ?_ ?_
    · intro s hs0 Γ p hG hp hA v hv hsh
      have hG' := hG
      obtain ⟨-, -, -, -, -, -, hGl, -⟩ := hG
      obtain ⟨w, hw⟩ : ∃ w, gword s (nm "evm_key_buf") = some w := by
        obtain ⟨u, hu, -⟩ := hGl (nm "evm_key_buf") (.ptr tB32) gt_evm_key_buf
        exact ⟨u, hu⟩
      have hl := Frames.gword_some hw
      have hv' : s.globals.lookup (nm "evm_key_buf") = some v := hv
      rw [hl] at hv'
      cases hv'
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_singleton] at hq
      subst hq
      exact ⟨w, lk_set_self _ _ _, key_bufOK' hG' hp hw⟩
    refine costP_seq_callD_S hH (Aux' := AuxL [(nm "key", 32)]) (PreC := fun _ _ => True) cs_tb
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "u256_to_be32") (B := bTb) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG hp hA vs hvs callee => by
        obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp)
        exact ⟨argsOK_any_buf rfl hAl hb hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine costP_dec_G hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)]) ?_ ?_
    · intro s hs0 Γ p hG hp hA v hv hsh
      obtain ⟨T, rfl, hT⟩ := tgt_eval hA.1 hv
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl
      · obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp)
        exact ⟨A, by rw [lk_set_ne _ _ (by decide)]; exact hAl, hb⟩
      · exact ⟨T, lk_set_self _ _ _, hT⟩
    refine costP_decCall_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (PreC := fun _ _ => True) cs_iw
      (Inv.calleeCostP_of_calleeCost iw_cost_fast)
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_iw hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_iw (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact lk_sv (by decide) _ _ _)) ?_
    have hxs : ∀ q ∈ ([(nm "key", 32), (nm "target", 20)] : List (MlS × Nat)),
        nm "access_cost" ≠ q.1 := by
      intro q hq
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl <;> decide
    refine costP_dec_G hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (fun s hs0 Γ p hG hp hA v hv hsh => auxL_setVar hxs _ hA) ?_
    refine costP_seq_ite_S (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (Inv.costP_of_cost (cost_assign _ _ _)) (Inv.costP_of_cost cost_skip)
      (Spec.hoare_assign (fun s _ hP v hv _ => fun _ => pgt_setVar hH hxs v hP))
      (Spec.hoare_skip (fun s _ h _ => h)) ?_
    refine costP_decCall_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (PreC := fun _ _ => True) cs_max
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "max") (B := 0) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee => ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact lk_sv (by decide) _ _ _)) ?_
    refine costP_seq_callD_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (PreC := fun _ _ => True) cs_chk
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "check_gas") (B := 0) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee => ⟨hargs_any (by simp) rfl hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine costP_seq_callD_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (PreC := fun _ _ => True) cs_cg
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "charge_gas") (B := 0) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_cg hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_cg (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine costP_seq_ite_S (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (costP_callD_S (sg := ⟨[.any, .any], [], [], true⟩) (PreC := fun _ _ => True)
        (Inv.calleeCostP_of_calleeCost wsk_cost_fast)
        (fun _ _ _ _ _ _ => trivial))
      (Inv.costP_of_cost cost_skip)
      (hoare_callD_S hH cs_wsk
        (fun s _ Γ p hG _ hA vs hvs callee =>
          ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_wsk hG hA⟩)
        (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
          auxL_core hH hG hA hargsOK capOK_wsk (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)))
      (Spec.hoare_skip (fun s _ h _ => h)) ?_
    refine costP_decCall_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)]) hGSO'
      (gso_condCost_fast (σ := σ) hGT) ?_
      (fun s _ Γ p hG hp hA vs hvs callee => by
        obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
        exact ⟨argsOK_buf_any rfl hAl hb hvs, reqOK_anyG rpsrCaps_any⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_rpsr (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact lk_sv (by decide) _ _ _)) ?_
    · intro s _ hP vs hvs callee
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        argsOK_buf_any rfl hAl hb hvs, trivial⟩
    refine Band.costP_decCall (gs_condCost_fast (σ := σ) hGT) ?_ (funSpec_true _) ?_
    · intro s _ hP vs hvs callee
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        argsOK_buf_any rfl hAl hb hvs, Frames.jrNZ_congr (s := s) rfl hA.1.1⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost ossSuf_cost_fast
  exact main s hs ⟨Γ, p, hG, hp, opA_init hp hpre, by simp⟩ hg

def oslSufBFast : Nat := (1 + 9663676433 + 0) + ((1 + 0 + 0) + 0)

theorem oslSuf_cost_fast : Cost σ guestCtx oslSuf oslSufBFast := by
  have hcPush : CalleeCost σ guestCtx (nm "stack_push") 9663676433 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hcPc : CalleeCost σ guestCtx (nm "pc_add") 0 := ssH23_cost (by simp [ssH23Pairs])
  unfold oslSuf oslSufBFast
  exact cost_seq (cost_call hcPush (by intro _ _ _ _ h; cases h))
    (cost_seq (cost_call hcPc (by intro _ _ _ _ h; cases h)) (cost_return _))

def oslBFast : Nat :=
  1 + 0 + (1 + bTb + 0 + (1 + bIwFast + (max (1 + 0 + 0) ((1 + 0 + 0) + (1 + bWskFast + 0)) +
    (1 + gsBFast + oslSufBFast))))

set_option linter.unusedVariables false in
theorem osl_condCost_fast {M : Nat}
    (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_sload") (Frames.sg0 [])
      (Frames.PreOpX guestC tEV tCK Frames.GP Frames.GR M) oslBFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := lookupCode_gen code_osl hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, hpre⟩ hg
  have main : Inv.CostP σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [])) oslBody
      oslBFast := by
    unfold oslBody oslBFast
    refine costP_decCall_S hH (Aux' := AuxL []) (PreC := fun _ _ => True) cs_pop
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "stack_pop") (B := 0) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_stop hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_stop (gw_nil rfl) hcore _ rfl rfl (by simp)) ?_
    refine costP_dec_G hH (Aux' := AuxL [(nm "key", 32)]) ?_ ?_
    · intro s hs0 Γ p hG hp hA v hv hsh
      have hG' := hG
      obtain ⟨-, -, -, -, -, -, hGl, -⟩ := hG
      obtain ⟨w, hw⟩ : ∃ w, gword s (nm "evm_key_buf") = some w := by
        obtain ⟨u, hu, -⟩ := hGl (nm "evm_key_buf") (.ptr tB32) gt_evm_key_buf
        exact ⟨u, hu⟩
      have hl := Frames.gword_some hw
      have hv' : s.globals.lookup (nm "evm_key_buf") = some v := hv
      rw [hl] at hv'
      cases hv'
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_singleton] at hq
      subst hq
      exact ⟨w, lk_set_self _ _ _, key_bufOK' hG' hp hw⟩
    refine costP_seq_callD_S hH (Aux' := AuxL [(nm "key", 32)]) (PreC := fun _ _ => True) cs_tb
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "u256_to_be32") (B := bTb) rfl))
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG hp hA vs hvs callee => by
        obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp)
        exact ⟨argsOK_any_buf rfl hAl hb hvs, reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine costP_dec_G hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)]) ?_ ?_
    · intro s hs0 Γ p hG hp hA v hv hsh
      obtain ⟨T, rfl, hT⟩ := tgt_eval hA.1 hv
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl
      · obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp)
        exact ⟨A, by rw [lk_set_ne _ _ (by decide)]; exact hAl, hb⟩
      · exact ⟨T, lk_set_self _ _ _, hT⟩
    refine costP_decCall_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (PreC := fun _ _ => True) cs_iw
      (Inv.calleeCostP_of_calleeCost iw_cost_fast)
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs callee =>
        ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_iw hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_iw (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact lk_sv (by decide) _ _ _)) ?_
    have cgC : ∀ n : Nat, Inv.CostP σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ))
        (AuxL [(nm "key", 32), (nm "target", 20)])) (callD (nm "charge_gas") [cw n]) (1 + 0 + 0) :=
      fun n => costP_callD_S (sg := ⟨[.any], [], [], false⟩) (PreC := fun _ _ => True)
        (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "charge_gas") (B := 0) rfl))
        (fun _ _ _ _ _ _ => trivial)
    have cgH : ∀ n : Nat, Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ))
        (AuxL [(nm "key", 32), (nm "target", 20)])) (callD (nm "charge_gas") [cw n])
        (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ))
          (AuxL [(nm "key", 32), (nm "target", 20)]) t) :=
      fun n => hoare_callD_S hH cs_cg
        (fun s _ Γ p hG _ hA vs hvs callee =>
          ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_cg hG hA⟩)
        (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
          auxL_core hH hG hA hargsOK capOK_cg (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl))
    have wskC : Inv.CostP σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ))
        (AuxL [(nm "key", 32), (nm "target", 20)]))
        (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")]) (1 + bWskFast + 0) :=
      costP_callD_S (sg := ⟨[.any, .any], [], [], true⟩) (PreC := fun _ _ => True)
        (Inv.calleeCostP_of_calleeCost wsk_cost_fast)
        (fun _ _ _ _ _ _ => trivial)
    have wskH : Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ))
        (AuxL [(nm "key", 32), (nm "target", 20)]))
        (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")])
        (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ))
          (AuxL [(nm "key", 32), (nm "target", 20)]) t) :=
      hoare_callD_S hH cs_wsk
        (fun s _ Γ p hG _ hA vs hvs callee =>
          ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_wsk hG hA⟩)
        (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
          auxL_core hH hG hA hargsOK capOK_wsk (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl))
    refine costP_seq_ite_S (Aux' := AuxL [(nm "key", 32), (nm "target", 20)]) (cgC 100)
      (Inv.costP_seq (R := PGt guestC (Hooks.guestHooksR (σ := σ))
        (AuxL [(nm "key", 32), (nm "target", 20)])) (cgC 2100) (cgH 2100) wskC)
      (cgH 100)
      (Spec.hoare_seq (cgH 2100) (fun r t _ hne _ _ h => absurd h hne)
        (hoare_pre wskH (fun s _ h => h rfl))) ?_
    refine Band.costP_decCall (gs_condCost_fast (σ := σ) hGT) ?_ (funSpec_true _) ?_
    · intro s _ hP vs hvs callee
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        argsOK_buf_any rfl hAl hb hvs, Frames.jrNZ_congr (s := s) rfl hA.1.1⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost oslSuf_cost_fast
  exact main s hs ⟨Γ, p, hG, hp, opA_init hp hpre, by simp⟩ hg

#eval ("pSetStorage", pSetStorage)
#eval ("ossBFast", ossBFast)
#eval ("oslBFast", oslBFast)
#print axioms oss_condCost_fast
#print axioms osl_condCost_fast

end InitECandidate.Solver.Band3
