import InitECandidate.Solver.CallLd.SszLit
import InitECandidate.Solver.CallLd.HpBody
import InitECandidate.Solver.CallLd.Walk2
import InitECandidate.Solver.CallLd.NprBody
import InitECandidate.Solver.CallLd.RlHit
import InitECandidate.Solver.Ssz.MerkleFast
import InitECandidate.Solver.Ssz.Mp2Fast
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Copy.Stride

/-!
# Fast `htr_new_payload_request` via `Ssz.MerkleFast` and `Ssz.Mp2Fast`

Prices the 11 SSZ leaf/container helpers directly via `CompactCostReplay.callee_cost` over a compact
table with `merkleize := mkPriceFast` (`3.447 × 10^{11}`) and `merkleize_progressive := mp2PriceFast`
(`2.243 × 10^{13}`), then re-walks `htr_payload` (`costS2`), `htr_request_list` (`RlHit` memory-domain
loop bound), `htr_requests`, and `htr_new_payload_request` (`costS`), dropping
`htr_new_payload_request` from `8.435 × 10^{33}` to `1.376 × 10^{24}` (`6.13 billion×` drop).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false

namespace InitECandidate.Solver.CallLd.NprFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.CallLd InitECandidate.Solver.CallLd.ReqList InitECandidate.Solver.CallLd.RlHit
open InitECandidate.Solver.AddrDec InitECandidate.Solver.TxAl
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## Compact direct `CompactCostReplay.callee_cost` chain for the 11 SSZ helpers -/

private theorem mk_lit : CalleeCost σ guestCtx (nm "merkleize") 344671126211 :=
  InitECandidate.Solver.Ssz.MerkleFast.merkleize_cost_fast.mono' (by decide +kernel)

private theorem mp2_lit : CalleeCost σ guestCtx (nm "merkleize_progressive") 22434761716847 :=
  InitECandidate.Solver.Ssz.Mp2Fast.mp2_cost_fast.mono' (by decide +kernel)

private def accPairs : List (MlS × Nat) :=
  [(nm "st_le64", 2), (nm "sha256_pair", 0), (nm "heap_release", 0),
   (nm "heap_mark", 0), (nm "alloc", 2)]

private theorem accPairs_all :
    accPairs.all (fun p => Shards.finalState.1.lookup p.1 == some p.2) = true := by decide_cbv

private theorem acc_cost {f : MlS} {B : Nat} (h : (f, B) ∈ accPairs := by decide) :
    CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1
    (beq_iff_eq.mp (List.all_eq_true.mp accPairs_all (f, B) h))

private def stBase : TblState :=
  ([(nm "merkleize_progressive", 22434761716847),
    (nm "merkleize", 344671126211),
    (nm "memcpy", 137438953508), (nm "memzero", 137438953508),
    (nm "alloc", 2), (nm "heap_mark", 0), (nm "heap_release", 0),
    (nm "sha256_pair", 0), (nm "st_le64", 2)], [], [])

private theorem stBase_sound : StateSound σ guestCtx stBase := by
  unfold stBase
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound stateSound_empty acc_cost) acc_cost) acc_cost) acc_cost) acc_cost)
      ((InitECandidate.Solver.CopyS.memzero_costS (σ := σ)).mono' (by decide +kernel)))
      ((InitECandidate.Solver.CopyS.memcpy_costS (σ := σ)).mono' (by decide +kernel)))
      mk_lit)
      mp2_lit

private theorem c_mix : CalleeCost σ guestCtx (nm "mix_in_length") 137438953513 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_mix_in_length) stBase_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 187) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_pack : CalleeCost σ guestCtx (nm "pack_bytes") 274877907021 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pack_bytes) stBase_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 192) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_u64 : CalleeCost σ guestCtx (nm "htr_u64_at") 274877907018 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_u64_at) stBase_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 195) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private def st0 : TblState :=
  overrideCost (overrideCost (overrideCost stBase (nm "mix_in_length") 137438953513)
    (nm "pack_bytes") 274877907021)
    (nm "htr_u64_at") 274877907018

private theorem st0_sound : StateSound σ guestCtx st0 :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stBase_sound c_mix) c_pack) c_u64

