import InitECandidate.Solver.M6.GetAcctG
import InitECandidate.Solver.MemSafe.Ops.ExtCode
import InitECandidate.Solver.MemSafe.Ops5.Ece
import InitECandidate.Solver.Stage4.OpStorGas

/-!
# G-aware bounds for the 5 account-reading EVM opcodes (`M6/AcctOpsG.lean`)

Proves `CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_...") (sg0 []) (PreOpX ...) B`
for all five account-reading opcodes, dropping every one below `351.2B` (`op_tstore`):
- `op_selfbalance`: `74.64B` (vs `5.22T`, **70×** drop)
- `op_balance`: `118.7B` (vs `5.44T`, **46×** drop)
- `op_extcodehash`: `162.7B` (vs `5.49T`, **34×** drop)
- `op_extcodesize`: `182.1B` (vs `5.27T`, **29×** drop)
- `op_extcodecopy`: `211.1B` (vs `5.48T`, **26×** drop)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.AcctOpsG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.M6.GetAcctG

variable {σ : Type}

/-! ## Unconditional callee prices from `Walk.hFind23` -/

private def aoU : List (MlS × Nat) :=
  [(nm "stack_pop", 0),
   (nm "to_address_masked", 9),
   (nm "access_gas_cost", 44023414834),
   (nm "charge_gas", 0),
   (nm "stack_push", 9663676433),
   (nm "stack_push_word", 9663676434),
   (nm "pc_add", 0),
   (nm "acct_is_empty", 9663676431),
   (nm "u256_from_be", 34359738381),
   (nm "sat_word", 0),
   (nm "words_of", 2),
   (nm "extend_memory_cost1", 20),
   (nm "add_sat", 0),
   (nm "extend_memory", 19327352863),
   (nm "buffer_read", 19327352860)]

private theorem aoU_all :
    aoU.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem aoU_cost {f : MlS} {B : Nat} (h : (f, B) ∈ aoU) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp aoU_all _ h))

/-! ## Generic `PreOpX` → `GK` cost bridge & `GK` call-cost helpers -/

private theorem condCost_of_gkM {M : Nat} {f : MlS} {ps : List (MlS × ShapeHOL)}
    {body : ProgHOL 64} {sh : ShapeHOL} {B : Nat}
    (hcode : guestCode f = some (ps, body, sh)) (hps : ps = [])
    (hbody : ∀ (Γ0 : Gam) (s0 : State σ) (p0 : Ptrs) (fs : List Frame) (e c : BitVec 64)
      (rest : List Frame), fs = (e, c) :: rest → Phi s0 ≤ M →
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 →
      Inv.CostP σ guestCtx (fun t => t = s0) body B) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) B := by
  intro vs body' callee rs hl s0 hs0 hpre hg
  obtain ⟨hloc, Γ0, p0, hG0, hp0, -, ⟨⟨⟨fs, hch, hE⟩, hΦM, -⟩, hJ⟩⟩ := hpre
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_gen hcode hl
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch.chain
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ, Γ0, p0, runT_refl hG0 hp0, hch, hE⟩, by omega, Or.inl rfl⟩
  exact hbody Γ0 s0 p0 fs e c rest hfs hΦM hk0 s0 hs0 rfl hg

private theorem condCost_of_gk {M : Nat} {f : MlS} {ps : List (MlS × ShapeHOL)}
    {body : ProgHOL 64} {sh : ShapeHOL} {B : Nat}
    (hcode : guestCode f = some (ps, body, sh)) (hps : ps = [])
    (hbody : ∀ (Γ0 : Gam) (s0 : State σ) (p0 : Ptrs) (fs : List Frame) (e c : BitVec 64)
      (rest : List Frame), fs = (e, c) :: rest →
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 →
      Inv.CostP σ guestCtx (fun t => t = s0) body B) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) B :=
  condCost_of_gkM hcode hps fun Γ0 s0 p0 fs e c rest hfs _ hk0 => hbody Γ0 s0 p0 fs e c rest hfs hk0

private theorem gk_callPre {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest)
    {d : Nat} {u0 : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs d u0)
    {E : GEnv} {f : MlS} {sg : Sig} {cs : List Cap} {args : List (ExpHOL 64)}
    (hok : PlainOKB E f sg cs args.length)
    {vs : List (ValueHOL 64)} (hvs : evs u0 args = some vs)
    (hA : ∀ (Γ1 : Gam) (p1 : Ptrs), RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs)
    (callee : Locs) :
    ∃ Γ1 p1, G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) ∧
      ptrsOf (callEntryStateHOLFinite u0 callee) = some p1 ∧
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ReqOK cs (callEntryStateHOLFinite u0 callee) Γ1 := by
  obtain ⟨⟨hJ, Γ1, p1, hrun, hch, hE⟩, -, -⟩ := hu
  obtain ⟨o, hevo, -⟩ := gk_head hfs hch
  have hG1 := hrun.2.2.2.2.2.1
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hGc : G guestC (Hooks.guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u0 callee) :=
    Struct.G_congr (s := u0) hF.hooks rfl rfl rfl rfl hG1
  have hReq : ReqOK cs (callEntryStateHOLFinite u0 callee) Γ1 := by
    have hr := reqOK_cs hG1 hJ hevo hok.2.2.2.2.2.2.1
    exact hr
  exact ⟨Γ1, p1, hGc, hrun.2.1, hA Γ1 p1 hrun hch hE, hReq⟩

private theorem hoare_of_gk_charge {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest)
    {x : ExpHOL 64} {u0 : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u0) :
    Hoare σ guestCtx (fun t => t = u0) (callD (nm "charge_gas") [x])
      (fun r t => r = none → GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 t ∧
        t.locals = u0.locals) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have H := Stage4.hl_chargeDynD hF charge_fp hfs (x := x) hu (D := 0) (fun _ _ => Nat.zero_le _)
  intro s hs hsu _ hr
  have h1 := hoare_of_hoareG H s hs hsu (by rw [hr]; simp [Tracked])
  rw [hr] at h1
  exact h1.1 rfl

