import InitECandidate.Solver.Stage4.StorageCheckers
import InitECandidate.Solver.Band3.WsShortFastG
import InitECandidate.Solver.Band3.OpSstoreFast
import InitECandidate.Solver.Band6.WgsAmort
import InitECandidate.Solver.MemSafe.Stor3.Final
import InitECandidate.Solver.MemSafe.Dn.Final
import InitECandidate.Solver.MemSafe.Frames.DearG
import InitECandidate.Solver.M6.WdPhiHp
import InitECandidate.Solver.M6.WarmDelegG
import InitECandidate.Solver.MemSafe.Stor3.Store12

/-!
# Pure-heap amortized `ws_storage_trie` → `op_sload` & `op_sstore` (`Stage4/WstAmort.lean`)

Amortizes `decode_witness_to_mpt` (`19.90Q`) directly against `Tight2.hpPotPure`
(with `hpU_pure = Band5.isB / 32 + 1`, ZERO increase to `hpPotMaxPure = 0.161e24`!):

1. `decRoot_amhp` (`_decode_witness_node_body`): `decBnFast = 6.56B`, `Ba = decBGFast = 19.90Q`.
2. `dwnm_amhp` → `dwn_amhp` → `dwtm_amhp` (`60.2B`) → `wst_amhp` (`285B`).
3. `wgsSuf_amhp` (`1.00T`) → `wgs_amhp` (`1.49T`) → `gso_amhp`/`gso_amhpE` (`1.80T`) →
   `gs_amhp`/`gs_amhpE` (`2.30T`).
4. `osl_amhpE` (`~2.6T`) and `oss_amhpE` (`~10.1T`): BOTH strictly below `DearG.bCreateG = 60.39T`,
   dropping `R_step` in `run_frames` by **6.79×** (`409.8T → 60.39T`)!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Stage4
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Tight2 (hpU_pure hpPotPure hpPotPure_anti AmortHp AmortCalleeHp)
open InitECandidate.Solver.HpAm (hpOf hpOf_of)
open InitECandidate.Solver.Wit.WstAmort (IsNorm)
open InitECandidate.Solver.Band3
open InitECandidate.Solver.Spec.Mpt.Dec hiding State
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.Spec.Mpt (goCond)

variable {σ : Type}

/-! ## 1. Pure-heap amortized `_decode_witness_node_body` (`decRoot_amhp`) -/

private theorem eval_eq_ev {s : State σ} {e : ExpHOL 64} {v : Option (ValueHOL 64)}
    (h : ev s e = v) :
    @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) e = v := h

private theorem evalF_eq_ev {s : State σ} {e : ExpHOL 64} {v : Option (ValueHOL 64)}
    (h : ev s e = v) :
    @evalHOLFinite 64 σ _ s (fun a => Classical.propDecidable (s.memaddrs a)) e = v := h

private theorem evalList_eq_evs {s : State σ} {es : List (ExpHOL 64)} {vs : Option (List (ValueHOL 64))}
    (h : evs s es = vs) :
    @evalListHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) es = vs := h

private theorem evalListF_eq_evs {s : State σ} {es : List (ExpHOL 64)} {vs : Option (List (ValueHOL 64))}
    (h : evs s es = vs) :
    @evalListHOLFinite 64 σ _ s (fun a => Classical.propDecidable (s.memaddrs a)) es = vs := h

private theorem wdM1_noCont : NoCont σ wdM1 := by
  unfold wdM1 wdM1K
  exact noCont_decCall (noCont_ite
    (noCont_seq (noCont_assign _ _ _) (noCont_assign _ _ _))
    (noCont_seq (noCont_store _ _)
      (noCont_seq (noCont_assign _ _ _)
        (noCont_seq (noCont_ite (noCont_assign _ _ _) (noCont_assign _ _ _))
          (noCont_assign _ _ _)))))

/-- Normal amortized cost of `_decode_witness_node_body`: `1 + wdC1 + 1 = 6,558,843,045`! -/
def decBnFast : Nat := 1 + Wit.DecFast.wdC1 + 1

private theorem wdRecW_le_32_hpU :
    Wit.MuFast.wdRecW Wit.DecFast.wdC1 Wit.DecFast.wdC2 Wit.DecFast.wdC0 ≤ 32 * hpU_pure := by
  unfold hpU_pure
  decide +kernel

private theorem decBa_le_decBGFast :
    decBnFast + max Wit.DecFast.wdC1 (max Wit.DecFast.wdC2 Wit.DecFast.wdC0) + 1 ≤ Wit.DecFast.decBGFast := by
  decide +kernel

/-- **Core pure-heap amortization theorem for `_decode_witness_node_body`**. -/
theorem decRoot_amhp :
    AmortCalleeHp σ guestCtx (nm "_decode_witness_node_body") (DecPre NdbW) decBnFast Wit.DecFast.decBGFast := by
  have hdsF : ∀ H, FreshFoot σ guestCtx (nm "_decode_step") (DecPreS H) (DecQ H) := fun H =>
    freshFoot_decode_step guestCtx_code
      (freshFoot_rlp_decode_fully guestCtx_code)
      (freshFoot_rlp_list_to_slices guestCtx_code)
      (freshFoot_rlp_item guestCtx_code)
      (freshFoot_compact_to_nibbles guestCtx_code)
      (freshFoot_node_new_branch guestCtx_code MemSafe.Helpers.alignedDom_guestCtx) H
  have hriF : FreshFoot σ guestCtx (nm "rlp_item") (fun _ _ => True) (fun _ _ _ _ _ => True) :=
    freshFoot_weaken (freshFoot_rlp_item guestCtx_code) (fun _ _ _ _ _ _ => trivial)
  have hrsF : ∀ H, FreshFoot σ guestCtx (nm "_resolve_step") (ResPre NdbW H) (ResQ H) := fun H =>
    freshFoot_resolve_step guestCtx_code wFrame_ndbW hriF
      (freshFoot_nodedb_lookup guestCtx_code H)
  intro vs body callee rs hl
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, Cc, rfl, -, -, -, hA, hB, hCc⟩ :=
    Spec.lookupCode_three code_decode_witness_node_body (by decide) (by decide) (by decide) hl'
  unfold wdBody
  refine Tight2.amhp_dec fun s _ ⟨hloc, hpre, _⟩ v0 hv0 _ => ?_
  obtain ⟨db, q, n, hvs, ⟨p, hp, hord⟩, H, p', hp', hqb, hqn, hHp, hWm⟩ := hpre
  have hHb : heapBase ≤ H := by omega
  rw [hp] at hp'; cases hp'
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  rw [ev_cw] at hv0; cases hv0
  refine Tight2.amhp_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1; rw [ev_cw] at hv1; cases hv1
  refine Tight2.amhp_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc, hB] at hv2; cases hv2
  refine Tight2.amhp_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst hs3
  rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc, hCc] at hv3; cases hv3
  refine Tight2.amhp_dec fun s4 _ hs4 v4 hv4 _ => ?_
  subst hs4; rw [ev_cw] at hv4; cases hv4
  refine Tight2.amhp_dec fun s5 _ hs5 v5 hv5 _ => ?_
  subst hs5; rw [ev_cw] at hv5; cases hv5
  refine Tight2.amhp_dec fun s6 _ hs6 v6 hv6 _ => ?_
  subst hs6; rw [ev_cw] at hv6; cases hv6
  refine (Tight2.amhp_seq (B1n := decBnFast) (B1a := Wit.DecFast.decBGFast) (B2n := 0) (B2a := 0) (R := fun _ => True)
    ?_ (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono (by omega) (by unfold decBnFast Wit.DecFast.decBGFast; omega)
  intro t0 ht0 ht0eq hg0
  subst ht0eq
  set t := setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1)))
    (setVarHOLFinite (nm "slot") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 1)))
        (setVarHOLFinite (nm "cur_n") (.val (.word n))
          (setVarHOLFinite (nm "cur_p") (.val (.word q))
            (setVarHOLFinite (nm "result") (.val (.word (BitVec.ofNat 64 0)))
              (setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s)))))) with ht_def
  have hsp0 := hord.2.2.2.2.1
  have hloc0 : WLoc db 0 0 1 q n 1 t.locals := by
    refine ⟨?_, ?_, ?_, ?_, fun h => absurd h (by decide), fun _ => ⟨?_, ?_⟩, ?_⟩
    all_goals simp (disch := decide) only [ht_def, lk_set_ne, lk_set_self]
    all_goals first | rfl | (rw [hloc]; exact hA)
  have hp0' : ptrsOf t = some p := (Band.ptrsOf_glob rfl).trans hp
  have hWI0 : WI NdbW db H p.sp t :=
    ⟨p, 0, 0, 1, q, n, 1, H, hp0', hloc0, hsp0, hHb, hWm, hord, le_rfl,
      le_rfl, hHp, wChain_zero _ _ _ _ _, fun h => absurd rfl h, fun _ => ⟨hqb, hqn⟩,
      fun h => absurd h (by decide)⟩
  have hloop := M6.WdPhiHp.wd_loop_amhp_weighted wFrame_ndbW (hdsF H) (hrsF H) hriF
    (C1 := Wit.DecFast.wdC1) (C2 := Wit.DecFast.wdC2) (C0 := Wit.DecFast.wdC0)
    wdRecW_le_32_hpU
    Wit.DecFast.wdM1_costP_fast Wit.DecFast.wdM2_costP_fast Wit.DecFast.wdM0_costP_fast t ht0 hWI0 hg0
  have hphi0 : M6.WdPhiHp.wdPhiHp Wit.DecFast.wdC1 Wit.DecFast.wdC2 Wit.DecFast.wdC0 p.sp t =
      hpPotPure t + decBnFast := by
    rw [M6.WdPhiHp.wdPhiHp_of hp0' hloc0 (by decide), Wit.MuFast.wdModeW_1']
    have hw0 : wPot t.memory p.sp p.sp 0 = 0 := by unfold wPot; simp
    unfold hpPotPure decBnFast
    rw [hpOf_of hp0', hw0, Nat.zero_mul, Nat.zero_add]
    omega
  rw [hphi0] at hloop
  refine ⟨fun hN => ?_, fun hA => ?_⟩
  · have h1 := hloop.1 hN
    rwa [← Nat.add_assoc] at h1
  · have h2 := hloop.2 hA
    have hassoc : (evaluateHOLFiniteState t (.while goCond wdLoopBody)).2.clock + (hpPotPure t + decBnFast) +
        max Wit.DecFast.wdC1 (max Wit.DecFast.wdC2 Wit.DecFast.wdC0) + 1 =
        (evaluateHOLFiniteState t (.while goCond wdLoopBody)).2.clock + hpPotPure t +
        (decBnFast + max Wit.DecFast.wdC1 (max Wit.DecFast.wdC2 Wit.DecFast.wdC0) + 1) := by
      simp only [Nat.add_assoc]
    rw [hassoc] at h2
    exact Nat.le_trans h2 (Nat.add_le_add_left decBa_le_decBGFast _)

/-! ## 2. Helpers + `dwnm_amhp` → `dwn_amhp` → `dwtm_amhp` → `wst_amhp` -/

private theorem amhp_of_hpMono {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B) (hp : hpMonoB hpMonoNames p = true)
    (hHp : ∀ s, InCtx s guestCtx → P s → HpState s) :
    AmortHp σ guestCtx P p B B :=
  Tight2.amhp_of_cost hc fun s hs hP hg _ => (hpMono_prog hp s hs (hHp s hs hP) hg).2

private theorem amhpE_of_hpMono {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B) (hp : hpMonoB hpMonoNames p = true)
    (hHp : ∀ s, InCtx s guestCtx → P s → HpState s) :
    AmortHpE σ guestCtx P p B B :=
  amhpE_of_cost hc fun s hs hP hg _ => (hpMono_prog hp s hs (hHp s hs hP) hg).2

private theorem amhp_callee_of_hpMono {f : MlS} {Pre : List (ValueHOL 64) → State σ → Prop} {B : Nat}
    (hf : hpMonoNames.contains f = true) (hc : Inv.CalleeCostP σ guestCtx f Pre B) :
    AmortCalleeHp σ guestCtx f (fun vs s => Pre vs s ∧ HpState s) B B :=
  Tight2.amhpCallee_of_cost hc (fun _ _ h => h.1)
    (FunSpec.mono (funSpec_hpMono hf) fun _ _ _ _ h hP v hv => by
      subst hv; exact (h (by simp [Good]) hP.2).2)

private theorem amhp_callA_exc {P : State σ → Prop} {x f hid hv : MlS}
    {args : List (ExpHOL 64)} {hprog : ProgHOL 64}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa Bh : Nat}
    (hf : AmortCalleeHp σ guestCtx f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hcH : Cost σ guestCtx hprog Bh)
    (hnnH : ∀ s : State σ, Good (evaluateHOLFiniteState s hprog).1 → ¬ IsNorm (evaluateHOLFiniteState s hprog).1) :
    AmortHp σ guestCtx P (.call (some (some (.local, x), some (hid, hv, hprog))) f args)
      (1 + Bfn) (1 + Bfa + Bh) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)]; dsimp only
  split; · intro hg; exact absurd rfl hg.2
  rename_i vs hvs
  split; · intro hg; exact absurd rfl hg.2
  rename_i body callee rs hlk
  have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
    rw [← hs.1]; exact hlk
  split; · intro hg; exact absurd rfl hg.1
  rename_i hclk0
  have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
    simp only [callEntryStateHOLFinite]; omega
  cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
  | mk r1 st =>
    try dsimp only
    cases r1 with
    | none => intro hg; exact absurd rfl hg.2
    | some rv =>
      cases rv with
      | returned v =>
        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
        split; swap; · intro hg; exact absurd rfl hg.2
        intro _
        have hf1 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1
          (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
        rw [hcall] at hf1; dsimp only at hf1
        refine ⟨fun _ => ?_, fun hA => absurd (Or.inl rfl) hA⟩
        have hpot1 : hpPotPure (setKvarHOLFinite .local x v { st with locals := s.locals }) = hpPotPure st := rfl
        have hpot0 : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        have hclk1 : (setKvarHOLFinite .local x v { st with locals := s.locals }).clock = st.clock := rfl
        dsimp only; rw [hpot1, hclk1]; rw [hpot0] at hf1; omega
      | exception eid ev =>
        dsimp only
        have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).2
          (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
        rw [hcall] at hf2; dsimp only at hf2
        have hpot0 : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        rw [hpot0] at hf2
        split
        · split
          · split
            · intro hgh
              have hst_ctx : InCtx st guestCtx := by
                have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rw [hcall] at this; exact this
              have hhc := hcH (setVarHOLFinite hv ev { st with locals := s.locals }) hst_ctx hgh
              have hnn := hnnH (setVarHOLFinite hv ev { st with locals := s.locals }) hgh
              refine ⟨fun hN => absurd hN hnn, fun _ => ?_⟩
              have hclk1 : (setVarHOLFinite hv ev { st with locals := s.locals }).clock = st.clock := rfl
              rw [hclk1] at hhc; omega
            · intro hg; exact absurd rfl hg.2
          · intro hg; exact absurd rfl hg.2
        · intro _
          have hce : (st.emptyLocalsHOLFinite).clock = st.clock := rfl
          refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
          rcases hN with h | ⟨_, h⟩ <;> cases h
      | finalFfi _ =>
        intro hg
        have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
          (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
        rw [hcall] at hf2; dsimp only at hf2
        have hpot0 : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        rw [hpot0] at hf2
        have hce : (st.emptyLocalsHOLFinite).clock = st.clock := rfl
        refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
        rcases hN with h | ⟨_, h⟩ <;> cases h
      | timeOut => intro hg; exact absurd rfl hg.1
      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

private theorem callD_ne_returned {f : MlS} {args : List (ExpHOL 64)} {s : State σ} {v : ValueHOL 64} :
    (evaluateHOLFiniteState s (callD f args)).1 ≠ some (.returned v) := by
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split; · simp
  split; · simp
  split; · simp
  rename_i body callee rs _ _
  cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
  | mk r st =>
    cases r with
    | none => simp
    | some rv =>
      cases rv with
      | returned _ => dsimp only; split <;> simp
      | _ => simp

private theorem relRaise_not_norm (x : String) (s : State σ)
    (hg : Good (evaluateHOLFiniteState s (Band.relRaise x)).1) :
    ¬ IsNorm (evaluateHOLFiniteState s (Band.relRaise x)).1 := by
  revert hg
  unfold Band.relRaise
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]; dsimp only
  cases h1 : evaluateHOLFiniteState s (callD (nm "scratch_release") [lv (nm "mark")]) with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.raise (nm x) (lv (nm "e")))]; dsimp only
      split
      · split
        · intro _ hN; rcases hN with h | ⟨_, h⟩ <;> cases h
        · intro hg; exact absurd rfl hg.2
      · intro hg; exact absurd rfl hg.2
    | some rv =>
      cases rv with
      | returned v => exact absurd (congrArg Prod.fst h1) callD_ne_returned
      | _ => intro _ hN; rcases hN with h | ⟨_, h⟩ <;> cases h