private theorem c_plist_chunks : CalleeCost σ guestCtx (nm "htr_plist_chunks") 22572200670362 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_plist_chunks) st0_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 189) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private def st_pc : TblState := overrideCost st0 (nm "htr_plist_chunks") 22572200670362
private theorem st_pc_sound : StateSound σ guestCtx st_pc := overrideCost_sound st0_sound c_plist_chunks

private theorem c_pbytes : CalleeCost σ guestCtx (nm "htr_pbytes") 22847078577387 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_pbytes) st_pc_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 190) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_pcontainer : CalleeCost σ guestCtx (nm "htr_pcontainer") 18446766645910221980 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_pcontainer) st_pc_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 191) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_bytes_vector : CalleeCost σ guestCtx (nm "htr_bytes_vector") 894426940254 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_bytes_vector) st0_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 193) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_bytes_list : CalleeCost σ guestCtx (nm "htr_bytes_list") 756987986750 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_bytes_list) st0_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 194) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private def st_bv : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost st_pc (nm "htr_pbytes") 22847078577387)
    (nm "htr_pcontainer") 18446766645910221980)
    (nm "htr_bytes_vector") 894426940254)
    (nm "htr_bytes_list") 756987986750

private theorem st_bv_sound : StateSound σ guestCtx st_bv :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound st_pc_sound
    c_pbytes) c_pcontainer) c_bytes_vector) c_bytes_list

private theorem c_withdrawal : CalleeCost σ guestCtx (nm "htr_withdrawal") 2063731787529 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_withdrawal) st_bv_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 208) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

def bDepF : Nat := 2820719774274
def bWdrF : Nat := 2408402913746
def bConsF : Nat := 3027951946982
def bBdepF : Nat := 2545841867255
def bBexF : Nat := 2133525006727

private theorem c_depF : CalleeCost σ guestCtx (nm "htr_deposit") bDepF :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_deposit) st_bv_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 211) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_wdrF : CalleeCost σ guestCtx (nm "htr_wdreq") bWdrF :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_wdreq) st_bv_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 212) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_consF : CalleeCost σ guestCtx (nm "htr_cons") bConsF :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_cons) st_bv_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 213) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_bdepF : CalleeCost σ guestCtx (nm "htr_bdep") bBdepF :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_bdep) st_bv_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 214) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem c_bexF : CalleeCost σ guestCtx (nm "htr_bexit") bBexF :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_htr_bexit) st_bv_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 215) (by decide +kernel)) ⟨_, rfl⟩)
    (by decide_cbv)

private def st1Lit : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost st_bv
    (nm "htr_withdrawal") 2063731787529)
    (nm "htr_deposit") bDepF)
    (nm "htr_wdreq") bWdrF)
    (nm "htr_cons") bConsF)
    (nm "htr_bdep") bBdepF)
    (nm "htr_bexit") bBexF

private theorem st1Lit_sound : StateSound σ guestCtx st1Lit :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound st_bv_sound c_withdrawal) c_depF) c_wdrF)
    c_consF) c_bdepF) c_bexF

private def litList : List (MlS × Nat) :=
  [(nm "htr_bexit", 2133525006727), (nm "htr_bdep", 2545841867255),
   (nm "htr_cons", 3027951946982), (nm "htr_wdreq", 2408402913746),
   (nm "htr_deposit", 2820719774274), (nm "htr_withdrawal", 2063731787529),
   (nm "htr_bytes_list", 756987986750), (nm "htr_bytes_vector", 894426940254),
   (nm "htr_pcontainer", 18446766645910221980), (nm "htr_pbytes", 22847078577387),
   (nm "htr_plist_chunks", 22572200670362),
   (nm "htr_u64_at", 274877907018), (nm "pack_bytes", 274877907021),
   (nm "mix_in_length", 137438953513),
   (nm "merkleize_progressive", 22434761716847), (nm "merkleize", 344671126211),
   (nm "memcpy", 137438953508), (nm "memzero", 137438953508),
   (nm "alloc", 2), (nm "heap_mark", 0), (nm "heap_release", 0),
   (nm "sha256_pair", 0), (nm "st_le64", 2)]

private def st1Flat : TblState := (litList, [], [])

private theorem st1Flat_eq : st1Lit = st1Flat := rfl