private theorem hoare_of_gk_callA {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest)
    {f : MlS} {sg : Sig} {cs : List Cap}
    (hmem : (f, sg, cs) ∈ ShardsJL.tab26) (hfpm : KeepsFp σ guestCtx f)
    {args : List (ExpHOL 64)} {E : GEnv} (hok : PlainOKB E f sg cs args.length)
    (hgwE : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {b : Bool} {u0 : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs (bd b) u0)
    (hA : ∀ vs, evs u0 args = some vs → ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u0 p0 p1 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs → ArgsOK guestC Γ1 p1 sg.params vs) :
    Hoare σ guestCtx (fun t => t = u0) (callD f args)
      (fun r t => r = none → GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs (bd b) t ∧
        t.locals = u0.locals) := by
  have H := hl_callA hmem hfpm hfs hok hgwE hu hA
  intro s hs hsu _ hr
  have h1 := hoare_of_hoareG H s hs hsu (by rw [hr]; simp [Tracked])
  rw [hr] at h1
  exact ⟨h1.1.1 rfl, h1.2 rfl⟩

/-- Shared `opsPfx` (`stack_pop`, `to_address_masked`, `access_gas_cost`) cost rule yielding
`GK ... 0 t` and `addr = e + 240`, `c ∈ {100, 3000}` for the tail `T`. -/
private abbrev bOpsPfx : Nat := 1 + 0 + (1 + 9 + (1 + 44023414834))

private theorem costP_opsPfx {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest)
    {T : ProgHOL 64} {BT : Nat} {u0 : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u0)
    (hT : ∀ (t : State σ) (cv : BitVec 64),
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 t →
      t.locals.lookup (nm "addr") = some (.val (.word (e + BitVec.ofNat 64 240))) →
      t.locals.lookup (nm "c") = some (.val (.word cv)) →
      (cv = BitVec.ofNat 64 100 ∨ cv = BitVec.ofNat 64 3000) →
      Inv.CostP σ guestCtx (fun s => s = t) T BT) :
    Inv.CostP σ guestCtx (fun s => s = u0) (opsPfx T) (bOpsPfx + BT) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0)
    (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  have hpop := aoU_cost (σ := σ) (f := nm "stack_pop") (B := 0) (by decide)
  have htam := aoU_cost (σ := σ) (f := nm "to_address_masked") (B := 9) (by decide)
  have hagc := aoU_cost (σ := σ) (f := nm "access_gas_cost") (B := 44023414834) (by decide)
  obtain ⟨Rpop, hSpop, hKpop⟩ := hC false false (nm "stack_pop") [] opsPfx_pop
  obtain ⟨Rtam, hStam, hKtam⟩ := hC false false (nm "to_address_masked") [lv (nm "av")] opsPfx_tam
  obtain ⟨Ragc, hSagc, hKagc⟩ := hC false false (nm "access_gas_cost") [lv (nm "addr")] opsPfx_agc
  unfold opsPfx bOpsPfx
  refine Inv.CostP.mono (B := 1 + 0 + (1 + 9 + (1 + 44023414834 + BT))) ?_ (by omega)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost hpop) (fun _ _ _ _ _ _ => trivial) hSpop ?_
  intro s1 _ hs1 vs1 hvs1 cal1 v1 st1 hR1 _ _
  subst s1
  have hS1 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0
      (setVarHOLFinite (nm "av") v1 { st1 with locals := u0.locals }) := by
    have h1 := hKpop u0 hu vs1 hvs1 cal1 (.returned v1) st1 hR1 (by simp [Good]) (not_abortive_ret v1)
    exact kok_loc hK (hK.congr _ _ _ h1 rfl rfl rfl rfl) _
  let t1 := setVarHOLFinite (nm "av") v1 { st1 with locals := u0.locals }
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost htam) (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and hStam tam_spec) ?_
  intro s2 _ hs2 vs2 hvs2 cal2 v2 st2 ⟨hR2, hTam⟩ _ _
  subst s2
  obtain ⟨G, hG, rfl⟩ := hTam (by simp [Good]) v2 rfl
  have hGe : gword t1 nmEv = some e := gk_gword hfs hS1
  have hGG : G = e := Option.some.inj (hG.symm.trans hGe)
  subst hGG
  have hS2 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0
      (setVarHOLFinite (nm "addr") (.val (.word (G + BitVec.ofNat 64 240))) { st2 with locals := t1.locals }) := by
    have h2 := hKtam t1 hS1 vs2 hvs2 cal2 (.returned _) st2 hR2 (by simp [Good]) (not_abortive_ret _)
    exact kok_loc hK (hK.congr _ _ _ h2 rfl rfl rfl rfl) _
  let t2 := setVarHOLFinite (nm "addr") (.val (.word (G + BitVec.ofNat 64 240))) { st2 with locals := t1.locals }
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost hagc) (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and hSagc agc_spec) ?_
  intro s3 _ hs3 vs3 hvs3 cal3 v3 st3 ⟨hR3, hAgc⟩ _ _
  subst s3
  have hv3 := hAgc (by simp [Good]) v3 rfl
  have hS3 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0
      (setVarHOLFinite (nm "c") v3 { st3 with locals := t2.locals }) := by
    have h3 := hKagc t2 hS2 vs3 hvs3 cal3 (.returned _) st3 hR3 (by simp [Good]) (not_abortive_ret _)
    exact kok_loc hK (hK.congr _ _ _ h3 rfl rfl rfl rfl) _
  have hlA : (setVarHOLFinite (nm "c") v3 { st3 with locals := t2.locals }).locals.lookup (nm "addr") =
      some (.val (.word (G + BitVec.ofNat 64 240))) := by
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  rcases hv3 with rfl | rfl
  · exact hT _ _ hS3 hlA (lk_set_self _ _ _) (Or.inl rfl)
  · exact hT _ _ hS3 hlA (lk_set_self _ _ _) (Or.inr rfl)

