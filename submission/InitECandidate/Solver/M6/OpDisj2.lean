import InitECandidate.Solver.M6.OpDisj1
import InitECandidate.Solver.MemSafe.Calls.All
import InitECandidate.Solver.MemSafe.Sc.EcoFinal

/-!
# M6: `CheapOrDrop98` for `op_call`, `op_callcode`, `op_staticcall`, `op_delegatecall`

In all four CALL opcodes, the prefix before `charge_gas(need)` executes only:
- 6 or 7 `stack_pop`s (`0`),
- `to_address_masked` (`42`),
- `u256_is_zero` (`0`, in `op_call`/`op_callcode`),
- `extend_memory_cost2` (`0`),
- `is_warm_address` (`44,023,414,833`),
- `add_sat` (`0`), and `charge_gas` (`0`),
for a total prefix budget `< 45B << B_pre = 300B < 351.11B`.

Once `charge_gas(need)` succeeds (`need ≥ 100`, or `need ≥ 11400` when transferring value),
rebasing the pre-`charge_gas` state `u5` and ghost-subtracting `97#64` from `EV_GAS_LEFT`
(`e + 64`) yields `d' = need - 97 ≥ 3` (or `≥ 2303 = mcgSt + 3`), so the existing
`Calls.oc_k2`, `Calls.cc_k2`, `Calls.sc_k2`, `Calls.dc_k2` apply UNMODIFIED and prove
`Phi t + 98 ≤ Phi s0` (on return) and `Phi t + 98 ≤ Phi s0 + act t` (on `EvmErr`)!
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Stage4

variable {σ : Type}

/-! ## 1. `Calls.KCall` ghost-`Φ` subtraction, rebase, and prefix step helpers -/

