import InitECandidate.Solver.Stage4.WstAmort

/-!
# Charge one exceptional witness step on storage lookup

Specialization of the Stage4.WstAmort witness call chain for the builder.
The weighted loop already bounds the exiting path by its initial potential,
one maximum mode cost, and the final loop tick. Preserve this bound through
both scratch release handlers, the trie, and ws_get_storage. The returning
path retains the original Stage4 cost and heap potential.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Stage4.StorageExit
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

/-! ## 1. Pure-heap amortized `_decode_witness_node_body` (`root_exit`) -/

/-- Normal amortized cost of `_decode_witness_node_body`: `1 + wdC1 + 1 = 6,558,843,045`! -/
def rootReturn : Nat := 1 + Wit.DecFast.wdC1 + 1

private theorem wdRecW_le_32_hpU :
    Wit.MuFast.wdRecW Wit.DecFast.wdC1 Wit.DecFast.wdC2 Wit.DecFast.wdC0 ≤ 32 * hpU_pure := by
  unfold hpU_pure
  decide +kernel

def decExit : Nat :=
  rootReturn + max Wit.DecFast.wdC1 (max Wit.DecFast.wdC2 Wit.DecFast.wdC0) + 1

/-- **Core pure-heap amortization theorem for `_decode_witness_node_body`**. -/
theorem root_exit :
    AmortCalleeHp σ guestCtx (nm "_decode_witness_node_body") (DecPre NdbW) rootReturn decExit := by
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
  refine (Tight2.amhp_seq (B1n := rootReturn) (B1a := decExit) (B2n := 0) (B2a := 0) (R := fun _ => True)
    ?_ (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono (by omega) (by decide +kernel)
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
      hpPotPure t + rootReturn := by
    rw [M6.WdPhiHp.wdPhiHp_of hp0' hloc0 (by decide), Wit.MuFast.wdModeW_1']
    have hw0 : wPot t.memory p.sp p.sp 0 = 0 := by unfold wPot; simp
    unfold hpPotPure rootReturn
    rw [hpOf_of hp0', hw0, Nat.zero_mul, Nat.zero_add]
    omega
  rw [hphi0] at hloop
  refine ⟨fun hN => ?_, fun hA => ?_⟩
  · have h1 := hloop.1 hN
    rwa [← Nat.add_assoc] at h1
  · have h2 := hloop.2 hA
    have hassoc : (evaluateHOLFiniteState t (.while goCond wdLoopBody)).2.clock + (hpPotPure t + rootReturn) +
        max Wit.DecFast.wdC1 (max Wit.DecFast.wdC2 Wit.DecFast.wdC0) + 1 =
        (evaluateHOLFiniteState t (.while goCond wdLoopBody)).2.clock + hpPotPure t +
        (rootReturn + max Wit.DecFast.wdC1 (max Wit.DecFast.wdC2 Wit.DecFast.wdC0) + 1) := by
      simp only [Nat.add_assoc]
    rw [hassoc] at h2
    exact h2

/-! ## 2. Helpers + `dwnm_exit` → `dwn_exit` → `dwtm_exit` → `wst_exit` -/

private theorem amhp_of_hpMono {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B) (hp : hpMonoB hpMonoNames p = true)
    (hHp : ∀ s, InCtx s guestCtx → P s → HpState s) :
    AmortHp σ guestCtx P p B B :=
  Tight2.amhp_of_cost hc fun s hs hP hg _ => (hpMono_prog hp s hs (hHp s hs hP) hg).2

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
private theorem cMemeq23 : CalleeCost σ guestCtx (nm "memeq") 9663676429 := CopyS.memeq_costT
private theorem cMemcpy23 : CalleeCost σ guestCtx (nm "memcpy") 9663676429 := CopyS.memcpy_costT

def dwnmExit : Nat := 1 + decExit + 1

def nodeReturn : Nat := 1 + rootReturn

theorem dwnm_exit :
    AmortCalleeHp σ guestCtx (nm "_decode_witness_node_mpt") Band.DwnmPre nodeReturn dwnmExit := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band.code_dwnm hl
  unfold Band.dwnmBody nodeReturn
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
    (amhp_callA_exc root_exit ?_ (Band.cost_relRaise cScrRel) (relRaise_not_norm "MptErr"))
    (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono (by omega) (by decide +kernel)
  rintro t _ rfl vs' hvs' callee'
  rw [evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hA)
    (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hB)
      (evs_cons (by rw [ev_lv, hl2 _ (by decide) (by decide)]; exact hC) evs_nil))] at hvs'
  cases hvs'
  exact Band.decPre_congr rfl rfl hdec

def dwnReturn : Nat := 1 + 0 + (1 + nodeReturn + (1 + 0 + 0 + 0))
def dwnExitBound : Nat :=
  max (1 + 0) (1 + 0 + max (1 + dwnmExit + (1 + 0 + 0)) (1 + nodeReturn + (1 + 0 + 0 + 0)))

theorem dwn_exit :
    AmortCalleeHp σ guestCtx (nm "_decode_witness_node") (DecPre NdbW) dwnReturn dwnExitBound := by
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
  unfold Band.dwnBody dwnReturn dwnExitBound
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
      (amhp_callA_exc dwnm_exit ?_ (Band.cost_relRaise cScrRel) (relRaise_not_norm "RlpErr"))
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
def dwtmReturn : Nat :=
  1 + 9663676429 + (0 + (1 + 44023414833 + (dwtmMptFailB + (1 + dwnReturn + dwtmTailB))))
def dwtmExitBound : Nat :=
  max (1 + 9663676429) (1 + 9663676429 + max 0 (0 + max (1 + 44023414833)
    (1 + 44023414833 + max dwtmMptFailB (dwtmMptFailB + max (1 + dwnExitBound) (1 + dwnReturn + dwtmTailB)))))

theorem dwtm_exit :
    AmortCalleeHp σ guestCtx (nm "decode_witness_to_mpt") Band.DwPre dwtmReturn dwtmExitBound := by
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
  unfold Band.dwtmBody dwtmReturn dwtmExitBound dwtmMptFailB dwtmTailB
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
  refine Tight2.amhp_decCall dwn_exit ?_ (funSpec_hpMono (f := nm "_decode_witness_node") (by decide_cbv)) ?_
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
def wstReturn : Nat := 1 + Wit.bHtabGet + (0 + (1 + dwtmReturn + wstTailB))
def wstExitBound : Nat :=
  max (1 + Wit.bHtabGet) (1 + Wit.bHtabGet + max 0 (0 + max (1 + dwtmExitBound) (1 + dwtmReturn + wstTailB)))

theorem wst_exit :
    AmortCalleeHp σ guestCtx (nm "ws_storage_trie") (fun _ s => Band.WsW s) wstReturn wstExitBound := by
  have hGetAm := amhp_callee_of_hpMono (σ := σ) (f := nm "htab_get") (Pre := fun _ _ => True) (by decide_cbv) (Inv.calleeCostP_of_calleeCost cHtabGet)
  have hSetTailMono : hpMonoB hpMonoNames
      (.seq (callD (nm "htab_set") [lv (nm "t"), lv (nm "root"), .op .add [lv (nm "node"), cw 1]])
        (.return (lv (nm "node")))) = true := by decide_cbv
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := MemSafe.lookupCode_gen Wit.code_wst hl
  unfold Wit.wstBody wstReturn wstExitBound wstTailB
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
  refine Tight2.amhp_decCall dwtm_exit ?_ (funSpec_hpMono (f := nm "decode_witness_to_mpt") (by decide_cbv)) ?_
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

private theorem amhp_guard {P : State σ → Prop} {c e : ExpHOL 64} {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : AmortHp σ guestCtx P k Bn Ba) :
    AmortHp σ guestCtx P (.seq (.ite c (.return e) .skip) k) Bn Ba := by
  have hite : AmortHp σ guestCtx P (.ite c (.return e) .skip) 0 0 :=
    (Tight2.amhp_ite Tight2.amhp_return Tight2.amhp_skip).mono (by decide) (by decide)
  exact (Tight2.amhp_seq hite
    (Spec.hoare_ite (Spec.hoare_return fun _ _ _ _ _ h => by cases h) (Spec.hoare_skip fun _ _ h _ => h.1))
    hk).mono (by omega) (by omega)

def wgsReturn : Nat :=
  1 + Band3.WsShortFastG.rootPFastG + (1 + 9663676429 + (1 + wstReturn + Band3.WsShortFastG.wgsSufBFast))
def wgsExitBound : Nat :=
  1 + Band3.WsShortFastG.rootPFastG + (1 + 9663676429 + max (1 + wstExitBound) (1 + wstReturn + Band3.WsShortFastG.wgsSufBFast))

theorem wgs_exit (hGT : Types.guestC.GT.lookup (nm "ws") = some (.nptr Types.tWSR)) :
    AmortCalleeHp σ guestCtx (nm "ws_get_storage")
      (fun _ s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p)
      wgsReturn wgsExitBound := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := lookupCode_gen code_wgs hl
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0⟩, _⟩ hg0
  have main : AmortHp σ guestCtx (PGt guestC (Hooks.guestHooksR (σ := σ)) (fun _ _ _ => True))
      wgsBody wgsReturn wgsExitBound := by
    unfold wgsBody wgsReturn wgsExitBound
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
    refine Tight2.amhp_decCall wst_exit ?_ (funSpec_hpMono (f := nm "ws_storage_trie") (by decide_cbv)) ?_
    · intro s _ ⟨Γ, p, hG, _, _⟩ _ _ cal
      exact Wit.witG_of_gt hGT Γ (callEntryStateHOLFinite s cal) ((Frames.G_locFree hH s _ _).mpr hG)
    · intro s _ ⟨Γ, p, hG, _, _⟩ _ _ cal v3 st3 hR3 _
      have hHp3 : HpState st3 := (hR3 (by simp [Good]) (hpState_of_G ((Frames.G_locFree hH s _ _).mpr hG))).1
      exact wgsSuf_amhp.pre fun t _ ht => by subst ht; exact hpState_congr_glob rfl hHp3
  exact main s0 hs0 ⟨Γ0, p0, hG0, hp0, trivial⟩ hg0

end InitECandidate.Solver.Stage4.StorageExit