/-! ## 1. `op_selfbalance` (`74.64B`) -/

private theorem cost_selfbalTail : Cost σ guestCtx selfbalTail (1 + 9663676433 + 0 + (1 + 0 + 0 + 0)) := by
  unfold selfbalTail
  exact cost_seq (cost_call (aoU_cost (f := nm "stack_push") (B := 9663676433) (by decide)) (fun _ _ _ _ h => by cases h))
    (cost_seq (cost_call (aoU_cost (f := nm "pc_add") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h))
      (cost_return _))

def bSelfbalG : Nat := (1 + 0 + 0) + (1 + bGaG + (1 + 9663676433 + 0 + (1 + 0 + 0 + 0)))

theorem selfbalance_g {M : Nat} :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_selfbalance") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) bSelfbalG := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_selfbalance) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 549) (by decide)) ⟨_, rfl⟩
  rw [selfbalBody_eq] at hcode
  refine condCost_of_gk hcode (by decide) fun Γ0 s0 p0 fs e c rest hfs hk0 => ?_
  unfold selfbalBody bSelfbalG
  refine Inv.costP_seq
    (Inv.costP_of_cost (cost_call (aoU_cost (f := nm "charge_gas") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h)))
    (hoare_of_gk_charge hfs hk0) ?_
  refine Band.costP_decCall get_account_cost_G ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost cost_selfbalTail)
  rintro u _ ⟨hu, -⟩ vs hvs cal
  exact gk_callPre hfs hu (ga_ok 1 rfl) hvs
    (fun Γ1 p1 hrun _ hE => tgt_argsOK hfs hu hvs hrun hE) cal

/-! ## 2. `op_balance` (`118.7B`) -/

def bBalG : Nat := bOpsPfx + ((1 + 0 + 0) + ((1 + bWamG + 0) + (1 + bGaG + (1 + 9663676433 + 0 + (1 + 0 + 0 + 0)))))

theorem balance_g {M : Nat} :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_balance") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) bBalG := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_balance) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 532) (by decide)) ⟨_, rfl⟩
  rw [balBody_eq] at hcode
  refine condCost_of_gk hcode (by decide) fun Γ0 s0 p0 fs e c rest hfs hk0 => ?_
  unfold balBody bBalG
  refine costP_opsPfx hfs hk0 fun t cv ht hlA hlC _ => ?_
  unfold balT
  refine Inv.costP_seq
    (Inv.costP_of_cost (cost_call (aoU_cost (f := nm "charge_gas") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h)))
    (hoare_of_gk_charge hfs ht) ?_
  refine Inv.costP_seq (R := fun u2 => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u2 ∧
      u2.locals.lookup (nm "addr") = some (.val (.word (e + BitVec.ofNat 64 240)))) ?_ ?_ ?_
  · refine Inv.costP_callD warm_after_charge_cost_G fun u _ ⟨hu, hlu⟩ vs hvs cal => ?_
    exact gk_callPre hfs hu opsBE_wam hvs
      (fun Γ1 p1 hrun hch _ => addr_argsOK2 hfs (hlu ▸ hlA) (hlu ▸ hlC) hvs hrun hch) cal
  · intro u hs ⟨hu, hlu⟩ htr hr
    have h1 := hoare_of_gk_callA hfs wam_mem wam_fp opsBE_wam (fun g h => h) (b := false) hu
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK2 hfs (hlu ▸ hlA) (hlu ▸ hlC) hvs hrun hch)
      u hs rfl htr hr
    exact ⟨h1.1, by rw [h1.2, hlu]; exact hlA⟩
  · refine Band.costP_decCall get_account_cost_G ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost cost_selfbalTail)
    intro u2 _ ⟨hu2, hlA2⟩ vs hvs cal
    exact gk_callPre hfs hu2 opsBE_ga hvs
      (fun Γ1 p1 hrun hch _ => addr_argsOK1 hfs hlA2 hvs hrun hch) cal

/-! ## 3. `op_extcodehash` (`162.7B`) -/

private abbrev bEhTail : Nat :=
  1 + 9663676431 + (max (1 + 9663676433 + 0) (1 + 34359738381 + (1 + 9663676433 + 0)) + (1 + 0 + 0 + 0))

private theorem cost_ehTail : Cost σ guestCtx ehTail bEhTail := by
  unfold ehTail bEhTail
  exact cost_decCall (aoU_cost (f := nm "acct_is_empty") (B := 9663676431) (by decide))
    (cost_seq
      (cost_ite
        (cost_call (aoU_cost (f := nm "stack_push") (B := 9663676433) (by decide)) (fun _ _ _ _ h => by cases h))
        (cost_decCall (aoU_cost (f := nm "u256_from_be") (B := 34359738381) (by decide))
          (cost_call (aoU_cost (f := nm "stack_push") (B := 9663676433) (by decide)) (fun _ _ _ _ h => by cases h))))
      (cost_seq (cost_call (aoU_cost (f := nm "pc_add") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h))
        (cost_return _)))

def bEchG : Nat := bOpsPfx + ((1 + 0 + 0) + ((1 + bWamG + 0) + (1 + bGaG + bEhTail)))