/-- Lift `Calls.KCall Γ0 u0 p0 fs Bs d st` to ghost state `u0'` with `d' = d - 97`. -/
theorem calls_kcall_ghostSub {Γ0 : Gam} {u0 st : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} {Bs : List (BitVec 64)} {d : Nat}
    (hG0 : G guestC (Hooks.guestHooksR (σ := σ)) Γ0 u0)
    (hch0 : ChainL guestC tEV tCK Γ0 u0 fs) (hfs : fs = (e, c) :: rest)
    (hle : BitVec.ofNat 64 97 ≤ fld u0.memory e 64)
    (hK : Calls.KCall Γ0 u0 p0 fs Bs d st) (hd : 98 ≤ d) :
    let u0' : State σ := { u0 with memory := Frames.upd u0.memory (e + 64#64) (fld u0.memory e 64 - 97#64) }
    ChainOf u0' fs ∧ act u0' = act u0 ∧ Phi u0' + 97 = Phi u0 ∧
    Calls.KCall Γ0 u0' p0 fs Bs (d - 97) st := by
  obtain ⟨hch', hact', hphi', hbk'⟩ := ghostSub hG0 hch0 hfs hle
  have h97 : (97#64 : BitVec 64).toNat = 97 := rfl
  rw [h97] at hphi'
  obtain ⟨hJ, ⟨Γ1, p1, hrun, hch1, hE1, hB1⟩, hΦ, hact⟩ := hK
  refine ⟨hch', hact', hphi', hJ, ⟨Γ1, p1, ?_, hch1, hE1, hB1⟩, ?_, ?_⟩
  · exact ⟨hrun.1, hrun.2.1, hrun.2.2.1, hrun.2.2.2.1, hrun.2.2.2.2.1, hrun.2.2.2.2.2.1,
      hrun.2.2.2.2.2.2.1, hbk' st hrun.2.2.2.2.2.2.2⟩
  · change Phi st + (d - 97) ≤ Phi { u0 with memory := Frames.upd u0.memory (e + 64#64) (fld u0.memory e 64 - 97#64) }
    omega
  · rcases hact with h | h
    · exact Or.inl (h.trans hact'.symm)
    · refine Or.inr ?_
      change Phi st < Phi { u0 with memory := Frames.upd u0.memory (e + 64#64) (fld u0.memory e 64 - 97#64) }
      omega

/-- Rebase `Calls.KCall Γ0 s0 p0 fs Bs 0 u` to `Calls.KCall Γu u pu fs Bs 0 u`. -/
theorem calls_kcall_rebase {Γ0 : Gam} {s0 u : State σ} {p0 : Ptrs} {fs : List Frame}
    {Bs : List (BitVec 64)} (hu : Calls.KCall Γ0 s0 p0 fs Bs 0 u) :
    ∃ Γu pu, G guestC (Hooks.guestHooksR (σ := σ)) Γu u ∧ ptrsOf u = some pu ∧
      ChainL guestC tEV tCK Γu u fs ∧ Phi u ≤ Phi s0 ∧
      (∀ b ∈ Bs, BufOK guestC Γu pu b.toNat 20) ∧
      Calls.KCall Γu u pu fs Bs 0 u := by
  obtain ⟨hJ, ⟨Γu, pu, hrun, hch, hE, hB⟩, hΦ, _⟩ := hu
  have hGu := hrun.2.2.2.2.2.1
  have hpu := hrun.2.1
  exact ⟨Γu, pu, hGu, hpu, hch, by omega, hB,
    hJ, ⟨Γu, pu, runT_refl hGu hpu, hch, hE, hB⟩, by omega, Or.inl rfl⟩

/-- Convert `Calls.QCall Γ0 u0'` (where `Phi u0' + 97 ≤ Phi s0`) to `CheapOrDrop98`. -/
theorem cd98_of_calls_qcall {Γ0 : Gam} {s0 u0' t : State σ} {ro : Option (PanSemResultExact 64)}
    {B : Nat} (hPhi : Phi u0' + 97 ≤ Phi s0) (hq : Calls.QCall Γ0 u0' ro t) :
    CheapOrDrop98 B s0 ro t := by
  refine ⟨fun v hv => Or.inr ?_, fun v hv => Or.inr ?_⟩
  · obtain ⟨_, _, hstep, -⟩ := hq (.returned v) hv (not_abortive_ret v)
    have hlt := (hstep.1 v rfl).2; omega
  · obtain ⟨_, _, hstep, -⟩ := hq (.exception nmEvmErr v) hv (not_abortive_evm v)
    have hle := (hstep.2 v rfl).2; omega

/-- `Calls.kcall_tab` also returning `act st = act u`. -/
private theorem kcall_tab_act {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} (hfs : fs = (e, c) :: rest) {E : GEnv}
    (hgw : ∀ g ∈ E.gw, g ∈ [Hooks.gJn]) {f : MlS} {sg : Sig} {cs : List Cap} {n : Nat}
    (hok : PlainOKB E f sg cs n) {Bs : List (BitVec 64)} {d : Nat} {u : State σ}
    (hu : Calls.KCall Γ0 s0 p0 fs Bs d u) {vs : List (ValueHOL 64)}
    (hA : ∀ (Γ1 : Gam) (p1 : Ptrs),
      RunT guestC (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 Γ1 u p0 p1 →
      ChainL guestC tEV tCK Γ1 u fs → ChainE GP GR Γ1 u fs →
      (∀ b ∈ Bs, BufOK guestC Γ1 p1 b.toNat 20) → ArgsOK guestC Γ1 p1 sg.params vs)
    {callee : Locs} {r : PanSemResultExact 64} {st : State σ}
    (hR : SumRelX guestC (Hooks.guestHooksR (σ := σ)) sg (fun _ s Γ => ReqOK cs s Γ)
      (fun vs s Γ a => ProtCell guestC Γ a ∧ CapPW cs s Γ a) (fun _ _ _ _ _ _ => True) vs
      (callEntryStateHOLFinite u callee) r st)
    (hfk : st.globals.lookup gFrame = (callEntryStateHOLFinite u callee).globals.lookup gFrame)
    (hg : Good (some r)) (hna : ¬ Abortive r) :
    Calls.KCall Γ0 s0 p0 fs Bs d st ∧
      (∀ j ∈ evProtSlots, j ∉ evKs cs → fld st.memory e (8 * j) = fld u.memory e (8 * j)) ∧
      fld st.memory e 112 = fld u.memory e 112 ∧ act st = act u := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨_, hsgw, hev, hcc, hjo, -, hcs, hks⟩ := hok
  obtain ⟨hJ, ⟨Γ1, p1, hrun, hch, hE, hB⟩, hΦ, hact⟩ := hu
  obtain ⟨o, hevo, -⟩ := gk_head hfs hch
  have hG1 := hrun.2.2.2.2.2.1
  obtain ⟨Γ2, p2, hrun2, hch2, hE2, hΦ2, hJ2, hact2, -, hBuf, hkE, -, hX⟩ := Calls.kc_coreB hF hfs
    (fun g h => hgw g (hsgw g h)) ⟨hev, hcc⟩ hjo (ks := evKs cs)
    (fun k hk => (hks k hk).1)
    (fun j hj hjk => (hks j hjk).2 (ksBad_3 j hj))
    (fun k hk hkx => (hks k hk).2 (ksBad_X k hkx))
    hrun hch hE hJ hR hfk hg hna
    (hA Γ1 p1 hrun hch hE hB)
    (reqOK_cs hG1 hJ hevo hcs)
    (fun a _ hw => capPW_cs (vs := vs) hF ((G_locFree hF.hooks u _ _).mpr hG1) hcs
      (fun k hk => (hks k hk).1) hw)
    (Or.inl ⟨fun h => (hks 8 h).2 (by decide), fun h => (hks 24 h).2 (by decide)⟩)
    (Or.inl ⟨fun h => (hks 18 h).2 (by decide), fun h => (hks 27 h).2 (by decide)⟩)
  refine ⟨⟨hJ2, ⟨Γ2, p2, hrun2, hch2, hE2, fun b hb => hBuf _ _ (hB b hb)⟩, by omega, ?_⟩,
    hkE, hX 14 (by decide), hact2⟩
  rw [hact2]; omega

/-- `stack_pop` preserves `Calls.KCall [] 0`, `act = 1`, and establishes `SP < CAP`. -/
private theorem calls_pop_step {Γ0 : Gam} {s0 u0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hau0 : act u0 = 1)
    (hu : Calls.KCall Γ0 s0 p0 fs [] 0 u0)
    {vs : List (ValueHOL 64)} {body : ProgHOL 64} {callee : Locs} {rs : ShapeHOL}
    {v : ValueHOL 64} {st : State σ}
    (huCtx : InCtx u0 guestCtx)
    (hl : lookupCodeHOLFinite guestCtx.code.lookup (nm "stack_pop") vs = some (body, callee, rs))
    (hvs : evs u0 [] = some vs)
    (hres : evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body = (some (.returned v), st))
    (hsh1 : shapeEqHOL (shapeOfHOLExact v) (shK 4) = true) :
    ∃ ws : List (BitVec 64), ws.length = 4 ∧ v = wv ws ∧
      Calls.KCall Γ0 s0 p0 fs [] 0 { st with locals := u0.locals } ∧
      (fld st.memory e 16).toNat < (fld st.memory e 232).toNat ∧
      act st = 1 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨R, hRf, hstep⟩ := callSem_gE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs false false
    (nm "stack_pop") [] pop_cl
  have hgk := Calls.kcall_gk hu
  have he : u0.globals.lookup Struct.gEv = some (.val (.word e)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs hgk)
  have hR := hRf vs body callee rs hl (callEntryStateHOLFinite u0 callee) huCtx rfl (.returned v) (by rw [hres])
  have hP := Calls.popSpecC (σ := σ) vs body callee rs hl (callEntryStateHOLFinite u0 callee) huCtx rfl (.returned v) (by rw [hres])
  rw [hres] at hR hP; dsimp only at hR hP
  have hk1 := hstep u0 hgk vs hvs callee (.returned v) st hR (by simp [Good]) (not_abortive_ret v)
  obtain ⟨hgl, hcase⟩ := hP (by simp [Good]) ⟨e, 0, 0⟩ he
  rcases hcase with ⟨hr, -⟩ | ⟨v', hr, hsp, hm⟩
  · cases hr
  have hSP := Calls.gk_stk hfs hgk
  obtain ⟨ws, hwl, hv⟩ := eq_wv_of_shapeEq' hsh1
  have hlt16 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by
    have h16 : fld st.memory e 16 = fld u0.memory e 16 - 1 := by
      rw [hm]; exact fld_upd_eq (q := e) (k := 16) _
    have h232 : fld st.memory e 232 = fld u0.memory e 232 := by
      rw [hm]; exact fld_upd_ne (q := e) (k := 16) (k' := 232) _ (off_ne e (by decide) (by decide) (by decide))
    have hsp' : fld u0.memory e 16 ≠ 0 := hsp
    have hne : (fld u0.memory e 16).toNat ≠ 0 := fun h =>
      hsp' (BitVec.eq_of_toNat_eq (by rw [h]; rfl))
    have h1 : (1 : BitVec 64) ≤ fld u0.memory e 16 := by
      rw [BitVec.le_def, show (1 : BitVec 64).toNat = 1 from rfl]; omega
    rw [h16, h232, BitVec.toNat_sub_of_le h1, show (1 : BitVec 64).toNat = 1 from rfl]; omega
  have hact : act st = 1 := by
    obtain ⟨⟨_, Γ1, p1, hrun1, hch1, _⟩, -⟩ := hgk
    obtain ⟨_, _, _, _, oe, oc, _, hord, hL, hfs', he', hc', hoe, hoeb, hoet,
      hoc, hocb, hoct, hse, hsc, hne⟩ := top_objs hF hrun1.2.2.2.2.2.1 hch1
    rw [hfs] at hfs'; cases hfs'; subst hoeb hocb
    have h104 : fld st.memory oe.base 104 = fld u0.memory oe.base 104 := by
      rw [hm]; exact fld_upd_ne (q := oe.base) (k := 16) (k' := 104) _ (off_ne oe.base (by decide) (by decide) (by decide))
    have h32 : fld st.memory oc.base 32 = fld u0.memory oc.base 32 := by
      have hne32 : oc.base + BitVec.ofNat 64 32 ≠ oe.base + BitVec.ofNat 64 16 :=
        cell_ne hord hL hoc hoe (by omega) (by omega) (Or.inl hne.symm)
      rw [hm]
      unfold fld MemSafe.rd Struct.upd
      split_ifs with h <;> first | rfl | exact absurd h hne32 | exact absurd h.symm hne32
    exact (act_keep he' hc' hgl h32 h104).trans hau0
  exact ⟨ws, hwl, hv, Calls.kcall_congr (Calls.kcall_of_gk hk1) rfl rfl rfl rfl, hlt16, hact⟩

/-- Shared `charge_gas(need); K` step on `Calls.KCall`: rebases `u5` and ghost-subtracts `97`! -/
private theorem calls_charge_disj {Γ0 : Gam} {s0 u5 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} {Bs : List (BitVec 64)} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hPh : Phi s0 < 2 ^ 64) (hau5 : act u5 = 1)
    (hu5 : Calls.KCall Γ0 s0 p0 fs Bs 0 u5) {NEED : BitVec 64} (hNge : 100 ≤ NEED.toNat)
    (hevN : ev u5 (lv (nm "need")) = some (.val (.word NEED)))
    {K : ProgHOL 64} {c_used : Nat} (hclk : s0.clock ≤ u5.clock + c_used) (hleC : c_used + 2 ≤ B_pre)
    (hk : ∀ (Γu : Gam) (u5' st6 : State σ) (pu : Ptrs) (_ : Fact (ChainOf u5' fs)),
      Phi u5' < 2 ^ 64 → act u5' = 1 → Phi u5' + 97 ≤ Phi s0 →
      Calls.KCall Γu u5' pu fs Bs (NEED.toNat - 97) st6 →
      st6.locals = u5.locals → NEED.toNat + 1 < 2 ^ 64 →
      st6.memory = chargeMem u5.memory e NEED →
      HoareG σ guestCtx (fun t => t = st6) K (Calls.QCall Γu u5')) :
    InCtx u5 guestCtx → Good (evaluateHOLFiniteState u5 (.seq (callD (nm "charge_gas") [lv (nm "need")]) K)).1 →
      CheapOrDrop98 B_pre s0
        (evaluateHOLFiniteState u5 (.seq (callD (nm "charge_gas") [lv (nm "need")]) K)).1
        (evaluateHOLFiniteState u5 (.seq (callD (nm "charge_gas") [lv (nm "need")]) K)).2 := by
  intro hu5Ctx hg5
  obtain ⟨Γu, pu, hGu, hpu, hchu, hΦu, hBu, hKu⟩ := calls_kcall_rebase hu5
  haveI : Fact (ChainOf u5 fs) := ⟨hchu.chain⟩
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hChgSpec : HoareG σ guestCtx (fun t => t = u5) (callD (nm "charge_gas") [lv (nm "need")])
      (fun ro st6 => ro = none →
        Calls.KCall Γu u5 pu fs Bs NEED.toNat st6 ∧ st6.locals = u5.locals ∧
        NEED.toNat + 1 < 2 ^ 64 ∧ NEED ≤ fld u5.memory e 64 ∧ st6.memory = chargeMem u5.memory e NEED) := by
    refine hoareG_callD
      (FunSpec.and (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec (charge_evSpec guestCtx_code hF)))
        charge_fp) (charge_sumSpec guestCtx_code hF)) ?_ ?_
    · intro s _ hs vs hvs cal v st ⟨⟨hR, hfk⟩, hΦR⟩ _
      subst hs
      rw [evs_cons hevN evs_nil] at hvs; cases hvs
      have hg' : Good (some (.returned v)) := by simp [Good]
      obtain ⟨hJ, ⟨Γ1, p1, hrun1, hch1, hE1, hB1⟩, hΦ0, hact0⟩ := id hKu
      obtain ⟨hb, hΦ1, hact1, hret⟩ := gk_charge hF hfs (Calls.kcall_gk hKu) (evs_cons hevN evs_nil) hR
        (hfk hg' (not_abortive_ret v)) hΦR hg' (not_abortive_ret v)
      obtain ⟨a, hva, hΦa⟩ := hret v rfl
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hva; subst hva
      obtain ⟨oe, hoe, hoeb, hoet⟩ := ev_obj hchu (by rw [hfs]; exact List.mem_cons_self ..)
      have hEvRun : EvRun tEV Γu (callEntryStateHOLFinite s cal) oe :=
        ⟨hoe, hoet, by show gword s nmEv = some oe.base; rw [hoeb]; exact gk_gword hfs (Calls.kcall_gk hKu)⟩
      obtain ⟨Γ', p1', p2', _, _, _, _, e', a', he', hvs', hcase⟩ := hR hg' (not_abortive_ret v) Γu
        ((G_locFree hF.hooks s _ _).mpr hGu) ⟨pu, (ptrsOf_congr rfl).trans hpu,
          argsOK_any (by simp [sg1n]) rfl⟩ ⟨oe, hEvRun⟩
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'; subst hvs'
      have he_eq : e' = e := Option.some.inj ((show gword s nmEv = some e' from he').symm.trans (gk_gword hfs (Calls.kcall_gk hKu)))
      subst he_eq
      rcases hcase with ⟨hbad, -⟩ | ⟨_, hle_cv, hmem_cv⟩
      · cases hbad
      · intro _
        obtain ⟨hJ2, Γ2, p2, hrun2, hch2, hE2⟩ := hb
        have hB2 : ∀ b ∈ Bs, BufOK guestC Γ2 p2 b.toNat 20 := by
          intro b hbB
          exact bufOK_runT hGu hrun2 (hBu b hbB)
        have hK6 : Calls.KCall Γu s pu fs Bs NEED.toNat { st with locals := s.locals } :=
          Calls.kcall_congr ⟨hJ2, ⟨Γ2, p2, hrun2, hch2, hE2, hB2⟩, by omega, Or.inl hact1⟩ rfl rfl rfl rfl
        have hcvlt : NEED.toNat + 1 < 2 ^ 64 := by
          have : Phi st + NEED.toNat = Phi s := hΦa
          have hpos : 1 ≤ Phi st := by
            rw [phi_eq hch2.chain]
            have hlen := length_le_wsum st.memory fs
            rw [hfs] at hlen ⊢; simp only [List.length_cons] at hlen; omega
          omega
        exact ⟨hK6, rfl, hcvlt, hle_cv, hmem_cv⟩
    · intro _ _ _ _ _ _ _ _ _ _ _; exact fun h => by cases h
  refine cd98_seq (c_used := c_used) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    hChgSpec hclk (by omega) ?_ hu5Ctx hg5
  intro st6 hst6 ⟨hK6, hloc6, hNlt, hleN, hmem6⟩ _ hg6
  have hle97 : (97#64 : BitVec 64) ≤ fld u5.memory e 64 := by
    have h1 : (97#64 : BitVec 64) ≤ NEED := by rw [BitVec.le_def]; change 97 ≤ NEED.toNat; omega
    exact BitVec.le_trans h1 hleN
  obtain ⟨hch', hact', hphi', hK6'⟩ := calls_kcall_ghostSub hGu hchu hfs hle97 hK6 (by omega)
  have hQ := hk Γu _ st6 pu ⟨hch'⟩ (by omega) (hact'.trans hau5) (by omega) hK6' hloc6 hNlt hmem6 st6 hst6 rfl hg6
  exact cd98_of_calls_qcall (by omega) hQ

/-! ## 2. Shared `extend_memory_cost2` + `is_warm_address` + `access_cost` prefix -/

/-- Shared prefix across all 4 CALL opcodes:
`x = extend_memory_cost2(in_start, in_size, out_start, out_size);`
`warm = is_warm_address(addrVar);`
`access_cost = 100; if warm == 0 { access_cost = 3000 }; K`.
Costs `≤ 44,023,414,836` ticks (`44.02B`). -/
private theorem call_emc2_warm_ac_disj {Γ0 : Gam} {s0 u0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} {Bs : List (BitVec 64)} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hau0 : act u0 = 1) (hu : Calls.KCall Γ0 s0 p0 fs Bs 0 u0)
    {xs : List (MlS × ValueHOL 64)} (hL : Calls.LocsAre u0.locals xs)
    {a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 : BitVec 64}
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    {addrVar : MlS} {K : ProgHOL 64} {c_used : Nat}
    (hclk : s0.clock ≤ u0.clock + c_used) (hleC : c_used + 600 ≤ B_pre)
    (hk : ∀ (W AC : BitVec 64) (t3 : State σ),
      InCtx t3 guestCtx →
      (AC = 100#64 ∨ AC = 3000#64) →
      Calls.KCall Γ0 s0 p0 fs Bs 0 t3 → act t3 = 1 →
      Calls.Slots e t3.memory u0.memory →
      Calls.LocsAre t3.locals ((nm "access_cost", .val (.word AC)) :: (nm "warm", .val (.word W)) ::
        (nm "x", wv [(emc2F a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 (fld u0.memory e 32)).1,
                     (emc2F a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 (fld u0.memory e 32)).2]) :: xs) →
      s0.clock ≤ t3.clock + (c_used + 600) →
      Good (evaluateHOLFiniteState t3 K).1 →
      CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState t3 K).1 (evaluateHOLFiniteState t3 K).2) :
    InCtx u0 guestCtx →
    Good (evaluateHOLFiniteState u0
      (.decCall (nm "x") (shK 2) (nm "extend_memory_cost2")
          [lv (nm "in_start"), lv (nm "in_size"), lv (nm "out_start"), lv (nm "out_size")]
        (.decCall (nm "warm") .one (nm "is_warm_address") [lv addrVar]
          (.dec (nm "access_cost") .one (cw 100)
            (.seq (.ite (.cmp .equal (lv (nm "warm")) (cw 0))
                (.assign .local (nm "access_cost") (cw 3000)) .skip)
              K))))).1 →
    CheapOrDrop98 B_pre s0
      (evaluateHOLFiniteState u0
        (.decCall (nm "x") (shK 2) (nm "extend_memory_cost2")
            [lv (nm "in_start"), lv (nm "in_size"), lv (nm "out_start"), lv (nm "out_size")]
          (.decCall (nm "warm") .one (nm "is_warm_address") [lv addrVar]
            (.dec (nm "access_cost") .one (cw 100)
              (.seq (.ite (.cmp .equal (lv (nm "warm")) (cw 0))
                  (.assign .local (nm "access_cost") (cw 3000)) .skip)
                K))))).1
      (evaluateHOLFiniteState u0
        (.decCall (nm "x") (shK 2) (nm "extend_memory_cost2")
            [lv (nm "in_start"), lv (nm "in_size"), lv (nm "out_start"), lv (nm "out_size")]
          (.decCall (nm "warm") .one (nm "is_warm_address") [lv addrVar]
            (.dec (nm "access_cost") .one (cw 100)
              (.seq (.ite (.cmp .equal (lv (nm "warm")) (cw 0))
                  (.assign .local (nm "access_cost") (cw 3000)) .skip)
                K))))).2 := by
  intro hu0 hg0
  have hE : u0.globals.lookup Struct.gEv = some (.val (.word e)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs (Calls.kcall_gk hu))
  set cur := fld u0.memory e 32 with hcur
  set XX := emc2F a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 cur with hXX
  -- 1. `x = extend_memory_cost2(...)`
  refine cd98_decCall (c_used := c_used) cost_emc2
    (R := fun v t => v = wv [XX.1, XX.2] ∧ Calls.KCall Γ0 s0 p0 fs Bs 0 t ∧
      Calls.LocsAre t.locals ((nm "x", wv [XX.1, XX.2]) :: xs) ∧
      t.memory = u0.memory ∧ t.globals = u0.globals)
    (fun vs b cal rs v st hl hvs _ hres _ _ => ?_)
    hclk (by omega) ?_ hu0 hg0
  · have hP := pure_emc2 (σ := σ) guestCtx_code vs b cal rs hl
      (callEntryStateHOLFinite u0 cal) hu0 rfl (.returned v)
      (by rw [hres]) (by simp [Good])
    have hdm := memaddrs_preserved (callEntryStateHOLFinite u0 cal) b
    have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u0 cal) b
    rw [hres] at hP hdm hbe; dsimp only at hP hdm hbe
    rw [evs_cons (Calls.la_ev hL l1) (evs_cons (Calls.la_ev hL l2)
      (evs_cons (Calls.la_ev hL l3) (evs_cons (Calls.la_ev hL l4) evs_nil)))] at hvs
    cases hvs
    obtain ⟨hm, hg, v', hv', hRv⟩ := hP
    cases hv'
    have hv := hRv a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 e rfl hE
    exact ⟨hv, Calls.kcall_congr hu hm hg hdm hbe,
      hv ▸ Calls.la_set (s := { st with locals := u0.locals }) hL _ _, hm, hg⟩
  intro vx u1 hu1 ⟨_, hK1, hL1, hm1, hg1⟩ hclk1 hg1'
  have hau1 : act u1 = 1 := (act_congr hm1 hg1).trans hau0
  -- 2. `warm = is_warm_address(addrVar)` (`506` ticks via `M6.WarmDelegG`)
  have hIwaLe : M6.WarmDelegG.bIwaG ≤ 550 := by decide +kernel
  refine cd98_decCallP (c_used := c_used + (1 + 42))
    M6.WarmDelegG.is_warm_address_cost_G
    (fun vs1 cal1 hvs1 => any1_reqOK_gk (Calls.kcall_gk hK1) rfl hvs1 cal1)
    (R := fun v t => ∃ W : BitVec 64, v = .val (.word W) ∧ Calls.KCall Γ0 s0 p0 fs Bs 0 t ∧
      Calls.Slots e t.memory u0.memory ∧ act t = 1 ∧
      Calls.LocsAre t.locals ((nm "warm", .val (.word W)) :: (nm "x", wv [XX.1, XX.2]) :: xs))
    (fun vs b cal rs v st hl hvs _ hres hsh1 _ => ?_)
    hclk1 (by omega) ?_ hu1 hg1'
  · obtain ⟨W, rfl⟩ := val_of_shapeEq_one' hsh1
    have hS := sumSpecA_relX (tabJL_guestR (σ := σ) _ _ _ Calls.iwa_mem)
      vs b cal rs hl (callEntryStateHOLFinite u1 cal) hu1 rfl (.returned (.val (.word W))) (by rw [hres])
    have hfk := Calls.iwa_fp (σ := σ) vs b cal rs hl (callEntryStateHOLFinite u1 cal) hu1 rfl (.returned (.val (.word W))) (by rw [hres])
    rw [hres] at hS hfk; dsimp only at hS hfk
    obtain ⟨hK2, hkE2, hk112, hact2⟩ := kcall_tab_act hfs (fun g h => h) Calls.callE_iwa hK1
      (fun _ _ _ _ _ _ => argsOK_any (by simp [Calls.iwaSg]) (by rw [evs_len hvs]; rfl))
      hS (hfk (by simp [Good]) (not_abortive_ret _)) (by simp [Good]) (not_abortive_ret _)
    have hS2 : Calls.Slots e st.memory u0.memory := by
      intro k hk
      have h0 : fld u1.memory e k = fld u0.memory e k := by rw [hm1]
      rw [← h0]
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hk
      rcases hk with rfl | rfl | rfl | rfl
      · exact hkE2 2 (by simp [evProtSlots]) (fun h => by simp [evKs] at h)
      · exact hkE2 29 (by simp [evProtSlots]) (fun h => by simp [evKs] at h)
      · exact hkE2 4 (by simp [evProtSlots]) (fun h => by simp [evKs] at h)
      · exact hk112
    exact ⟨W, rfl, Calls.kcall_congr hK2 rfl rfl rfl rfl, hS2, hact2.trans hau1,
      Calls.la_set (s := { st with locals := u1.locals }) hL1 _ _⟩
  intro vw u2 hu2 ⟨W, _, hK2, hS2, hau2, hL2⟩ hclk2 hg2
  -- 3. `access_cost = 100; if warm == 0 { access_cost = 3000 }; K`
  refine cd98_dec (fun v hv _ hg3 => ?_) hg2
  rw [ev_cw] at hv; cases hv
  set u2a := setVarHOLFinite (nm "access_cost") (.val (.word 100#64)) u2
  have hLa := Calls.la_set hL2 (nm "access_cost") (.val (.word 100#64))
  have hIteH : HoareG σ guestCtx (fun t => t = u2a)
      (.ite (.cmp .equal (lv (nm "warm")) (cw 0)) (.assign .local (nm "access_cost") (cw 3000)) .skip)
      (fun ro t => ro = none → t.memory = u2.memory ∧ t.globals = u2.globals ∧
        t.memaddrs = u2.memaddrs ∧ t.be = u2.be ∧ ∃ AC : BitVec 64,
        (AC = 100#64 ∨ AC = 3000#64) ∧
        Calls.LocsAre t.locals ((nm "access_cost", .val (.word AC)) :: (nm "warm", .val (.word W)) ::
          (nm "x", wv [XX.1, XX.2]) :: xs)) := by
    refine hoareG_ite ?_ ?_
    · refine hoareG_assign fun t _ ⟨ht, _⟩ w hw _ => ?_
      subst ht; rw [ev_cw] at hw; cases hw
      exact fun _ => ⟨rfl, rfl, rfl, rfl, 3000#64, Or.inr rfl, Calls.la_shadow (Calls.la_set hLa _ _)⟩
    · exact hoareG_skip fun t _ ⟨ht, _⟩ _ => by
        subst ht; exact ⟨rfl, rfl, rfl, rfl, 100#64, Or.inl rfl, hLa⟩
  refine cd98_seq (c_used := c_used + (1 + 42) + (1 + M6.WarmDelegG.bIwaG)) (Ba := 0)
    (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    hIteH hclk2 (by omega) ?_ hu2 hg3
  intro t3 ht3 ⟨hm3, hg3', hd3, hb3, AC, hAC, hL3⟩ hclk3 hg3''
  exact hk W AC t3 ht3 hAC (Calls.kcall_congr hK2 hm3 hg3' hd3 hb3)
    ((act_congr hm3 hg3').trans hau2) (by intro k hk'; rw [hm3]; exact hS2 k hk')
    hL3 (by omega) hg3''

/-- Shared `ocK1b` / `ccK1b` continuation (`transfer_cost` + `add_sat` + `charge_gas(need)`). -/
private theorem call_k1b_disj {Γ0 : Gam} {s0 u3 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} {Bs : List (BitVec 64)} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hPh : Phi s0 < 2 ^ 64) (hau3 : act u3 = 1)
    (hu3 : Calls.KCall Γ0 s0 p0 fs Bs 0 u3)
    {ys : List (MlS × ValueHOL 64)} (hL3 : Calls.LocsAre u3.locals ys)
    {v0 v1 v2 v3 Z AC X0 X1 : BitVec 64}
    (hZ : Z = Struct.isZeroF v0 v1 v2 v3)
    (hAC : AC = 100#64 ∨ AC = 3000#64)
    (lvz : ys.lookup (nm "vz") = some (.val (.word Z)))
    (lac : ys.lookup (nm "access_cost") = some (.val (.word AC)))
    (lx : ys.lookup (nm "x") = some (wv [X0, X1]))
    {K2 : ProgHOL 64} {c_used : Nat} (hclk : s0.clock ≤ u3.clock + c_used) (hleC : c_used + 4 ≤ B_pre)
    (hk : ∀ (Γu : Gam) (u5' st6 : State σ) (pu : Ptrs) (TC NEED : BitVec 64)
      (_ : Fact (ChainOf u5' fs)),
      Phi u5' < 2 ^ 64 → act u5' = 1 → Phi u5' + 97 ≤ Phi s0 →
      Calls.KCall Γu u5' pu fs Bs (NEED.toNat - 97) st6 →
      Calls.LocsAre st6.locals ((nm "need", .val (.word NEED)) :: (nm "transfer_cost", .val (.word TC)) :: ys) →
      X0 ≠ Struct.wMax → (Calls.mcgSt v0 v1 v2 v3).toNat + 3 ≤ NEED.toNat - 97 →
      st6.memory = chargeMem u3.memory e NEED →
      HoareG σ guestCtx (fun t => t = st6) K2 (Calls.QCall Γu u5')) :
    InCtx u3 guestCtx →
    Good (evaluateHOLFiniteState u3
      (.dec (nm "transfer_cost") .one (cw 0)
        (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
            (.assign .local (nm "transfer_cost") (cw 11300)) .skip)
          (.decCall (nm "need") .one (nm "add_sat")
              [.op .add [lv (nm "access_cost"), lv (nm "transfer_cost")], .rfield 0 (lv (nm "x"))]
            (.seq (callD (nm "charge_gas") [lv (nm "need")]) K2))))).1 →
    CheapOrDrop98 B_pre s0
      (evaluateHOLFiniteState u3
        (.dec (nm "transfer_cost") .one (cw 0)
          (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
              (.assign .local (nm "transfer_cost") (cw 11300)) .skip)
            (.decCall (nm "need") .one (nm "add_sat")
                [.op .add [lv (nm "access_cost"), lv (nm "transfer_cost")], .rfield 0 (lv (nm "x"))]
              (.seq (callD (nm "charge_gas") [lv (nm "need")]) K2))))).1
      (evaluateHOLFiniteState u3
        (.dec (nm "transfer_cost") .one (cw 0)
          (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
              (.assign .local (nm "transfer_cost") (cw 11300)) .skip)
            (.decCall (nm "need") .one (nm "add_sat")
                [.op .add [lv (nm "access_cost"), lv (nm "transfer_cost")], .rfield 0 (lv (nm "x"))]
              (.seq (callD (nm "charge_gas") [lv (nm "need")]) K2))))).2 := by
  intro hu3Ctx hg3
  refine cd98_dec (fun v hv _ hg3a => ?_) hg3
  rw [ev_cw] at hv; cases hv
  set u3a := setVarHOLFinite (nm "transfer_cost") (.val (.word 0#64)) u3
  have hLt := Calls.la_set hL3 (nm "transfer_cost") (.val (.word 0#64))
  have hvz : ev u3a (lv (nm "vz")) = some (.val (.word Z)) :=
    Calls.la_ev hLt (Calls.lk_cons_ne (by decide) lvz)
  have hIteT : HoareG σ guestCtx (fun t => t = u3a)
      (.ite (.cmp .equal (lv (nm "vz")) (cw 0)) (.assign .local (nm "transfer_cost") (cw 11300)) .skip)
      (fun ro t => ro = none → t.memory = u3.memory ∧ t.globals = u3.globals ∧
        t.memaddrs = u3.memaddrs ∧ t.be = u3.be ∧ ∃ TC : BitVec 64,
        (TC = if Z = 0 then 11300#64 else 0) ∧
        Calls.LocsAre t.locals ((nm "transfer_cost", .val (.word TC)) :: ys)) := by
    refine hoareG_ite ?_ ?_
    · refine hoareG_assign fun t _ ⟨ht, w, hw, hw0⟩ w' hw' _ => ?_
      subst ht; rw [ev_cw] at hw'; cases hw'
      rw [Struct.cmp_eq_val hvz (ev_cw _ 0)] at hw
      have hZ0 : Z = 0 := by
        by_contra h
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
        split at hw
        · rename_i hz; exact h (of_decide_eq_true hz)
        · exact hw0 hw.symm
      exact fun _ => ⟨rfl, rfl, rfl, rfl, _, by rw [if_pos hZ0], Calls.la_shadow (Calls.la_set hLt _ _)⟩
    · refine hoareG_skip fun t _ ⟨ht, hc⟩ _ => ?_
      subst ht; rw [Struct.cmp_eq_val hvz (ev_cw _ 0)] at hc
      have hZ0 : Z ≠ 0 := fun h => by simp [h] at hc
      exact ⟨rfl, rfl, rfl, rfl, _, by rw [if_neg hZ0]; rfl, hLt⟩
  refine cd98_seq (c_used := c_used) (Ba := 0)
    (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    hIteT hclk (by omega) ?_ hu3Ctx hg3a
  intro t4 ht4 ⟨hm4, hg4, hd4, hb4, TC, hTC, hL4⟩ hclk4 hg4'
  have hk4 : Calls.KCall Γ0 s0 p0 fs Bs 0 t4 := Calls.kcall_congr hu3 hm4 hg4 hd4 hb4
  have hACn : AC.toNat = 100 ∨ AC.toNat = 3000 := by rcases hAC with rfl | rfl <;> decide
  have hTCn : TC.toNat = 0 ∨ TC.toNat = 11300 := by rw [hTC]; split <;> decide
  set NEED := Struct.addSatF (AC + TC) X0 with hNEED
  refine cd98_decCall (c_used := c_used + 0) cost_as
    (R := fun v t => v = .val (.word NEED) ∧ Calls.KCall Γ0 s0 p0 fs Bs 0 t ∧
      Calls.LocsAre t.locals ((nm "need", .val (.word NEED)) :: (nm "transfer_cost", .val (.word TC)) :: ys) ∧
      t.memory = u3.memory ∧ t.globals = u3.globals)
    (fun vs b cal rs v st hl hvs _ hres _ _ => ?_)
    hclk4 (by omega) ?_ ht4 hg4'
  · have hP := Struct.pure_add_sat (σ := σ) guestCtx_code vs b cal rs hl
      (callEntryStateHOLFinite t4 cal) ht4 rfl (.returned v)
      (by rw [hres]) (by simp [Good])
    have hdm := memaddrs_preserved (callEntryStateHOLFinite t4 cal) b
    have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite t4 cal) b
    rw [hres] at hP hdm hbe; dsimp only at hP hdm hbe
    obtain ⟨hm, hg, v1, hv1, hspec⟩ := hP; cases hv1
    have hac4 := Calls.la_ev hL4 (Calls.lk_cons_ne (by decide) lac)
    have htc4 := Calls.la_ev hL4 (x := nm "transfer_cost") (v := .val (.word TC)) rfl
    have hx0 := Struct.ev_wv_word (hL4 (nm "x") (wv [X0, X1]) (Calls.lk_cons_ne (by decide) lx)) (i := 0) (by simp)
    rw [evs_cons (ev_add2 hac4 htc4) (evs_cons hx0 evs_nil)] at hvs; cases hvs
    have hv := hspec _ _ rfl
    exact ⟨hv, Calls.kcall_congr hk4 hm hg hdm hbe,
      hv ▸ Calls.la_set (s := { st with locals := t4.locals }) hL4 _ _, hm.trans hm4, hg.trans hg4⟩
  intro vn u5 hu5 ⟨_, hK5, hL5, hm5, hg5⟩ hclk5 hg5'
  have hACTC : (AC + TC).toNat = AC.toNat + TC.toNat := by
    rw [BitVec.toNat_add]; exact Nat.mod_eq_of_lt (by omega)
  have hNge : 100 ≤ NEED.toNat := by
    have : (AC + TC).toNat ≤ NEED.toNat := by rw [hNEED]; exact Struct.addSatF_ge _ _
    omega
  refine calls_charge_disj hfs hPh ((act_congr hm5 hg5).trans hau3) hK5 hNge (Calls.la_ev hL5 rfl)
    hclk5 (by omega) ?_ hu5 hg5'
  intro Γu u5' st6 pu hFact hPh' ha' hPhi' hK6 hloc6 hNlt hmem6
  have hNne : NEED ≠ Struct.wMax := fun h => by rw [h] at hNlt; exact absurd hNlt (by decide)
  obtain ⟨hNv, hNlt'⟩ := Struct.addSatF_ne_max hNne
  have hX0 : X0 ≠ Struct.wMax := fun h => by
    rw [h] at hNlt'; have : (Struct.wMax).toNat = 2 ^ 64 - 1 := by decide
    omega
  have hd : (Calls.mcgSt v0 v1 v2 v3).toNat + 3 ≤ NEED.toNat - 97 := by
    have h1 := Calls.mcgSt_le hZ hTC
    rw [← hNEED] at hNv
    rcases hTCn with h | h
    · rw [h] at h1; omega
    · omega
  exact hk Γu u5' st6 pu TC NEED hFact hPh' ha' hPhi' hK6 (hloc6 ▸ hL5) hX0 hd (hm5 ▸ hmem6)

/-! ## 3. Shared prefix for `op_call` / `op_callcode` / `op_staticcall` / `op_delegatecall` -/

/-- `to_address_masked` step preserving `Calls.KCall [] 0` and `act = 1`. -/
private theorem calls_tam_step {Γ0 : Gam} {s0 u2 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hau2 : act u2 = 1) (hu2 : Calls.KCall Γ0 s0 p0 fs [] 0 u2)
    {vs : List (ValueHOL 64)} {body : ProgHOL 64} {callee : Locs} {rs : ShapeHOL}
    {v : ValueHOL 64} {st : State σ} (hu2Ctx : InCtx u2 guestCtx)
    (hl : lookupCodeHOLFinite guestCtx.code.lookup (nm "to_address_masked") vs = some (body, callee, rs))
    {argVar : MlS} (hvs : evs u2 [lv argVar] = some vs)
    (hres : evaluateHOLFiniteState (callEntryStateHOLFinite u2 callee) body = (some (.returned v), st)) :
    v = .val (.word (e + 240#64)) ∧ Calls.KCall Γ0 s0 p0 fs [] 0 { st with locals := u2.locals } ∧ act st = 1 := by
  have hS := sumSpecA_relX (tabJL_guestR (σ := σ) _ _ _ Calls.tam_memC)
    vs body callee rs hl (callEntryStateHOLFinite u2 callee) hu2Ctx rfl (.returned v) (by rw [hres])
  have hfk := Calls.tam_fpC (σ := σ) vs body callee rs hl (callEntryStateHOLFinite u2 callee) hu2Ctx rfl (.returned v) (by rw [hres])
  have hT := tam_spec (σ := σ) vs body callee rs hl (callEntryStateHOLFinite u2 callee) hu2Ctx rfl (.returned v) (by rw [hres])
  rw [hres] at hS hfk; dsimp only at hS hfk
  obtain ⟨hK3, -, -, hact3⟩ := kcall_tab_act hfs (fun g h => h) Calls.callE_tam hu2
    (fun _ _ _ _ _ _ => argsOK_any (by simp [Calls.tamSgC]) (by rw [evs_len hvs]; rfl))
    hS (hfk (by simp [Good]) (not_abortive_ret _)) (by simp [Good]) (not_abortive_ret _)
  obtain ⟨G, hG, rfl⟩ := hT (by simp [Good]) v rfl
  have hGe : G = e := Option.some.inj ((show gword u2 nmEv = some G from hG).symm.trans (gk_gword hfs (Calls.kcall_gk hu2)))
  subst hGe
  exact ⟨rfl, Calls.kcall_congr hK3 rfl rfl rfl rfl, hact3.trans hau2⟩

/-! ## 4. `op_call_disj`, `op_callcode_disj`, `op_staticcall_disj`, `op_delegatecall_disj` -/

/-- **`op_call` gas-drop disjunction** (`B_pre = 300B < 351.11B` or `Phi` drops by `≥ 98`). -/
theorem op_call_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_call") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        M ≤ 30000002 →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, hrdy0⟩, hJ0⟩ hM hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_call) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 603) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_call" = (declPair Guest.Software.guestFn_op_call).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps; obtain ⟨-, rfl, -⟩ := hps
  rw [Calls.ocBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  haveI : Fact (ChainOf s0 fs) := ⟨hch0.chain⟩
  have ha0 : act s0 = 1 := by unfold act; rw [if_pos hrdy0]
  have hK0 : Calls.KCall Γ0 s0 p0 fs [] 0 s0 :=
    Calls.kcall_of_gk ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hPh : Phi s0 < 2 ^ 64 := by omega
  have hL0 := Calls.la_nil s0.locals
  unfold Calls.ocBody at hg0 ⊢
  -- 1. `gasv = stack_pop()`
  refine cd98_decCall (c_used := 0) cost_pop
    (R := fun v t => ∃ g0 g1 g2 g3, v = wv [g0, g1, g2, g3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals [(nm "gasv", wv [g0, g1, g2, g3])] ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs ha0 hK0 hs0 hl1 hvs1 hres1 hsh1
      obtain ⟨g0, g1, g2, g3, rfl⟩ := Struct.wv4 hw
      exact ⟨g0, g1, g2, g3, rfl, Calls.kcall_loc hK _,
        Calls.la_set (s := { st1 with locals := s0.locals }) hL0 _ _, hact⟩)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro _ u1 hu1 ⟨g0, g1, g2, g3, _, hK1, hL1, hau1⟩ hclk1 hg1
  -- 2. `tov = stack_pop()`
  refine cd98_decCall (c_used := 1) cost_pop
    (R := fun v t => ∃ w2 : List (BitVec 64), v = wv w2 ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, _, rfl, hK, _, hact⟩ := calls_pop_step hfs hau1 hK1 hu1 hl1 hvs1 hres1 hsh1
      exact ⟨ws, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u1.locals }) hL1 _ _, hact⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro _ u2 hu2 ⟨w2, _, hK2, hL2, hau2⟩ hclk2 hg2
  -- 3. `to = to_address_masked(tov)`
  refine cd98_decCall (c_used := 2) cost_tam
    (R := fun v t => v = .val (.word (e + 240#64)) ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "to", .val (.word (e + 240#64))) :: (nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      obtain ⟨rfl, hK, hact⟩ := calls_tam_step hfs hau2 hK2 hu2 hl1 hvs1 hres1
      exact ⟨rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u2.locals }) hL2 _ _, hact⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro _ u3 hu3 ⟨_, hK3, hL3, hau3⟩ hclk3 hg3
  -- 4-8. `value`, `in_start`, `in_size`, `out_start`, `out_size`
  refine cd98_decCall (c_used := 2 + (1 + 9)) cost_pop
    (R := fun v t => ∃ v0 v1 v2 v3, v = wv [v0, v1, v2, v3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "value", wv [v0, v1, v2, v3]) :: (nm "to", .val (.word (e + 240#64))) ::
        (nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau3 hK3 hu3 hl1 hvs1 hres1 hsh1
      obtain ⟨v0, v1', v2', v3', rfl⟩ := Struct.wv4 hw
      exact ⟨v0, v1', v2', v3', rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u3.locals }) hL3 _ _, hact⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro _ u4 hu4 ⟨v0, v1, v2, v3, _, hK4, hL4, hau4⟩ hclk4 hg4
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1) cost_pop
    (R := fun v t => ∃ a0 a1 a2 a3, v = wv [a0, a1, a2, a3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "in_start", wv [a0, a1, a2, a3]) :: (nm "value", wv [v0, v1, v2, v3]) ::
        (nm "to", .val (.word (e + 240#64))) :: (nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau4 hK4 hu4 hl1 hvs1 hres1 hsh1
      obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hw
      exact ⟨a0, a1, a2, a3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u4.locals }) hL4 _ _, hact⟩)
    hclk4 (by decide +kernel) ?_ hu4 hg4
  intro _ u5 hu5 ⟨a0, a1, a2, a3, _, hK5, hL5, hau5⟩ hclk5 hg5
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1) cost_pop
    (R := fun v t => ∃ b0 b1 b2 b3, v = wv [b0, b1, b2, b3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (nm "value", wv [v0, v1, v2, v3]) :: (nm "to", .val (.word (e + 240#64))) ::
        (nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau5 hK5 hu5 hl1 hvs1 hres1 hsh1
      obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hw
      exact ⟨b0, b1, b2, b3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u5.locals }) hL5 _ _, hact⟩)
    hclk5 (by decide +kernel) ?_ hu5 hg5
  intro _ u6 hu6 ⟨b0, b1, b2, b3, _, hK6, hL6, hau6⟩ hclk6 hg6
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1) cost_pop
    (R := fun v t => ∃ o0 o1 o2 o3, v = wv [o0, o1, o2, o3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "out_start", wv [o0, o1, o2, o3]) :: (nm "in_size", wv [b0, b1, b2, b3]) ::
        (nm "in_start", wv [a0, a1, a2, a3]) :: (nm "value", wv [v0, v1, v2, v3]) ::
        (nm "to", .val (.word (e + 240#64))) :: (nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau6 hK6 hu6 hl1 hvs1 hres1 hsh1
      obtain ⟨o0, o1, o2, o3, rfl⟩ := Struct.wv4 hw
      exact ⟨o0, o1, o2, o3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u6.locals }) hL6 _ _, hact⟩)
    hclk6 (by decide +kernel) ?_ hu6 hg6
  intro _ u7 hu7 ⟨o0, o1, o2, o3, _, hK7, hL7, hau7⟩ hclk7 hg7
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1 + 1) cost_pop
    (R := fun v t => ∃ z0 z1 z2 z3, v = wv [z0, z1, z2, z3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "out_size", wv [z0, z1, z2, z3]) :: (nm "out_start", wv [o0, o1, o2, o3]) ::
        (nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (nm "value", wv [v0, v1, v2, v3]) :: (nm "to", .val (.word (e + 240#64))) ::
        (nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      (fld t.memory e 16).toNat < (fld t.memory e 232).toNat ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, hsp, hact⟩ := calls_pop_step hfs hau7 hK7 hu7 hl1 hvs1 hres1 hsh1
      obtain ⟨z0, z1, z2, z3, rfl⟩ := Struct.wv4 hw
      exact ⟨z0, z1, z2, z3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u7.locals }) hL7 _ _, hsp, hact⟩)
    hclk7 (by decide +kernel) ?_ hu7 hg7
  intro _ u8 hu8 ⟨z0, z1, z2, z3, _, hK8, hL8, hsp8, hau8⟩ hclk8 hg8
  -- `ocK0`: `msg = EV 112`; `vz = u256_is_zero(value)`; static check; `ocK1`
  unfold Calls.ocK0 at hg8 ⊢
  refine cd98_dec (fun v hv _ hg8a => ?_) hg8
  obtain ⟨hv', -⟩ := ev_gLoad_eq (g := "ev") (k := 112) (gk_gword hfs (Calls.kcall_gk hK8)) hv
  subst hv'
  set MSG := fld u8.memory e 112 with hMSG
  set u8a := setVarHOLFinite (nm "msg") (.val (.word MSG)) u8
  have hK8a : Calls.KCall Γ0 s0 p0 fs [] 0 u8a := Calls.kcall_congr hK8 rfl rfl rfl rfl
  have hL8a := Calls.la_set hL8 (nm "msg") (.val (.word MSG))
  set Z := Struct.isZeroF v0 v1 v2 v3 with hZ
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1 + 1 + 1) cost_u256z
    (R := fun v t => v = .val (.word Z) ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "vz", .val (.word Z)) :: (nm "msg", .val (.word MSG)) ::
        (nm "out_size", wv [z0, z1, z2, z3]) :: (nm "out_start", wv [o0, o1, o2, o3]) ::
        (nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (nm "value", wv [v0, v1, v2, v3]) :: (nm "to", .val (.word (e + 240#64))) ::
        (nm "tov", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      t.memory = u8.memory ∧ t.globals = u8.globals)
    (fun vs1 b1 cal1 rs1 vr1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_u256_is_zero (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite u8a cal1) hu8 rfl (.returned vr1)
        (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite u8a cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u8a cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      obtain ⟨hm, hg, vr2, hv2, hspec⟩ := hP; cases hv2
      rw [evs_cons (Calls.la_ev hL8a (x := nm "value") (v := wv [v0, v1, v2, v3]) rfl) evs_nil] at hvs1; cases hvs1
      have hv := hspec v0 v1 v2 v3 rfl
      exact ⟨hv, Calls.kcall_congr hK8a hm hg hdm hbe,
        hv ▸ Calls.la_set (s := { st1 with locals := u8a.locals }) hL8a _ _, hm, hg⟩)
    hclk8 (by decide +kernel) ?_ hu8 hg8a
  intro _ u9 hu9 ⟨_, hK9, hL9, hm9, hg9⟩ hclk9 hg9'
  have hau9 : act u9 = 1 := (act_congr hm9 hg9).trans hau8
  -- Static check: `ite ocStatic (raise EvmErr 8) skip` (`Ba = 0`, raises → cheap prefix!)
  have hStatH : HoareG σ guestCtx (fun t => t = u9)
      (.ite Calls.ocStatic (.raise (nm "EvmErr") (cw 8)) .skip) (fun ro t => ro = none → t = u9) := by
    refine hoareG_ite ?_ (hoareG_skip fun _ _ h _ => h.1)
    exact hoareG_raise fun _ _ _ _ _ h => by cases h
  refine cd98_seq (c_used := 2 + (1 + 9) + 1 + 1 + 1 + 1 + 1 + 1) (Ba := 0)
    (Inv.costP_of_cost (cost_ite (cost_raise _ _) cost_skip))
    hStatH hclk9 (by decide +kernel) ?_ hu9 hg9'
  intro u9' hu9' rfl hclk9' hg9''
  -- `ocK1`: `call_emc2_warm_ac_disj` then `call_k1b_disj` then `Calls.oc_k2`!
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs (Calls.kcall_gk hK9)
  set cur := fld u9'.memory e 32 with hcur
  set XX := emc2F a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 cur with hXX
  unfold Calls.ocK1 at hg9'' ⊢
  refine call_emc2_warm_ac_disj hfs hau9 hK9 hL9
    (a0 := a0) (a1 := a1) (a2 := a2) (a3 := a3) (b0 := b0) (b1 := b1) (b2 := b2) (b3 := b3)
    (o0 := o0) (o1 := o1) (o2 := o2) (o3 := o3) (z0 := z0) (z1 := z1) (z2 := z2) (z3 := z3)
    rfl rfl rfl rfl
    hclk9' (by decide +kernel) ?_ hu9' hg9''
  intro W AC t3 ht3 hAC hK3t haut3 hS3 hL3t hclk3t hg3t
  unfold Calls.ocK1b at hg3t ⊢
  refine call_k1b_disj hfs hPh haut3 hK3t hL3t hZ hAC rfl rfl rfl
    hclk3t (by decide +kernel) ?_ ht3 hg3t
  intro Γu u5' st6 pu TC NEED hFact hPh' ha' _ hK6 hL6 hX0 hd hmem6
  obtain ⟨hX32, hXb, hin, hout⟩ := emc2_ok hc32 hcb hX0
  have hS6 : Calls.Slots e st6.memory u9'.memory := by rw [hmem6]; exact Calls.slots_charge hS3
  exact Calls.oc_k2 Calls.preHyps_guestR (Calls.callHyps_of_eco Sc.ecoHyp_proved) hfs hPh' ha'
    hK6 hL6 rfl rfl rfl rfl rfl rfl
    rfl rfl rfl rfl
    (by show fld st6.memory e 112 = MSG; rw [hS6 112 (by simp), hm9])
    (by show (fld st6.memory e 16).toNat < (fld st6.memory e 232).toNat
        rw [hS6 16 (by simp), hS6 232 (by simp), hm9]; exact hsp8)
    (by show fld st6.memory e 32 = cur; rw [hS6 32 (by simp)]) hX32 hXb hout hin hd

/-- **`op_callcode` gas-drop disjunction** (`B_pre = 300B < 351.11B` or `Phi` drops by `≥ 98`). -/
theorem op_callcode_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_callcode") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        M ≤ 30000002 →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, hrdy0⟩, hJ0⟩ hM hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_callcode) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 604) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_callcode" = (declPair Guest.Software.guestFn_op_callcode).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps; obtain ⟨-, rfl, -⟩ := hps
  rw [Calls.ccBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  haveI : Fact (ChainOf s0 fs) := ⟨hch0.chain⟩
  have ha0 : act s0 = 1 := by unfold act; rw [if_pos hrdy0]
  have hK0 : Calls.KCall Γ0 s0 p0 fs [] 0 s0 :=
    Calls.kcall_of_gk ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hPh : Phi s0 < 2 ^ 64 := by omega
  have hL0 := Calls.la_nil s0.locals
  unfold Calls.ccBody at hg0 ⊢
  refine cd98_decCall (c_used := 0) cost_pop
    (R := fun v t => ∃ g0 g1 g2 g3, v = wv [g0, g1, g2, g3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals [(nm "gasv", wv [g0, g1, g2, g3])] ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs ha0 hK0 hs0 hl1 hvs1 hres1 hsh1
      obtain ⟨g0, g1, g2, g3, rfl⟩ := Struct.wv4 hw
      exact ⟨g0, g1, g2, g3, rfl, Calls.kcall_loc hK _,
        Calls.la_set (s := { st1 with locals := s0.locals }) hL0 _ _, hact⟩)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro _ u1 hu1 ⟨g0, g1, g2, g3, _, hK1, hL1, hau1⟩ hclk1 hg1
  refine cd98_decCall (c_used := 1) cost_pop
    (R := fun v t => ∃ w2 : List (BitVec 64), v = wv w2 ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, _, rfl, hK, _, hact⟩ := calls_pop_step hfs hau1 hK1 hu1 hl1 hvs1 hres1 hsh1
      exact ⟨ws, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u1.locals }) hL1 _ _, hact⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro _ u2 hu2 ⟨w2, _, hK2, hL2, hau2⟩ hclk2 hg2
  refine cd98_decCall (c_used := 2) cost_tam
    (R := fun v t => v = .val (.word (e + 240#64)) ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "code_address0", .val (.word (e + 240#64))) :: (nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      obtain ⟨rfl, hK, hact⟩ := calls_tam_step hfs hau2 hK2 hu2 hl1 hvs1 hres1
      exact ⟨rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u2.locals }) hL2 _ _, hact⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro _ u3 hu3 ⟨_, hK3, hL3, hau3⟩ hclk3 hg3
  refine cd98_decCall (c_used := 2 + (1 + 9)) cost_pop
    (R := fun v t => ∃ v0 v1 v2 v3, v = wv [v0, v1, v2, v3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "value", wv [v0, v1, v2, v3]) :: (nm "code_address0", .val (.word (e + 240#64))) ::
        (nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau3 hK3 hu3 hl1 hvs1 hres1 hsh1
      obtain ⟨v0, v1', v2', v3', rfl⟩ := Struct.wv4 hw
      exact ⟨v0, v1', v2', v3', rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u3.locals }) hL3 _ _, hact⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro _ u4 hu4 ⟨v0, v1, v2, v3, _, hK4, hL4, hau4⟩ hclk4 hg4
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1) cost_pop
    (R := fun v t => ∃ a0 a1 a2 a3, v = wv [a0, a1, a2, a3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "in_start", wv [a0, a1, a2, a3]) :: (nm "value", wv [v0, v1, v2, v3]) ::
        (nm "code_address0", .val (.word (e + 240#64))) :: (nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau4 hK4 hu4 hl1 hvs1 hres1 hsh1
      obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hw
      exact ⟨a0, a1, a2, a3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u4.locals }) hL4 _ _, hact⟩)
    hclk4 (by decide +kernel) ?_ hu4 hg4
  intro _ u5 hu5 ⟨a0, a1, a2, a3, _, hK5, hL5, hau5⟩ hclk5 hg5
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1) cost_pop
    (R := fun v t => ∃ b0 b1 b2 b3, v = wv [b0, b1, b2, b3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (nm "value", wv [v0, v1, v2, v3]) :: (nm "code_address0", .val (.word (e + 240#64))) ::
        (nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau5 hK5 hu5 hl1 hvs1 hres1 hsh1
      obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hw
      exact ⟨b0, b1, b2, b3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u5.locals }) hL5 _ _, hact⟩)
    hclk5 (by decide +kernel) ?_ hu5 hg5
  intro _ u6 hu6 ⟨b0, b1, b2, b3, _, hK6, hL6, hau6⟩ hclk6 hg6
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1) cost_pop
    (R := fun v t => ∃ o0 o1 o2 o3, v = wv [o0, o1, o2, o3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "out_start", wv [o0, o1, o2, o3]) :: (nm "in_size", wv [b0, b1, b2, b3]) ::
        (nm "in_start", wv [a0, a1, a2, a3]) :: (nm "value", wv [v0, v1, v2, v3]) ::
        (nm "code_address0", .val (.word (e + 240#64))) :: (nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau6 hK6 hu6 hl1 hvs1 hres1 hsh1
      obtain ⟨o0, o1, o2, o3, rfl⟩ := Struct.wv4 hw
      exact ⟨o0, o1, o2, o3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u6.locals }) hL6 _ _, hact⟩)
    hclk6 (by decide +kernel) ?_ hu6 hg6
  intro _ u7 hu7 ⟨o0, o1, o2, o3, _, hK7, hL7, hau7⟩ hclk7 hg7
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1 + 1) cost_pop
    (R := fun v t => ∃ z0 z1 z2 z3, v = wv [z0, z1, z2, z3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "out_size", wv [z0, z1, z2, z3]) :: (nm "out_start", wv [o0, o1, o2, o3]) ::
        (nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (nm "value", wv [v0, v1, v2, v3]) :: (nm "code_address0", .val (.word (e + 240#64))) ::
        (nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      (fld t.memory e 16).toNat < (fld t.memory e 232).toNat ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, hsp, hact⟩ := calls_pop_step hfs hau7 hK7 hu7 hl1 hvs1 hres1 hsh1
      obtain ⟨z0, z1, z2, z3, rfl⟩ := Struct.wv4 hw
      exact ⟨z0, z1, z2, z3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u7.locals }) hL7 _ _, hsp, hact⟩)
    hclk7 (by decide +kernel) ?_ hu7 hg7
  intro _ u8 hu8 ⟨z0, z1, z2, z3, _, hK8, hL8, hsp8, hau8⟩ hclk8 hg8
  -- `ccK0`: `msg = EV 112`; `to = lds(msg + 32)`; `ccK1`
  unfold Calls.ccK0 at hg8 ⊢
  refine cd98_dec (fun v hv _ hg8a => ?_) hg8
  obtain ⟨hv', -⟩ := ev_gLoad_eq (g := "ev") (k := 112) (gk_gword hfs (Calls.kcall_gk hK8)) hv
  subst hv'
  set MSG := fld u8.memory e 112 with hMSG
  set u8a := setVarHOLFinite (nm "msg") (.val (.word MSG)) u8
  have hK8a : Calls.KCall Γ0 s0 p0 fs [] 0 u8a := Calls.kcall_congr hK8 rfl rfl rfl rfl
  have hL8a := Calls.la_set hL8 (nm "msg") (.val (.word MSG))
  refine cd98_dec (fun v hv _ hg8b => ?_) hg8a
  obtain ⟨w, hw, -, rfl⟩ := ev_load_one hv
  rw [ev_add2 (Calls.la_ev hL8a rfl) (ev_cw _ 32)] at hw; cases hw
  rw [mem_rd u8a.memory (MSG + 32#64)] at hg8b ⊢
  set TO := MemSafe.rd u8a.memory (MSG + 32#64) with hTO
  set u8b := setVarHOLFinite (nm "to") (.val (.word TO)) u8a
  have hK8b : Calls.KCall Γ0 s0 p0 fs [TO] 0 u8b := Calls.kcall_congr (Calls.kcall_msg32 hfs hK8a) rfl rfl rfl rfl
  have hL8b := Calls.la_set hL8a (nm "to") (.val (.word TO))
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs (Calls.kcall_gk hK8b)
  set cur := fld u8b.memory e 32 with hcur
  set XX := emc2F a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 cur with hXX
  unfold Calls.ccK1 at hg8b ⊢
  refine call_emc2_warm_ac_disj hfs (show act u8b = 1 from hau8) hK8b hL8b
    (a0 := a0) (a1 := a1) (a2 := a2) (a3 := a3) (b0 := b0) (b1 := b1) (b2 := b2) (b3 := b3)
    (o0 := o0) (o1 := o1) (o2 := o2) (o3 := o3) (z0 := z0) (z1 := z1) (z2 := z2) (z3 := z3)
    rfl rfl rfl rfl
    hclk8 (by decide +kernel) ?_ hu8 hg8b
  intro W AC t3 ht3 hAC hK3t haut3 hS3 hL3t hclk3t hg3t
  -- `vz = u256_is_zero(value)` then `ccK1b`
  set Z := Struct.isZeroF v0 v1 v2 v3 with hZ
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1 + 1 + 1 + 600) cost_u256z
    (R := fun v t => v = .val (.word Z) ∧ Calls.KCall Γ0 s0 p0 fs [TO] 0 t ∧
      Calls.LocsAre t.locals ((nm "vz", .val (.word Z)) :: (nm "access_cost", .val (.word AC)) ::
        (nm "warm", .val (.word W)) :: (nm "x", wv [XX.1, XX.2]) ::
        (nm "to", .val (.word TO)) :: (nm "msg", .val (.word MSG)) ::
        (nm "out_size", wv [z0, z1, z2, z3]) :: (nm "out_start", wv [o0, o1, o2, o3]) ::
        (nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (nm "value", wv [v0, v1, v2, v3]) :: (nm "code_address0", .val (.word (e + 240#64))) ::
        (nm "cav", wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      t.memory = t3.memory ∧ t.globals = t3.globals)
    (fun vs1 b1 cal1 rs1 vr1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_u256_is_zero (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite t3 cal1) ht3 rfl (.returned vr1)
        (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite t3 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite t3 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      obtain ⟨hm, hg, vr2, hv2, hspec⟩ := hP; cases hv2
      rw [evs_cons (Calls.la_ev hL3t (x := nm "value") (v := wv [v0, v1, v2, v3]) rfl) evs_nil] at hvs1; cases hvs1
      have hv := hspec v0 v1 v2 v3 rfl
      exact ⟨hv, Calls.kcall_congr hK3t hm hg hdm hbe,
        hv ▸ Calls.la_set (s := { st1 with locals := t3.locals }) hL3t _ _, hm, hg⟩)
    hclk3t (by decide +kernel) ?_ ht3 hg3t
  intro _ t3z ht3z ⟨_, hK3z, hL3z, hm3z, hg3z⟩ hclk3z hg3z'
  unfold Calls.ccK1b at hg3z' ⊢
  refine call_k1b_disj hfs hPh ((act_congr hm3z hg3z).trans haut3) hK3z hL3z hZ hAC
    rfl rfl rfl hclk3z (by decide +kernel) ?_ ht3z hg3z'
  intro Γu u5' st6 pu TC NEED hFact hPh' ha' _ hK6 hL6 hX0 hd hmem6
  obtain ⟨hX32, hXb, hin, hout⟩ := emc2_ok hc32 hcb hX0
  have hS6 : Calls.Slots e st6.memory u8b.memory := by
    rw [hmem6, hm3z]; exact Calls.slots_charge hS3
  exact Calls.cc_k2 Calls.preHyps_guestR (Calls.callHyps_of_eco Sc.ecoHyp_proved) hfs hPh' ha'
    hK6 hL6 rfl rfl rfl rfl rfl rfl
    rfl rfl (List.mem_cons_self ..) rfl
    (by show (fld st6.memory e 16).toNat < (fld st6.memory e 232).toNat
        rw [hS6 16 (by simp), hS6 232 (by simp)]; exact hsp8)
    (by show fld st6.memory e 32 = cur; rw [hS6 32 (by simp)]) hX32 hXb hout hin hd

/-- Shared body for `op_staticcall` and `op_delegatecall` (identical up to `v1`/`v2` names and `K2`). -/
private theorem sc_dc_disj_core {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hPh : Phi s0 < 2 ^ 64) (ha0 : act s0 = 1)
    (hK0 : Calls.KCall Γ0 s0 p0 fs [] 0 s0)
    (vCav vAddr : MlS) (K2 : ProgHOL 64)
    (hNe1 : vAddr ≠ nm "gasv") (hNe2 : vAddr ≠ nm "in_start") (hNe3 : vAddr ≠ nm "in_size")
    (hNe4 : vAddr ≠ nm "out_start") (hNe5 : vAddr ≠ nm "out_size") (hNe6 : vAddr ≠ nm "msg")
    (hNe7 : vAddr ≠ nm "x") (hNe8 : vAddr ≠ nm "warm") (hNe9 : vAddr ≠ nm "access_cost")
    (hNe10 : vAddr ≠ nm "need") (hNeCav : vCav ≠ nm "gasv")
    (hk2 : ∀ (Γu : Gam) (u5' st6 : State σ) (pu : Ptrs)
      (g0 g1 g2 g3 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG cur X0 X1 NEED : BitVec 64)
      (xs : List (MlS × ValueHOL 64)) (_ : Fact (ChainOf u5' fs)),
      Phi u5' < 2 ^ 64 → act u5' = 1 →
      Calls.KCall Γu u5' pu fs [] (NEED.toNat - 97) st6 →
      Calls.LocsAre st6.locals xs →
      xs.lookup (nm "gasv") = some (wv [g0, g1, g2, g3]) →
      xs.lookup (nm "x") = some (wv [X0, X1]) →
      xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]) →
      xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]) →
      xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]) →
      xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]) →
      xs.lookup (nm "msg") = some (.val (.word MSG)) →
      xs.lookup vAddr = some (.val (.word (e + 240#64))) →
      fld st6.memory e 112 = MSG →
      (fld st6.memory e 16).toNat < (fld st6.memory e 232).toNat →
      fld st6.memory e 32 = cur → X1.toNat % 32 = 0 → cur.toNat + X1.toNat < 2 ^ 37 →
      (Struct.isZeroF z0 z1 z2 z3 = 0 →
        (Struct.satWordF o0 o1 o2 o3).toNat + (Struct.satWordF z0 z1 z2 z3).toNat ≤ cur.toNat + X1.toNat) →
      (Struct.isZeroF b0 b1 b2 b3 = 0 →
        (Struct.satWordF a0 a1 a2 a3).toNat + (Struct.satWordF b0 b1 b2 b3).toNat ≤ cur.toNat + X1.toNat) →
      3 ≤ NEED.toNat - 97 →
      HoareG σ guestCtx (fun t => t = st6) K2 (Calls.QCall Γu u5')) :
    let body : ProgHOL 64 :=
      .decCall (nm "gasv") (shK 4) (nm "stack_pop") []
        (.decCall vCav (shK 4) (nm "stack_pop") []
          (.decCall vAddr .one (nm "to_address_masked") [lv vCav]
            (.decCall (nm "in_start") (shK 4) (nm "stack_pop") []
              (.decCall (nm "in_size") (shK 4) (nm "stack_pop") []
                (.decCall (nm "out_start") (shK 4) (nm "stack_pop") []
                  (.decCall (nm "out_size") (shK 4) (nm "stack_pop") []
                    (.dec (nm "msg") .one (.load .one (.op .add [gv (nm "ev"), cw 112]))
                      (.decCall (nm "x") (shK 2) (nm "extend_memory_cost2")
                          [lv (nm "in_start"), lv (nm "in_size"), lv (nm "out_start"), lv (nm "out_size")]
                        (.decCall (nm "warm") .one (nm "is_warm_address") [lv vAddr]
                          (.dec (nm "access_cost") .one (cw 100)
                            (.seq (.ite (.cmp .equal (lv (nm "warm")) (cw 0))
                                (.assign .local (nm "access_cost") (cw 3000)) .skip)
                              (.decCall (nm "need") .one (nm "add_sat") [lv (nm "access_cost"), .rfield 0 (lv (nm "x"))]
                                (.seq (callD (nm "charge_gas") [lv (nm "need")]) K2)))))))))))))
    InCtx s0 guestCtx → Good (evaluateHOLFiniteState s0 body).1 →
      CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  intro body hs0 hg0
  have hL0 := Calls.la_nil s0.locals
  dsimp only [body] at hg0 ⊢
  refine cd98_decCall (c_used := 0) cost_pop
    (R := fun v t => ∃ g0 g1 g2 g3, v = wv [g0, g1, g2, g3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals [(nm "gasv", wv [g0, g1, g2, g3])] ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs ha0 hK0 hs0 hl1 hvs1 hres1 hsh1
      obtain ⟨g0, g1, g2, g3, rfl⟩ := Struct.wv4 hw
      exact ⟨g0, g1, g2, g3, rfl, Calls.kcall_loc hK _,
        Calls.la_set (s := { st1 with locals := s0.locals }) hL0 _ _, hact⟩)
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro _ u1 hu1 ⟨g0, g1, g2, g3, _, hK1, hL1, hau1⟩ hclk1 hg1
  refine cd98_decCall (c_used := 1) cost_pop
    (R := fun v t => ∃ w2 : List (BitVec 64), v = wv w2 ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((vCav, wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, _, rfl, hK, _, hact⟩ := calls_pop_step hfs hau1 hK1 hu1 hl1 hvs1 hres1 hsh1
      exact ⟨ws, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u1.locals }) hL1 _ _, hact⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro _ u2 hu2 ⟨w2, _, hK2, hL2, hau2⟩ hclk2 hg2
  refine cd98_decCall (c_used := 2) cost_tam
    (R := fun v t => v = .val (.word (e + 240#64)) ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((vAddr, .val (.word (e + 240#64))) :: (vCav, wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      obtain ⟨rfl, hK, hact⟩ := calls_tam_step hfs hau2 hK2 hu2 hl1 hvs1 hres1
      exact ⟨rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u2.locals }) hL2 _ _, hact⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro _ u3 hu3 ⟨_, hK3, hL3, hau3⟩ hclk3 hg3
  refine cd98_decCall (c_used := 2 + (1 + 9)) cost_pop
    (R := fun v t => ∃ a0 a1 a2 a3, v = wv [a0, a1, a2, a3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "in_start", wv [a0, a1, a2, a3]) :: (vAddr, .val (.word (e + 240#64))) ::
        (vCav, wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau3 hK3 hu3 hl1 hvs1 hres1 hsh1
      obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hw
      exact ⟨a0, a1, a2, a3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u3.locals }) hL3 _ _, hact⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro _ u4 hu4 ⟨a0, a1, a2, a3, _, hK4, hL4, hau4⟩ hclk4 hg4
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1) cost_pop
    (R := fun v t => ∃ b0 b1 b2 b3, v = wv [b0, b1, b2, b3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (vAddr, .val (.word (e + 240#64))) :: (vCav, wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau4 hK4 hu4 hl1 hvs1 hres1 hsh1
      obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hw
      exact ⟨b0, b1, b2, b3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u4.locals }) hL4 _ _, hact⟩)
    hclk4 (by decide +kernel) ?_ hu4 hg4
  intro _ u5 hu5 ⟨b0, b1, b2, b3, _, hK5, hL5, hau5⟩ hclk5 hg5
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1) cost_pop
    (R := fun v t => ∃ o0 o1 o2 o3, v = wv [o0, o1, o2, o3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "out_start", wv [o0, o1, o2, o3]) :: (nm "in_size", wv [b0, b1, b2, b3]) ::
        (nm "in_start", wv [a0, a1, a2, a3]) :: (vAddr, .val (.word (e + 240#64))) ::
        (vCav, wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, _, hact⟩ := calls_pop_step hfs hau5 hK5 hu5 hl1 hvs1 hres1 hsh1
      obtain ⟨o0, o1, o2, o3, rfl⟩ := Struct.wv4 hw
      exact ⟨o0, o1, o2, o3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u5.locals }) hL5 _ _, hact⟩)
    hclk5 (by decide +kernel) ?_ hu5 hg5
  intro _ u6 hu6 ⟨o0, o1, o2, o3, _, hK6, hL6, hau6⟩ hclk6 hg6
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1) cost_pop
    (R := fun v t => ∃ z0 z1 z2 z3, v = wv [z0, z1, z2, z3] ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "out_size", wv [z0, z1, z2, z3]) :: (nm "out_start", wv [o0, o1, o2, o3]) ::
        (nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (vAddr, .val (.word (e + 240#64))) :: (vCav, wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      (fld t.memory e 16).toNat < (fld t.memory e 232).toNat ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws, hw, rfl, hK, hsp, hact⟩ := calls_pop_step hfs hau6 hK6 hu6 hl1 hvs1 hres1 hsh1
      obtain ⟨z0, z1, z2, z3, rfl⟩ := Struct.wv4 hw
      exact ⟨z0, z1, z2, z3, rfl, Calls.kcall_loc hK _, Calls.la_set (s := { st1 with locals := u6.locals }) hL6 _ _, hsp, hact⟩)
    hclk6 (by decide +kernel) ?_ hu6 hg6
  intro _ u7 hu7 ⟨z0, z1, z2, z3, _, hK7, hL7, hsp7, hau7⟩ hclk7 hg7
  refine cd98_dec (fun v hv _ hg7a => ?_) hg7
  obtain ⟨hv', -⟩ := ev_gLoad_eq (g := "ev") (k := 112) (gk_gword hfs (Calls.kcall_gk hK7)) hv
  subst hv'
  set MSG := fld u7.memory e 112 with hMSG
  set u7a := setVarHOLFinite (nm "msg") (.val (.word MSG)) u7
  have hK7a : Calls.KCall Γ0 s0 p0 fs [] 0 u7a := Calls.kcall_congr hK7 rfl rfl rfl rfl
  have hL7a := Calls.la_set hL7 (nm "msg") (.val (.word MSG))
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs (Calls.kcall_gk hK7a)
  set cur := fld u7a.memory e 32 with hcur
  set XX := emc2F a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 cur with hXX
  refine call_emc2_warm_ac_disj hfs (show act u7a = 1 from hau7) hK7a hL7a
    (a0 := a0) (a1 := a1) (a2 := a2) (a3 := a3) (b0 := b0) (b1 := b1) (b2 := b2) (b3 := b3)
    (o0 := o0) (o1 := o1) (o2 := o2) (o3 := o3) (z0 := z0) (z1 := z1) (z2 := z2) (z3 := z3)
    rfl rfl rfl rfl
    hclk7 (by decide +kernel) ?_ hu7 hg7a
  intro W AC t3 ht3 hAC hK3t haut3 hS3 hL3t hclk3t hg3t
  have hACn : AC.toNat = 100 ∨ AC.toNat = 3000 := by rcases hAC with rfl | rfl <;> decide
  set NEED := Struct.addSatF AC XX.1 with hNEED
  refine cd98_decCall (c_used := 2 + (1 + 9) + 1 + 1 + 1 + 1 + 600) cost_as
    (R := fun v t => v = .val (.word NEED) ∧ Calls.KCall Γ0 s0 p0 fs [] 0 t ∧
      Calls.LocsAre t.locals ((nm "need", .val (.word NEED)) :: (nm "access_cost", .val (.word AC)) ::
        (nm "warm", .val (.word W)) :: (nm "x", wv [XX.1, XX.2]) :: (nm "msg", .val (.word MSG)) ::
        (nm "out_size", wv [z0, z1, z2, z3]) :: (nm "out_start", wv [o0, o1, o2, o3]) ::
        (nm "in_size", wv [b0, b1, b2, b3]) :: (nm "in_start", wv [a0, a1, a2, a3]) ::
        (vAddr, .val (.word (e + 240#64))) :: (vCav, wv w2) :: [(nm "gasv", wv [g0, g1, g2, g3])]) ∧
      t.memory = t3.memory ∧ t.globals = t3.globals)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 _ _ => by
      have hP := Struct.pure_add_sat (σ := σ) guestCtx_code vs1 b1 cal1 rs1 hl1
        (callEntryStateHOLFinite t3 cal1) ht3 rfl (.returned v1)
        (by rw [hres1]) (by simp [Good])
      have hdm := memaddrs_preserved (callEntryStateHOLFinite t3 cal1) b1
      have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite t3 cal1) b1
      rw [hres1] at hP hdm hbe; dsimp only at hP hdm hbe
      obtain ⟨hm, hg, v2, hv2, hspec⟩ := hP; cases hv2
      have hac := Calls.la_ev hL3t (x := nm "access_cost") (v := .val (.word AC)) rfl
      have hx0 := Struct.ev_wv_word (hL3t (nm "x") (wv [XX.1, XX.2]) rfl) (i := 0) (by simp)
      rw [evs_cons hac (evs_cons hx0 evs_nil)] at hvs1; cases hvs1
      have hv := hspec _ _ rfl
      exact ⟨hv, Calls.kcall_congr hK3t hm hg hdm hbe,
        hv ▸ Calls.la_set (s := { st1 with locals := t3.locals }) hL3t _ _, hm, hg⟩)
    hclk3t (by decide +kernel) ?_ ht3 hg3t
  intro _ u8 hu8 ⟨_, hK8, hL8, hm8, hg8⟩ hclk8 hg8'
  have hNge : 100 ≤ NEED.toNat := by
    have : AC.toNat ≤ NEED.toNat := by rw [hNEED]; exact Struct.addSatF_ge _ _
    omega
  refine calls_charge_disj hfs hPh ((act_congr hm8 hg8).trans haut3) hK8 hNge (Calls.la_ev hL8 rfl)
    hclk8 (by decide +kernel) ?_ hu8 hg8'
  intro Γu u5' st6 pu hFact hPh' ha' _ hK6 hloc6 hNlt hmem6
  have hNne : NEED ≠ Struct.wMax := fun h => by rw [h] at hNlt; exact absurd hNlt (by decide)
  obtain ⟨hNv, hNlt'⟩ := Struct.addSatF_ne_max hNne
  have hX0 : XX.1 ≠ Struct.wMax := fun h => by
    rw [h] at hNlt'; have : (Struct.wMax).toNat = 2 ^ 64 - 1 := by decide
    omega
  obtain ⟨hX32, hXb, hin, hout⟩ := emc2_ok hc32 hcb hX0
  have hS6 : Calls.Slots e st6.memory u7a.memory := by rw [hmem6, hm8]; exact Calls.slots_charge hS3
  exact hk2 Γu u5' st6 pu g0 g1 g2 g3 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG cur XX.1 XX.2 NEED
    _ hFact hPh' ha' hK6 (hloc6 ▸ hL8)
    (Calls.lk_cons_ne (by decide) (Calls.lk_cons_ne (by decide) (Calls.lk_cons_ne (by decide)
      (Calls.lk_cons_ne (by decide) (Calls.lk_cons_ne (by decide) (Calls.lk_cons_ne (by decide)
        (Calls.lk_cons_ne (by decide) (Calls.lk_cons_ne (by decide) (Calls.lk_cons_ne (by decide)
          (Calls.lk_cons_ne hNe1.symm (Calls.lk_cons_ne hNeCav.symm rfl)))))))))))
    rfl rfl rfl rfl rfl rfl
    (Calls.lk_cons_ne hNe10 (Calls.lk_cons_ne hNe9 (Calls.lk_cons_ne hNe8 (Calls.lk_cons_ne hNe7
      (Calls.lk_cons_ne hNe6 (Calls.lk_cons_ne hNe5 (Calls.lk_cons_ne hNe4 (Calls.lk_cons_ne hNe3
        (Calls.lk_cons_ne hNe2 (by simp))))))))))
    (by show fld st6.memory e 112 = MSG; rw [hS6 112 (by simp)]; rfl)
    (by show (fld st6.memory e 16).toNat < (fld st6.memory e 232).toNat
        rw [hS6 16 (by simp), hS6 232 (by simp)]; exact hsp7)
    (by show fld st6.memory e 32 = cur; rw [hS6 32 (by simp)]) hX32 hXb hout hin (by omega)

/-- **`op_staticcall` gas-drop disjunction** (`B_pre = 300B < 351.11B` or `Phi` drops by `≥ 98`). -/
theorem op_staticcall_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_staticcall") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        M ≤ 30000002 →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, hrdy0⟩, hJ0⟩ hM hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_staticcall) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 606) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_staticcall" = (declPair Guest.Software.guestFn_op_staticcall).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps; obtain ⟨-, rfl, -⟩ := hps
  rw [Calls.scBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  haveI : Fact (ChainOf s0 fs) := ⟨hch0.chain⟩
  have ha0 : act s0 = 1 := by unfold act; rw [if_pos hrdy0]
  have hK0 : Calls.KCall Γ0 s0 p0 fs [] 0 s0 :=
    Calls.kcall_of_gk ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  exact sc_dc_disj_core hfs (by omega) ha0 hK0 (nm "tov") (nm "to") Calls.scK2
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide)
    (fun Γu u5' st6 pu g0 g1 g2 g3 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG cur X0 X1 NEED xs hFact hPh' ha' hK6 hL6 lg lx l1 l2 l3 l4 l8 l9 h112 hsp hcur hX32 hXb hout hin hd =>
      Calls.sc_k2 Calls.preHyps_guestR (Calls.callHyps_of_eco Sc.ecoHyp_proved) hfs hPh' ha'
        hK6 hL6 lg lx l1 l2 l3 l4 l8 l9 h112 hsp hcur hX32 hXb hout hin hd)
    hs0 hg0

/-- **`op_delegatecall` gas-drop disjunction** (`B_pre = 300B < 351.11B` or `Phi` drops by `≥ 98`). -/
theorem op_delegatecall_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_delegatecall") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        M ≤ 30000002 →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, hrdy0⟩, hJ0⟩ hM hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_delegatecall) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 605) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_delegatecall" = (declPair Guest.Software.guestFn_op_delegatecall).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps; obtain ⟨-, rfl, -⟩ := hps
  rw [Calls.dcBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  haveI : Fact (ChainOf s0 fs) := ⟨hch0.chain⟩
  have ha0 : act s0 = 1 := by unfold act; rw [if_pos hrdy0]
  have hK0 : Calls.KCall Γ0 s0 p0 fs [] 0 s0 :=
    Calls.kcall_of_gk ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  exact sc_dc_disj_core hfs (by omega) ha0 hK0 (nm "cav") (nm "code_address0") Calls.dcK2
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide)
    (fun Γu u5' st6 pu g0 g1 g2 g3 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG cur X0 X1 NEED xs hFact hPh' ha' hK6 hL6 lg lx l1 l2 l3 l4 l8 l9 h112 hsp hcur hX32 hXb hout hin hd =>
      Calls.dc_k2 Calls.preHyps_guestR (Calls.callHyps_of_eco Sc.ecoHyp_proved) hfs hPh' ha'
        hK6 hL6 lg lx l1 l2 l3 l4 l8 l9 h112 hsp hcur hX32 hXb hout hin hd)
    hs0 hg0

end InitECandidate.Solver.M6

#print axioms InitECandidate.Solver.M6.op_call_disj
#print axioms InitECandidate.Solver.M6.op_callcode_disj
#print axioms InitECandidate.Solver.M6.op_staticcall_disj
#print axioms InitECandidate.Solver.M6.op_delegatecall_disj