private def w23List : List (MlS × Nat) :=
  [(nm "scratch_release", 0), (nm "scratch_mark", 0), (nm "mpt_fail", 0),
   (nm "nodedb_lookup", 44023414833), (nm "alloc", 2), (nm "htab_get", Wit.bHtabGet),
   (nm "htab_has", 44023414832), (nm "is_warm_storage_key", Band3.bIwFast),
   (nm "warm_storage_key", Band3.bWskFast)]

private theorem w23List_all :
    w23List.all (fun p => Walk.hFind23 p.1 == some p.2) = true := by decide_cbv

private theorem w23_mem {f : MlS} {B : Nat} (h : (f, B) ∈ w23List) : CalleeCost σ guestCtx f B :=
  Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp w23List_all (f, B) h))

private theorem cScrRel : CalleeCost σ guestCtx (nm "scratch_release") 0 := w23_mem (by simp [w23List])
private theorem cScrMark : CalleeCost σ guestCtx (nm "scratch_mark") 0 := w23_mem (by simp [w23List])
private theorem cMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 := w23_mem (by simp [w23List])
private theorem cNdbLookup : CalleeCost σ guestCtx (nm "nodedb_lookup") 44023414833 := w23_mem (by simp [w23List])
private theorem cAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := w23_mem (by simp [w23List])
private theorem cHtabGet : CalleeCost σ guestCtx (nm "htab_get") Wit.bHtabGet := w23_mem (by simp [w23List])
private theorem cHtabHas : CalleeCost σ guestCtx (nm "htab_has") 44023414832 := w23_mem (by simp [w23List])
private theorem cSkMake : CalleeCost σ guestCtx (nm "sk_make") Band3.bSk :=
  Tight.tFind_cost (f := nm "sk_make") (B := Band3.bSk) (by decide_cbv)
private theorem cMemeq23 : CalleeCost σ guestCtx (nm "memeq") 9663676429 := CopyS.memeq_costT
private theorem cMemcpy23 : CalleeCost σ guestCtx (nm "memcpy") 9663676429 := CopyS.memcpy_costT
private theorem cIwFast : CalleeCost σ guestCtx (nm "is_warm_storage_key") Band3.bIwFast := w23_mem (by simp [w23List])
private theorem cWskFast : CalleeCost σ guestCtx (nm "warm_storage_key") Band3.bWskFast := w23_mem (by simp [w23List])

def dwnmBnFast : Nat := 1 + decBnFast

theorem dwnm_amhp :
    AmortCalleeHp σ guestCtx (nm "_decode_witness_node_mpt") Band.DwnmPre dwnmBnFast Wit.DecFast.dwnmBFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwnm hl
  unfold Band.dwnmBody dwnmBnFast
  refine Tight2.amhp_dec fun s _ ⟨hloc, hpre, _⟩ v0 _ _ => ?_
  refine Tight2.amhp_dec fun s1 _ hs1 v1 _ _ => ?_
  subst hs1
  obtain ⟨a, b, c, d, rfl, hdec⟩ := hpre
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hC := (hbind 2 (by decide) (by simp)).1
  have hl2 : ∀ y, nm "nd" ≠ y → nm "e" ≠ y →
      (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0 s)).locals.lookup y = callee.lookup y := by
    intro y h1 h2; rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, hloc]
  refine (Tight2.amhp_seq (R := fun _ => True)
    (amhp_callA_exc decRoot_amhp ?_ (Band.cost_relRaise cScrRel) (relRaise_not_norm "MptErr"))
    (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono (by omega) (by decide +kernel)
  rintro t _ rfl vs' hvs' callee'
  rw [evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hA)
    (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hB)
      (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hC) evs_nil))] at hvs'
  cases hvs'
  exact Band.decPre_congr rfl rfl hdec

def dwnBnFast : Nat := 1 + 0 + (1 + dwnmBnFast + (1 + 0 + 0 + 0))
private def dwnBaFast : Nat :=
  max (1 + 0) (1 + 0 + max (1 + Wit.DecFast.dwnmBFast + (1 + 0 + 0)) (1 + dwnmBnFast + (1 + 0 + 0 + 0)))
private theorem dwnBaFast_le : dwnBaFast ≤ Wit.DecFast.dwnBFast := by decide +kernel

theorem dwn_amhp :
    AmortCalleeHp σ guestCtx (nm "_decode_witness_node") (DecPre NdbW) dwnBnFast Wit.DecFast.dwnBFast := by
  have hScrMarkAm := amhp_callee_of_hpMono (σ := σ) (f := nm "scratch_mark") (Pre := fun _ _ => True) (by decide_cbv)
    (Inv.calleeCostP_of_calleeCost cScrMark)
  have hScrRelTail : hpMonoB hpMonoNames (.seq (callD (nm "scratch_release") [lv (nm "mark")]) (.return (lv (nm "nd")))) = true := by
    decide_cbv
  have hDwnmCallMono : hpMonoB hpMonoNames
      (.call (some (some (.local, nm "nd"), some (nm "RlpErr", nm "e", Band.relRaise "RlpErr")))
        (nm "_decode_witness_node_mpt") [lv (nm "db"), lv (nm "p"), lv (nm "n"), lv (nm "mark")]) = true := by
    decide_cbv
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwn hl
  refine AmortHp.mono (Bn := dwnBnFast) (Ba := dwnBaFast) ?_ le_rfl dwnBaFast_le
  unfold Band.dwnBody dwnBnFast dwnBaFast
  refine Tight2.amhp_decCall hScrMarkAm ?_ (MemSafe.markSpec'_scratch_mark guestCtx_code) ?_
  · rintro s _ ⟨_, hdec, _⟩ _ _ _
    obtain ⟨_, _, _, _, ⟨p, hp, hord⟩, -⟩ := hdec
    exact ⟨trivial, hpState_of_ptrs hp hord.2.1⟩
  · rintro s _ ⟨hloc, hdec, _⟩ vs0 hvs0 callee0 vm st hR _
    rw [evs_nil] at hvs0; cases hvs0
    obtain ⟨hm, hg, -⟩ := hR (by simp [Good]) rfl
    have hdec' : DecPre NdbW vs st := Band.decPre_congr hm hg hdec
    obtain ⟨a, b, c, rfl, ⟨p, hp, hord⟩, -⟩ := id hdec'
    have hA := (hbind 0 (by decide) (by simp)).1
    have hB := (hbind 1 (by decide) (by simp)).1
    have hC := (hbind 2 (by decide) (by simp)).1
    refine Tight2.amhp_dec fun s1 _ hs1 v0 _ _ => ?_
    subst hs1
    refine Tight2.amhp_dec fun s2 _ hs2 v1 _ _ => ?_
    subst hs2
    have hl3 : ∀ y, nm "nd" ≠ y → nm "e" ≠ y → nm "mark" ≠ y →
        (setVarHOLFinite (nm "nd") v1 (setVarHOLFinite (nm "e") v0
          (setVarHOLFinite (nm "mark") vm { st with locals := s.locals }))).locals.lookup y = callee.lookup y := by
      intro y h1 h2 h3
      rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, lk_set_ne _ _ h3]
      exact congrArg (fun l => l.lookup y) hloc
    refine Tight2.amhp_seq (R := HpState)
      (amhp_callA_exc dwnm_amhp ?_ (Band.cost_relRaise cScrRel) (relRaise_not_norm "RlpErr"))
      ?_ (amhp_of_hpMono (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) cScrRel (by intro _ _ _ _ h; cases h)) (cost_return _)))
        hScrRelTail fun _ _ h => h)
    · rintro t _ rfl vs' hvs' callee'
      rw [evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hA)
        (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hB)
          (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hC)
            (evs_cons (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]) evs_nil)))] at hvs'
      cases hvs'
      exact ⟨.val (.word a), .val (.word b), .val (.word c), vm, rfl, Band.decPre_congr rfl rfl hdec'⟩
    · intro t ht hteq htr hr
      subst hteq
      exact (hpMono_prog hDwnmCallMono _ ht (hpState_of_ptrs hp hord.2.1) (by rw [hr]; simp [Good])).1

private def dwtmTailB : Nat := max (1 + 2 + ((1 + 9663676429 + 0) + 0)) 0 + 0
private def dwtmMptFailB : Nat := max (1 + 0 + 0) 0
def dwtmBnFast : Nat :=
  1 + 9663676429 + (0 + (1 + 44023414833 + (dwtmMptFailB + (1 + dwnBnFast + dwtmTailB))))
private def dwtmBaFast : Nat :=
  max (1 + 9663676429) (1 + 9663676429 + max 0 (0 + max (1 + 44023414833)
    (1 + 44023414833 + max dwtmMptFailB (dwtmMptFailB + max (1 + Wit.DecFast.dwnBFast) (1 + dwnBnFast + dwtmTailB)))))
private theorem dwtmBaFast_le : dwtmBaFast ≤ Wit.DecFast.dwtmBFast := by decide +kernel

