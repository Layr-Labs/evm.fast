import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.InsW.Cost
import InitECandidate.Solver.InsW.InsNd
import InitECandidate.Solver.KeyL.InsNode
import InitECandidate.Solver.Keccak.Bloom
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Band2.DeleteNodeFast
import InitECandidate.Solver.Band7.Ms8

/-!
# `mpt_set` with a key of at most 32 bytes: `NdShape`/`NdDisj` insertion + short-key `mpt_nibble_key`

`ms8_condCostW` upgrades `ms8_condCostAt` (`Band7/Ms8.lean`) under `MsPre8K` (`klen ≤ 32`):
1. `mpt_nibble_key(m, key, klen)` prices `keccak256(key, klen, mpt_hash_scratch)` via
   `Keccak.small_callee_fast` (`65,729` ticks instead of `3.15 × 10^21`), cutting `bMnk` from
   `3.23 × 10^21` to `bMnkSmall = 137,439,019,246`.
2. `_mpt_insert_node(root, nb, L, 0, vptr, vlen)` uses `InsW.insert_cost_nd` (`NdShape` + `NdDisj`
   + `KeyNib` from `G` after `mpt_nibble_key`), cutting `priceW` from `8.71 × 10^25` to
   `priceD = 10,778,032,618,426`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.InsW
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (State Ptrs ptrsOf gword heapBase heapEnd nullMax AllocOK rd Gam
  Obj Fits InObj G Hooks Sig SumCore Ext CondCost ArgsOK ArgCells WCell ProtCell FoldOK CSumm)
open InitECandidate.Solver.MemSafe.Types (guestC nodeU tB40)
open InitECandidate.Solver.Band4 InitECandidate.Solver.Band7

variable {σ : Type}

/-! ## `mpt_nibble_key` with `klen ≤ 32` -/

def bK2n : Nat := 68719476754

def bMnkSmall : Nat :=
  max ((1 + Keccak.smallPFast + 0) + (1 + 2 + ((1 + bK2n + 0) + 0))) 0 +
    (1 + 2 + ((1 + bK2n + 0) + 0))

def MnkPre32 (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ kl : BitVec 64, vs[2]? = some (.val (.word kl)) ∧ kl.toNat ≤ 32

theorem mnk_cost_small : Inv.CalleeCostP σ guestCtx (nm "mpt_nibble_key") MnkPre32 bMnkSmall := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen MemSafe.MptH.code_mpt_nibble_key hl
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    MemSafe.Wire.calleeCost_guest (f := nm "alloc") (B := 2) rfl
  have hK2n : CalleeCost σ guestCtx (nm "key_to_nibbles") bK2n :=
    Walk.hFind_cost (f := nm "key_to_nibbles") (B := bK2n) (by decide_cbv)
  have hTail : ∀ (x : MlS) (e1 e2 e3 e4 : ExpHOL 64),
      Cost σ guestCtx (.decCall x .one (nm "alloc") [e1]
        (.seq (callD (nm "key_to_nibbles") [e2, e3, lv x]) (.return (.rstruct [lv x, e4]))))
        (1 + 2 + ((1 + bK2n + 0) + 0)) := fun x e1 e2 e3 e4 =>
    cost_decCall hAlloc (cost_seq (cost_call hK2n (by intro _ _ _ _ h; cases h)) (cost_return _))
  intro s hs ⟨hloc, kl, hkl, hkl32⟩ hg
  have h2 : 2 < vs.length := by rcases vs with _ | ⟨_, _ | ⟨_, _ | _⟩⟩ <;> simp_all
  have hkl_lk : s.locals.lookup (nm "klen") = some (.val (.word kl)) := by
    rw [hloc]
    have := (hbind 2 (by rw [hlen]; exact h2) h2).1
    rw [List.getElem?_eq_getElem h2] at hkl
    simp only [Option.some.injEq] at hkl
    rw [← hkl]; exact this
  have hP : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "klen") = some (.val (.word kl)))
      MemSafe.MptH.mnkBody bMnkSmall := by
    unfold MemSafe.MptH.mnkBody bMnkSmall
    refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (hTail _ _ _ _ _))
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (hTail _ _ _ _ _))
    refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
    rintro t _ ⟨htk, -⟩ vs' hvs' callee'
    obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨v1, r2, rfl, hv1, -⟩ := evs_cons_inv h1
    rw [ev_lw htk] at hv1; cases hv1
    exact ⟨kl, rfl, hkl32⟩
  exact hP s hs hkl_lk hg