theorem extcodehash_g {M : Nat} :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_extcodehash") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) bEchG := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_extcodehash) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 548) (by decide)) ⟨_, rfl⟩
  rw [ehBody_eq] at hcode
  refine condCost_of_gk hcode (by decide) fun Γ0 s0 p0 fs e c rest hfs hk0 => ?_
  unfold ehBody bEchG
  refine costP_opsPfx hfs hk0 fun t cv ht hlA hlC _ => ?_
  unfold ehT
  refine Inv.costP_seq
    (Inv.costP_of_cost (cost_call (aoU_cost (f := nm "charge_gas") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h)))
    (hoare_of_gk_charge hfs ht) ?_
  refine Inv.costP_seq (R := fun u2 => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u2 ∧
      u2.locals.lookup (nm "addr") = some (.val (.word (e + BitVec.ofNat 64 240)))) ?_ ?_ ?_
  · refine Inv.costP_callD warm_after_charge_cost_G fun u _ ⟨hu, hlu⟩ vs hvs cal => ?_
    exact gk_callPre hfs hu opsBE_wam hvs
      (fun Γ1 p1 hrun hch _ => addr_argsOK2 hfs (hlu ▸ hlA) (hlu ▸ hlC) hvs hrun hch) cal
  · intro u hs ⟨hu, hlu⟩ htr hr
    have h1 := hoare_of_gk_callA hfs wam_mem wam_fp opsBE_wam (fun g h => h) (b := false) hu
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK2 hfs (hlu ▸ hlA) (hlu ▸ hlC) hvs hrun hch)
      u hs rfl htr hr
    exact ⟨h1.1, by rw [h1.2, hlu]; exact hlA⟩
  · refine Band.costP_decCall get_account_cost_G ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost cost_ehTail)
    intro u2 _ ⟨hu2, hlA2⟩ vs hvs cal
    exact gk_callPre hfs hu2 opsBE_ga hvs
      (fun Γ1 p1 hrun hch _ => addr_argsOK1 hfs hlA2 hvs hrun hch) cal

/-! ## 4. `op_extcodesize` (`182.1B`) -/

private abbrev bEsTail : Nat := 1 + 9663676434 + 0 + (1 + 0 + 0 + 0)

private theorem cost_esTail : Cost σ guestCtx esTail bEsTail := by
  unfold esTail bEsTail
  exact cost_seq (cost_call (aoU_cost (f := nm "stack_push_word") (B := 9663676434) (by decide)) (fun _ _ _ _ h => by cases h))
    (cost_seq (cost_call (aoU_cost (f := nm "pc_add") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h))
      (cost_return _))

def bEcsG : Nat := bOpsPfx + ((1 + 0 + 0) + ((1 + bWamG + 0) + (1 + bEcoG + bEsTail)))

theorem extcodesize_g {M : Nat} :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_extcodesize") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) bEcsG := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_extcodesize) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 544) (by decide)) ⟨_, rfl⟩
  rw [esBody_eq] at hcode
  refine condCost_of_gk hcode (by decide) fun Γ0 s0 p0 fs e c rest hfs hk0 => ?_
  unfold esBody bEcsG
  refine costP_opsPfx hfs hk0 fun t cv ht hlA hlC _ => ?_
  unfold esT
  refine Inv.costP_seq
    (Inv.costP_of_cost (cost_call (aoU_cost (f := nm "charge_gas") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h)))
    (hoare_of_gk_charge hfs ht) ?_
  refine Inv.costP_seq (R := fun u2 => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u2 ∧
      u2.locals.lookup (nm "addr") = some (.val (.word (e + BitVec.ofNat 64 240)))) ?_ ?_ ?_
  · refine Inv.costP_callD warm_after_charge_cost_G fun u _ ⟨hu, hlu⟩ vs hvs cal => ?_
    exact gk_callPre hfs hu opsBE_wam hvs
      (fun Γ1 p1 hrun hch _ => addr_argsOK2 hfs (hlu ▸ hlA) (hlu ▸ hlC) hvs hrun hch) cal
  · intro u hs ⟨hu, hlu⟩ htr hr
    have h1 := hoare_of_gk_callA hfs wam_mem wam_fp opsBE_wam (fun g h => h) (b := false) hu
      (fun vs hvs Γ1 p1 hrun hch _ => addr_argsOK2 hfs (hlu ▸ hlA) (hlu ▸ hlC) hvs hrun hch)
      u hs rfl htr hr
    exact ⟨h1.1, by rw [h1.2, hlu]; exact hlA⟩
  · refine Band.costP_decCall ext_code_of_cost_G ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost cost_esTail)
    intro u2 _ ⟨hu2, hlA2⟩ vs hvs cal
    exact gk_callPre hfs hu2 opsBE_eoc hvs
      (fun Γ1 p1 hrun hch _ => addr_argsOK1 hfs hlA2 hvs hrun hch) cal

/-! ## 5. `op_extcodecopy` (`211.1B`) -/

private theorem hoare_of_seq_skip {P : State σ → Prop} {p : ProgHOL 64} {R : State σ → Prop}
    (h : HoareG σ guestCtx P (.seq p .skip) (fun ro t => ro = none → R t)) :
    Hoare σ guestCtx P p (fun ro t => ro = none → R t) := by
  intro s hs hP htr hr
  have h1 := hoare_of_hoareG h s hs hP (by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases hp : evaluateHOLFiniteState s p with
    | mk r1 t1 =>
      rw [hp] at hr; dsimp only at hr; subst hr
      rw [evaluateHOLFiniteState_skip]; trivial)
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
  cases hp : evaluateHOLFiniteState s p with
  | mk r1 t1 =>
    rw [hp] at hr h1; dsimp only at hr h1; subst hr
    rw [evaluateHOLFiniteState_skip] at h1
    exact h1 rfl

private abbrev bEceTail : Nat :=
  max (1 + 0 + (1 + 0 + (1 + 19327352860 + 0))) 0 + (1 + 0 + 0 + 0)