theorem dwtm_amhp :
    AmortCalleeHp σ guestCtx (nm "decode_witness_to_mpt") Band.DwPre dwtmBnFast Wit.DecFast.dwtmBFast := by
  have hMemeqAm := amhp_callee_of_hpMono (σ := σ) (f := nm "memeq") (Pre := fun _ _ => True) (by decide_cbv) (Inv.calleeCostP_of_calleeCost cMemeq23)
  have hNdbAm := amhp_callee_of_hpMono (σ := σ) (f := nm "nodedb_lookup") (Pre := fun _ _ => True) (by decide_cbv) (Inv.calleeCostP_of_calleeCost cNdbLookup)
  have hMptFailAm : AmortHp σ guestCtx HpState
      (.ite (.cmp .equal (.rfield 0 (lv (nm "r"))) (cw 0)) (callD (nm "mpt_fail") [cw 1]) .skip)
      dwtmMptFailB dwtmMptFailB :=
    amhp_of_hpMono
      (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h; cases h)) cost_skip))
      (by decide_cbv) (fun _ _ h => h)
  have hTailMono : hpMonoB hpMonoNames
      (.seq (.ite (.cmp .notEqual (lv (nm "nd")) (cw 0))
        (.decCall (nm "h") .one (nm "alloc") [cw 32]
          (.seq (callD (nm "memcpy") [lv (nm "h"), lv (nm "root_hash"), cw 32])
            (.store (.op .add [lv (nm "nd"), cw 24]) (lv (nm "h"))))) .skip)
        (.return (lv (nm "nd")))) = true := by decide_cbv
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwtm hl
  refine AmortHp.mono (Bn := dwtmBnFast) (Ba := dwtmBaFast) ?_ le_rfl dwtmBaFast_le
  unfold Band.dwtmBody dwtmBnFast dwtmBaFast dwtmMptFailB dwtmTailB
  refine Tight2.amhp_decCall hMemeqAm
    (fun s _ ⟨_, ⟨_, _, _, p0, hp0, hord, _⟩, _⟩ _ _ _ => ⟨trivial, hpState_of_ptrs hp0 hord.2.1⟩)
    ((ndb_mw guestCtx_code memeq_mem').and (ndb_ptrs guestCtx_code memeq_mem')) ?_
  rintro s _ ⟨hloc, ⟨db, rh, rfl, p0, hp0, hord, hW⟩, _⟩ _ _ callee1 v1 st1 ⟨hm1, hpt1⟩ _
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  let J : State σ → Prop := fun t => t.memory = s.memory ∧
    ptrsOf t = some p0 ∧ t.locals.lookup (nm "db") = some (.val (.word db)) ∧
    t.locals.lookup (nm "root_hash") = some rh
  have j1 : J (setVarHOLFinite (nm "is_empty") v1 { st1 with locals := s.locals }) := by
    refine ⟨hm1, ?_, ?_, ?_⟩
    · exact (Band.ptrsOf_glob rfl).trans (hpt1.trans ((Band.ptrsOf_glob rfl).trans hp0))
    · rw [lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hA
    · rw [lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hB
  refine Tight2.amhp_seq (R := J)
    ((Tight2.amhp_ite Tight2.amhp_return Tight2.amhp_skip).mono (by decide) (by decide))
    (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun t _ ht _ => by rw [ht.1]; exact j1)) ?_
  refine Tight2.amhp_decCall hNdbAm
    (fun t _ ⟨_, jp, _, _⟩ _ _ _ => ⟨trivial, hpState_of_ptrs jp hord.2.1⟩)
    ((ndb_mw guestCtx_code nodedb_lookup_mem).and
      ((ndb_ptrs guestCtx_code nodedb_lookup_mem).and (funSpec_nodedb_lookup_ret guestCtx_code))) ?_
  rintro t _ ⟨jm, jp, jdb, jrh⟩ vs2 hvs2 callee2 v2 st2 ⟨hm2, hpt2, hret⟩ hsh2
  rw [evs_cons (by rw [ev_lv]; exact jdb) (evs_cons (by rw [ev_lv]; exact jrh) evs_nil)] at hvs2
  cases hvs2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh2
  match ws, hws with
  | [x, y, z], _ =>
  have hnl : NlRet p0.hp (wv [x, y, z]) :=
    hret _ rfl db rh p0.hp rfl (by show NdbW db p0.hp t.memory; rw [jm]; exact hW)
  let t2 := setVarHOLFinite (nm "r") (wv [x, y, z]) { st2 with locals := t.locals }
  have hr2 : ev t2 (lv (nm "r")) = some (wv [x, y, z]) := by rw [ev_lv]; exact lk_set_self _ _ _
  have hm2' : t2.memory = s.memory := hm2.trans jm
  have hp2' : ptrsOf t2 = some p0 := (Band.ptrsOf_glob rfl).trans (hpt2.trans ((Band.ptrsOf_glob rfl).trans jp))
  have hdb2 : t2.locals.lookup (nm "db") = some (.val (.word db)) := by
    show (setVarHOLFinite _ _ _).locals.lookup _ = _; rw [lk_set_ne _ _ (by decide)]; exact jdb
  refine Tight2.amhp_seq
    (R := fun u => u = t2 ∧ ev u (.cmp .equal (.rfield 0 (lv (nm "r"))) (cw 0)) = some (.val (.word 0)))
    (hMptFailAm.pre fun u _ hu => by subst hu; exact hpState_of_ptrs hp2' hord.2.1)
    (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ h _ => ⟨h.2.1, h.2.2⟩) ?_
  refine Tight2.amhp_decCall dwn_amhp ?_ (funSpec_hpMono (f := nm "_decode_witness_node") (by decide_cbv)) ?_
  · rintro u _ ⟨rfl, hc⟩ vs3 hvs3 callee3
    obtain ⟨x', y', hx', hy', hxy⟩ := cmp_false hc
    rw [ev_rfield_wv hr2 (by simp)] at hx'
    rw [ev_cw] at hy'; cases hx'; cases hy'
    have hx0 : x ≠ 0 := equal_false hxy
    obtain ⟨hy1, hy2⟩ := hnl x y z rfl hx0
    rw [evs_cons (by rw [ev_lv]; exact hdb2) (evs_cons (ev_rfield_wv hr2 (by simp))
      (evs_cons (ev_rfield_wv hr2 (by simp)) evs_nil))] at hvs3
    cases hvs3
    refine ⟨db, y, z, rfl, ⟨p0, (Band.ptrsOf_glob rfl).trans hp2', hord⟩, p0.hp, p0,
      (Band.ptrsOf_glob rfl).trans hp2', hy1, hy2, le_rfl, ?_⟩
    show NdbW db p0.hp t2.memory; rw [hm2']; exact hW
  · intro u _ ⟨hu, _⟩ _ _ _ v3 st3 hR3 _
    subst hu
    have hHp3 : HpState st3 := (hR3 (by simp [Good]) (hpState_of_ptrs hp2' hord.2.1)).1
    exact amhp_of_hpMono
      (Inv.costP_of_cost (cost_seq (cost_ite
        (cost_decCall cAlloc (cost_seq (cost_call (Bh := 0) cMemcpy23 (by intro _ _ _ _ h; cases h)) (cost_store _ _)))
        cost_skip) (cost_return _)))
      hTailMono fun w _ hw => by subst hw; exact hpState_congr_glob rfl hHp3

private def wstTailB : Nat := 1 + Wit.bHtabSet + 0 + 0
def wstBnFast : Nat := 1 + Wit.bHtabGet + (0 + (1 + dwtmBnFast + wstTailB))
private def wstBaFast : Nat :=
  max (1 + Wit.bHtabGet) (1 + Wit.bHtabGet + max 0 (0 + max (1 + Wit.DecFast.dwtmBFast) (1 + dwtmBnFast + wstTailB)))
private theorem wstBaFast_le : wstBaFast ≤ Wit.wstB := by decide +kernel

theorem wst_amhp :
    AmortCalleeHp σ guestCtx (nm "ws_storage_trie") (fun _ s => Band.WsW s) wstBnFast Wit.wstB := by
  have hGetAm := amhp_callee_of_hpMono (σ := σ) (f := nm "htab_get") (Pre := fun _ _ => True) (by decide_cbv) (Inv.calleeCostP_of_calleeCost cHtabGet)
  have hSetTailMono : hpMonoB hpMonoNames
      (.seq (callD (nm "htab_set") [lv (nm "t"), lv (nm "root"), .op .add [lv (nm "node"), cw 1]])
        (.return (lv (nm "node")))) = true := by decide_cbv
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := MemSafe.lookupCode_gen Wit.code_wst hl
  refine AmortHp.mono (Bn := wstBnFast) (Ba := wstBaFast) ?_ le_rfl wstBaFast_le
  unfold Wit.wstBody wstBnFast wstBaFast wstTailB
  refine Tight2.amhp_dec fun s hs ⟨_, hW, _⟩ v hv _ => ?_
  obtain ⟨w, hw, hnn⟩ := Wit.ws_nonnull hs hv
  have hHp_s : HpState s := by
    obtain ⟨w', hw', hwc⟩ := hW
    rw [hw] at hw'; cases hw'
    rcases hwc with hlt | ⟨p, hp, hord, _⟩
    · omega
    · exact hpState_of_ptrs hp hord.2.1
  refine Tight2.amhp_decCall hGetAm
    (fun u _ hu _ _ _ => by subst hu; exact ⟨trivial, hpState_congr_glob rfl hHp_s⟩)
    ((ndb_mw guestCtx_code htab_get_mem).and ((ndb_ptrs guestCtx_code htab_get_mem).and
      (funSpec_gw (σ := σ) (X := guestCtx) (by rw [guestCtx_code]; exact Wit.ndb_gwClosed_ws)
        htab_get_mem))) ?_
  rintro u _ rfl _ _ callee2 v2 st2 ⟨hm2, hp2, hg2⟩ _
  let J : State σ → Prop := fun t => t.memory = s.memory ∧
    ptrsOf t = ptrsOf s ∧ t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws")
  have j1 : J (setVarHOLFinite (nm "m") v2 { st2 with locals := (setVarHOLFinite (nm "t") v s).locals }) := by
    refine ⟨hm2, ?_, hg2⟩
    exact (Band.ptrsOf_glob rfl).trans (hp2.trans (Band.ptrsOf_glob rfl))
  refine Tight2.amhp_seq (R := J)
    ((Tight2.amhp_ite Tight2.amhp_return Tight2.amhp_skip).mono (by decide) (by decide))
    (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun t _ ht _ => by rw [ht.1]; exact j1)) ?_
  refine Tight2.amhp_decCall dwtm_amhp ?_ (funSpec_hpMono (f := nm "decode_witness_to_mpt") (by decide_cbv)) ?_
  · rintro t _ ⟨jm, jp, jg⟩ vs3 hvs3 callee3
    obtain ⟨a1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs3
    obtain ⟨a2, vs'', rfl, -, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    obtain ⟨x, hx, -, rfl⟩ := ev_load1_inv' h1
    obtain ⟨w', c, hw', hc, he⟩ := ev_add2_inv' hx
    cases he
    have hg := Wit.ev_gvar hw'
    rw [ev_cw] at hc; cases hc
    have hww : w' = w := by
      have h' : gword t (nm "ws") = some w' := by unfold gword; rw [hg]
      unfold gword at h' hw; rw [jg, hw] at h'; exact (Option.some.inj h').symm
    subst hww
    have hW' : Band.WsW (callEntryStateHOLFinite t callee3) :=
      Wit.wsW_congr jm ((Band.ptrsOf_glob rfl).trans jp) jg hW
    have hwE : gword (callEntryStateHOLFinite t callee3) (nm "ws") = some w' := by
      show gword t (nm "ws") = some w'; unfold gword at hw ⊢; rw [jg]; exact hw
    have e0 : w' + BitVec.ofNat 64 0 = w' := by simp
    rw [e0]
    exact Band.dwPre_of_wsW hW' hwE hnn a2
  · intro t _ ⟨_, jp, _⟩ _ _ callee3 v3 st3 hR3 _
    have hHp_t : HpState (callEntryStateHOLFinite t callee3) :=
      (hpState_of_ptrs_eq ((Band.ptrsOf_glob rfl).trans jp) hHp_s).1
    have hHp3 : HpState st3 := (hR3 (by simp [Good]) hHp_t).1
    exact amhp_of_hpMono
      (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) Walk.hs_cost3 (by intro _ _ _ _ h; cases h)) (cost_return _)))
      hSetTailMono fun w _ hw => by subst hw; exact hpState_congr_glob rfl hHp3

/-! ## 3. `wgsSuf_amhp` → `wgs_amhp` → `gso_amhp`/`gso_amhpE` → `gs_amhp`/`gs_amhpE` -/

/-- `Band3.wgsSuf` preserves `hpOf s ≤ hpOf t` on normal returns/fallthrough from `HpState s` alone:
`heap_mark` reads `H0`, `alloc(32)` advances `heap_ptr`, `keccak256` & `trie_lookup` preserve `ptrsOf`,
`heap_release(mark)` restores `heap_ptr := H0`, and the suffix (`rlp_decode_fully`, `u256_from_be`) is `hpMonoB`. -/
theorem wgsSuf_amhp :
    AmortHp σ guestCtx HpState Band3.wgsSuf Band3.WsShortFastG.wgsSufBFast Band3.WsShortFastG.wgsSufBFast := by
  have hTailMono : hpMonoB hpMonoNames
      (.seq (.ite (.cmp .equal (.rfield 0 (lv (nm "r"))) (cw 0)) (.return zero4) .skip)
        (.decCall (nm "it") Band3.sh4 (nm "rlp_decode_fully") [.rfield 1 (lv (nm "r")), .rfield 2 (lv (nm "r"))]
          (.seq (.ite (.cmp .equal (.rfield 0 (lv (nm "it"))) (cw 1)) (.return zero4) .skip)
            (.seq (.ite (.cmp .lower (cw 32) (.rfield 2 (lv (nm "it")))) (.raise (nm "StateErr") (cw 1)) .skip)
              (.decCall (nm "v") Band3.sh4 (nm "u256_from_be") [.rfield 1 (lv (nm "it")), .rfield 2 (lv (nm "it"))]
                (.return (lv (nm "v")))))))) = true := by decide_cbv
  refine Tight2.amhp_of_cost (Inv.costP_of_cost Band3.WsShortFastG.wgsSuf_cost_fast) ?_
  intro s0 hs0 hHp0 hg0 hN0
  obtain ⟨H0, F0, S0, hgH, hgF, hgS, hH0le⟩ := hHp0
  have hp0 : ptrsOf s0 = some ⟨H0.toNat, F0.toNat, S0.toNat⟩ := by unfold ptrsOf; rw [hgH, hgF, hgS]
  have hH0_hp : hpOf s0 = H0.toNat := hpOf_of hp0
  revert hg0 hN0
  unfold Band3.wgsSuf
  -- Step 1: `mark = heap_mark()`
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split; · intro hg; exact absurd rfl hg.2
  rename_i vs1 hvs1
  split; · intro hg; exact absurd rfl hg.2
  rename_i b1 c1 r1 hlk1
  split; · intro hg; exact absurd rfl hg.1
  have hlk1X : lookupCodeHOLFinite guestCtx.code.lookup (nm "heap_mark") vs1 = some (b1, c1, r1) := by
    rw [← hs0.1]; exact hlk1
  have hvs1_nil : vs1 = [] := by
    change evs s0 [] = some vs1 at hvs1; rw [evs_nil] at hvs1; exact (Option.some.inj hvs1).symm
  cases hc1 : evaluateHOLFiniteState (callEntryStateHOLFinite s0 c1) b1 with
  | mk res1 st1 =>
    dsimp only
    cases res1 with
    | none => intro hg; exact absurd rfl hg.2
    | some rv1 =>
      cases rv1 with
      | returned v1 =>
        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
        have hmk := MemSafe.markSpec'_heap_mark (σ := σ) guestCtx_code vs1 b1 c1 r1 hlk1X
          (callEntryStateHOLFinite s0 c1) hs0 rfl (.returned v1) (by rw [hc1])
        rw [hc1] at hmk; dsimp only at hmk
        obtain ⟨-, hgl1, hv1⟩ := hmk (by simp [Good]) hvs1_nil
        have hv1eq : v1 = .val (.word H0) := MemSafe.mark_val_word (hv1 v1 rfl) hgH
        subst hv1eq
        set u1 := setVarHOLFinite (nm "mark") (.val (.word H0)) { st1 with locals := s0.locals }
        have hu1_ctx : InCtx u1 guestCtx := by
          have := inCtx_eval (s := callEntryStateHOLFinite s0 c1) hs0 b1; rw [hc1] at this; exact this
        have hu1_hp : HpState u1 := hpState_congr_glob hgl1 ⟨H0, F0, S0, hgH, hgF, hgS, hH0le⟩
        -- Step 2: `h = alloc(32)`
        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; · intro hg; exact absurd rfl hg.2
        rename_i vs2 hvs2
        split; · intro hg; exact absurd rfl hg.2
        rename_i b2 c2 r2 hlk2
        split; · intro hg; exact absurd rfl hg.1
        have hlk2X : lookupCodeHOLFinite guestCtx.code.lookup (nm "alloc") vs2 = some (b2, c2, r2) := by
          rw [← hu1_ctx.1]; exact hlk2
        cases hc2 : evaluateHOLFiniteState (callEntryStateHOLFinite u1 c2) b2 with
        | mk res2 st2 =>
          dsimp only
          cases res2 with
          | none => intro hg; exact absurd rfl hg.2
          | some rv2 =>
            cases rv2 with
            | returned v2 =>
              dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
              have hal := alloc_hpState vs2 b2 c2 r2 hlk2X (callEntryStateHOLFinite u1 c2) hu1_ctx rfl
                (.returned v2) (by rw [hc2]) (by simp [Good]) hu1_hp
              rw [hc2] at hal; dsimp only at hal
              set u2 := setVarHOLFinite (nm "h") v2 { st2 with locals := u1.locals }
              have hu2_ctx : InCtx u2 guestCtx := by
                have := inCtx_eval (s := callEntryStateHOLFinite u1 c2) hu1_ctx b2; rw [hc2] at this; exact this
              have hu2_hp : HpState u2 := hpState_congr_glob rfl hal.1
              have hmark2 : u2.locals.lookup (nm "mark") = some (.val (.word H0)) := by
                rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
              -- Step 3: `keccak256(key, 32, h)`
              rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
              cases hc3 : evaluateHOLFiniteState u2 (callD (nm "keccak256") [lv (nm "key"), cw 32, lv (nm "h")]) with
              | mk res3 st3 =>
                dsimp only
                cases res3 with
                | some rv3 =>
                  intro hg3 hN3
                  exfalso
                  rcases hN3 with h | ⟨v, h⟩
                  · cases h
                  · cases h; exact callD_ne_returned (congrArg Prod.fst hc3)
                | none =>
                  have hkec : ptrsOf st3 = ptrsOf u2 ∧ st3.locals = u2.locals := by
                    unfold callD at hc3; rw [evaluateHOLFiniteState_eq_evaluate_def] at hc3; dsimp only at hc3
                    split at hc3; · cases hc3
                    rename_i vs3 hvs3
                    split at hc3; · cases hc3
                    rename_i b3 c3 r3 hlk3
                    split at hc3; · cases hc3
                    have hlk3X : lookupCodeHOLFinite guestCtx.code.lookup (nm "keccak256") vs3 = some (b3, c3, r3) := by
                      rw [← hu2_ctx.1]; exact hlk3
                    cases h3e : evaluateHOLFiniteState (callEntryStateHOLFinite u2 c3) b3 with
                    | mk rr3 tt3 =>
                      rw [h3e] at hc3; try dsimp only at hc3
                      cases rr3 with
                      | none => cases hc3
                      | some rv3 =>
                        cases rv3 with
                        | returned _ =>
                          dsimp only at hc3; split at hc3
                          · cases hc3
                            have hkp3 := MemSafe.Loc.keccak_keep (σ := σ) guestCtx_code vs3 b3 c3 r3 hlk3X
                              (callEntryStateHOLFinite u2 c3) hu2_ctx rfl _ (by rw [h3e])
                            rw [h3e] at hkp3; exact ⟨hkp3, rfl⟩
                          · cases hc3
                        | _ => cases hc3
                  have hHp3 : HpState st3 := (hpState_of_ptrs_eq hkec.1 hu2_hp).1
                  have hst3_ctx : InCtx st3 guestCtx := by
                    have := inCtx_eval hu2_ctx (callD (nm "keccak256") [lv (nm "key"), cw 32, lv (nm "h")]); rw [hc3] at this; exact this
                  have hmark3 : st3.locals.lookup (nm "mark") = some (.val (.word H0)) := by rw [hkec.2]; exact hmark2
                  -- Step 4: `r = trie_lookup(node, h)`
                  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                  split; · intro hg; exact absurd rfl hg.2
                  rename_i vs4 hvs4
                  split; · intro hg; exact absurd rfl hg.2
                  rename_i b4 c4 r4 hlk4
                  split; · intro hg; exact absurd rfl hg.1
                  have hlk4X : lookupCodeHOLFinite guestCtx.code.lookup (nm "trie_lookup") vs4 = some (b4, c4, r4) := by
                    rw [← hst3_ctx.1]; exact hlk4
                  cases hc4 : evaluateHOLFiniteState (callEntryStateHOLFinite st3 c4) b4 with
                  | mk res4 st4 =>
                    dsimp only
                    cases res4 with
                    | none => intro hg; exact absurd rfl hg.2
                    | some rv4 =>
                      cases rv4 with
                      | returned v4 =>
                        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
                        have hkp4 := MemSafe.Loc.tl_keep (σ := σ) guestCtx_code vs4 b4 c4 r4 hlk4X
                          (callEntryStateHOLFinite st3 c4) hst3_ctx rfl (.returned v4) (by rw [hc4])
                        rw [hc4] at hkp4; dsimp only at hkp4
                        have hHp4 : HpState st4 := (hpState_of_ptrs_eq hkp4 hHp3).1
                        set u4 := setVarHOLFinite (nm "r") v4 { st4 with locals := st3.locals }
                        have hu4_ctx : InCtx u4 guestCtx := by
                          have := inCtx_eval (s := callEntryStateHOLFinite st3 c4) hst3_ctx b4; rw [hc4] at this; exact this
                        have hu4_hp : HpState u4 := hpState_congr_glob rfl hHp4
                        have hmark4 : u4.locals.lookup (nm "mark") = some (.val (.word H0)) := by
                          rw [lk_set_ne _ _ (by decide)]; exact hmark3
                        -- Step 5: `heap_release(mark); tail`
                        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                        cases hc5 : evaluateHOLFiniteState u4 (callD (nm "heap_release") [lv (nm "mark")]) with
                        | mk res5 st5 =>
                          dsimp only
                          cases res5 with
                          | some rv5 =>
                            intro _ hN5
                            exfalso
                            rcases hN5 with h | ⟨_, h⟩
                            · cases h
                            · cases h; exact callD_ne_returned (congrArg Prod.fst hc5)
                          | none =>
                            have hrel5 : HpState st5 ∧ hpOf st5 = H0.toNat := by
                              unfold callD at hc5; rw [evaluateHOLFiniteState_eq_evaluate_def] at hc5; dsimp only at hc5
                              split at hc5; · cases hc5
                              rename_i vs5 hvs5
                              have hvs5_eq : vs5 = [.val (.word H0)] := by
                                have h0 : evs u4 [lv (nm "mark")] = some [.val (.word H0)] := evs_cons (ev_lw hmark4) evs_nil
                                change evs u4 [lv (nm "mark")] = some vs5 at hvs5
                                rw [h0] at hvs5; exact (Option.some.inj hvs5).symm
                              subst hvs5_eq
                              split at hc5; · cases hc5
                              rename_i b5 c5 r5 hlk5
                              split at hc5; · cases hc5
                              have hlk5X : lookupCodeHOLFinite guestCtx.code.lookup (nm "heap_release") [.val (.word H0)] = some (b5, c5, r5) := by
                                rw [← hu4_ctx.1]; exact hlk5
                              cases h5e : evaluateHOLFiniteState (callEntryStateHOLFinite u4 c5) b5 with
                              | mk rr5 tt5 =>
                                rw [h5e] at hc5; try dsimp only at hc5
                                cases rr5 with
                                | none => cases hc5
                                | some rv5 =>
                                  cases rv5 with
                                  | returned _ =>
                                    dsimp only at hc5; split at hc5
                                    · cases hc5
                                      have hrl5 := MemSafe.releaseSpec_heap_release (σ := σ) guestCtx_code _ b5 c5 r5 hlk5X
                                        (callEntryStateHOLFinite u4 c5) hu4_ctx rfl _ (by rw [h5e])
                                      rw [h5e] at hrl5; dsimp only at hrl5
                                      obtain ⟨p4, hp4, _⟩ := hpState_ptrs hu4_hp
                                      obtain ⟨-, hw5, ho5⟩ := hrl5 (by simp [Good]) H0 rfl
                                      have hpt5 : ptrsOf tt5 = some (AllocImpl.setP p4 .heap H0.toNat) :=
                                        AllocImpl.ptrsOf_set (s := callEntryStateHOLFinite u4 c5) (t := tt5) (p := p4) hp4 .heap hw5 ho5
                                      exact ⟨hpState_congr_glob rfl (hpState_of_ptrs hpt5 hH0le),
                                        (hpOf_congr_glob (s := tt5) rfl).trans (hpOf_of hpt5)⟩
                                    · cases hc5
                                  | _ => cases hc5
                            have hst5_ctx : InCtx st5 guestCtx := by
                              have := inCtx_eval hu4_ctx (callD (nm "heap_release") [lv (nm "mark")]); rw [hc5] at this; exact this
                            intro hg_tail _
                            have hm_tail := (hpMono_prog hTailMono st5 hst5_ctx hrel5.1 hg_tail).2
                            calc hpOf s0 = H0.toNat := hH0_hp
                              _ = hpOf st5 := hrel5.2.symm
                              _ ≤ hpOf (evaluateHOLFiniteState st5 _).2 := hm_tail
                              _ = _ := (hpOf_congr_glob (s := (evaluateHOLFiniteState st5 _).2) rfl).symm
                      | exception _ _ | finalFfi _ => intro _ hN; rcases hN with h | ⟨_, h⟩ <;> cases h
                      | timeOut => intro hg; exact absurd rfl hg.1
                      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2
            | exception _ _ | finalFfi _ => intro _ hN; rcases hN with h | ⟨_, h⟩ <;> cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error | «break» | «continue» => intro hg; exact absurd rfl hg.2
      | exception _ _ | finalFfi _ => intro _ hN; rcases hN with h | ⟨_, h⟩ <;> cases h
      | timeOut => intro hg; exact absurd rfl hg.1
      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

/-! ### Summary-threaded `AmortHp` and `AmortHpE` combinators (mirroring `Band3/Core.lean`) -/

private theorem amhp_decCall_S (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf Bkn Bka : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpreC : ∀ s, InCtx s guestCtx → PGt guestC (Hooks.guestHooksR (σ := σ)) Aux s →
      ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hAux : ∀ (s st : State σ) (callee : Lcs) Γ p Γ' p' (vs : List (ValueHOL 64)) (v : ValueHOL 64),
      shapeEqHOL (shapeOfHOLExact v) sh = true → G guestC (Hooks.guestHooksR (σ := σ)) Γ s → Aux s Γ p →
      evs s args = some vs → ArgsOK guestC Γ p sg.params vs →
      SumCore guestC (Hooks.guestHooksR (σ := σ)) sg
        (fun a => ProtCell guestC Γ a ∧ PW vs (callEntryStateHOLFinite s callee) Γ a) Γ
        (callEntryStateHOLFinite s callee) vs (.returned v) st Γ' p p' →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ' →
      Aux' (setVarHOLFinite rn v { st with locals := s.locals }) Γ' p')
    (hk : AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bkn Bka) :
    AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (.decCall rn sh f args k)
      (1 + Bf + Bkn) (1 + Bf + Bka) := by
  have hfA : AmortCalleeHp σ guestCtx f
      (fun vs s => PreC vs s ∧ ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs s Γ) Bf Bf :=
    Tight2.amhpCallee_of_cost hf (fun _ _ h => h.1)
      (FunSpec.mono hs fun vs s r t h ⟨_, Γ, p, hG, hp, hargsOK, hpre⟩ v hv => by
        subst hv
        obtain ⟨Γ', p0, p', hcore, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargsOK⟩ hpre
        have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of hcore.2.1]; exact hcore.2.2.1.1)
  refine (Tight2.amhp_decCall (Bkn := Bkn) (Bka := Bka) hfA ?_ hs ?_).mono le_rfl (by omega)
  · intro s hs0 hP vs hvs callee
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    exact ⟨hpreC s hs0 ⟨Γ, p, hG, hp, hA⟩ vs hvs callee, Γ, p,
      (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩
  · intro s hs0 hP vs hvs callee v st hR hsh
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
      (Frames.G_locFree hH s _ _).mpr hG
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    obtain ⟨Γ', p0, p', hcore, hq⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
      ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hargsOK⟩ hpre
    have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
    subst e0
    refine hk.pre fun t _ ht => by
      rw [ht]
      exact ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hcore.2.1,
        hAux s st callee Γ p0 Γ' p' vs v hsh hG hA hvs hargsOK hcore hq⟩

private theorem amhp_seq_callD_S (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf Bkn Bka : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpreC : ∀ s, InCtx s guestCtx → PGt guestC (Hooks.guestHooksR (σ := σ)) Aux s →
      ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hAux : ∀ (s st : State σ) (callee : Lcs) Γ p Γ' p' (vs : List (ValueHOL 64)) (v : ValueHOL 64),
      G guestC (Hooks.guestHooksR (σ := σ)) Γ s → Aux s Γ p → evs s args = some vs → ArgsOK guestC Γ p sg.params vs →
      SumCore guestC (Hooks.guestHooksR (σ := σ)) sg
        (fun a => ProtCell guestC Γ a ∧ PW vs (callEntryStateHOLFinite s callee) Γ a) Γ
        (callEntryStateHOLFinite s callee) vs (.returned v) st Γ' p p' →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ' →
      Aux' { st with locals := s.locals } Γ' p')
    (hk : AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bkn Bka) :
    AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (.seq (callD f args) k)
      (1 + Bf + Bkn) (1 + Bf + Bka) := by
  have hfA : AmortCalleeHp σ guestCtx f
      (fun vs s => PreC vs s ∧ ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs s Γ) Bf Bf :=
    Tight2.amhpCallee_of_cost hf (fun _ _ h => h.1)
      (FunSpec.mono hs fun vs s r t h ⟨_, Γ, p, hG, hp, hargsOK, hpre⟩ v hv => by
        subst hv
        obtain ⟨Γ', p0, p', hcore, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargsOK⟩ hpre
        have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of hcore.2.1]; exact hcore.2.2.1.1)
  refine (Tight2.amhp_seq (R := PGt guestC (Hooks.guestHooksR (σ := σ)) Aux')
    (Tight2.amhp_callD hfA fun s hs0 hP vs hvs callee => by
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
      exact ⟨hpreC s hs0 ⟨Γ, p, hG, hp, hA⟩ vs hvs callee, Γ, p,
        (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩)
    (hoare_callD hs fun s hs0 hP vs hvs callee v st hR _ _ => by
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
        (Frames.G_locFree hH s _ _).mpr hG
      obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
      obtain ⟨Γ', p0, p', hcore, hq⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
        ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hargsOK⟩ hpre
      have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
      subst e0
      exact ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hcore.2.1,
        hAux s st callee Γ p0 Γ' p' vs v hG hA hvs hargsOK hcore hq⟩)
    hk).mono le_rfl (by omega)

private theorem amhp_callA {P : State σ → Prop} {x f : MlS} {args : List (ExpHOL 64)}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hf : AmortCalleeHp σ guestCtx f PreC Bfn Bfa)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee)) :
    AmortHp σ guestCtx P (.call (some (some (.local, x), none)) f args) (1 + Bfn) (1 + Bfa) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)]; dsimp only
  split; · intro hg; exact absurd rfl hg.2
  rename_i vs hvs
  split; · intro hg; exact absurd rfl hg.2
  rename_i body callee rs hlk
  have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
    rw [← hs.1]; exact hlk
  split; · intro hg; exact absurd rfl hg.1
  rename_i hclk0
  have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
    simp only [callEntryStateHOLFinite]; omega
  cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
  | mk r1 st =>
    try dsimp only
    cases r1 with
    | none => intro hg; exact absurd rfl hg.2
    | some rv =>
      cases rv with
      | returned v =>
        dsimp only; split; swap; · intro hg; exact absurd rfl hg.2
        split; swap; · intro hg; exact absurd rfl hg.2
        intro _
        have hf1 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; simp [Good])).1
          (by rw [hcall]; exact Or.inr ⟨v, rfl⟩)
        rw [hcall] at hf1; dsimp only at hf1
        refine ⟨fun _ => ?_, fun hA => absurd (Or.inl rfl) hA⟩
        have hpot1 : hpPotPure (setKvarHOLFinite .local x v { st with locals := s.locals }) = hpPotPure st := rfl
        have hpot0 : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        have hclk1 : (setKvarHOLFinite .local x v { st with locals := s.locals }).clock = st.clock := rfl
        dsimp only; rw [hpot1, hclk1]; rw [hpot0] at hf1; omega
      | exception _ _ | finalFfi _ =>
        intro hg
        have hf2 := (hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs
          ⟨rfl, hpre s hs hP vs hvs callee, by rw [hcall]; simp⟩ (by rw [hcall]; exact hg)).2
          (by rw [hcall]; rintro (h | ⟨_, h⟩) <;> cases h)
        rw [hcall] at hf2; dsimp only at hf2
        have hpot0 : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        rw [hpot0] at hf2
        have hce : (st.emptyLocalsHOLFinite).clock = st.clock := rfl
        refine ⟨fun hN => ?_, fun _ => by dsimp only; omega⟩
        rcases hN with h | ⟨_, h⟩ <;> cases h
      | timeOut => intro hg; exact absurd rfl hg.1
      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