private theorem st1Flat_sound : StateSound σ guestCtx st1Flat := st1Flat_eq ▸ st1Lit_sound

def tbPF (g : MlS) : Option Nat := litList.lookup g

theorem tbPF_sound : TblSound σ guestCtx tbPF := (st1Flat_sound (σ := σ)).1

/-! ## Fast `htr_payload` (step-by-step `costS2` walk) -/

private theorem hpc_23 : costS2 tbPF hpS23 = some 22847078577388 := by rw [hpS23]; simp only [costS2]; all_goals decide_cbv
private theorem hpc_22 : costS2 tbPF hpS22 = some 785019642597847387757653 := by rw [hpS22]; simp only [costS2, hpc_23]; all_goals decide_cbv
private theorem hpc_32 : costS2 tbPF hpS32 = some 2063731787530 := by rw [hpS32]; simp only [costS2]; all_goals decide_cbv
private theorem hpc_31 : costS2 tbPF hpS31 = some 70909284299863710777187 := by rw [hpS31]; simp only [costS2, hpc_32]; all_goals decide_cbv
private theorem hpc_40 : costS2 tbPF hpS40 = some 1 := by rw [hpS40]; simp only [costS2]; all_goals decide_cbv
private theorem hpc_39 : costS2 tbPF hpS39 = some 18446766645910221982 := by rw [hpS39]; simp only [costS2, hpc_40]; all_goals decide_cbv
private theorem hpc_38 : costS2 tbPF hpS38 = some 18446766920788129001 := by rw [hpS38]; simp only [costS2, hpc_39]; all_goals decide_cbv
private theorem hpc_37 : costS2 tbPF hpS37 = some 18446789767866706389 := by rw [hpS37]; simp only [costS2, hpc_38]; all_goals decide_cbv
private theorem hpc_36 : costS2 tbPF hpS36 = some 18446790042744613408 := by rw [hpS36]; simp only [costS2, hpc_37]; all_goals decide_cbv
private theorem hpc_35 : costS2 tbPF hpS35 = some 18446790317622520427 := by rw [hpS35]; simp only [costS2, hpc_36]; all_goals decide_cbv
private theorem hpc_34 : costS2 tbPF hpS34 = some 18446790317622520428 := by rw [hpS34]; simp only [costS2, hpc_35]; all_goals decide_cbv
private theorem hpc_33 : costS2 tbPF hpS33 = some 18446812889823190791 := by rw [hpS33]; simp only [costS2, hpc_34]; all_goals decide_cbv
private theorem hpc_30 : costS2 tbPF hpS30 = some 70927731112753533967978 := by rw [hpS30]; simp only [costS2, hpc_31, hpc_33]; all_goals decide_cbv
private theorem hpc_29 : costS2 tbPF hpS29 = some 70927731112753533967978 := by rw [hpS29]; simp only [costS2, hpc_30]; all_goals decide_cbv
private theorem hpc_28 : costS2 tbPF hpS28 = some 70927731112753533967981 := by rw [hpS28]; simp only [costS2, hpc_29]; all_goals decide_cbv
private theorem hpc_27 : costS2 tbPF hpS27 = some 70927731112753533967981 := by rw [hpS27]; simp only [costS2, hpc_28]; all_goals decide_cbv
private theorem hpc_26 : costS2 tbPF hpS26 = some 70927731112753533967981 := by rw [hpS26]; simp only [costS2, hpc_27]; all_goals decide_cbv
private theorem hpc_25 : costS2 tbPF hpS25 = some 70927731112753533967982 := by rw [hpS25]; simp only [costS2, hpc_26]; all_goals decide_cbv
private theorem hpc_24 : costS2 tbPF hpS24 = some 70927731135325734638345 := by rw [hpS24]; simp only [costS2, hpc_25]; all_goals decide_cbv
private theorem hpc_21 : costS2 tbPF hpS21 = some 855947373733173122395998 := by rw [hpS21]; simp only [costS2, hpc_22, hpc_24]; all_goals decide_cbv
private theorem hpc_20 : costS2 tbPF hpS20 = some 855947373733173122395998 := by rw [hpS20]; simp only [costS2, hpc_21]; all_goals decide_cbv
private theorem hpc_19 : costS2 tbPF hpS19 = some 855947373733173122396001 := by rw [hpS19]; simp only [costS2, hpc_20]; all_goals decide_cbv
private theorem hpc_18 : costS2 tbPF hpS18 = some 855947373733173122396002 := by rw [hpS18]; simp only [costS2, hpc_19]; all_goals decide_cbv
private theorem hpc_17 : costS2 tbPF hpS17 = some 855947373733173122396002 := by rw [hpS17]; simp only [costS2, hpc_18]; all_goals decide_cbv
private theorem hpc_16 : costS2 tbPF hpS16 = some 855947373733173122396002 := by rw [hpS16]; simp only [costS2, hpc_17]; all_goals decide_cbv
private theorem hpc_15 : costS2 tbPF hpS15 = some 855947373733310561349511 := by rw [hpS15]; simp only [costS2, hpc_16]; all_goals decide_cbv
private theorem hpc_14 : costS2 tbPF hpS14 = some 855947373733448000303020 := by rw [hpS14]; simp only [costS2, hpc_15]; all_goals decide_cbv
private theorem hpc_13 : costS2 tbPF hpS13 = some 855947373734204988289771 := by rw [hpS13]; simp only [costS2, hpc_14]; all_goals decide_cbv
private theorem hpc_12 : costS2 tbPF hpS12 = some 855947373734479866196790 := by rw [hpS12]; simp only [costS2, hpc_13]; all_goals decide_cbv
private theorem hpc_11 : costS2 tbPF hpS11 = some 855947373734754744103809 := by rw [hpS11]; simp only [costS2, hpc_12]; all_goals decide_cbv
private theorem hpc_10 : costS2 tbPF hpS10 = some 855947373735029622010828 := by rw [hpS10]; simp only [costS2, hpc_11]; all_goals decide_cbv
private theorem hpc_9 : costS2 tbPF hpS9 = some 855947373735304499917847 := by rw [hpS9]; simp only [costS2, hpc_10]; all_goals decide_cbv
private theorem hpc_8 : costS2 tbPF hpS8 = some 855947373735441938871356 := by rw [hpS8]; simp only [costS2, hpc_9]; all_goals decide_cbv
private theorem hpc_7 : costS2 tbPF hpS7 = some 855947373736336365811611 := by rw [hpS7]; simp only [costS2, hpc_8]; all_goals decide_cbv
private theorem hpc_6 : costS2 tbPF hpS6 = some 855947373736473804765120 := by rw [hpS6]; simp only [costS2, hpc_7]; all_goals decide_cbv
private theorem hpc_5 : costS2 tbPF hpS5 = some 855947373736611243718629 := by rw [hpS5]; simp only [costS2, hpc_6]; all_goals decide_cbv
private theorem hpc_4 : costS2 tbPF hpS4 = some 855947373737505670658884 := by rw [hpS4]; simp only [costS2, hpc_5]; all_goals decide_cbv
private theorem hpc_3 : costS2 tbPF hpS3 = some 855947373737643109612393 := by rw [hpS3]; simp only [costS2, hpc_4]; all_goals decide_cbv
private theorem hpc_2 : costS2 tbPF hpS2 = some 855947373737643109612396 := by rw [hpS2]; simp only [costS2, hpc_3]; all_goals decide_cbv
private theorem hpc_1 : costS2 tbPF hpS1 = some 855947373737643109612397 := by rw [hpS1]; simp only [costS2, hpc_2]; all_goals decide_cbv
private theorem hpc_0 : costS2 tbPF hpS0 = some 855947373737643109612397 := by rw [hpS0]; simp only [costS2, hpc_1]; all_goals decide_cbv