/-! ## `mpt_set` with `klen ≤ 32` -/

/-- The insertion price under `NdShape`/`NdDisj`/`KeyNib` (`InsNd.priceD = 10,778,032,618,426`). -/
abbrev priceW : Nat := priceD

def msPriceW : Nat := 1 + bMnkSmall + (max (1 + Band2.DeleteNodeFast.dnBFast + 0) (1 + priceW + 0) + (0 + 0))

/-- `MsPre8` and a key of at most 32 bytes. -/
def MsPre8K (vs : List (ValueHOL 64)) (s : State σ) (Γ : Gam) : Prop :=
  MsPre8 vs s Γ ∧ ∃ kl : BitVec 64, vs[2]? = some (.val (.word kl)) ∧ kl.toNat ≤ 32

theorem ms8_condCostW {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H)
    (hK : CSumm σ guestCtx guestC H (nm "keccak256") (MemSafe.WaveHelpers.sigKeccak 32 false) []) :
    CondCost σ guestCtx guestC H (nm "mpt_set") msSig MsPre8K msPriceW := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_ms hl
  unfold msBody msPriceW
  refine Band.costP_decCall (Pre := MnkPre32)
    mnk_cost_small ?_
    ((MemSafe.MptH.sumSpec_mpt_nibble_key hF hK).and ret_mpt_nibble_key) ?_
  · rintro s _ ⟨hloc, Γ, p, hG, hp, -, ⟨m, key, klen, vptr, vlen, rfl, hrec, hkl2⟩, kl, hkl, hkl32⟩
      vs' hvs' callee'
    have hm : s.locals.lookup (nm "m") = some (.val (.word m)) := by
      rw [hloc]; exact (hbind 0 (by decide) (by simp)).1
    have hkey : s.locals.lookup (nm "key") = some (.val (.word key)) := by
      rw [hloc]; exact (hbind 1 (by decide) (by simp)).1
    have hklen : s.locals.lookup (nm "klen") = some (.val (.word klen)) := by
      rw [hloc]; exact (hbind 2 (by decide) (by simp)).1
    rw [evs_cons (ev_lw hm) (evs_cons (ev_lw hkey) (evs_cons (ev_lw hklen) evs_nil))] at hvs'
    cases hvs'
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq,
      ValueHOL.val.injEq, HolWordLab.word.injEq] at hkl
    subst hkl
    exact ⟨klen, rfl, hkl32⟩
  rintro s _ ⟨hloc, Γ, p, hG, hp, -, ⟨m, key, klen, vptr, vlen, rfl, hrec, hkl2⟩, kl, hkl, hkl32⟩ vs' hvs'
    callee' v st ⟨hS, hRet⟩ _ _
  have hm : s.locals.lookup (nm "m") = some (.val (.word m)) := by
    rw [hloc]; exact (hbind 0 (by decide) (by simp)).1
  have hkey : s.locals.lookup (nm "key") = some (.val (.word key)) := by
    rw [hloc]; exact (hbind 1 (by decide) (by simp)).1
  have hklen : s.locals.lookup (nm "klen") = some (.val (.word klen)) := by
    rw [hloc]; exact (hbind 2 (by decide) (by simp)).1
  have hvp : s.locals.lookup (nm "vptr") = some (.val (.word vptr)) := by
    rw [hloc]; exact (hbind 3 (by decide) (by simp)).1
  have hvl : s.locals.lookup (nm "vlen") = some (.val (.word vlen)) := by
    rw [hloc]; exact (hbind 4 (by decide) (by simp)).1
  rw [evs_cons (ev_lw hm) (evs_cons (ev_lw hkey) (evs_cons (ev_lw hklen) evs_nil))] at hvs'
  cases hvs'
  -- the entry state of `mpt_nibble_key`
  have hG1 : G guestC H Γ (callEntryStateHOLFinite s callee') :=
    MemSafe.G_congr (s := s) (t := callEntryStateHOLFinite s callee') hF.hH rfl rfl rfl rfl hG
  have hp1 : ptrsOf (callEntryStateHOLFinite s callee') = some p := by
    rw [mnk_ptrs (t := callEntryStateHOLFinite s callee') (s := s) rfl]; exact hp
  obtain ⟨Γ', p1, p', hcore, -⟩ := hS (mnk_good_ret v) (by simp [MemSafe.Abortive]) Γ hG1
    ⟨p, hp1, mnk_argsOK rfl⟩ (fun KL h => by cases h; exact hkl2)
  have hp1e : p1 = p := by
    have := hcore.1; rw [hp1] at this; cases this; rfl
  subst hp1e
  have hG' : G guestC H Γ' st := hcore.2.2.2.2.2.1
  have hext : Ext Γ Γ' := hcore.2.2.2.1
  obtain ⟨nb, L, rfl, hbe, hnb8, -, hnbL, hsec1, hsec2, hnib⟩ :=
    hRet m key klen rfl (mnkIn_of_G hG1 hkl2) v rfl
  -- the root slot is kept
  obtain ⟨pr, hpr, hm8, hm1, hm16, hmno, -, hroot⟩ := hrec
  rw [hp] at hpr
  cases hpr
  have hkeep : st.memory m = s.memory m :=
    mnk_cell_kept hcore hG1 hm1 (by omega) hmno
  have hroot' : Fits Γ' nodeU (rd st.memory m) := by
    unfold rd; rw [hkeep]; exact MemSafe.fits_ext hext hroot
  -- the continuation
  refine Inv.costP_dec fun t _ ht w hw _ => ?_
  subst ht
  have hmt : (setVarHOLFinite (nm "nk") (.rStruct [.val (.word nb), .val (.word L)])
      { st with locals := s.locals }).locals.lookup (nm "m") = some (.val (.word m)) := by
    rw [lk_set_ne _ _ (by decide)]; exact hm
  have hw' := Band2.ev_lds_lv hmt hw
  subst hw'
  have e0 : m + BitVec.ofNat 64 0 = m := by simp
  rw [e0]
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  · -- delete
    refine Inv.costP_call (Bh := 0) Band2.DeleteNodeFast.mpt_delete_node_costP_fast ?_ (by intro _ _ _ _ h; cases h)
    rintro u _ ⟨hu, cw', hc, hc0⟩ vs2 hvs2 callee2
    have hl_root : u.locals.lookup (nm "root") = some (.val (.word (rd st.memory m))) := by
      rw [hu]; exact lk_set_self _ _ _
    have hl_nk : u.locals.lookup (nm "nk") = some (.rStruct [.val (.word nb), .val (.word L)]) := by
      rw [hu, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnkv : ev u (lv (nm "nk")) = some (.rStruct [.val (.word nb), .val (.word L)]) := hl_nk
    rw [evs_cons (ev_lw hl_root) (evs_cons (ev_rfield hnkv 0) (evs_cons (ev_rfield hnkv 1)
      (evs_cons (ev_cw _ 0) evs_nil)))] at hvs2
    cases hvs2
    have hum : (callEntryStateHOLFinite u callee2).memory = st.memory := by rw [hu]; rfl
    have hug : (callEntryStateHOLFinite u callee2).globals = st.globals := by rw [hu]; rfl
    have hud : (callEntryStateHOLFinite u callee2).memaddrs = st.memaddrs := by rw [hu]; rfl
    have hub : (callEntryStateHOLFinite u callee2).be = st.be := by rw [hu]; rfl
    have hKN := keyNib_of_nib hnbL hnib
    have hKN' : Mpt.KeyNib (callEntryStateHOLFinite u callee2).be (callEntryStateHOLFinite u callee2).memory nb L
        (BitVec.ofNat 64 0) := by
      rw [hum, hub, hbe]; exact hKN
    exact Band.delPre_of_G (MemSafe.G_congr hF.hH hum hug hud hub hG') hroot' hKN'
  · -- insert (`InsNd.insert_cost_nd`)
    have hkl' : kl = klen := by
      simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq,
        ValueHOL.val.injEq, HolWordLab.word.injEq] at hkl
      exact hkl.symm
    subst hkl'
    have hL64 : L.toNat ≤ 64 := by
      by_cases h0 : rd (callEntryStateHOLFinite s callee').memory (m + BitVec.ofNat 64 8) = 0
      · have := hsec2 h0; omega
      · have := hsec1 h0; omega
    refine Inv.costP_call (Bh := 0) insert_cost_nd ?_ (by intro _ _ _ _ h; cases h)
    rintro u _ ⟨hu, hc⟩ vs2 hvs2 callee2
    have hl_root : u.locals.lookup (nm "root") = some (.val (.word (rd st.memory m))) := by
      rw [hu]; exact lk_set_self _ _ _
    have hl_nk : u.locals.lookup (nm "nk") = some (.rStruct [.val (.word nb), .val (.word L)]) := by
      rw [hu, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hnkv : ev u (lv (nm "nk")) = some (.rStruct [.val (.word nb), .val (.word L)]) := hl_nk
    obtain ⟨va, vs3, rfl, ha1, hvs3⟩ := evs_cons_inv hvs2
    obtain ⟨vb, vs4, rfl, hb2, hvs4⟩ := evs_cons_inv hvs3
    obtain ⟨vc, vs5, rfl, hc3, hvs5⟩ := evs_cons_inv hvs4
    obtain ⟨vd, vs6, rfl, hd4, -⟩ := evs_cons_inv hvs5
    rw [ev_lw hl_root] at ha1
    rw [ev_rfield hnkv 0] at hb2
    rw [ev_rfield hnkv 1] at hc3
    rw [ev_cw] at hd4
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at ha1 hb2 hc3 hd4
    subst ha1 hb2 hc3 hd4
    have hum : (callEntryStateHOLFinite u callee2).memory = st.memory := by rw [hu]; rfl
    have hug : (callEntryStateHOLFinite u callee2).globals = st.globals := by rw [hu]; rfl
    have hud : (callEntryStateHOLFinite u callee2).memaddrs = st.memaddrs := by rw [hu]; rfl
    have hub : (callEntryStateHOLFinite u callee2).be = st.be := by rw [hu]; rfl
    have hGu : G guestC H Γ' (callEntryStateHOLFinite u callee2) :=
      MemSafe.G_congr hF.hH hum hug hud hub hG'
    obtain ⟨pu, hpu, hordu, -⟩ := id hGu
    have hKN := keyNib_of_nib hnbL hnib
    have hKN' : Mpt.KeyNib (callEntryStateHOLFinite u callee2).be (callEntryStateHOLFinite u callee2).memory nb L
        (BitVec.ofNat 64 0) := by
      rw [hum, hub, hbe]; exact hKN
    refine ⟨rd st.memory m, nb, L, BitVec.ofNat 64 0, Band.NdOf Γ', pu.hp,
      rfl, rfl, rfl, rfl, by simpa using hL64, hordu.2.1,
      Band.ndShape_of_G hGu hpu, Band.ndDisj_of_G hGu, Band.nullOrNd_of_fits hroot', hKN'⟩

theorem ms8_condCostW_R :
    CondCost σ guestCtx guestC (MemSafe.Hooks.guestHooksR (σ := σ)) (nm "mpt_set") msSig MsPre8K
      msPriceW :=
  ms8_condCostW MemSafe.Rec.foldOK_guestR
    (MemSafe.WaveHelpers.csumm_keccak256 MemSafe.Rec.foldOK_guestR Mpt.Leaves.domTop_guestCtx (le_refl _) false)

#eval ("bMnkSmall", bMnkSmall)
#eval ("msPriceW", msPriceW)
#print axioms ms8_condCostW_R

end InitECandidate.Solver.InsW