private theorem amhp_seq_callA_S (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {x f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf Bkn Bka : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpreC : ∀ s, InCtx s guestCtx → PGt guestC (Hooks.guestHooksR (σ := σ)) Aux s →
      ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hAux : ∀ (s st : State σ) (callee : Lcs) Γ p Γ' p' (vs : List (ValueHOL 64)) (v : ValueHOL 64),
      G guestC (Hooks.guestHooksR (σ := σ)) Γ s → Aux s Γ p → evs s args = some vs → ArgsOK guestC Γ p sg.params vs →
      SumCore guestC (Hooks.guestHooksR (σ := σ)) sg
        (fun a => ProtCell guestC Γ a ∧ PW vs (callEntryStateHOLFinite s callee) Γ a) Γ
        (callEntryStateHOLFinite s callee) vs (.returned v) st Γ' p p' →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ' →
      Aux' (setKvarHOLFinite .local x v { st with locals := s.locals }) Γ' p')
    (hk : AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bkn Bka) :
    AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux)
      (.seq (.call (some (some (.local, x), none)) f args) k)
      (1 + Bf + Bkn) (1 + Bf + Bka) := by
  have hfA : AmortCalleeHp σ guestCtx f
      (fun vs s => PreC vs s ∧ ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs s Γ) Bf Bf :=
    Tight2.amhpCallee_of_cost hf (fun _ _ h => h.1)
      (FunSpec.mono hs fun vs s r t h ⟨_, Γ, p, hG, hp, hargsOK, hpre⟩ v hv => by
        subst hv
        obtain ⟨Γ', p0, p', hcore, -⟩ := h (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargsOK⟩ hpre
        have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans hp)
        subst e0; rw [hpOf_of hp, hpOf_of hcore.2.1]; exact hcore.2.2.1.1)
  refine (Tight2.amhp_seq (R := PGt guestC (Hooks.guestHooksR (σ := σ)) Aux')
    (amhp_callA hfA fun s hs0 hP vs hvs callee => by
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
      exact ⟨hpreC s hs0 ⟨Γ, p, hG, hp, hA⟩ vs hvs callee, Γ, p,
        (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩)
    (hoare_callA hs fun s hs0 hP vs hvs callee v st hR _ _ _ => by
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
        (Frames.G_locFree hH s _ _).mpr hG
      obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
      obtain ⟨Γ', p0, p', hcore, hq⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
        ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hargsOK⟩ hpre
      have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
      subst e0
      exact ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hcore.2.1,
        hAux s st callee Γ p0 Γ' p' vs v hG hA hvs hargsOK hcore hq⟩)
    hk).mono le_rfl (by omega)

private theorem amhp_guard {P : State σ → Prop} {c e : ExpHOL 64} {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : AmortHp σ guestCtx P k Bn Ba) :
    AmortHp σ guestCtx P (.seq (.ite c (.return e) .skip) k) Bn Ba := by
  have hite : AmortHp σ guestCtx P (.ite c (.return e) .skip) 0 0 :=
    (Tight2.amhp_ite Tight2.amhp_return Tight2.amhp_skip).mono (by decide) (by decide)
  exact (Tight2.amhp_seq hite
    (Spec.hoare_ite (Spec.hoare_return fun _ _ _ _ _ h => by cases h) (Spec.hoare_skip fun _ _ h _ => h.1))
    hk).mono (by omega) (by omega)

/-- Pure-heap amortized `ws_get_storage` (`wgsBnFast ≈ 1.50T` vs `wgsB = 62.67Q`)! -/
def wgsBnFast : Nat :=
  1 + Band3.WsShortFastG.rootPFastG + (1 + 9663676429 + (1 + wstBnFast + Band3.WsShortFastG.wgsSufBFast))
private def wgsBaFast : Nat :=
  1 + Band3.WsShortFastG.rootPFastG + (1 + 9663676429 + max (1 + Wit.wstB) (1 + wstBnFast + Band3.WsShortFastG.wgsSufBFast))
private theorem wgsBaFast_le : wgsBaFast ≤ Band3.wgsB := by decide +kernel

theorem wgs_amhp (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHp σ guestCtx (nm "ws_get_storage")
      (fun _ s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p)
      wgsBnFast Band3.wgsB := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := lookupCode_gen code_wgs hl
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0⟩, _⟩ hg0
  have main : AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (fun _ _ _ => True))
      wgsBody wgsBnFast Band3.wgsB := by
    refine AmortHp.mono (Bn := wgsBnFast) (Ba := wgsBaFast) ?_ le_rfl wgsBaFast_le
    unfold wgsBody wgsBnFast wgsBaFast
    refine amhp_decCall_S hH (Aux' := fun _ _ _ => True) cs_root
      (Band3.WsShortFastG.root_cost_G (σ := σ))
      (fun s _ ⟨Γ, p, hG, hp, _⟩ _ _ cal =>
        ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp⟩)
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ => trivial) ?_
    refine amhp_decCall_S hH (Aux' := fun _ _ _ => True) (PreC := fun _ _ => True) cs_memeq
      (Inv.calleeCostP_of_calleeCost cMemeq23)
      (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ => trivial) ?_
    refine amhp_guard ?_
    refine Tight2.amhp_decCall wst_amhp ?_ (funSpec_hpMono (f := nm "ws_storage_trie") (by decide_cbv)) ?_
    · intro s _ ⟨Γ, p, hG, _, _⟩ _ _ cal
      exact Wit.witG_of_gt hGT Γ (callEntryStateHOLFinite s cal) ((Frames.G_locFree hH s _ _).mpr hG)
    · intro s _ ⟨Γ, p, hG, _, _⟩ _ _ cal v3 st3 hR3 _
      have hHp3 : HpState st3 := (hR3 (by simp [Good]) (hpState_of_G ((Frames.G_locFree hH s _ _).mpr hG))).1
      exact wgsSuf_amhp.pre fun t _ ht => by subst ht; exact hpState_congr_glob rfl hHp3
  exact main s0 hs0 ⟨Γ0, p0, hG0, hp0, trivial⟩ hg0

private theorem gaCaps_reqOK_w {s : State σ} {Γ : Gam} : ReqOK M6.GetAcctG.gaCaps s Γ := by
  intro c hc hne
  simp only [M6.GetAcctG.gaCaps, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    exact (hne rfl).elim

private theorem skCaps_reqOK_w {s : State σ} {Γ : Gam}
    (hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ s) (hJ : JrNZ s) :
    ReqOK M6.WarmDelegG.skCaps s Γ := by
  intro c hc _
  simp only [M6.WarmDelegG.skCaps, List.mem_singleton] at hc; subst hc
  obtain ⟨e, he, het, hgw⟩ := Frames.sk_obj hG hJ
  exact ⟨e, he, het, hgw⟩

private theorem gcCaps_reqOK_w {s : State σ} {Γ : Gam}
    (hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ s) (hJ : JrNZ s) :
    ReqOK M6.GetAcctG.gcCaps s Γ := by
  intro c hc hne
  rcases List.mem_cons.mp hc with rfl | hm
  · obtain ⟨e, he, het, hgw⟩ := Frames.sk_obj hG hJ
    exact ⟨e, he, het, hgw⟩
  · exact gaCaps_reqOK_w c hm hne

private theorem argsOK_sl {Γ : Gam} {p : Ptrs} {th : Nat} {T : BitVec 64} {v1 v2 : ValueHOL 64}
    (hT : Fits Γ (.ptr th) T) :
    ArgsOK guestC Γ p [PT.fits (.ptr th), .any, .any] [.val (.word T), v1, v2] := by
  refine ⟨rfl, fun i pt w hpt hw => ?_⟩
  rcases i with _ | _ | _ | i
  · simp only [List.getElem?_cons_zero, Option.some.injEq] at hpt hw
    subst hpt hw; exact ⟨T, rfl, hT⟩
  · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
    subst hpt; trivial
  · simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
    subst hpt; trivial
  · simp at hpt

/-- Pure-heap amortized `get_storage_original` (`gsoBnFast ≈ 1.54T` vs `gsoB = 62.68Q`)! -/
def gsoBnFast : Nat :=
  1 + 44023414832 + (1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + (1 + wgsBnFast + 0)))
private def gsoBaFast : Nat :=
  1 + 44023414832 + (1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + max (1 + Band3.wgsB) (1 + wgsBnFast + 0)))
private theorem gsoBaFast_le : gsoBaFast ≤ Band3.gsoB := by decide +kernel

theorem gso_amhp (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHp σ guestCtx (nm "get_storage_original")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p gsoSig.params vs)
      gsoBnFast Band3.gsoB := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_gso (by decide) hl
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, hargs0⟩, _⟩ hg0
  obtain ⟨w, hw, hbw⟩ := auxA_init2 (sg := gsoSig) rfl hargs0 (callee := callee) hA
  have main : AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxA (nm "addr") 20))
      gsoBody gsoBnFast Band3.gsoB := by
    refine AmortHp.mono (Bn := gsoBnFast) (Ba := gsoBaFast) ?_ le_rfl gsoBaFast_le
    unfold gsoBody gsoBnFast gsoBaFast
    refine amhp_decCall_S hH (Aux' := AuxA (nm "addr") 20) (PreC := fun _ _ => True) cs_has
      (Inv.calleeCostP_of_calleeCost cHtabHas) (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v _ hG hA hvs _ hcore hq =>
        auxA_step hA (stp_of_core_s hH hG hcore) (Band3.lk_sv (by decide) v st s.locals)) ?_
    refine amhp_guard ?_
    refine amhp_decCall_S hH (Aux' := AuxA (nm "addr") 20) cs_stor
      M6.WarmDelegG.stor_lookup_bs_cost_G
      (fun s hs0 ⟨Γ, p, hG, hp, _⟩ vs hvs cal => by
        obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
        obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        obtain ⟨T, rfl, hT⟩ := ldG_fits hs0 hG (g := nm "bs") (t := tBS) (by decide) (k := 4)
          (th := tHTbt20) (off := 32) rfl (by omega) (by decide) rfl h1
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
          argsOK_sl hT, Band3.reqOK_nil⟩)
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v _ hG hA hvs _ hcore hq =>
        auxA_step hA (stp_of_core_s hH hG hcore) (Band3.lk_sv (by decide) v st s.locals)) ?_
    refine amhp_guard ?_
    refine amhp_seq_callD_S hH (Aux' := AuxA (nm "addr") 20) cs_rpsr
      M6.GetAcctG.rpsr_cost_G
      (fun s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs cal => by
        obtain ⟨A, hAl, hb⟩ := hA
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
          argsOK_addr20 rfl hAl hb hvs, gaCaps_reqOK_w⟩)
      (fun s _ Γ p _ _ hA vs hvs _ => by
        obtain ⟨A, hAl, hb⟩ := hA; exact ⟨argsOK_addr20 rfl hAl hb hvs, reqOK_anyG rpsrCaps_any⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        auxA_step hA (stp_of_core_s hH hG hcore) rfl) ?_
    refine Tight2.amhp_decCall (wgs_amhp hGT) ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => Tight2.amhp_return
    intro s _ ⟨Γ, p, hG, hp, _⟩ _ _ cal
    exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp⟩
  exact main s0 hs0 ⟨Γ0, p0, hG0, hp0, w, by rw [hloc]; exact hw, hbw⟩ hg0

theorem gso_amhpE (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHpE σ guestCtx (nm "get_storage_original")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p gsoSig.params vs)
      gsoBnFast Band3.gsoB :=
  amhpE_of_amhp_noEvm (gso_amhp hGT) noEvm_gso

/-- Pure-heap amortized `get_storage` (`gsBnFast ≈ 1.59T` vs `gsB = 62.68Q`)! -/
def gsBnFast : Nat :=
  1 + Htab.bSkMakeFast + (1 + Htab.bSetFast + (1 + M6.WarmDelegG.bStorLookupG +
    (1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + (1 + wgsBnFast + 0)))))
private def gsBaFast : Nat :=
  1 + Htab.bSkMakeFast + (1 + Htab.bSetFast + (1 + M6.WarmDelegG.bStorLookupG +
    (1 + M6.WarmDelegG.bStorLookupG + (1 + M6.GetAcctG.bRpsrG + max (1 + Band3.wgsB) (1 + wgsBnFast + 0)))))
private theorem gsBaFast_le : gsBaFast ≤ Band3.gsB := by decide +kernel

theorem gs_amhp (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHp σ guestCtx (nm "get_storage")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p gsSig.params vs ∧ JrNZ s)
      gsBnFast Band3.gsB := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_gs (by decide) hl
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, hargs0, hJ0⟩, _⟩ hg0
  obtain ⟨w, hw, hbw⟩ := auxA_init2 (sg := gsSig) rfl hargs0 (callee := callee) hA
  have main : AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) AuxJ)
      gsBody gsBnFast Band3.gsB := by
    refine AmortHp.mono (Bn := gsBnFast) (Ba := gsBaFast) ?_ le_rfl gsBaFast_le
    unfold gsBody gsBnFast gsBaFast
    refine amhp_decCall_S hH (Aux' := AuxK) (PreC := fun _ _ => True) cs_sk
      (Inv.calleeCostP_of_calleeCost Htab.sk_make_cost_fast) (fun _ _ _ _ _ _ => trivial)
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, by
        intro c hc _; simp only [List.mem_singleton] at hc; subst hc
        obtain ⟨e, he, het, hgw⟩ := Frames.sk_obj hG hA.2; exact ⟨e, he, het, hgw⟩⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs _ hcore hq => by
        obtain ⟨K, rfl⟩ := val_of_shapeEq_one' hsh
        have hstp := stp_of_core_s hH hG hcore
        refine ⟨⟨auxA_step hA.1 hstp (Band3.lk_sv (by decide) _ st s.locals),
          jrNZ_core jrPG_guest jrOut_nil hA.2 hcore rfl⟩, K, lk_set_self _ _ _, ?_⟩
        have hfit : Fits Γ' (.ptr tB64) K :=
          hcore.2.2.2.2.2.2.2.2.2 (.val (.word K)) rfl 0 (.fits (.ptr 24)) K rfl (by simp [flattenHOL])
        exact b64_buf52 (s := setVarHOLFinite (nm "k") (.val (.word K)) { st with locals := s.locals })
          ((Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1)
          ((Frames.ptrsOf_congr rfl).trans hcore.2.1) hfit) ?_
    refine amhp_seq_callD_S hH (Aux' := AuxJ) cs_set52
      Htab.htab_set_cost_fast
      (fun s hs0 ⟨Γ, p, hG, hp, hA⟩ vs hvs cal => by
        obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
        obtain ⟨a2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        obtain ⟨K, hKl, _⟩ := hA.2
        rw [ev_lv, hKl] at h2; cases h2
        rw [ev_cw] at h3; cases h3
        obtain ⟨T, rfl, hT⟩ := ldG_fits hs0 hG (g := nm "ts") (t := tTS) (by decide) (k := 3)
          (th := tHTh52) (off := 24) rfl (by omega) (by decide) rfl h1
        obtain ⟨o, ho, hob, hot⟩ := hT
        exact Htab.newLeafPre_of_G Hooks.htabHooks_guestR
          ((Frames.G_locFree hH s _ _).mpr hG) ho hob (by rw [hot]; decide))
      (fun s hs0 Γ p hG _ hA vs hvs _ => by
        obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
        obtain ⟨a2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        obtain ⟨K, hKl, hKb⟩ := hA.2
        rw [ev_lv, hKl] at h2; cases h2
        rw [ev_cw] at h3; cases h3
        obtain ⟨T, rfl, hT⟩ := ldG_fits hs0 hG (g := nm "ts") (t := tTS) (by decide) (k := 3)
          (th := tHTh52) (off := 24) rfl (by omega) (by decide) rfl h1
        exact ⟨argsOK_set52 hT hKb, reqOK_anyG capsHT_any⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1.1 (stp_of_core_s hH hG hcore) rfl,
          jrNZ_core (sg := HtabEntries.setSig tHTh52) jrPG_guest
            (by simp [HtabEntries.setSig, Frames.jrOut_iff]) hA.1.2 hcore rfl⟩) ?_
    refine amhp_decCall_S hH (Aux' := AuxJ) cs_stor
      M6.WarmDelegG.stor_lookup_cost_G
      (fun s hs0 ⟨Γ, p, hG, hp, _⟩ vs hvs cal => by
        obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
        obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        obtain ⟨T, rfl, hT⟩ := ldG_fits hs0 hG (g := nm "ts") (t := tTS) (by decide) (k := 4)
          (th := tHTt20) (off := 32) rfl (by omega) (by decide) rfl h1
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
          argsOK_sl hT, Band3.reqOK_nil⟩)
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v _ hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1 (stp_of_core_s hH hG hcore) (Band3.lk_sv (by decide) v st s.locals),
          jrNZ_core jrPG_guest jrOut_nil hA.2 hcore rfl⟩) ?_
    unfold gsGuardV
    refine amhp_guard ?_
    refine amhp_seq_callA_S hH (Aux' := AuxJ) cs_stor
      M6.WarmDelegG.stor_lookup_bs_cost_G
      (fun s hs0 ⟨Γ, p, hG, hp, _⟩ vs hvs cal => by
        obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
        obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        obtain ⟨T, rfl, hT⟩ := ldG_fits hs0 hG (g := nm "bs") (t := tBS) (by decide) (k := 4)
          (th := tHTbt20) (off := 32) rfl (by omega) (by decide) rfl h1
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
          argsOK_sl hT, Band3.reqOK_nil⟩)
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1 (stp_of_core_s hH hG hcore) (lk_set_ne _ _ (by decide)),
          jrNZ_core jrPG_guest jrOut_nil hA.2 hcore rfl⟩) ?_
    refine amhp_guard ?_
    refine amhp_seq_callD_S hH (Aux' := AuxJ) cs_rpsr
      M6.GetAcctG.rpsr_cost_G
      (fun s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs cal => by
        obtain ⟨A, hAl, hb⟩ := hA.1
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
          argsOK_addr20 rfl hAl hb hvs, gaCaps_reqOK_w⟩)
      (fun s _ Γ p _ _ hA vs hvs _ => by
        obtain ⟨A, hAl, hb⟩ := hA.1; exact ⟨argsOK_addr20 rfl hAl hb hvs, reqOK_anyG rpsrCaps_any⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs _ hcore hq =>
        ⟨auxA_step hA.1 (stp_of_core_s hH hG hcore) rfl,
          jrNZ_core (sg := ⟨[.buf 20], [], [], true⟩) jrPG_guest (by simp [Frames.jrOut_iff]) hA.2 hcore rfl⟩) ?_
    refine Tight2.amhp_decCall (wgs_amhp hGT) ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => Tight2.amhp_return
    intro s _ ⟨Γ, p, hG, hp, _⟩ _ _ cal
    exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp⟩
  exact main s0 hs0 ⟨Γ0, p0, hG0, hp0, ⟨w, by rw [hloc]; exact hw, hbw⟩, hJ0⟩ hg0

theorem gs_amhpE (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHpE σ guestCtx (nm "get_storage")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p gsSig.params vs ∧ JrNZ s)
      gsBnFast Band3.gsB :=
  amhpE_of_amhp_noEvm (gs_amhp hGT) noEvm_gs

/-! ## 4. Pure-heap amortized `op_sload` (`osl_amhpE`) & `op_sstore` (`oss_amhpE`) -/

private theorem amhpE_decCall_S (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {Bf Bkn Bka : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f (fun _ _ => True) Bf)
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hAux : ∀ (s st : State σ) (callee : Lcs) Γ p Γ' p' (vs : List (ValueHOL 64)) (v : ValueHOL 64),
      shapeEqHOL (shapeOfHOLExact v) sh = true → G guestC (Hooks.guestHooksR (σ := σ)) Γ s → Aux s Γ p →
      evs s args = some vs → ArgsOK guestC Γ p sg.params vs →
      SumCore guestC (Hooks.guestHooksR (σ := σ)) sg
        (fun a => ProtCell guestC Γ a ∧ PW vs (callEntryStateHOLFinite s callee) Γ a) Γ
        (callEntryStateHOLFinite s callee) vs (.returned v) st Γ' p p' →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ' →
      Aux' (setVarHOLFinite rn v { st with locals := s.locals }) Γ' p')
    (hk : AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bkn Bka) :
    AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (.decCall rn sh f args k)
      (1 + Bf + Bkn) (1 + Bf + Bka) := by
  have hfA := amhpE_of_sumSpecA hs hf (fun _ _ _ => trivial)
  refine (amhpE_decCall (Bkn := Bkn) (Bka := Bka) hfA ?_ hs ?_).mono le_rfl (by omega)
  · intro s hs0 hP vs hvs callee
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩
  · intro s hs0 hP vs hvs callee v st hR hsh
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
      (Frames.G_locFree hH s _ _).mpr hG
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    obtain ⟨Γ', p0, p', hcore, hq⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
      ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hargsOK⟩ hpre
    have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
    subst e0
    refine hk.pre fun t _ ht => by
      rw [ht]
      exact ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hcore.2.1,
        hAux s st callee Γ p0 Γ' p' vs v hsh hG hA hvs hargsOK hcore hq⟩

private theorem amhpE_decCall_SA (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa Bkn Bka : Nat}
    (hf : AmortCalleeHpE σ guestCtx f PreC Bfn Bfa)
    (hpreC : ∀ s, InCtx s guestCtx → PGt guestC (Hooks.guestHooksR (σ := σ)) Aux s →
      ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hAux : ∀ (s st : State σ) (callee : Lcs) Γ p Γ' p' (vs : List (ValueHOL 64)) (v : ValueHOL 64),
      shapeEqHOL (shapeOfHOLExact v) sh = true → G guestC (Hooks.guestHooksR (σ := σ)) Γ s → Aux s Γ p →
      evs s args = some vs → ArgsOK guestC Γ p sg.params vs →
      SumCore guestC (Hooks.guestHooksR (σ := σ)) sg
        (fun a => ProtCell guestC Γ a ∧ PW vs (callEntryStateHOLFinite s callee) Γ a) Γ
        (callEntryStateHOLFinite s callee) vs (.returned v) st Γ' p p' →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ' →
      Aux' (setVarHOLFinite rn v { st with locals := s.locals }) Γ' p')
    (hk : AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bkn Bka) :
    AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (.decCall rn sh f args k)
      (1 + Bfn + Bkn) (max (1 + Bfa) (1 + Bfn + Bka)) := by
  refine amhpE_decCall hf hpreC hs ?_
  intro s hs0 hP vs hvs callee v st hR hsh
  obtain ⟨Γ, p, hG, hp, hA⟩ := hP
  have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    (Frames.G_locFree hH s _ _).mpr hG
  obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
  obtain ⟨Γ', p0, p', hcore, hq⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
    ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hargsOK⟩ hpre
  have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
  subst e0
  refine hk.pre fun t _ ht => by
    subst ht
    exact ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
      (Frames.ptrsOf_congr rfl).trans hcore.2.1,
      hAux s st callee Γ p0 Γ' p' vs v hsh hG hA hvs hargsOK hcore hq⟩

private theorem amhpE_seq_callD_S (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {Bf Bkn Bka : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f (fun _ _ => True) Bf)
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hAux : ∀ (s st : State σ) (callee : Lcs) Γ p Γ' p' (vs : List (ValueHOL 64)) (v : ValueHOL 64),
      G guestC (Hooks.guestHooksR (σ := σ)) Γ s → Aux s Γ p → evs s args = some vs → ArgsOK guestC Γ p sg.params vs →
      SumCore guestC (Hooks.guestHooksR (σ := σ)) sg
        (fun a => ProtCell guestC Γ a ∧ PW vs (callEntryStateHOLFinite s callee) Γ a) Γ
        (callEntryStateHOLFinite s callee) vs (.returned v) st Γ' p p' →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ' →
      Aux' { st with locals := s.locals } Γ' p')
    (hk : AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bkn Bka) :
    AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (.seq (callD f args) k)
      (1 + Bf + Bkn) (1 + Bf + Bka) := by
  have hfA := amhpE_of_sumSpecA hs hf (fun _ _ _ => trivial)
  refine (amhpE_seq (R := PGt guestC (Hooks.guestHooksR (σ := σ)) Aux')
    (amhpE_callD hfA fun s hs0 hP vs hvs callee => by
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩)
    (hoare_callD hs fun s hs0 hP vs hvs callee v st hR _ _ => by
      obtain ⟨Γ, p, hG, hp, hA⟩ := hP
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
        (Frames.G_locFree hH s _ _).mpr hG
      obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
      obtain ⟨Γ', p0, p', hcore, hq⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
        ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hargsOK⟩ hpre
      have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
      subst e0
      exact ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hcore.2.1,
        hAux s st callee Γ p0 Γ' p' vs v hG hA hvs hargsOK hcore hq⟩)
    hk).mono le_rfl (by omega)

private theorem amhpE_dec_G (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64} {Bn Ba : Nat}
    (hAux : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ v, ev s e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      Aux' (setVarHOLFinite x v s) Γ p)
    (hk : AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bn Ba) :
    AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (.dec x sh e k) Bn Ba :=
  amhpE_dec fun s hs0 ⟨Γ, p, hG, hp, hA⟩ v hv hsh =>
    hk.pre fun t _ ht => by
      subst ht
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        hAux s hs0 Γ p hG hp hA v hv hsh⟩

private theorem amhpE_of_sumSpecA_P {C : Cfg} {H : Hooks σ} {f : MlS} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx C H f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {B : Nat}
    (hc : Inv.CalleeCostP σ guestCtx f PreC B) :
    AmortCalleeHpE σ guestCtx f
      (fun vs s => PreC vs s ∧ ∃ Γ p, G C H Γ s ∧ ptrsOf s = some p ∧ ArgsOK C Γ p sg.params vs ∧ Pre vs s Γ) B B := by
  intro vs body callee rs hl s hctx ⟨hloc, ⟨hpreC, hpre⟩, hne⟩ hg
  have hc1 := hc vs body callee rs hl s hctx ⟨hloc, hpreC⟩ hg
  refine ⟨fun hNE => ?_, fun _ => by omega⟩
  cases hr : (evaluateHOLFiniteState s body).1 with
  | none => exact absurd hr hne
  | some rv =>
    rw [hr] at hNE hg
    have hna : ¬ Abortive rv := by
      cases rv with
      | returned _ => simp [Abortive]
      | exception eid _ =>
        simp only [IsNormOrEvm] at hNE; subst hNE; simp [Abortive, nmEvmErr, trapErr]; decide
      | _ => simp [IsNormOrEvm] at hNE
    obtain ⟨Γ, p, hG, hp, hargs, hP⟩ := hpre
    obtain ⟨Γ', p0, p', hcore, -⟩ := hs vs body callee rs hl s hctx hloc rv hr hg hna Γ hG ⟨p, hp, hargs⟩ hP
    have hp0 : p0 = p := Option.some.inj (hcore.1.symm.trans hp)
    subst hp0
    have hle : hpOf s ≤ hpOf (evaluateHOLFiniteState s body).2 := by
      rw [hpOf_of hp, hpOf_of hcore.2.1]; exact hcore.2.2.1.1
    have hpot := hpPotPure_anti hle
    omega

private theorem amhpE_decCall_SP (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux Aux' : State σ → Gam → Ptrs → Prop}
    {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf Bkn Bka : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpreC : ∀ s, InCtx s guestCtx → PGt guestC (Hooks.guestHooksR (σ := σ)) Aux s →
      ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hAux : ∀ (s st : State σ) (callee : Lcs) Γ p Γ' p' (vs : List (ValueHOL 64)) (v : ValueHOL 64),
      shapeEqHOL (shapeOfHOLExact v) sh = true → G guestC (Hooks.guestHooksR (σ := σ)) Γ s → Aux s Γ p →
      evs s args = some vs → ArgsOK guestC Γ p sg.params vs →
      SumCore guestC (Hooks.guestHooksR (σ := σ)) sg
        (fun a => ProtCell guestC Γ a ∧ PW vs (callEntryStateHOLFinite s callee) Γ a) Γ
        (callEntryStateHOLFinite s callee) vs (.returned v) st Γ' p p' →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ' →
      Aux' (setVarHOLFinite rn v { st with locals := s.locals }) Γ' p')
    (hk : AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux') k Bkn Bka) :
    AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (.decCall rn sh f args k)
      (1 + Bf + Bkn) (1 + Bf + Bka) := by
  have hfA := amhpE_of_sumSpecA_P hs hf
  refine (amhpE_decCall (Bkn := Bkn) (Bka := Bka) hfA ?_ hs ?_).mono le_rfl (by omega)
  · intro s hs0 hP vs hvs callee
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    exact ⟨hpreC s hs0 ⟨Γ, p, hG, hp, hA⟩ vs hvs callee, Γ, p,
      (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩
  · intro s hs0 hP vs hvs callee v st hR hsh
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
      (Frames.G_locFree hH s _ _).mpr hG
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    obtain ⟨Γ', p0, p', hcore, hq⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
      ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hargsOK⟩ hpre
    have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
    subst e0
    refine hk.pre fun t _ ht => by
      rw [ht]
      exact ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hcore.2.1,
        hAux s st callee Γ p0 Γ' p' vs v hsh hG hA hvs hargsOK hcore hq⟩

private theorem amhpE_callD_SP (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux : State σ → Gam → Ptrs → Prop}
    {f : MlS} {args : List (ExpHOL 64)} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpreC : ∀ s, InCtx s guestCtx → PGt guestC (Hooks.guestHooksR (σ := σ)) Aux s →
      ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ) :
    AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (callD f args) (1 + Bf) (1 + Bf) :=
  amhpE_callD (amhpE_of_sumSpecA_P hs hf) fun s hs0 hP vs hvs callee => by
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    exact ⟨hpreC s hs0 ⟨Γ, p, hG, hp, hA⟩ vs hvs callee, Γ, p,
      (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩

private theorem amhpE_callD_S (hH : HooksLawful guestC (Hooks.guestHooksR (σ := σ)))
    {Aux : State σ → Gam → Ptrs → Prop}
    {f : MlS} {args : List (ExpHOL 64)} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hs : SumSpecA σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg Pre PW Q)
    {Bf : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f (fun _ _ => True) Bf)
    (hargs : ∀ s, InCtx s guestCtx → ∀ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s →
      ptrsOf s = some p → Aux s Γ p → ∀ vs, evs s args = some vs → ∀ callee,
        ArgsOK guestC Γ p sg.params vs ∧ Pre vs (callEntryStateHOLFinite s callee) Γ) :
    AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) Aux) (callD f args) (1 + Bf) (1 + Bf) :=
  amhpE_callD (amhpE_of_sumSpecA hs hf (fun _ _ _ => trivial)) fun s hs0 hP vs hvs callee => by
    obtain ⟨Γ, p, hG, hp, hA⟩ := hP
    obtain ⟨hargsOK, hpre⟩ := hargs s hs0 Γ p hG hp hA vs hvs callee
    exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, hargsOK, hpre⟩

/-- Normal amortized cost of `op_sload` (`≈ 1.62T`, **below `DearG.bCreateG`**!). -/
private def oslIteBn : Nat := max (1 + 0) ((1 + 0) + (1 + M6.WarmDelegG.bWskG))
private def oslIteBa : Nat := max (1 + 0) (max (1 + 0) ((1 + 0) + (1 + M6.WarmDelegG.bWskG)))
def oslBnFast : Nat :=
  1 + 0 + (1 + bTb + (1 + M6.WarmDelegG.bIwskG + (oslIteBn + (1 + gsBnFast + oslSufBFast))))
private def oslBaFast : Nat :=
  1 + 0 + (1 + bTb + (1 + M6.WarmDelegG.bIwskG + max oslIteBa (oslIteBn + max (1 + Band3.gsB) (1 + gsBnFast + oslSufBFast))))
private theorem oslBaFast_le : oslBaFast ≤ Band3.oslBFast := by
  have hgs : gsBnFast ≤ Band3.gsB := by decide +kernel
  have hiw : M6.WarmDelegG.bIwskG ≤ Band3.bIwFast := by decide +kernel
  have hwsk : M6.WarmDelegG.bWskG ≤ Band3.bWskFast := by decide +kernel
  unfold oslBaFast oslIteBa oslIteBn Band3.oslBFast; omega

theorem oslBnFast_le_oslBFast : oslBnFast ≤ Band3.oslBFast := by
  decide +kernel

theorem osl_amhpE {M : Nat}
    (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHpE σ guestCtx (nm "op_sload")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (Frames.sg0 []).params vs ∧
        Frames.PreOpX guestC tEV tCK Frames.GP Frames.GR M vs s Γ)
      oslBnFast Band3.oslBFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hGS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage")
      Band3.gsSig Stor3.gsCaps :=
    Stor3.csumm_gs_R MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hOslSufMono : hpMonoB hpMonoNames oslSuf = true := by decide_cbv
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := lookupCode_gen code_osl hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, hpre⟩, _⟩ hg
  have main : AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL []))
      oslBody oslBnFast Band3.oslBFast := by
    refine AmortHpE.mono (Bn := oslBnFast) (Ba := oslBaFast) ?_ le_rfl oslBaFast_le
    unfold oslBody oslBnFast oslBaFast oslIteBn oslIteBa
    refine amhpE_decCall_S hH (Aux' := AuxL []) cs_pop
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "stack_pop") (B := 0) rfl))
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_stop hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_stop (gw_nil rfl) hcore _ rfl rfl (by simp)) ?_
    refine amhpE_dec_G hH (Aux' := AuxL [(nm "key", 32)]) ?_ ?_
    · intro s _ Γ p hG hp hA v hv _
      have hG' := hG
      obtain ⟨-, -, -, -, -, -, hGl, -⟩ := hG
      obtain ⟨w, hw⟩ : ∃ w, gword s (nm "evm_key_buf") = some w := by
        obtain ⟨u, hu, -⟩ := hGl (nm "evm_key_buf") (.ptr tB32) gt_evm_key_buf; exact ⟨u, hu⟩
      have hl := Frames.gword_some hw
      have hv' : s.globals.lookup (nm "evm_key_buf") = some v := hv
      rw [hl] at hv'; cases hv'
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_singleton] at hq; subst hq
      exact ⟨w, lk_set_self _ _ _, key_bufOK' hG' hp hw⟩
    refine amhpE_seq_callD_S hH (Aux' := AuxL [(nm "key", 32)]) cs_tb
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "u256_to_be32") (B := bTb) rfl))
      (fun s _ Γ p _ _ hA vs hvs _ => by
        obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp); exact ⟨argsOK_any_buf rfl hAl hb hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine amhpE_dec_G hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)]) ?_ ?_
    · intro s _ Γ p hG hp hA v hv _
      obtain ⟨T, rfl, hT⟩ := tgt_eval hA.1 hv
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl
      · obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp)
        exact ⟨A, by rw [lk_set_ne _ _ (by decide)]; exact hAl, hb⟩
      · exact ⟨T, lk_set_self _ _ _, hT⟩
    refine amhpE_decCall_SP hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      cs_iw M6.WarmDelegG.is_warm_storage_key_cost_G
      (fun s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs cal => by
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
          (Frames.G_locFree hH s _ _).mpr hG
        exact ⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp,
          hargs_any (by simp [M6.WarmDelegG.iwskSig]) rfl hvs,
          skCaps_reqOK_w hGe (Frames.jrNZ_congr rfl hA.1.1)⟩)
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_iw hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_iw (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact Band3.lk_sv (by decide) _ _ _)) ?_
    have hCg := fun (n : Nat) => amhpE_callD_S hH (Aux := AuxL [(nm "key", 32), (nm "target", 20)])
      (args := [cw n]) cs_cg
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "charge_gas") (B := 0) rfl))
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_cg hG hA⟩)
    have hCgH : ∀ n : Nat, Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
        (callD (nm "charge_gas") [cw n])
        (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]) t) :=
      fun n => hoare_callD_S hH cs_cg
        (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_cg hG hA⟩)
        (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
          auxL_core hH hG hA hargsOK capOK_cg (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl))
    have hWsk := amhpE_callD_SP hH (Aux := AuxL [(nm "key", 32), (nm "target", 20)])
      (args := [lv (nm "target"), lv (nm "key")]) cs_wsk
      M6.WarmDelegG.warm_storage_key_cost_G
      (fun s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs cal => by
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
          (Frames.G_locFree hH s _ _).mpr hG
        exact ⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp,
          hargs_any (by simp [M6.GetAcctG.gcSig]) rfl hvs,
          gcCaps_reqOK_w hGe (Frames.jrNZ_congr rfl hA.1.1)⟩)
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_wsk hG hA⟩)
    have hWskH : Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
        (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")])
        (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]) t) :=
      hoare_callD_S hH cs_wsk
        (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_wsk hG hA⟩)
        (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
          auxL_core hH hG hA hargsOK capOK_wsk (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl))
    have hIteA := amhpE_ite (c := .cmp .notEqual (lv (nm "warm")) (cw 0)) ((hCg 100).pre fun _ _ h => h.1)
      ((amhpE_seq (hCg 2100) (hCgH 2100) hWsk).pre fun _ _ h => h.1)
    have hIteH : Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
        (.ite (.cmp .notEqual (lv (nm "warm")) (cw 0)) (callD (nm "charge_gas") [cw 100])
          (.seq (callD (nm "charge_gas") [cw 2100]) (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")])))
        (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]) t) :=
      Spec.hoare_ite (Spec.hoare_pre (hCgH 100) fun _ _ h => h.1)
        (Spec.hoare_pre (Spec.hoare_seq (hCgH 2100) (fun _ _ _ hr _ _ h => absurd h hr)
          (Spec.hoare_pre hWskH fun _ _ h => h rfl)) fun _ _ h => h.1)
    refine amhpE_seq hIteA hIteH ?_
    unfold CSumm at hGS
    refine amhpE_decCall (gs_amhpE hGT) ?_ hGS ?_
    · intro s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs _
      obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        argsOK_buf_any rfl hAl hb hvs, Frames.jrNZ_congr (s := s) rfl hA.1.1⟩
    · intro s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs callee v st hR _
      obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
        (Frames.G_locFree hH s _ _).mpr hG
      have hreq : ReqOK Stor3.gsCaps (callEntryStateHOLFinite s callee) Γ :=
        reqOK_evsk (by unfold Stor3.gsCaps; decide) hGe (opA_congr rfl rfl hA.1)
      obtain ⟨Γ', _, _, hcore, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
        ⟨p, (Frames.ptrsOf_congr rfl).trans hp, argsOK_buf_any rfl hAl hb hvs⟩ hreq
      have hHpSt : HpState st := hpState_of_G hcore.2.2.2.2.2.1
      exact amhpE_of_hpMono (Inv.costP_of_cost Band3.oslSuf_cost_fast) hOslSufMono
        fun t _ ht => by subst ht; exact hpState_congr_glob rfl hHpSt
  exact main s hs ⟨Γ, p, hG, hp, opA_init hp hpre, by simp⟩ hg

private theorem pgt_store12 {e1 : ExpHOL 64}
    (hw1 : ∀ s : State σ, ∀ v, ev s e1 = some v → ∃ x : BitVec 64, v = .val (.word x)) :
    Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
      (.store Band3.evR e1)
      (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]) t) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  refine Spec.hoare_store fun s _ ⟨Γ, p, hG, hp, hA⟩ a v mem ha hv hmem _ => ?_
  obtain ⟨hJ, oe, om, hoe, hoet, hoeg, hom, homt, homsz, hrd14, hbuf4⟩ := hA.1
  obtain ⟨p0, hp0, hord, hL, -⟩ := id hG
  obtain ⟨w, c, hw, hc, rfl⟩ := Spec.ev_add2_inv (a := .var .global (nm "ev")) (b := cw 0x60) ha
  rw [ev_cw] at hc; cases hc
  have hwe : w = oe.base := Option.some.inj ((Frames.gword_of hw).symm.trans hoeg)
  subst hwe
  obtain ⟨x, rfl⟩ := hw1 s v hv
  simp only [flattenHOL] at hmem
  obtain ⟨-, rfl⟩ := Spec.stores_one hmem
  have hsc := Stor3.sumCore_store12 hF (t := { s with memory := Frames.upd s.memory (oe.base + BitVec.ofNat 64 96) x })
    (vs := []) (PW := fun _ => False) hG hp hoe hoet rfl rfl rfl rfl
  have hse := Frames.ev_size hF hL hoe hoet
  have hne14 : oe.cell 14 ≠ oe.base + BitVec.ofNat 64 96 :=
    cell_ne hord hL hoe hoe (k := 112) (k' := 96) (by omega) (by omega) (Or.inr (by omega))
  have hneM : om.cell 4 ≠ oe.base + BitVec.ofNat 64 96 :=
    cell_ne hord hL hom hoe (k := 32) (k' := 96) (by omega) (by omega)
      (Or.inl (base_ne_of_ty hL hom hoe (by rcases homt with h | h <;> rw [h, hoet] <;> decide)))
  have hr14 : MemSafe.rd (Frames.upd s.memory (oe.base + BitVec.ofNat 64 96) x) (oe.cell 14) = om.base := by
    rw [Frames.rd_upd, if_neg hne14]; exact hrd14
  have hr4 : MemSafe.rd (Frames.upd s.memory (oe.base + BitVec.ofNat 64 96) x) (om.cell 4) =
      MemSafe.rd s.memory (om.cell 4) := by
    rw [Frames.rd_upd, if_neg hneM]
  refine ⟨Γ, p, hsc.2.2.2.2.2.1, hp,
    ⟨hJ, oe, om, hoe, hoet, hoeg, hom, homt, homsz, hr14, by
      change BufOK guestC Γ p (MemSafe.rd (Frames.upd s.memory (oe.base + BitVec.ofNat 64 96) x) (om.cell 4)).toNat 20
      rw [hr4]; exact hbuf4⟩,
    fun q hq => hA.2 q hq⟩

private theorem hoare_evDriver {f : MlS} {args : List (ExpHOL 64)}
    (hspec : FunSpec σ guestCtx f (fun _ s r t => Good (some r) →
      ∃ e, gword s nmEv = some e ∧ t.globals = s.globals ∧
        ModifiesOnly (fun a => ∃ j ∈ evDriverSlots, a = e + BitVec.ofNat 64 (8 * j)) s.memory t.memory)) :
    Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
      (callD f args)
      (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]) t) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  refine hoare_callD (FunSpec.and hspec (Frames.funSpec_dom _)) ?_
  intro s _ ⟨Γ, p, hG, hp, hA⟩ vs _ callee v st ⟨hR, hd, hbe⟩ _ _
  obtain ⟨e, he, hglob, hmod⟩ := hR (by simp [Good])
  have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    (Frames.G_locFree hH s _ _).mpr hG
  obtain ⟨p0, hp0, hord, hL, -⟩ := id hGe
  obtain ⟨hJ, oe, om, hoe, hoet, hoeg, hom, homt, homsz, hrd14, hbuf4⟩ := hA.1
  have hbe_eq : oe.base = e := Option.some.inj (hoeg.symm.trans he)
  subst hbe_eq
  have hsafe : SafeCells guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee)
      (fun a => ∃ j ∈ evDriverSlots, a = oe.base + BitVec.ofNat 64 (8 * j)) := by
    rintro a ⟨j, hj, rfl⟩
    exact Frames.safe_ev hF hL hoe hoet hj (by simp [Obj.cell])
  have hGt : G guestC (Hooks.guestHooksR (σ := σ)) Γ st :=
    Frames.G_safe hF.hooks hGe hsafe hmod hglob hd hbe
  have hse := Frames.ev_size hF hL hoe hoet
  have hne14 : ¬ (∃ j ∈ evDriverSlots, oe.cell 14 = oe.base + BitVec.ofNat 64 (8 * j)) := by
    rintro ⟨j, hj, h⟩
    have hj' : j ≤ 24 ∧ j ≠ 14 := by simp [evDriverSlots] at hj; omega
    exact cell_ne hord hL hoe hoe (k := 112) (k' := 8 * j) (by omega) (by omega) (Or.inr (by omega)) h
  have hneM : ¬ (∃ j ∈ evDriverSlots, om.cell 4 = oe.base + BitVec.ofNat 64 (8 * j)) := by
    rintro ⟨j, hj, h⟩
    have hj' : j ≤ 24 := by simp [evDriverSlots] at hj; omega
    exact cell_ne hord hL hom hoe (k := 32) (k' := 8 * j) (by omega) (by omega)
      (Or.inl (base_ne_of_ty hL hom hoe (by rcases homt with h' | h' <;> rw [h', hoet] <;> decide))) h
  have hr14 : MemSafe.rd st.memory (oe.cell 14) = om.base := by
    unfold MemSafe.rd; rw [hmod (oe.cell 14) hne14]; exact hrd14
  have hr4 : MemSafe.rd st.memory (om.cell 4) = MemSafe.rd s.memory (om.cell 4) := by
    unfold MemSafe.rd; rw [hmod (om.cell 4) hneM]; rfl
  refine ⟨Γ, p, (Frames.G_locFree hH st _ _).mpr hGt, (Frames.ptrsOf_congr hglob).trans hp,
    ⟨Frames.jrNZ_congr hglob hJ, oe, om, hoe, hoet,
      by unfold gword; dsimp only; rw [hglob]; exact hoeg,
      hom, homt, homsz, hr14, by rw [hr4]; exact hbuf4⟩,
    fun q hq => hA.2 q hq⟩

private def ossSufBG : Nat :=
  1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 +
    (max 0 0 + (max (max 0 0 + (max 0 0 + max 0 0)) 0 +
      (max 0 0 + (max (1 + 1 + 0) 0 + ((1 + 0 + 0) + ((1 + 1 + 0) +
        ((1 + M6.WarmDelegG.bSetStorG + 0) + ((1 + 0 + 0) + 0)))))))))))))

private theorem ossSuf_costP_G :
    Inv.CostP σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
      Band3.ossSuf ossSufBG := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have csEq : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "u256_eq") ⟨[.any, .any], [], [], false⟩ [] :=
    ctab% Rec.tab26_guestR
  have csZ : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "u256_is_zero") ⟨[.any], [], [], false⟩ [] :=
    ctab% Rec.tab26_guestR
  have hCrDrv : FunSpec σ guestCtx (nm "credit_state_gas_refund") (fun _ s r t => Good (some r) →
      ∃ e, gword s nmEv = some e ∧ t.globals = s.globals ∧
        ModifiesOnly (fun a => ∃ j ∈ evDriverSlots, a = e + BitVec.ofNat 64 (8 * j)) s.memory t.memory) :=
    FunSpec.mono (Frames.credit_spec guestCtx_code) fun _ s _ t h hg => by
      obtain ⟨e, a, -, he, -, hglob, hm⟩ := h hg
      refine ⟨e, he, hglob, ?_⟩
      rw [hm]; unfold Frames.creditMem
      refine modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _) ?_ _) ?_ _) ?_ _
      · exact ⟨8, by simp [evDriverSlots], rfl⟩
      · exact ⟨24, by simp [evDriverSlots], rfl⟩
      · exact ⟨9, by simp [evDriverSlots], rfl⟩
  have hCsDrv : FunSpec σ guestCtx (nm "charge_state_gas") (fun _ s r t => Good (some r) →
      ∃ e, gword s nmEv = some e ∧ t.globals = s.globals ∧
        ModifiesOnly (fun a => ∃ j ∈ evDriverSlots, a = e + BitVec.ofNat 64 (8 * j)) s.memory t.memory) :=
    FunSpec.mono (Frames.csg_spec guestCtx_code) fun _ s _ t h hg => by
      obtain ⟨e, a, -, he, hglob, hcase⟩ := h hg
      refine ⟨e, he, hglob, ?_⟩
      rcases hcase with ⟨-, -, hm⟩ | ⟨-, -, -, hm⟩ | ⟨-, -, -, hm⟩
      · rw [hm]
        exact modifiesOnly_upd (modifiesOnly_refl _ _) ⟨9, by simp [evDriverSlots], rfl⟩ _
      · rw [hm]; unfold Frames.csgMem
        refine modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _) ?_ _) ?_ _) ?_ _
        · exact ⟨9, by simp [evDriverSlots], rfl⟩
        · exact ⟨8, by simp [evDriverSlots], rfl⟩
        · exact ⟨24, by simp [evDriverSlots], rfl⟩
      · rw [hm]; exact modifiesOnly_refl _ _
  have hcEq : CalleeCost σ guestCtx (nm "u256_eq") 0 := Wire.calleeCost_guest (f := nm "u256_eq") (B := 0) rfl
  have hcZ : CalleeCost σ guestCtx (nm "u256_is_zero") 0 := Wire.calleeCost_guest (f := nm "u256_is_zero") (B := 0) rfl
  have hcCr : CalleeCost σ guestCtx (nm "credit_state_gas_refund") 1 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hcCg : CalleeCost σ guestCtx (nm "charge_gas") 0 := Wire.calleeCost_guest (f := nm "charge_gas") (B := 0) rfl
  have hcCs : CalleeCost σ guestCtx (nm "charge_state_gas") 1 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hcPc : CalleeCost σ guestCtx (nm "pc_add") 0 := Wire.calleeCost_guest (f := nm "pc_add") (B := 0) rfl
  have hDC0 : ∀ {rn : MlS} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {sg : Sig} {Bk : Nat},
      (rn ≠ nm "key" ∧ rn ≠ nm "target") →
      (∀ p ∈ sg.params, p = .any) → sg.params.length = args.length → sg.gw = [] →
      CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg [] →
      CalleeCost σ guestCtx f 0 →
      Inv.CostP σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)])) k Bk →
      Inv.CostP σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
        (.decCall rn .one f args k) (1 + 0 + Bk) := by
    intro rn f args k sg Bk ⟨hneK, hneT⟩ hpa hlen hgw hcs hcf hk
    refine Band3.costP_decCall_S hH hcs (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcf)
      (fun _ _ _ _ _ _ => trivial)
      (fun _ _ _ _ _ _ _ vs hvs _ => ⟨hargs_any hpa hlen hvs, Band3.reqOK_nil⟩)
      (fun s st _ _ _ _ _ _ v _ hG hA _ hargsOK hcore _ =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil hgw) hcore _ rfl rfl fun q hq => by
          simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
          rcases hq with rfl | rfl
          · exact Band3.lk_sv hneK v st s.locals
          · exact Band3.lk_sv hneT v st s.locals) hk
  have hxsGc : ∀ q ∈ ([(nm "key", 32), (nm "target", 20)] : List (MlS × Nat)), nm "gas_cost" ≠ q.1 := by
    intro q hq; simp only [List.mem_cons, List.not_mem_nil, or_false] at hq; rcases hq with rfl | rfl <;> decide
  have hxsSg : ∀ q ∈ ([(nm "key", 32), (nm "target", 20)] : List (MlS × Nat)), nm "state_gas" ≠ q.1 := by
    intro q hq; simp only [List.mem_cons, List.not_mem_nil, or_false] at hq; rcases hq with rfl | rfl <;> decide
  unfold Band3.ossSuf ossSufBG
  refine hDC0 (by decide) (by simp) rfl rfl csEq hcEq ?_
  refine hDC0 (by decide) (by simp) rfl rfl csEq hcEq ?_
  refine hDC0 (by decide) (by simp) rfl rfl csEq hcEq ?_
  refine hDC0 (by decide) (by simp) rfl rfl csZ hcZ ?_
  refine hDC0 (by decide) (by simp) rfl rfl csZ hcZ ?_
  refine hDC0 (by decide) (by simp) rfl rfl csZ hcZ ?_
  refine Inv.costP_dec fun s _ ⟨Γ, p, hG, hp, hA⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)])) ?_
    (fun t _ ht => by subst ht; exact pgt_setVar hH hxsGc v ⟨Γ, p, hG, hp, hA⟩)
  refine Inv.costP_seq (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    (Spec.hoare_ite (Spec.hoare_assign fun _ _ hP v _ _ _ => pgt_setVar hH hxsGc v hP.1)
      (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
  refine Inv.costP_seq
    (Inv.costP_of_cost (cost_ite (cost_seq (cost_ite (cost_store _ _) cost_skip)
      (cost_seq (cost_ite (cost_store _ _) cost_skip) (cost_ite (cost_store _ _) cost_skip))) cost_skip))
    (Spec.hoare_ite
      (Spec.hoare_pre (Spec.hoare_seq
        (Spec.hoare_ite (Spec.hoare_pre (pgt_store12 fun _ _ hv => by
            obtain ⟨_, _, -, -, rfl⟩ := Frames.ev_op_add_inv hv; exact ⟨_, rfl⟩) fun _ _ h => h.1)
          (Spec.hoare_skip fun _ _ h _ => h.1))
        (fun _ _ _ hr _ _ h => absurd h hr)
        (Spec.hoare_pre (Spec.hoare_seq
          (Spec.hoare_ite (Spec.hoare_pre (pgt_store12 fun _ _ hv => by
              obtain ⟨_, _, -, -, rfl⟩ := Frames.ev_op_sub_inv hv; exact ⟨_, rfl⟩) fun _ _ h => h.1)
            (Spec.hoare_skip fun _ _ h _ => h.1))
          (fun _ _ _ hr _ _ h => absurd h hr)
          (Spec.hoare_pre (Spec.hoare_ite (Spec.hoare_pre (pgt_store12 fun _ _ hv => by
              obtain ⟨_, _, -, -, rfl⟩ := Frames.ev_op_add_inv hv; exact ⟨_, rfl⟩) fun _ _ h => h.1)
            (Spec.hoare_skip fun _ _ h _ => h.1)) fun _ _ h => h rfl)) fun _ _ h => h rfl))
        fun _ _ h => h.1)
      (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
  refine Inv.costP_dec fun s _ ⟨Γ, p, hG, hp, hA⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)])) ?_
    (fun t _ ht => by subst ht; exact pgt_setVar hH hxsSg v ⟨Γ, p, hG, hp, hA⟩)
  refine Inv.costP_seq (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    (Spec.hoare_ite (Spec.hoare_assign fun _ _ hP v _ _ _ => pgt_setVar hH hxsSg v hP.1)
      (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
  refine Inv.costP_seq
    (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) hcCr (fun _ _ _ _ h => by cases h)) cost_skip))
    (Spec.hoare_ite (Spec.hoare_pre (hoare_evDriver hCrDrv) fun _ _ h => h.1)
      (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
  refine Inv.costP_seq (Inv.costP_of_cost (cost_call (Bh := 0) hcCg (fun _ _ _ _ h => by cases h)))
    (hoare_callD_S hH cs_cg
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_cg hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore _ =>
        auxL_core hH hG hA hargsOK capOK_cg (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl))) ?_
  refine Inv.costP_seq (Inv.costP_of_cost (cost_call (Bh := 0) hcCs (fun _ _ _ _ h => by cases h)))
    (hoare_evDriver hCsDrv) ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) hcPc (fun _ _ _ _ h => by cases h)) (cost_return _)))
  refine Inv.costP_callD M6.WarmDelegG.set_storage_cost_G ?_
  intro s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs cal
  obtain ⟨a1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  obtain ⟨T, hTl, hTb⟩ := hA.2 (nm "target", 20) (by simp)
  rw [ev_lv, hTl] at h1; cases h1
  refine ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, ?_, gaCaps_reqOK_w⟩
  refine ⟨rfl, fun i pt w hpt hw => ?_⟩
  rcases i with _ | _ | _ | i
  · simp only [M6.WarmDelegG.ssCostSig, List.getElem?_cons_zero, Option.some.injEq] at hpt hw
    subst hpt hw; exact ⟨T, rfl, hTb⟩
  · simp only [M6.WarmDelegG.ssCostSig, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
    subst hpt; trivial
  · simp only [M6.WarmDelegG.ssCostSig, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
    subst hpt; trivial
  · simp [M6.WarmDelegG.ssCostSig] at hpt

/-- Normal amortized cost of `op_sstore` (`≈ 3.70T < 98 * 38.65B = 3.79T`)! -/
private def ossTailBn : Nat := 1 + gsoBnFast + (1 + gsBnFast + ossSufBG)
private def ossTailBa : Nat := max (1 + Band3.gsoB) (1 + gsoBnFast + max (1 + Band3.gsB) (1 + gsBnFast + ossSufBG))
def ossBnFast : Nat :=
  1 + 0 + (1 + 0 + (1 + 0 + (1 + bTb + (1 + M6.WarmDelegG.bIwskG + (0 + (1 + 0 + (1 + 0 + (1 + 0 +
    (max (1 + M6.WarmDelegG.bWskG) 0 + ossTailBn)))))))))
private def ossBaFast : Nat :=
  1 + 0 + (1 + 0 + (1 + 0 + (1 + bTb + (1 + M6.WarmDelegG.bIwskG + max 0 (0 + (1 + 0 + (1 + 0 + (1 + 0 +
    max (max (1 + M6.WarmDelegG.bWskG) 0) (max (1 + M6.WarmDelegG.bWskG) 0 + ossTailBa)))))))))
private theorem ossBaFast_le : ossBaFast ≤ Band3.ossBFast := by
  have hgso : gsoBnFast ≤ Band3.gsoB := by decide +kernel
  have hgs : gsBnFast ≤ Band3.gsB := by decide +kernel
  have hiw : M6.WarmDelegG.bIwskG ≤ Band3.bIwFast := by decide +kernel
  have hwsk : M6.WarmDelegG.bWskG ≤ Band3.bWskFast := by decide +kernel
  have hsuf : ossSufBG ≤ Band3.ossSufBFast := by decide +kernel
  unfold ossBaFast ossTailBa Band3.ossBFast; omega

theorem ossBnFast_le_ossBFast : ossBnFast ≤ Band3.ossBFast := by
  decide +kernel

theorem oss_amhpE {M : Nat}
    (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHpE σ guestCtx (nm "op_sstore")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (Frames.sg0 []).params vs ∧
        Frames.PreOpX guestC tEV tCK Frames.GP Frames.GR M vs s Γ)
      ossBnFast Band3.ossBFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hGSO : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage_original")
      Band3.gsoSig Band3.rpsrCaps :=
    Stor3.csumm_gso_R MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hGS : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_storage")
      Band3.gsSig Stor3.gsCaps :=
    Stor3.csumm_gs_R MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hOssSufMono : hpMonoB hpMonoNames ossSuf = true := by decide_cbv
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := lookupCode_gen code_oss hl
  rintro s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, hpre⟩, _⟩ hg
  have main : AmortHpE σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL []))
      ossBody ossBnFast Band3.ossBFast := by
    refine AmortHpE.mono (Bn := ossBnFast) (Ba := ossBaFast) ?_ le_rfl ossBaFast_le
    unfold ossBody ossBnFast ossBaFast ossTailBn ossTailBa
    refine amhpE_seq_callD_S hH (Aux' := AuxL []) cs_rns
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "require_not_static") (B := 0) rfl))
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine amhpE_decCall_S hH (Aux' := AuxL []) cs_pop
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "stack_pop") (B := 0) rfl))
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_stop hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_stop (gw_nil rfl) hcore _ rfl rfl (by simp)) ?_
    refine amhpE_decCall_S hH (Aux' := AuxL []) cs_pop
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "stack_pop") (B := 0) rfl))
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_stop hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_stop (gw_nil rfl) hcore _ rfl rfl (by simp)) ?_
    refine amhpE_dec_G hH (Aux' := AuxL [(nm "key", 32)]) ?_ ?_
    · intro s _ Γ p hG hp hA v hv _
      have hG' := hG
      obtain ⟨-, -, -, -, -, -, hGl, -⟩ := hG
      obtain ⟨w, hw⟩ : ∃ w, gword s (nm "evm_key_buf") = some w := by
        obtain ⟨u, hu, -⟩ := hGl (nm "evm_key_buf") (.ptr tB32) gt_evm_key_buf; exact ⟨u, hu⟩
      have hl := Frames.gword_some hw
      have hv' : s.globals.lookup (nm "evm_key_buf") = some v := hv
      rw [hl] at hv'; cases hv'
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_singleton] at hq; subst hq
      exact ⟨w, lk_set_self _ _ _, key_bufOK' hG' hp hw⟩
    refine amhpE_seq_callD_S hH (Aux' := AuxL [(nm "key", 32)]) cs_tb
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "u256_to_be32") (B := bTb) rfl))
      (fun s _ Γ p _ _ hA vs hvs _ => by
        obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp); exact ⟨argsOK_any_buf rfl hAl hb hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine amhpE_dec_G hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)]) ?_ ?_
    · intro s _ Γ p hG hp hA v hv _
      obtain ⟨T, rfl, hT⟩ := tgt_eval hA.1 hv
      refine ⟨opA_congr rfl rfl hA.1, fun q hq => ?_⟩
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl
      · obtain ⟨A, hAl, hb⟩ := hA.2 (nm "key", 32) (by simp)
        exact ⟨A, by rw [lk_set_ne _ _ (by decide)]; exact hAl, hb⟩
      · exact ⟨T, lk_set_self _ _ _, hT⟩
    refine amhpE_decCall_SP hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      cs_iw M6.WarmDelegG.is_warm_storage_key_cost_G
      (fun s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs cal => by
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
          (Frames.G_locFree hH s _ _).mpr hG
        exact ⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp,
          hargs_any (by simp [M6.WarmDelegG.iwskSig]) rfl hvs,
          skCaps_reqOK_w hGe (Frames.jrNZ_congr rfl hA.1.1)⟩)
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_iw hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_iw (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact Band3.lk_sv (by decide) _ _ _)) ?_
    have hxs : ∀ q ∈ ([(nm "key", 32), (nm "target", 20)] : List (MlS × Nat)),
        nm "access_cost" ≠ q.1 := by
      intro q hq; simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl <;> decide
    refine amhpE_dec_G hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      (fun _ _ _ _ _ _ hA v _ _ => auxL_setVar hxs v hA) ?_
    refine amhpE_seq
      ((amhpE_ite amhpE_assign_local amhpE_skip).mono (by decide) (by decide))
      (hoare_ite (Spec.hoare_assign (fun s _ hP v hv _ _ => pgt_setVar hH hxs v hP.1))
        (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
    refine amhpE_decCall_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      cs_max (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "max") (B := 0) rfl))
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact Band3.lk_sv (by decide) _ _ _)) ?_
    refine amhpE_seq_callD_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      cs_chk (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "check_gas") (B := 0) rfl))
      (fun s _ Γ p _ _ _ vs hvs _ => ⟨hargs_any (by simp) rfl hvs, Band3.reqOK_nil⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_nil (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    refine amhpE_seq_callD_S hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)])
      cs_cg (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "charge_gas") (B := 0) rfl))
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_cg hG hA⟩)
      (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_cg (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl)) ?_
    have hWsk := amhpE_callD_SP hH (Aux := AuxL [(nm "key", 32), (nm "target", 20)])
      (args := [lv (nm "target"), lv (nm "key")]) cs_wsk
      M6.WarmDelegG.warm_storage_key_cost_G
      (fun s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs cal => by
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
          (Frames.G_locFree hH s _ _).mpr hG
        exact ⟨Γ, p, hGe, (Frames.ptrsOf_congr rfl).trans hp,
          hargs_any (by simp [M6.GetAcctG.gcSig]) rfl hvs,
          gcCaps_reqOK_w hGe (Frames.jrNZ_congr rfl hA.1.1)⟩)
      (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_wsk hG hA⟩)
    have hWskH : Hoare σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]))
        (callD (nm "warm_storage_key") [lv (nm "target"), lv (nm "key")])
        (fun r t => r = none → PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)]) t) :=
      hoare_callD_S hH cs_wsk
        (fun s _ Γ p hG _ hA vs hvs _ => ⟨hargs_any (by simp) rfl hvs, reqOK_ent hH evsk_wsk hG hA⟩)
        (fun s st callee Γ p Γ' p' vs v hG hA hvs hargsOK hcore hq =>
          auxL_core hH hG hA hargsOK capOK_wsk (gw_nil rfl) hcore _ rfl rfl (fun _ _ => rfl))
    refine amhpE_seq
      (amhpE_ite (hWsk.pre fun _ _ h => h.1) amhpE_skip)
      (hoare_ite (hoare_pre hWskH fun _ _ h => h.1) (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
    refine amhpE_decCall_SA hH (Aux' := AuxL [(nm "key", 32), (nm "target", 20)]) hGSO
      (gso_amhpE hGT)
      (fun s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs _ => by
        obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
        exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
          argsOK_buf_any rfl hAl hb hvs⟩)
      (fun s _ Γ p _ _ hA vs hvs _ => by
        obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
        exact ⟨argsOK_buf_any rfl hAl hb hvs, reqOK_anyG rpsrCaps_any⟩)
      (fun s st callee Γ p Γ' p' vs v hsh hG hA hvs hargsOK hcore hq =>
        auxL_core hH hG hA hargsOK capOK_rpsr (gw_nil rfl) hcore _ rfl rfl
          (fun q hq => by
            simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
            rcases hq with rfl | rfl <;> exact Band3.lk_sv (by decide) _ _ _)) ?_
    unfold CSumm at hGS
    refine amhpE_decCall (gs_amhpE hGT) ?_ hGS ?_
    · intro s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs _
      obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
      exact ⟨Γ, p, (Frames.G_locFree hH s _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp,
        argsOK_buf_any rfl hAl hb hvs, Frames.jrNZ_congr (s := s) rfl hA.1.1⟩
    · intro s _ ⟨Γ, p, hG, hp, hA⟩ vs hvs callee v st hR _
      obtain ⟨A, hAl, hb⟩ := hA.2 (nm "target", 20) (by simp)
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
        (Frames.G_locFree hH s _ _).mpr hG
      have hreq : ReqOK Stor3.gsCaps (callEntryStateHOLFinite s callee) Γ :=
        reqOK_evsk (by unfold Stor3.gsCaps; decide) hGe (opA_congr rfl rfl hA.1)
      obtain ⟨Γ', p0, p', hcore, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ hGe
        ⟨p, (Frames.ptrsOf_congr rfl).trans hp, argsOK_buf_any rfl hAl hb hvs⟩ hreq
      have e0 : p0 = p := Option.some.inj (hcore.1.symm.trans ((Frames.ptrsOf_congr rfl).trans hp))
      subst e0
      have hCapGs : CapOK Stor3.gsCaps := by unfold CapOK Stor3.gsCaps rpsrCaps; decide
      have hAuxSt : PGt guestC (Hooks.guestHooksR (σ := σ)) (AuxL [(nm "key", 32), (nm "target", 20)])
          (setVarHOLFinite (nm "current") v { st with locals := s.locals }) :=
        ⟨Γ', p', (Frames.G_locFree hH st _ _).mpr hcore.2.2.2.2.2.1,
          (Frames.ptrsOf_congr rfl).trans hcore.2.1,
          auxL_core hH hG hA (argsOK_buf_any rfl hAl hb hvs) hCapGs (gw_nil rfl) hcore _ rfl rfl
            fun q hq => by
              simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
              rcases hq with rfl | rfl <;> exact Band3.lk_sv (by decide) v st s.locals⟩
      exact (amhpE_of_hpMono ossSuf_costP_G hOssSufMono
        fun t _ ⟨_, _, hGt, _, _⟩ => hpState_of_G hGt).pre fun t _ ht => by subst ht; exact hAuxSt
  exact main s hs ⟨Γ, p, hG, hp, opA_init hp hpre, by simp⟩ hg

#eval ("decBnFast", decBnFast)
#eval ("dwtmBnFast", dwtmBnFast)
#eval ("wstBnFast", wstBnFast)
#eval ("wgsBnFast", wgsBnFast)
#eval ("gsoBnFast", gsoBnFast)
#eval ("gsBnFast", gsBnFast)
#eval ("oslBnFast", oslBnFast)
#eval ("ossBnFast", ossBnFast)
#eval ("DearG.bCreateG", DearG.bCreateG)

end InitECandidate.Solver.Stage4

#print axioms InitECandidate.Solver.Stage4.decRoot_amhp
#print axioms InitECandidate.Solver.Stage4.wst_amhp
#print axioms InitECandidate.Solver.Stage4.wgs_amhp
#print axioms InitECandidate.Solver.Stage4.osl_amhpE
#print axioms InitECandidate.Solver.Stage4.oss_amhpE