abbrev hpPriceFast : Nat := 855947373737643109612397

theorem hp_cost_fast : CalleeCost σ guestCtx (nm "htr_payload") hpPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_hpB] at h
  have : actual = hpS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact costS2_sound tbPF_sound _ _ hpc_0

/-! ## Fast `htr_request_list` and `htr_requests` -/

def bIterF : Nat := 1 + bConsF
def bHitF : Nat := (2 ^ 35 + 9) * (bIterF + 1)
def bRestF : Nat := 22572200670364
def rlPriceFast : Nat := 1 + 0 + (1 + 2 + (bHitF + bRestF))

private theorem loop_costP_fast (o : Option (ValueHOL 64)) : Inv.CostP σ guestCtx (KP o) rlLoop bIterF := by
  by_cases e0 : o = some (.val (.word (BitVec.ofNat 64 0)))
  · subst e0
    refine (chain _ (ite_hit _ 0 c_depF) (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    unfold bIterF bDepF bConsF; simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e1 : o = some (.val (.word (BitVec.ofNat 64 1)))
  · subst e1
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 1 c_wdrF)
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    unfold bIterF bWdrF bConsF; simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e2 : o = some (.val (.word (BitVec.ofNat 64 2)))
  · subst e2
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 2 c_consF)
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    unfold bIterF bConsF; simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e3 : o = some (.val (.word (BitVec.ofNat 64 3)))
  · subst e3
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 3 c_bdepF)
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    unfold bIterF bBdepF bConsF; simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e4 : o = some (.val (.word (BitVec.ofNat 64 4)))
  · subst e4
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 4 c_bexF)).mono ?_
    unfold bIterF bBexF bConsF; simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  exact (chain _ (ite_miss _ e0) (ite_miss _ e1) (ite_miss _ e2) (ite_miss _ e3) (ite_miss _ e4)).mono
    (by simp only [Nat.max_self, Nat.add_zero]; omega)