private theorem cost_eceTail : Cost σ guestCtx (.seq (.ite (.cmp .notEqual (lv (nm "n")) (cw 0)) eceThen .skip) cfbTail) bEceTail := by
  unfold eceThen cfbTail bEceTail
  exact cost_seq
    (cost_ite
      (cost_decCall (aoU_cost (f := nm "sat_word") (B := 0) (by decide))
        (cost_decCall (aoU_cost (f := nm "sat_word") (B := 0) (by decide))
          (cost_call (aoU_cost (f := nm "buffer_read") (B := 19327352860) (by decide)) (fun _ _ _ _ h => by cases h))))
      cost_skip)
    (cost_seq (cost_call (aoU_cost (f := nm "pc_add") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h))
      (cost_return _))

def bEceG : Nat :=
  1 + 0 + (1 + 9 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 2 + (1 + 20 +
    (1 + 44023414834 + (1 + 0 + ((1 + 0 + 0) + ((1 + bWamG + 0) +
      ((1 + 19327352863 + 0) + (1 + bEcoG + bEceTail)))))))))))))

theorem extcodecopy_g {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_extcodecopy") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) bEceG := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_extcodecopy) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 545) (by decide)) ⟨_, rfl⟩
  rw [eceBody_eq] at hcode
  refine condCost_of_gkM hcode (by decide) fun Γ0 s0 p0 fs e c rest hfs hΦM hk0 => ?_
  have hP64 : Phi s0 < 2 ^ 64 := by omega
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γ0)
    (s0 := s0) (p0 := p0) (fs := fs)
  have hC := callSem_opsE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  obtain ⟨Rpop, hSpop, hKpop⟩ := hC false false (nm "stack_pop") [] opsPfx_pop
  obtain ⟨Rtam, hStam, hKtam⟩ := hC false false (nm "to_address_masked") [lv (nm "av")] opsPfx_tam
  have stepPop : ∀ {rn : MlS} {sh : ShapeHOL} {k : ProgHOL 64} {Bk : Nat} {u : State σ},
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u →
      (∀ (v : ValueHOL 64) (st : State σ), shapeEqHOL (shapeOfHOLExact v) sh = true →
        GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0
          (setVarHOLFinite rn v { st with locals := u.locals }) →
        Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u.locals }) k Bk) →
      Inv.CostP σ guestCtx (fun t => t = u) (.decCall rn sh (nm "stack_pop") [] k) (1 + 0 + Bk) := by
    intro rn sh k Bk u hu hk
    refine Band.costP_decCall (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost (aoU_cost (f := nm "stack_pop") (B := 0) (by decide)))
      (fun _ _ _ _ _ _ => trivial) hSpop ?_
    intro s1 _ hs1 vs1 hvs1 cal1 v st hR _ hsh
    subst s1
    have h1 := hKpop u hu vs1 hvs1 cal1 (.returned v) st hR (by simp [Good]) (not_abortive_ret v)
    exact hk v st hsh (kok_loc hK (hK.congr _ _ _ h1 rfl rfl rfl rfl) _)
  have stepPure : ∀ {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
      {Bf Bk : Nat} {R : List (ValueHOL 64) → State σ → ValueHOL 64 → Prop} {u : State σ},
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u →
      CalleeCost σ guestCtx f Bf →
      Struct.PureR σ guestCtx f R →
      (∀ vs cal v (st : State σ), evs u args = some vs →
        st.memory = u.memory → st.globals = u.globals → st.memaddrs = u.memaddrs → st.be = u.be →
        R vs (callEntryStateHOLFinite u cal) v → shapeEqHOL (shapeOfHOLExact v) sh = true →
        GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0
          (setVarHOLFinite rn v { st with locals := u.locals }) →
        Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := u.locals }) k Bk) →
      Inv.CostP σ guestCtx (fun t => t = u) (.decCall rn sh f args k) (1 + Bf + Bk) := by
    intro rn f sh args k Bf Bk R u hu hcf hPure hk
    refine Band.costP_decCall (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost hcf) (fun _ _ _ _ _ _ => trivial)
      (FunSpec.and hPure (Frames.funSpec_dom _)) ?_
    intro s1 _ hs1 vs1 hvs1 cal1 v st ⟨hR, hma, hbe⟩ _ hsh
    subst s1
    obtain ⟨hm, hgl, v', hv', hRv⟩ := hR (by simp [Good])
    cases hv'
    exact hk vs1 cal1 v st hvs1 hm hgl hma hbe hRv hsh
      (kok_loc hK (hK.congr _ _ _ hu hm hgl hma hbe) _)
  unfold eceBody bEceG
  -- 1. av = stack_pop()
  refine stepPop hk0 fun v1 st1 _ hS1 => ?_
  set t1 := setVarHOLFinite (nm "av") v1 { st1 with locals := s0.locals }
  -- 2. addr = to_address_masked(av)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (aoU_cost (f := nm "to_address_masked") (B := 9) (by decide)))
    (fun _ _ _ _ _ _ => trivial) (FunSpec.and hStam tam_spec) ?_
  rintro _ _ rfl vs2 hvs2 cal2 v2 st2 ⟨hR2, hTam⟩ _ _
  obtain ⟨G, hG, rfl⟩ := hTam (by simp [Good]) v2 rfl
  have hGe : gword t1 nmEv = some e := gk_gword hfs hS1
  have hGG : G = e := Option.some.inj (hG.symm.trans hGe)
  subst hGG
  have hS2 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0
      (setVarHOLFinite (nm "addr") (.val (.word (G + BitVec.ofNat 64 240))) { st2 with locals := t1.locals }) :=
    kok_loc hK (hK.congr _ _ _ (hKtam t1 hS1 vs2 hvs2 cal2 (.returned _) st2 hR2 (by simp [Good]) (not_abortive_ret _)) rfl rfl rfl rfl) _
  set t2 := setVarHOLFinite (nm "addr") (.val (.word (G + BitVec.ofNat 64 240))) { st2 with locals := t1.locals }
  -- 3..5. mstart, cstart, size
  refine stepPop hS2 fun v3 st3 hsh3 hS3 => ?_
  obtain ⟨ws3, hws3, rfl⟩ := eq_wv_of_shapeEq' hsh3
  obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hws3
  refine stepPop hS3 fun v4 st4 _ hS4 => ?_
  refine stepPop hS4 fun v5 st5 hsh5 hS5 => ?_
  obtain ⟨ws5, hws5, rfl⟩ := eq_wv_of_shapeEq' hsh5
  obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hws5
  set t5 := setVarHOLFinite (nm "size") (wv [b0, b1, b2, b3])
    { st5 with locals := (setVarHOLFinite (nm "cstart") v4
      { st4 with locals := (setVarHOLFinite (nm "mstart") (wv [a0, a1, a2, a3])
        { st3 with locals := t2.locals }).locals }).locals }
  -- 6. n = sat_word(size)
  refine stepPure hS5 (aoU_cost (f := nm "sat_word") (B := 0) (by decide)) (Struct.pure_sat_word guestCtx_code)
    fun vs6 cal6 v6 st6 hvs6 hm6 hg6 hma6 hbe6 hRv6 _ hS6 => ?_
  have hsize6 : ev t5 (lv (nm "size")) = some (wv [b0, b1, b2, b3]) := by
    rw [ev_lv]; exact lk_set_self _ _ _
  rw [evs_cons hsize6 evs_nil] at hvs6; cases hvs6
  have hnv6 := hRv6 b0 b1 b2 b3 rfl; subst hnv6
  set t6 := setVarHOLFinite (nm "n") (.val (.word (Struct.satWordF b0 b1 b2 b3))) { st6 with locals := t5.locals }
  -- 7. w = words_of(n)
  refine stepPure hS6 (aoU_cost (f := nm "words_of") (B := 2) (by decide)) (Struct.pure_words_of guestCtx_code)
    fun vs7 cal7 v7 st7 hvs7 hm7 hg7 hma7 hbe7 hRv7 _ hS7 => ?_
  have hn7 : ev t6 (lv (nm "n")) = some (.val (.word (Struct.satWordF b0 b1 b2 b3))) := by
    rw [ev_lv]; exact lk_set_self _ _ _
  rw [evs_cons hn7 evs_nil] at hvs7; cases hvs7
  have hwv7 := hRv7 _ rfl; subst hwv7
  set t7 := setVarHOLFinite (nm "w") (.val (.word (Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3)))) { st7 with locals := t6.locals }
  -- 8. x = extend_memory_cost1(mstart, size)
  refine stepPure hS7 (aoU_cost (f := nm "extend_memory_cost1") (B := 20) (by decide)) (Struct.pure_extend_memory_cost1 guestCtx_code)
    fun vs8 cal8 v8 st8 hvs8 hm8 hg8 hma8 hbe8 hRv8 _ hS8 => ?_
  have hms8 : ev t7 (lv (nm "mstart")) = some (wv [a0, a1, a2, a3]) := by
    rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hsz8 : ev t7 (lv (nm "size")) = some (wv [b0, b1, b2, b3]) := by
    rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  rw [evs_cons hms8 (evs_cons hsz8 evs_nil)] at hvs8; cases hvs8
  have hE8 : (callEntryStateHOLFinite t7 cal8).globals.lookup Struct.gEv = some (.val (.word G)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs (hK.congr _ _ _ hS7 rfl rfl rfl rfl))
  have hvv8 := hRv8 a0 a1 a2 a3 b0 b1 b2 b3 G rfl hE8
  obtain ⟨X1, X2, hCX⟩ : ∃ X1 X2, Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3
      (rd (callEntryStateHOLFinite t7 cal8).memory (G + BitVec.ofNat 64 32)) = (X1, X2) := ⟨_, _, rfl⟩
  rw [hCX] at hvv8; simp only at hvv8; subst hvv8
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs hS8
  -- 9. acc = access_gas_cost(addr) (using `tabJL_guestR` for slot-4 preservation!)
  have hAgcSpec := tabJL_guestR (σ := σ) (nm "access_gas_cost") ⟨[.any], [], [], false⟩ [] ece_agc_mem
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (aoU_cost (f := nm "access_gas_cost") (B := 44023414834) (by decide)))
    (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (FunSpec.and (sumSpecA_relX hAgcSpec) ece_agc_fp) agc_spec) ?_
  rintro _ _ rfl vs9 hvs9 cal9 v9 st9 ⟨⟨hR9, hfp9⟩, hAgc⟩ _ _
  have hv9 := hAgc (by simp [Good]) v9 rfl
  obtain ⟨cv, rfl, hcv⟩ : ∃ cv : BitVec 64, v9 = .val (.word cv) ∧
      (cv = BitVec.ofNat 64 100 ∨ cv = BitVec.ofNat 64 3000) := by
    rcases hv9 with rfl | rfl <;> exact ⟨_, rfl, by simp⟩
  obtain ⟨hS9_base, hsl9⟩ := gk_plainAK hF hfs (fun g h => h) ece_opsE_agc hS8 hvs9
    (fun Γ1 p1 _ _ _ => argsOK_any (by simp) (by simp [Struct.evs_len1 hvs9]))
    hR9 (hfp9 (by simp [Good]) (not_abortive_ret _)) (by simp [Good]) (not_abortive_ret _)
  have hmem9 : fld st9.memory G 32 = fld st8.memory G 32 := hsl9 4 ece_4_prot ece_4_agc
  set t9 := setVarHOLFinite (nm "acc") (.val (.word cv)) { st9 with locals := (setVarHOLFinite (nm "x") (wv [X1, X2]) { st8 with locals := t7.locals }).locals }
  have hS9 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 t9 :=
    kok_loc hK (hK.congr _ _ _ hS9_base rfl rfl rfl rfl) _
  -- 10. cost = add_sat(...)
  refine stepPure hS9 (aoU_cost (f := nm "add_sat") (B := 0) (by decide)) (Struct.pure_add_sat guestCtx_code)
    fun vs10 cal10 v10 st10 hvs10 hm10 hg10 hma10 hbe10 hRv10 _ hS10 => ?_
  set u10 := setVarHOLFinite (nm "cost") v10 { st10 with locals := t9.locals }
  have hlA10 : u10.locals.lookup (nm "addr") = some (.val (.word (G + BitVec.ofNat 64 240))) := by
    show u10.locals.lookup (nm "addr") = _
    dsimp only [u10, t9, t7, t6, t5, t2]
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
      lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
      lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]
    exact lk_set_self _ _ _
  have hlAcc10 : u10.locals.lookup (nm "acc") = some (.val (.word cv)) := by
    dsimp only [u10, t9]
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hlX10 : u10.locals.lookup (nm "x") = some (wv [X1, X2]) := by
    dsimp only [u10, t9]
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hcost10 : ev t9 eceCostE =
      some (.val (.word (cv + (BitVec.ofNat 64 100 + BitVec.ofNat 64 3 * Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3))))) := by
    unfold eceCostE
    have h1 : ev t9 (lv (nm "acc")) = some (.val (.word cv)) := by
      rw [ev_lv]; exact lk_set_self _ _ _
    have h2 : ev t9 (lv (nm "w")) = some (.val (.word (Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3)))) := by
      dsimp only [t9, t7]
      rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have h3 := ev_mul2 (ev_cw t9 3) h2
    unfold ev at h1 h3 ⊢
    simp only [evalHOLExact, evalListHOLExact, cw] at h1 h3 ⊢
    rw [h1, h3]
    simp [wordOpHOL, wordOp, valueIsWord, valueWord]
  have hx0_10 : ev t9 (Struct.rf 0 "x") = some (.val (.word X1)) :=
    Struct.ev_wv_word (ws := [X1, X2]) (by show t9.locals.lookup (nm "x") = some (wv [X1, X2]); dsimp only [t9]; rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _) (i := 0) (by simp)
  rw [evs_cons hcost10 (evs_cons hx0_10 evs_nil)] at hvs10; cases hvs10
  have hcv10 := hRv10 _ _ rfl; subst hcv10
  have hmem32 : rd (callEntryStateHOLFinite t7 cal8).memory (G + BitVec.ofNat 64 32) = fld st10.memory G 32 := by
    rw [hm10, show t9.memory = st9.memory from rfl, hmem9]
    show rd st7.memory (G + BitVec.ofNat 64 32) = fld st8.memory G 32
    rw [hm8]; rfl
  have hemok : (Struct.addSatF (cv + (BitVec.ofNat 64 100 + BitVec.ofNat 64 3 * Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3))) X1).toNat + 1 < 2 ^ 64 →
      X2.toNat % 32 = 0 ∧ (fld st10.memory G 32).toNat + X2.toNat < 2 ^ 37 := by
    intro ha1
    have hne : X1 ≠ Struct.wMax := by
      intro h
      rw [h, Struct.addSatF_max, Struct.wMax_toNat] at ha1; omega
    have hem : (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 (rd (callEntryStateHOLFinite t7 cal8).memory (G + BitVec.ofNat 64 32))).1 ≠ Struct.wMax := by
      rw [hCX]; exact hne
    have hc32' : (fld st10.memory G 32).toNat % 32 = 0 := by
      rw [hm10, show t9.memory = st9.memory from rfl, hmem9]; exact hc32
    have hcb' : (fld st10.memory G 32).toNat < 2 ^ 37 := by
      rw [hm10, show t9.memory = st9.memory from rfl, hmem9]; exact hcb
    obtain ⟨h32, hlt, -⟩ := Struct.emc1_ok (cur := rd (callEntryStateHOLFinite t7 cal8).memory (G + BitVec.ofNat 64 32))
      (by rw [hmem32]; exact hc32') (by rw [hmem32]; exact hcb') hem
    rw [hCX] at h32 hlt; simp only at h32 hlt; rw [hmem32] at hlt
    exact ⟨h32, hlt⟩
  -- 11. charge_gas(cost)
  let aCost := Struct.addSatF (cv + (BitVec.ofNat 64 100 + BitVec.ofNat 64 3 * Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3))) X1
  have hChSpec := FunSpec.and (FunSpec.and (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec
    (charge_evSpec (σ := σ) guestCtx_code hF))) charge_fp) (charge_sumSpec guestCtx_code hF))
    (FunSpec.and (charge_spec (σ := σ) guestCtx_code) (Frames.funSpec_dom (σ := σ) (X := guestCtx) _))
  refine Inv.costP_seq
    (R := fun u1 => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u1 ∧
      u1.locals = u10.locals ∧ aCost.toNat + 1 < 2 ^ 64 ∧
      (fld u1.memory G 32).toNat = (fld st10.memory G 32).toNat)
    (Inv.costP_of_cost (cost_call (aoU_cost (f := nm "charge_gas") (B := 0) (by decide)) (fun _ _ _ _ h => by cases h)))
    (hoare_callD hChSpec fun u _ hu vs hvs cal v st ⟨⟨⟨hR, hfk⟩, hΦR⟩, hC, _⟩ _ _ => by
      subst hu
      have hx : ev u10 (lv (nm "cost")) = some (.val (.word aCost)) := by rw [ev_lv]; exact lk_set_self _ _ _
      rw [evs_cons hx evs_nil] at hvs; cases hvs
      have hg : Good (some (.returned v)) := by simp [Good]
      obtain ⟨hb, hΦ1, hact1, hret⟩ := gk_charge hF hfs hS10 (evs_cons hx evs_nil) hR
        (hfk hg (not_abortive_ret v)) hΦR hg (not_abortive_ret v)
      obtain ⟨-, hΦ0, hact0⟩ := id hS10
      obtain ⟨a', ha', hΦa⟩ := hret v rfl
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at ha'; subst ha'
      have hpos : 1 ≤ Phi st := by
        obtain ⟨Γ2, p2, -, hch2, -⟩ := hb.2
        rw [phi_eq hch2.chain, hfs, wsum_cons]; have := wt_pos st.memory (G, c); omega
      obtain ⟨e', a'', hva, he', -, hcase⟩ := hC hg
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hva; subst hva
      rcases hcase with ⟨hr, -, -⟩ | ⟨-, -, hm⟩
      · cases hr
      have he'' : e' = G := Option.some.inj (he'.symm.trans (gk_gword hfs (hK.congr _ _ _ hS10 rfl rfl rfl rfl)))
      rw [he''] at hm
      have hactF : act st = act s0 ∨ Phi st + 1 ≤ Phi s0 := by
        rw [hact1]
        rcases hact0 with h | h
        · exact Or.inl h
        · exact Or.inr (by omega)
      refine ⟨hK.congr _ _ _ ⟨hb, by omega, hactF⟩ rfl rfl rfl rfl, rfl, by omega, ?_⟩
      show (fld st.memory G 32).toNat = (fld st10.memory G 32).toNat
      rw [hm, fld_charge32]; rfl) ?_
  -- 12. warm_after_charge(addr, acc)
  have argsWam : ∀ {u : State σ},
      u.locals.lookup (nm "addr") = some (.val (.word (G + BitVec.ofNat 64 240))) →
      u.locals.lookup (nm "acc") = some (.val (.word cv)) →
      ∀ vs, evs u [lv (nm "addr"), lv (nm "acc")] = some vs → ∀ Γ1 p1,
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u p0 p1 →
      ChainL guestC tEV tCK Γ1 u fs → ChainE GP GR Γ1 u fs → ArgsOK guestC Γ1 p1 wamSg.params vs := by
    intro u hA hAc vs hvs Γ1 p1 hrun hch _
    rw [evs_cons (by rw [ev_lv]; exact hA) (evs_cons (by rw [ev_lv]; exact hAc) evs_nil)] at hvs
    cases hvs
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | _ | i
    · simp only [wamSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv; subst hpt hv
      exact ⟨_, rfl, addr_bufOK hfs hrun hch⟩
    · simp only [wamSg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt hv; subst hpt hv
      trivial
    · simp [wamSg] at hpt
  have hWamSpec := FunSpec.and (sumSpecA_relX (tabJL_guestR (σ := σ) (nm "warm_after_charge") wamSg gaCaps wam_mem)) wam_fp
  refine Inv.costP_seq (R := fun u2 => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u2 ∧
      u2.locals = u10.locals ∧ aCost.toNat + 1 < 2 ^ 64 ∧
      (fld u2.memory G 32).toNat = (fld st10.memory G 32).toNat) ?_ ?_ ?_
  · refine Inv.costP_callD warm_after_charge_cost_G fun u _ ⟨hu, hlu, _, _⟩ vs hvs cal => ?_
    exact gk_callPre hfs hu opsBE_wam hvs (argsWam (hlu ▸ hlA10) (hlu ▸ hlAcc10) vs hvs) cal
  · refine hoare_callD hWamSpec fun u _ ⟨hu, hlu, ha1, hm1⟩ vs hvs cal v st ⟨hR, hfp⟩ _ _ => ?_
    obtain ⟨hKt', hsl'⟩ := gk_plainAK hF hfs (fun g h => h) opsBE_wam hu hvs
      (argsWam (hlu ▸ hlA10) (hlu ▸ hlAcc10) vs hvs) hR
      (hfp (by simp [Good]) (not_abortive_ret v)) (by simp [Good]) (not_abortive_ret v)
    have hmw := hsl' 4 ece_4_prot ece_4_ga
    exact ⟨hK.congr _ _ _ hKt' rfl rfl rfl rfl, hlu, ha1, by show (fld st.memory G 32).toNat = _; rw [hmw, hm1]⟩
  -- 13. extend_memory(x.1)
  refine Inv.costP_seq (R := fun u3 => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u3 ∧
      u3.locals = u10.locals)
    (Inv.costP_of_cost (cost_call (aoU_cost (f := nm "extend_memory") (B := 19327352863) (by decide)) (fun _ _ _ _ h => by cases h)))
    (hoare_callD (funSpec_em (σ := σ)) fun u2 _ ⟨hu2, hlu2, ha1, hm2⟩ vs hvs cal v st hR _ _ => by
      obtain ⟨h32, hlt⟩ := hemok ha1
      have hx1 : ev u2 (Struct.rf 1 "x") = some (.val (.word X2)) :=
        Struct.ev_wv_word (ws := [X1, X2]) (hlu2 ▸ hlX10) (i := 1) (by simp)
      rw [evs_cons hx1 evs_nil] at hvs; cases hvs
      obtain ⟨-, hKt'', -, -⟩ := gk_em hfs hu2 h32 (by rw [hm2]; omega) hR (by simp [Good]) (not_abortive_ret v)
      exact ⟨hK.congr _ _ _ hKt'' rfl rfl rfl rfl, hlu2⟩) ?_
  -- 14. code = ext_code_of(addr); ...
  refine Band.costP_decCall ext_code_of_cost_G ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost cost_eceTail)
  intro u3 _ ⟨hu3, hlu3⟩ vs hvs cal
  exact gk_callPre hfs hu3 opsBE_eoc hvs
    (fun Γ1 p1 hrun hch _ => addr_argsOK1 hfs (hlu3 ▸ hlA10) hvs hrun hch) cal

end InitECandidate.Solver.M6.AcctOpsG