private theorem hit_while_fast (o : Nat) (ho : o < 5) :
    Inv.CostP σ guestCtx (KP (kw o)) (.while lc rlLoop) bHitF := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hsl : alignSlack 64 = 8 := by decide
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  refine (BalR.costP_while_addrI (AddrDec.strideAddr rootsN iN 32) lo (L + alignSlack 64) 32
    (by unfold addrStepMax at hL; omega) (fun s h => h) ((loop_costP_fast _).pre fun _ _ h => h.1)
    (fun _ => rfl) ?_).mono ?_
  · intro t ht hI _ hcomp
    have hx : LoopExit (evaluateHOLFiniteState t rlLoop).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hh := loop_hit (σ := σ) t.locals o ho hI t ht rfl
      (by rcases hcomp with h | h <;> rw [h] <;> trivial) hcomp
    obtain ⟨R, I, hR, hI', hm⟩ := hh
    have hk' := keeps_kind (σ := σ) t hx
    have hR' := keeps_roots (σ := σ) t hx
    have hi' := steps_i (σ := σ) t I hI' hcomp
    refine ⟨by unfold KP; rw [hk']; exact hI, R + I * BitVec.ofNat 64 32, ?_, hit_offset hdom hLs hm,
      BitVec.ofNat 64 32, by decide, by decide, ?_⟩
    · unfold AddrDec.strideAddr wordLocal; rw [hR, hI']
    · unfold AddrDec.strideAddr wordLocal
      rw [hR', hR, hi']
      simp only [stepFun, if_true]
      congr 1
      rw [BitVec.add_mul]; simp [BitVec.add_assoc]
  · unfold bHitF; rw [hsl]; exact Nat.mul_le_mul_right _ (by omega)

private theorem while_cost_fast : Cost σ guestCtx (.while lc rlLoop) bHitF := by
  have key : ∀ o, Inv.CostP σ guestCtx (KP o) (.while lc rlLoop) bHitF := by
    intro o
    have hb : (2 ^ 64 + 1) * (0 + 1) ≤ bHitF := by unfold bHitF bIterF bConsF; omega
    by_cases e0 : o = kw 0
    · subst e0; exact hit_while_fast 0 (by omega)
    by_cases e1 : o = kw 1
    · subst e1; exact hit_while_fast 1 (by omega)
    by_cases e2 : o = kw 2
    · subst e2; exact hit_while_fast 2 (by omega)
    by_cases e3 : o = kw 3
    · subst e3; exact hit_while_fast 3 (by omega)
    by_cases e4 : o = kw 4
    · subst e4; exact hit_while_fast 4 (by omega)
    refine (miss_while o fun j hj => ?_).mono hb
    interval_cases j <;> assumption
  exact Inv.cost_of_costP_true fun s hs _ hg => key (s.locals.lookup kindN) s hs rfl hg

private theorem rest_cost_fast : Cost σ guestCtx rlRest bRestF :=
  CompactCostReplay.program_cost st1Flat_sound (by decide_cbv)

abbrev rlPriceFastLit : Nat := 104039636739070214875336

theorem rl_cost_fast : CalleeCost σ guestCtx (nm "htr_request_list") rlPriceFastLit := by
  have h : CalleeCost σ guestCtx (nm "htr_request_list") rlPriceFast := by
    intro vs actual callee rs lookup
    obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
    rw [guestCtx_code, code_htr_request_list] at h
    have : actual = rlBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
    rw [this, eBody]
    exact cost_decCall (acc_cost (f := nm "heap_mark") (B := 0))
      (cost_decCall (acc_cost (f := nm "alloc") (B := 2))
      (cost_dec (cost_seq while_cost_fast rest_cost_fast)))
  exact h.mono' (by unfold rlPriceFastLit rlPriceFast bHitF bIterF bConsF bRestF; omega)

abbrev rqPriceFast : Nat := 520216630461996984598671

private def st3Fast : TblState := ((nm "htr_request_list", rlPriceFastLit) :: litList, [], [])

private theorem st3Fast_sound : StateSound σ guestCtx st3Fast :=
  overrideCost_sound st1Flat_sound rl_cost_fast

theorem rq_cost_fast : CalleeCost σ guestCtx (nm "htr_requests") rqPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_htr_requests] at h
  have : actual = rqBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact CompactCostReplay.program_cost st3Fast_sound (by decide_cbv)

/-! ## Fast `htr_new_payload_request` (step-by-step `costS` walk) -/

def tbNF (g : MlS) : Option Nat :=
  ((nm "htr_payload", hpPriceFast) :: (nm "htr_requests", rqPriceFast) :: litList).lookup g

theorem tbNF_sound : TblSound σ guestCtx tbNF := by
  intro g B hg
  unfold tbNF at hg
  rw [List.lookup_cons] at hg
  split at hg
  · rename_i h
    have hg' : g = nm "htr_payload" := beq_iff_eq.mp h
    subst hg'; cases hg; exact hp_cost_fast
  · rw [List.lookup_cons] at hg
    split at hg
    · rename_i h
      have hg' : g = nm "htr_requests" := beq_iff_eq.mp h
      subst hg'; cases hg; exact rq_cost_fast
    · exact tbPF_sound g B hg

private theorem nrc_7 : costS tbNF nrS7 = some 1 := by rw [nrS7]; simp only [costS]; all_goals decide_cbv
private theorem nrc_6 : costS tbNF nrS6 = some 344671126213 := by rw [nrS6]; simp only [costS, nrc_7]; all_goals decide_cbv
private theorem nrc_5 : costS tbNF nrS5 = some 520216630462341655724885 := by rw [nrS5]; simp only [costS, nrc_6]; all_goals decide_cbv
private theorem nrc_4 : costS tbNF nrS4 = some 520216630462479094678394 := by rw [nrS4]; simp only [costS, nrc_5]; all_goals decide_cbv
private theorem nrc_3 : costS tbNF nrS3 = some 520216630485051295348757 := by rw [nrS3]; simp only [costS, nrc_4]; all_goals decide_cbv
private theorem nrc_2 : costS tbNF nrS2 = some 1376164004222694404961155 := by rw [nrS2]; simp only [costS, nrc_3]; all_goals decide_cbv
private theorem nrc_1 : costS tbNF nrS1 = some 1376164004222694404961158 := by rw [nrS1]; simp only [costS, nrc_2]; all_goals decide_cbv
private theorem nrc_0 : costS tbNF nrS0 = some 1376164004222694404961159 := by rw [nrS0]; simp only [costS, nrc_1]; all_goals decide_cbv

abbrev nprPriceFast : Nat := 1376164004222694404961159

theorem npr_cost_fast : CalleeCost σ guestCtx (nm "htr_new_payload_request") nprPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_nrB] at h
  have : actual = nrS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact costS_sound tbNF_sound _ _ nrc_0

#eval ("nprPriceFast", nprPriceFast)
#print axioms npr_cost_fast

end InitECandidate.Solver.CallLd.NprFast
