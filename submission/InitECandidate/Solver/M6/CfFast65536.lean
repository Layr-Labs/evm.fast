import InitECandidate.Solver.Dst.HeapClear
import InitECandidate.Solver.M6.KeccakHspan
import InitECandidate.Solver.M6.GetAcctG
import InitECandidate.Solver.M6.GetAcctG2
import InitECandidate.Solver.Tight2.QuickCuts
import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.Rlp.TwFastG
import InitECandidate.Solver.Band3.WsShortFastG
import InitECandidate.Solver.Dst.SetCode
import InitECandidate.Solver.MemSafe.Frames.CfCost
import InitECandidate.Solver.MemSafe.Frames.IcsWire

/-!
# Fast `trie_lookup`, `get_account`, `set_code`, and `create_finish` (`M6/CfFast65536.lean`)

Cuts `create_finish` under `G ∧ CfPre` from `152.47B` down to **`54.51B`** (`-97.96B`!) with
ZERO edits to any upstream file:
1. **`tl_callee_m6`**: replaces `TwFast.memeq_64` (`86` ticks) with `Copy.Tiny.memeq_tiny (M := 64)`
   (`24` ticks), cutting `twLBM6` from `90` to `28` and `trie_lookup` from `26.90B` to **`8.78B`**.
2. **`get_account_cost_m6`**: feeds `tl_callee_m6` into `leaf_cost_m6 → gao_cost_m6 → get_account_cost_m6`,
   cutting `get_account` from `64.99B` to **`46.85B`**.
3. **`sc_cost_65536` & `cf_condCost_65536`**: under `n ≤ 65536` (established by `create_finish`'s guard
   `if n >+ 65536 { throw EvmErr 4 }`), prices:
   - `memcpy(stored_code, code, n)` via `Copy.Bound.memcpy_bound (M := 65536)` (`10,255` vs `9.66B`),
   - `keccak256(code, n, h)` via `M6.KeccakHspan.keccak256_cost_M 65536` (`144K` vs `50.84B`),
   - `memeq(h, empty_code_hash, 32)` via `Copy.Tiny.memeq_tiny (M := 32)` (`19` vs `9.66B`),
   - `acct_copy(a)` via `Tight2.QuickCuts.acct_copy_cost_fast` (`26` vs `9.66B`),
   - `get_account(addr)` via `get_account_cost_m6` (`46.85B` vs `64.99B`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.CfFast65536
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Loc
open InitECandidate.Solver.MemSafe.Struct InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Spec.Mpt (NullOrNd NdClosed byteOf nsz nsz_ge)
open InitECandidate.Solver.Spec.Mpt.Leaves (ret_keccak256 KOK KIn kIn_kbuf)
open InitECandidate.Solver.Band (NdOf ndClosed_of_G nullOrNd_of_fits)
open InitECandidate.Solver.MemSafe.St2 (NibSep)
open InitECandidate.Solver.Rlp InitECandidate.Solver.Rlp.TwFast InitECandidate.Solver.Rlp.TwFastG
open InitECandidate.Solver.Band3.WsShortFastG
open InitECandidate.Solver.Dst

variable {σ : Type}

/-! ## 1. Fast `trie_walk` & `trie_lookup` with `Copy.Tiny.memeq_tiny (M := 64)` (`8.78B`) -/

abbrev eqPM6 : Nat := Copy.Tiny.tinyCopy 64

private theorem memeq_64_m6 : Inv.CalleeCostP σ guestCtx (nm "memeq") EqPre64 eqPM6 :=
  Copy.Tiny.memeq_tiny (M := 64) (by decide)

private theorem leaf_costP64_m6 :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twLeaf (1 + eqPM6 + 0) := by
  unfold twLeaf
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  refine (Inv.costP_seq (Ba := 1 + eqPM6 + 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))).mono (by omega)
  refine (Inv.costP_ite (Ba := 1 + eqPM6 + 0) ?_ (Inv.costP_of_cost cost_skip)).mono (by omega)
  refine Band.costP_decCall (Pre := EqPre64) (Bk := 0) memeq_64_m6 ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)).mono (by omega))
  rintro t _ ⟨rfl, hc⟩ vs hvs callee
  obtain ⟨P, N, hp, hn, hPN, hN⟩ := hT
  obtain ⟨w3, hw3, h3⟩ := evs3_third hvs
  obtain ⟨w, hw, hw0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  have hy' := ev_sub2 (s := setVarHOLFinite (nm "rl") v s)
    (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hn)) (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hp))
  rw [hy'] at hy; cases hy; rw [hx] at hw3; cases hw3
  refine ⟨x, h3, ?_⟩
  have : x = N - P := by simpa [wordCmpHOL] using hxy
  rw [this, sub_small hPN]
  omega

private theorem ext_costP64_m6 :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twExt (1 + eqPM6 + 0) := by
  unfold twExt
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  obtain ⟨P, N, hp, hn, hPN, hN⟩ := hT
  refine (Inv.costP_seq (Ba := 0) (Bb := 1 + eqPM6 + 0) (R := fun t => t = setVarHOLFinite (nm "sl") v s ∧
      ev t (.cmp .lower (.op .sub [lv (nm "nlen"), lv (nm "pos")]) (lv (nm "sl"))) =
        some (.val (.word 0)))
    ((Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)).mono (by omega)) ?_ ?_).mono (by omega)
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) ?_
    exact hoare_skip fun t _ h _ => h
  refine Band.costP_decCall (Pre := EqPre64) (Bk := 0) memeq_64_m6 ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => (Inv.costP_of_cost
      (cost_seq (cost_ite (cost_return _) cost_skip) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono
        (by omega))
  rintro t _ ⟨rfl, hc⟩ vs hvs callee
  obtain ⟨w3, hw3, h3⟩ := evs3_third hvs
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
  have hx' := ev_sub2 (s := setVarHOLFinite (nm "sl") v s)
    (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hn)) (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hp))
  rw [hx'] at hx; cases hx; rw [hy] at hw3; cases hw3
  refine ⟨y, h3, ?_⟩
  have := sub_small hPN
  simp [wordCmpHOL, BitVec.lt_def] at hxy
  omega

/-- Both continuations after `memeq` contain only zero-cost operations. -/
abbrev twLBM6 : Nat := 1 + bFail + max (1 + eqPM6 + 0) (1 + eqPM6 + 0)

private theorem twBody_costP_m6 :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twLoopBody twLBM6 := by
  have hf : CalleeCost σ guestCtx (nm "mpt_fail") bFail :=
    InitECandidate.Solver.Walk.W6.hFind_cost (f := nm "mpt_fail") (B := bFail) (by decide_cbv)
  unfold twLoopBody twLBM6
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  have hT' : TI (setVarHOLFinite (nm "k") v s).locals := ti_upd (by decide) (by decide) hT
  refine Inv.costP_seq (Ba := 1 + bFail) (R := fun t => TI t.locals)
    ((Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) hf (fun _ _ _ _ h => by simp at h)) cost_skip)).mono
      (by omega)) ?_ ?_
  · refine hoare_pre (P := fun t => TI t.locals) ?_ (fun t _ h => by subst h; exact hT')
    refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
    exact hoare_callD (funSpec_true _) fun t _ h _ _ _ _ _ _ _ => fun _ => h.1
  refine Wit.DecFast.costP_brSeq (R := fun t => TI t.locals) ?_
    (Inv.CostP.pre leaf_costP64_m6 (fun t _ h => h.1)) (fun _ h _ => h) ?_
  · unfold twLeaf
    refine hoare_dec fun t _ _ w _ _ => ?_
    refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial)
      (fun _ _ _ hr _ _ => hr) ?_
    exact hoare_return fun _ _ _ _ _ => by simp
  · refine (Inv.costP_ite (Inv.CostP.pre ext_costP64_m6 (fun t _ h => h.1))
      (Inv.CostP.pre (Inv.costP_of_cost ?_) (fun _ _ _ => trivial))).mono (Nat.le_of_eq (Nat.max_eq_left
        (Nat.zero_le _)))
    unfold twBranch
    exact (cost_seq (cost_ite (cost_dec (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_return _))) cost_skip) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))).mono (by omega)

abbrev twPM6 : Nat := (64 * (extCap + 1 + 1) + (extCap + 1) + 1) * (twLBM6 + 1) + 0

private theorem tw_while_costG_m6 {Γ : Gam} {s0 : State σ} {M : Mem} {be : Bool} {NB NL : BitVec 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0)
    (hNF : NodeFrame (NdOf Γ) s0.memory M)
    (hNL : NL.toNat ≤ 64)
    (hNib : ∀ j, j < NL.toNat → byteOf M be (NB + BitVec.ofNat 64 j) < 16) :
    CostP σ guestCtx
      (fun s => twA guestCtx.memaddrs s ≤ 64 ∧ WI (NdOf Γ) M be NB NL s)
      (.while twCond twLoopBody)
      ((64 * (extCap + 1 + 1) + (extCap + 1) + 1) * (twLBM6 + 1)) := by
  have hNS : NullSafe (guestCtx : Ctx 64) := fun x hx => (Rec.foldOK_guestR (σ := σ)).hNS x hx
  have hCl : NdClosed M (NdOf Γ) := ndClosed_transport hNF (ndClosed_of_G hG)
  obtain ⟨hfB, hfInj⟩ := ext_rank_bound hG hNF
  let Q := zQNd (NdOf Γ) guestCtx.memaddrs M
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    twA guestCtx.memaddrs s * (extCap + 2) + runLenG Q (zG M) (extCap + 1) (wl s (nm "node"))
  let InvI : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    twA guestCtx.memaddrs s ≤ 64 ∧ WI (NdOf Γ) M be NB NL s
  let Doomed : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    InCtx s guestCtx ∧ WI (NdOf Γ) M be NB NL s ∧
      ∃ V, s.locals.lookup (nm "node") = some (.val (.word V)) ∧
        runLenG Q (zG M) (extCap + 1) V = extCap + 1
  have hTI : ∀ s : PanSemStateFiniteExact 64 σ, WI (NdOf Γ) M be NB NL s → TI s.locals := by
    rintro s ⟨N, POS, hW, hle, -⟩
    exact ⟨POS, NL, hW.2.2.2.1, hW.2.2.1, hle, hNL⟩
  have hbody : Inv.CostP σ guestCtx (fun s => InvI s ∧ CondTrue s twCond) twLoopBody twLBM6 :=
    Inv.CostP.pre twBody_costP_m6 (fun s _ ⟨⟨_, hwi⟩, _⟩ => hTI s hwi)
  have hwi_clk : ∀ s : PanSemStateFiniteExact 64 σ, WI (NdOf Γ) M be NB NL s →
      WI (NdOf Γ) M be NB NL (decClockHOLFinite s) := fun _ h => h
  refine costP_while_doomedP InvI μ (64 * (extCap + 1 + 1) + (extCap + 1)) Doomed
    hbody (fun s ⟨h1, h2⟩ => ⟨h1, hwi_clk s h2⟩) ?_ ?_ ?_
  · intro s _ ⟨hA, _⟩ _ _
    have h2 : runLenG Q (zG M) (extCap + 1) (wl s (nm "node")) ≤ extCap + 1 := runLenG_le _ _ _ _
    have := Nat.mul_le_mul_right (extCap + 2) hA
    dsimp only [μ]; omega
  · intro s hs ⟨hA, hwi⟩ hc _ hnd hexit
    have hwb := walk_body guestCtx_code hNS hCl hNib (decClockHOLFinite s) hs
      ⟨hwi_clk s hwi, Spec.condTrue_decClock.mpr hc⟩
      (by rcases hexit with h | h <;> rw [h] <;> simp [Tracked])
    have hstep := tw_step guestCtx_code (decClockHOLFinite s) (decClockHOLFinite s) hs
      ⟨rfl, Spec.condTrue_decClock.mpr hc⟩
      (by rcases hexit with h | h <;> rw [h] <;> simp [Tracked]) hexit
    have hA0 : twA guestCtx.memaddrs (decClockHOLFinite s) = twA guestCtx.memaddrs s := rfl
    generalize evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody = E at hwb hstep hexit ⊢
    obtain ⟨r, t⟩ := E
    dsimp only at hwb hstep hexit ⊢
    have hrnone : r = none := by
      rcases hexit with h | h
      · exact h
      · exact absurd h hwb.2.2.1
    have hwi' : WI (NdOf Γ) M be NB NL t := hwb.1 hrnone
    rcases hstep with hlt | ⟨V, hV, hQ, hn, hm, hAt⟩
    · rw [hA0] at hlt
      have h2 : runLenG Q (zG M) (extCap + 1) (wl t (nm "node")) ≤ extCap + 1 := runLenG_le _ _ _ _
      have := Nat.mul_le_mul_right (extCap + 2) (Nat.succ_le_of_lt hlt)
      rw [Nat.succ_mul] at this
      refine ⟨⟨by omega, hwi'⟩, ?_⟩
      dsimp only [μ]; omega
    · rw [hA0] at hAt
      have hV' : s.locals.lookup (nm "node") = some (.val (.word V)) := hV
      obtain ⟨N0, POS0, hW0, hle0, hNd0⟩ := id hwi
      have hVeq : V = N0 := by have h1 := hV'.symm.trans hW0.1; simpa using h1
      have hM0 : s.memory = M := hW0.2.2.2.2.1
      have hQ' : zQ guestCtx.memaddrs M V = true := hM0 ▸ hQ
      have hNdV : NdOf Γ V := by
        subst hVeq
        have hD := (zQ_dom hQ').2
        have hns := hNS V hD
        rcases hNd0 with h | h
        · omega
        · exact h
      have hQV : Q V = true := zQNd_mk hNdV hQ'
      have hn' : t.locals.lookup (nm "node") = some (.val (.word (zG M V))) := hM0 ▸ hn
      have hnotfull : runLenG Q (zG M) (extCap + 1) V ≠ extCap + 1 := fun h => hnd ⟨hs, hwi, V, hV', h⟩
      have hR0 : runLenG Q (zG M) (extCap + 1) V = runLenG Q (zG M) extCap (zG M V) + 1 := by
        simp only [runLenG, hQV, if_true]
      have hle := runLenG_le Q (zG M) extCap (zG M V)
      have hR1 := runLenG_succ_of_lt Q (zG M) extCap (zG M V) (by omega)
      refine ⟨⟨by rw [hAt]; exact hA, hwi'⟩, ?_⟩
      dsimp only [μ]; rw [hAt, wl_of hV', wl_of hn', hR1, hR0]; omega
  · intro s ⟨hs, hwi, V, hV, hfull⟩
    have hQV : Q V = true := (runLenG_eq_iff Q (zG M) (extCap + 1) V).mp hfull 0 (by omega)
    have hQ' : zQ guestCtx.memaddrs M V = true := (zQNd_true hQV).2
    have hV0 := (zQ_dom hQ').1
    obtain ⟨_, _, hW0, -, -⟩ := id hwi
    have hM0 : s.memory = M := hW0.2.2.2.2.1
    have hcond : CondTrue s twCond := by
      refine ⟨1, ?_, by decide⟩
      have : ev s twCond = some (.val (.word (if wordCmpHOL .notEqual V (BitVec.ofNat 64 0)
            then 1 else 0))) := ev_cmp (ev_lw hV) (ev_cw _ 0)
      rw [show wordCmpHOL .notEqual V (BitVec.ofNat 64 0) = true by simp [wordCmpHOL]; exact hV0] at this
      exact this
    refine ⟨hcond, fun hg => ?_⟩
    have hd := tw_doom guestCtx_code M V hQ' (decClockHOLFinite s) hs ⟨hM0, hV⟩ hg
    obtain ⟨hr, hm, hn⟩ := hd
    have hwb := walk_body guestCtx_code hNS hCl hNib (decClockHOLFinite s) hs
      ⟨hwi_clk s hwi, Spec.condTrue_decClock.mpr hcond⟩ (by rw [hr]; simp [Tracked])
    refine ⟨Or.inl hr, inCtx_eval (s := decClockHOLFinite s) hs twLoopBody, hwb.1 hr,
      zG M V, hn, runLen_full_fin hfB hfInj V hfull⟩

theorem tw_callee_m6 : Inv.CalleeCostP σ guestCtx (nm "trie_walk") TwPreG twPM6 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hAl, hBl, hCl⟩ :=
    lookupCode_three code_trie_walk (by decide) (by decide) (by decide) hl
  unfold twBody twPM6
  refine Inv.costP_dec fun s _ ⟨hloc, Γ, s0, N, NB, NL, hvs, hG, hNF, hNd, hNL, hNib⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hw := tw_while_costG_m6 (σ := σ) hG hNF hNL hNib
  refine Inv.CostP.pre (P := fun t => twA guestCtx.memaddrs t ≤ 64 ∧ WI (NdOf Γ) s.memory s.be NB NL t)
    (Inv.costP_seq (R := fun _ => True) (fun t ht hI hg => (hw t ht hI hg).1)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) ?_
  rintro t _ rfl
  have hnd : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "node") =
      some (.val (.word N)) := by rw [TxAl.lk_setVar_ne (by decide), hloc]; exact hAl
  have hnb : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "nibs") =
      some (.val (.word NB)) := by rw [TxAl.lk_setVar_ne (by decide), hloc]; exact hBl
  have hnl : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "nlen") =
      some (.val (.word NL)) := by rw [TxAl.lk_setVar_ne (by decide), hloc]; exact hCl
  have hpos : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "pos") =
      some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  refine ⟨?_, N, BitVec.ofNat 64 0, ⟨hnd, hnb, hnl, hpos, rfl, rfl⟩, by simp, hNd⟩
  unfold twA; rw [wl_of hnl, wl_of hpos]; refine (cnt_le_n _ _ _).trans ?_; simpa using hNL

abbrev tlPM6 : Nat := (1 + Rlp.HdrFast.bK2nHspan + 0) + (1 + twPM6 + 0)

theorem tl_callee_m6 : Inv.CalleeCostP σ guestCtx (nm "trie_lookup") TlPreG tlPM6 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hAl, hBl⟩ := lookupCode_two code_trie_lookup (by decide) hl
  intro s hs ⟨hloc, Γ, s0, N, H, hvs, hG, hNF0, hSep, hNd⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  obtain ⟨O, hgO, hO8, hOb1, hOb2, hsep⟩ := hSep
  have hE : heapEnd < 2 ^ 62 := by decide
  have hSE : heapEnd ≤ scratchEnd := by decide
  have hgl : s.globals.lookup (nm "mpt_nib_scratch") = some (.val (.word O)) := AllocImpl.lookup_of_gword hgO
  have hlr : s.locals.lookup (nm "root") = some (.val (.word N)) := by rw [hloc]; exact hAl
  have hlk : s.locals.lookup (nm "key_hash32") = some (.val (.word H)) := by rw [hloc]; exact hBl
  suffices hC : Inv.CostP σ guestCtx (fun t => t = s) MemSafe.Loc.tlBody tlPM6 from hC s hs rfl hg
  unfold MemSafe.Loc.tlBody tlPM6
  refine Inv.costP_seq (R := fun t => t.globals = s.globals ∧ t.locals = s.locals ∧
      NodeFrame (NdOf Γ) s0.memory t.memory ∧ Band4.NibOK t.memory s.be O 64 ∧ t.be = s.be) ?_ ?_ ?_
  · refine Inv.costP_callD Rlp.HdrFast.k2n_callee_hspan ?_
    rintro u _ rfl vs' hvs' _
    obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2; exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  · refine hoare_callD ((MemSafe.Helpers.foot_key_to_nibbles guestCtx_code).and
        (Band4.ret_key_to_nibbles guestCtx_code)) ?_
    rintro u _ rfl vs' hvs' callee w st ⟨hfoot, hret⟩ _ _
    rw [evs_cons (ev_lw hlk) (evs_cons (ev_cw _ 32) (evs_cons (by rw [ev_gv]; exact hgl) evs_nil))] at hvs'
    simp only [Option.some.injEq] at hvs'; subst hvs'
    have hON : O.toNat + 2 * (BitVec.ofNat 64 32).toNat < 2 ^ 64 := by simp only [BitVec.toNat_ofNat]; omega
    obtain ⟨hgs, hm⟩ := hfoot (by simp [Good]) ⟨O, BitVec.ofNat 64 32, rfl, rfl, Or.inr (by
      simp only [BitVec.toNat_ofNat]; omega)⟩
    obtain ⟨hbe, hnib⟩ := hret _ _ _ rfl hON w rfl
    refine ⟨hgs, rfl, ?_, hnib, hbe⟩
    have hnf1 : NodeFrame (NdOf Γ) u.memory st.memory :=
      nodeFrame_of_sep hO8 hsep (hm.mono fun a ⟨D, N', hD, hN', hov⟩ => by
        simp [MemSafe.argW, MemSafe.wordOf] at hD hN'; subst hD; subst hN'; simpa using hov)
    intro a ha c hc1 hc2
    have htag : rd u.memory a = rd s0.memory a :=
      rd_nf hNF0 ha le_rfl (by have := nsz_ge (rd s0.memory a); omega)
    rw [hnf1 a ha c hc1 (by rw [htag]; exact hc2), hNF0 a ha c hc1 hc2]
  · refine Inv.costP_call tw_callee_m6 ?_ (fun _ _ _ _ h => by cases h)
    rintro t _ ⟨hgs, hl2, hnf, hnib, hbe⟩ vs' hvs' _
    have hglt : t.globals.lookup (nm "mpt_nib_scratch") = some (.val (.word O)) := by rw [hgs]; exact hgl
    have hlrt : t.locals.lookup (nm "root") = some (.val (.word N)) := by rw [hl2]; exact hlr
    rw [evs_cons (ev_lw hlrt) (evs_cons (by rw [ev_gv]; exact hglt) (evs_cons (ev_cw _ 64) evs_nil))] at hvs'
    simp only [Option.some.injEq] at hvs'; subst hvs'
    exact ⟨Γ, s0, N, O, BitVec.ofNat 64 64, rfl, hG, hnf, hNd, by decide, fun j hj => by
      have := hnib j (by simpa using hj); show byteOf t.memory t.be _ < 16; rw [hbe]; exact this⟩

/-! ## 2. `ws_account_leaf`, `ws_get_account_optional`, and `get_account` under `G` (`46.85B`) -/

abbrev leafPM6 : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + (1 + tlPM6 + ((1 + 0 + 0) + 0))))

theorem leaf_cost_m6 : Inv.CalleeCostP σ guestCtx (nm "ws_account_leaf") WsGPre leafPM6 := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, rfl, hsa, hla⟩ := lookupCode_one code_ws_account_leaf hl
  obtain ⟨A, rfl⟩ := val_of_shapeEq_one hsa
  intro s hs ⟨hloc, Γ, q, hG, hq⟩ hg
  obtain ⟨q', hq', ho, -⟩ := id hG
  rw [hq] at hq'; cases hq'
  have hND := ndPrem_of_G hG hq (fun x hx => hF.hNS x (hs.2.1 ▸ hx))
  have hRS := MemSafe.Loc.rootSep_of_G hS MemSafe.Dn.cfg_hWSz hG hq (fun x hx => hF.hNS x (hs.2.1 ▸ hx))
  obtain ⟨hCl, hroot, ⟨pp, hpp, hTrie, hVB⟩, hNibSep⟩ := hND
  have hpq : pp = q := by rw [hq] at hpp; exact (Option.some.inj hpp).symm
  subst pp
  obtain ⟨hShape, -, hKB, -⟩ := hTrie
  obtain ⟨ks, kp, hks, hkp, hks8, hkp8, hksb, hkse, hkpb, hkpe, hsepk⟩ := hKB
  obtain ⟨O, hgO, hO8, hOb1, hOb2, hsepO⟩ := hNibSep
  have hE : heapEnd < 2 ^ 62 := by decide
  obtain ⟨H0, F0, S0, hgH, hgF, hgS, hqe⟩ := AllocImpl.ptrsOf_some hq
  have hqh : q.hp ≤ heapEnd := ho.2.1
  have hKOK : KOK s ks kp := ⟨hks, hkp, hks8, hkp8, by omega, by omega⟩
  suffices H : Inv.CostP σ guestCtx (fun t => t = s) MemSafe.Loc.leafBody leafPM6 from H s hs rfl hg
  unfold MemSafe.Loc.leafBody leafPM6
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hMark) (fun _ _ _ _ _ _ => trivial)
    (markSpec'_heap_mark guestCtx_code) ?_
  intro s1 _ hs1 vs1 hvs1 callee1 v1 st1 hR1 _ _
  rcases hs1.symm with rfl
  have hvs0 : vs1 = [] := by rw [evs_nil] at hvs1; exact (Option.some.inj hvs1).symm
  subst hvs0
  obtain ⟨hm1, hg1, hv1⟩ := hR1 (by simp [Good]) rfl
  have hv1' : v1 = .val (.word H0) := mark_val_word (hv1 v1 rfl) hgH
  subst hv1'
  set u1 := setVarHOLFinite (nm "mark") (.val (.word H0)) { st1 with locals := s.locals } with hu1
  have hq1 : ptrsOf u1 = some q := (Spec.Mpt.ptrsOf_frame (by rw [hu1]; exact hg1)).trans hq
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc) (fun _ _ _ _ _ _ => trivial)
    (allocSpec_alloc guestCtx_code) ?_
  intro s2 _ hs2 vs2 hvs2 callee2 v2 st2 hR2 _ _
  rcases hs2.symm with rfl
  rw [evs_cons (ev_cw _ 32) evs_nil] at hvs2
  simp only [Option.some.injEq] at hvs2; subst hvs2
  obtain ⟨hm2, hg2, p2, hp2, ho2, hmono2, hret2⟩ := hR2 (by simp [Good]) _ q rfl hq1 ho
  obtain ⟨T, rfl, hT8, hLive, hfresh⟩ := hret2 v2 rfl
  set u2 := setVarHOLFinite (nm "h") (.val (.word T)) { st2 with locals := u1.locals } with hu2
  have hmem2 : u2.memory = s.memory := by show st2.memory = s.memory; rw [hm2]; exact hm1
  have hgl2 : ∀ g, g ≠ gHeap → u2.globals.lookup g = s.globals.lookup g := by
    intro g hg'; show st2.globals.lookup g = _; rw [hg2 g hg']; show st1.globals.lookup g = _; rw [hg1]; rfl
  have h32 : (32#64 : BitVec 64).toNat = 32 := by decide
  rw [h32] at hLive hfresh
  have hLive' : heapBase ≤ T.toNat ∧ T.toNat + 32 ≤ p2.hp := hLive
  have hTq : q.hp ≤ T.toNat := by
    by_contra hlt; exact hfresh T.toNat le_rfl (by omega) (Or.inl ⟨by omega, by omega⟩)
  have hp2h : p2.hp ≤ heapEnd := ho2.2.1
  have gw2 : ∀ g, g ≠ gHeap → gword u2 g = gword s g := fun g hg' => by unfold gword; rw [hgl2 g hg']
  have hla2 : u2.locals.lookup (nm "addr") = some (.val (.word A)) := by
    rw [hu2, lk_set_ne _ _ (by decide)]; show u1.locals.lookup _ = _
    rw [hu1, lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hla
  have hh2 : u2.locals.lookup (nm "h") = some (.val (.word T)) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun t => t.locals = u2.locals ∧
      (∀ g, g ≠ gHeap → t.globals.lookup g = s.globals.lookup g) ∧
      MemSafe.ModifiesOnly (fun a => KIn ks kp a ∨ MemSafe.Overlap T.toNat 32 a) s.memory t.memory) ?_ ?_ ?_
  · refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
    rintro u _ rfl vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, hv1, -⟩ := evs_cons_inv h1
    rw [ev_cw] at hv1; cases hv1; exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  · refine hoare_callD (ret_keccak256 guestCtx_code Helpers.alignedDom_guestCtx Spec.Mpt.Leaves.domTop_guestCtx) ?_
    rintro s3 _ rfl vs3 hvs3 callee3 v3 st3 hR3 _ _
    rw [evs_cons (ev_lw hla2) (evs_cons (ev_cw _ 20) (evs_cons (ev_lw hh2) evs_nil))] at hvs3
    simp only [Option.some.injEq] at hvs3; subst hvs3
    have hK : KOK (u2.callEntryStateHOLFinite callee3) ks kp :=
      ⟨(gw2 (nm "keccak_st") (by decide)).trans hks, (gw2 (nm "keccak_pad") (by decide)).trans hkp, hks8, hkp8, by omega, by omega⟩
    obtain ⟨hg3, hmod3⟩ := hR3 _ rfl A (BitVec.ofNat 64 20) T ks kp rfl hK (by omega)
    refine ⟨rfl, fun g hg' => ?_, ?_⟩
    · show st3.globals.lookup g = _; rw [hg3]; exact hgl2 g hg'
    · show MemSafe.ModifiesOnly _ s.memory st3.memory; rw [← hmem2]; exact hmod3
  refine Band.costP_decCall tl_callee_m6 ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ =>
    Inv.costP_of_cost (cost_seq (cost_call hRel (by intro _ _ _ _ h; cases h)) (cost_return _))
  intro s4 hs4 ⟨hl4, hg4, hmod4⟩ vs4 hvs4 cal4
  have hf : NodeFrame (NdOf Γ) s.memory s4.memory := by
    intro a ha c hc1 hc2
    refine hmod4 c ?_
    rintro (hk | ⟨hc8, hc3, hc4⟩)
    · rcases hk with ⟨k1, k2⟩ | ⟨k1, k2⟩
      · rcases (hsepk a ha).1 with h | h <;> omega
      · rcases (hsepk a ha).2 with h | h <;> omega
    · have := (hShape a ha).2.1; omega
  have hrdtag : ∀ a, NdOf Γ a → rd s4.memory a = rd s.memory a := fun a ha =>
    rd_nf hf ha le_rfl (by have := Spec.Mpt.nsz_ge (rd s.memory a); omega)
  obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs4
  obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have hx2' : x2 = .val (.word T) := by rw [ev_lw (by rw [hl4]; exact hh2)] at hx2; exact (Option.some.inj hx2).symm
  subst hx2'
  obtain ⟨a, ha, hdom, hx1e⟩ := ev_load_one hx1
  obtain ⟨y, z, hy, hz, hyz⟩ := Inv.ev_add2_inv ha
  rw [ev_gv] at hy; rw [ev_cw] at hz
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hz hyz
  subst hz; subst hyz
  have hgw : gword s (nm "ws") = some y := AllocImpl.gword_of_lookup (by rw [← hg4 _ (by decide)]; exact hy)
  have hmem' : s.memaddrs (y + BitVec.ofNat 64 24) := by
    have h1 := hs4.2.1; have h2 := hs.2.1; rw [← h2] at h1; rw [← h1]; exact hdom
  obtain ⟨hAl, hnK⟩ := hRS y hgw hmem'
  have hroot' : rd s4.memory (y + BitVec.ofNat 64 24) = rd s.memory (y + BitVec.ofNat 64 24) := by
    unfold rd
    rw [hmod4 _ ?_]
    rintro (hk | ⟨hc8, hc3, hc4⟩)
    · exact hnK (kIn_kbuf hKOK hk)
    · by_cases hge : T.toNat ≤ (y + BitVec.ofNat 64 24).toNat
      · exact hfresh _ hge (by omega) hAl
      · omega
  have hx1v : x1 = .val (.word (rd s.memory (y + BitVec.ofNat 64 24))) := by
    rw [hx1e, Spec.Mpt.mem_word s4.memory _, hroot']
  have hNdR : NullOrNd (NdOf Γ) (rd s.memory (y + BitVec.ofNat 64 24)) := hroot y hgw hmem'
  have hSep4 : NibSep (callEntryStateHOLFinite s4 cal4) (NdOf Γ) := by
    refine ⟨O, ?_, hO8, hOb1, hOb2, fun a ha => ?_⟩
    · simp only [callEntryStateHOLFinite]; unfold gword; rw [hg4 _ (by decide)]; exact hgO
    · simp only [callEntryStateHOLFinite]; rw [hrdtag a ha]; exact hsepO a ha
  exact ⟨Γ, s, rd s.memory (y + BitVec.ofNat 64 24), T, by rw [hx1v], hG, hf, hSep4, hNdR⟩

abbrev gaoPM6 : Nat := 1 + leafPM6 + (0 + (1 + 2 + ((1 + Rlp.DecFastG.bDecAcctFast + 0) + 0)))

theorem gao_cost_m6 : Inv.CalleeCostP σ guestCtx (nm "ws_get_account_optional") WsGPre gaoPM6 := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, rfl, -, -⟩ := lookupCode_one MemSafe.St2.code_gao hl
  intro s0 hs0 ⟨hloc, Γ, q, hG, hq⟩ hg
  obtain ⟨q', hq', ho, -⟩ := id hG
  rw [hq] at hq'; cases hq'
  have hND := ndPrem_of_G hG hq (fun x hx => hF.hNS x (hs0.2.1 ▸ hx))
  have hRS := MemSafe.Loc.rootSep_of_G hS MemSafe.Dn.cfg_hWSz hG hq (fun x hx => hF.hNS x (hs0.2.1 ▸ hx))
  suffices H : Inv.CostP σ guestCtx (fun t => t = s0) MemSafe.St2.gaoBody gaoPM6 from H s0 hs0 rfl hg
  unfold MemSafe.St2.gaoBody gaoPM6
  refine Band.costP_decCall leaf_cost_m6 ?_ (MemSafe.Loc.leafLoc' (σ := σ)) ?_
  · rintro t _ rfl _ _ cal
    exact ⟨Γ, q, Struct.G_congr (s := t) hF.hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hq⟩
  intro s _ hs_eq _ _ cal1 v1 st1 hR1 _ hsh1
  rcases hs_eq.symm with rfl
  obtain ⟨ws1, hwl1, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh1
  match ws1, hwl1 with
  | [x, y, z], _ =>
  obtain ⟨⟨q1, hq1, ho1, hqle⟩, hleaf⟩ := hR1 q ((Frames.ptrsOf_congr rfl).trans hq) ho hRS _ rfl
  set u1 := setVarHOLFinite (nm "leaf") (wv [x, y, z]) { st1 with locals := s0.locals } with hu1
  have hlf1 : u1.locals.lookup (nm "leaf") = some (wv [x, y, z]) := lk_set_self _ _ _
  have hq_u1 : ptrsOf u1 = some q1 := (Frames.ptrsOf_congr rfl).trans hq1
  refine Inv.costP_seq (R := fun t => t = u1 ∧ x ≠ 0)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) ?_
    refine hoare_skip fun t _ ⟨ht, hc⟩ _ => ?_
    rcases ht.symm with rfl
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc
    rw [Spec.Mpt.Dec.ev_rfield_w hlf1 rfl] at ha; cases ha
    rw [ev_cw] at hb; cases hb; exact ⟨rfl, equal_false hab⟩
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc) (fun _ _ _ _ _ _ => trivial)
    (allocSpec_alloc guestCtx_code) ?_
  intro t _ ⟨ht, hx0⟩ vs2 hvs2 cal2 va st2 hR2 _ _
  rcases ht.symm with rfl
  rw [evs_cons (ev_cw _ 56) evs_nil] at hvs2
  simp only [Option.some.injEq] at hvs2; subst hvs2
  obtain ⟨-, -, q2, hq2, ho2, hmono2, hva⟩ := hR2 (by simp [Good]) _ q1 rfl hq_u1 ho1
  obtain ⟨A, rfl, -⟩ := hva va rfl
  obtain ⟨n, hn, hval⟩ := hleaf x y z rfl hx0 (NdOf Γ) hND
  have hbd := MemSafe.St2.vIn_bd hS.hV hG hq (MemSafe.St2.valOf_vIn hS hG hn hval)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD Rlp.DecFastG.decAcct_callee_hspan ?_
  rintro w _ rfl vs3 hvs3 cal3
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs3
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hlfw : (setVarHOLFinite (nm "a") (.val (.word A)) { st2 with locals := u1.locals }).locals.lookup (nm "leaf") =
      some (wv [x, y, z]) := by rw [lk_set_ne _ _ (by decide)]; exact hlf1
  rw [Spec.Mpt.Dec.ev_rfield_w hlfw rfl] at ha1; cases ha1
  rw [Spec.Mpt.Dec.ev_rfield_w hlfw rfl] at ha2; cases ha2
  rw [ev_lw (lk_set_self _ _ _)] at ha3; cases ha3
  refine ⟨y, z, A, rfl, q2, (Frames.ptrsOf_congr rfl).trans hq2, ho2, ?_⟩
  rcases hbd with rfl | ⟨h1, h2⟩
  · exact Or.inl rfl
  · exact Or.inr ⟨h1, le_trans h2 (le_trans hqle hmono2.1)⟩

local macro "chk_cost_m6" : tactic =>
  `(tactic| (
    conv => lhs; arg 4; cbv
    conv => lhs; arg 3; cbv
    decide +kernel))

private def tblGa0 : CPriceTbl :=
  ⟨[(nm "acct_empty", 4)],
   [(nm "ws_get_account_optional", gaoPM6)],
   [(nm "record_pre_state_read", M6.GetAcctG.gaSig, M6.GetAcctG.gaCaps, M6.GetAcctG.bRpsrG)]⟩

private theorem tblGa0_sound : CPriceTblSound σ tblGa0 where
  hu f B h := by
    simp only [tblGa0, List.mem_cons, List.not_mem_nil, or_false] at h
    obtain ⟨rfl, rfl⟩ := Prod.mk.inj h
    exact InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  hw f B h := by
    simp only [tblGa0, List.mem_cons, List.not_mem_nil, or_false] at h
    obtain ⟨rfl, rfl⟩ := Prod.mk.inj h
    exact gao_cost_m6
  hc f sg cs B h := by
    simp only [tblGa0, List.mem_cons, List.not_mem_nil, or_false] at h
    cases h
    exact M6.GetAcctG.rpsr_cost_G

private theorem addC_m6 {T : CPriceTbl} (hT : CPriceTblSound σ T)
    {f : MlS} {sg : Sig} {cs : List Cap} {B : Nat}
    (hc : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg (fun _ s Γ => ReqOK cs s Γ) B) :
    CPriceTblSound σ ⟨T.u, T.w, (f, sg, cs, B) :: T.c⟩ where
  hu := hT.hu
  hw := hT.hw
  hc f' sg' cs' B' h := by
    rcases List.mem_cons.mp h with heq | hm
    · cases heq; exact hc
    · exact hT.hc f' sg' cs' B' hm

def bGpsaoM6 : Nat := (1 + Htab.bSetFast + 0) + (1 + Htab.bGetFast + (0 + ((1 + M6.GetAcctG.bRpsrG + 0) + (1 + gaoPM6 + 0))))

private theorem gpsao_cost_m6 :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_pre_state_account_optional")
      M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) bGpsaoM6 :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 372)
      (by have := M6.GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩)
    M6.GetAcctG.miniTab_sound M6.GetAcctG.gaCaps_ok rfl tblGa0_sound (by chk_cost_m6)

private def tblGa1 : CPriceTbl :=
  ⟨tblGa0.u, tblGa0.w, (nm "get_pre_state_account_optional", M6.GetAcctG.gaSig, M6.GetAcctG.gaCaps, bGpsaoM6) :: tblGa0.c⟩

def bGaoAcctM6 : Nat := (1 + Htab.bSetFast + 0) + (1 + Htab.bGetFast + (0 + (1 + bGpsaoM6 + 0)))

private theorem gao_acct_cost_m6 :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_account_optional")
      M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) bGaoAcctM6 :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 374)
      (by have := M6.GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩)
    M6.GetAcctG.miniTab_sound M6.GetAcctG.gaCaps_ok rfl (addC_m6 tblGa0_sound gpsao_cost_m6) (by chk_cost_m6)

private def tblGa2 : CPriceTbl :=
  ⟨tblGa1.u, tblGa1.w, (nm "get_account_optional", M6.GetAcctG.gaSig, M6.GetAcctG.gaCaps, bGaoAcctM6) :: tblGa1.c⟩

def bGaM6 : Nat := 1 + bGaoAcctM6 + (max (1 + 4 + 0) 0 + 0)

theorem get_account_cost_m6 :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_account")
      M6.GetAcctG.gaSig (fun _ s Γ => ReqOK M6.GetAcctG.gaCaps s Γ) bGaM6 :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 375)
      (by have := M6.GetAcctG.guestAst_len_gt; omega)) ⟨_, rfl⟩)
    M6.GetAcctG.miniTab_sound M6.GetAcctG.gaCaps_ok rfl
    (addC_m6 (addC_m6 tblGa0_sound gpsao_cost_m6) gao_acct_cost_m6) (by chk_cost_m6)

/-! ## 3. `set_code` and `create_finish` under `n ≤ 65536` (`54.51B` vs `152.47B`) -/

def CodeLen65536 (vs : List (ValueHOL 64)) : Prop :=
  ∃ n : BitVec 64, vs[2]? = some (.val (.word n)) ∧ n.toNat ≤ 65536

def LenL65536 (l : MemSafe.WaveHelpers.LocalsH) : Prop :=
  ∃ n : BitVec 64, l.lookup (nm "code_len") = some (.val (.word n)) ∧ n.toNat ≤ 65536

private theorem lenL65536_to_lenL {l : MemSafe.WaveHelpers.LocalsH} (h : LenL65536 l) :
    MemSafe.Sc.LenL l := by
  obtain ⟨n, hn, hle⟩ := h; exact ⟨n, hn, by omega⟩

private theorem lenL65536_set {x : MlS} (hx : x ≠ nm "code_len") (u : State σ) (v : ValueHOL 64)
    (h : LenL65536 u.locals) : LenL65536 (setVarHOLFinite x v u).locals := by
  obtain ⟨n, hn, hle⟩ := h; exact ⟨n, (lk_set_ne _ _ hx).trans hn, hle⟩

private theorem scIte_costP_m6 (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC MemSafe.Sc.scCaps) (hsg : a.sg = MemSafe.Sc.scSig) (hcp : a.caps = MemSafe.Sc.scCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (fun t => IG a MemSafe.Sc.A2 Γ Θ t ∧ MemSafe.Sc.LenL t.locals)
      MemSafe.Sc.scIte bScIte := by
  open MemSafe.Sc MemSafe.MptH in
  have hE : scE.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H scE.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : scE.sg = a.sg := hsg.symm
  have hcE : scE.caps = a.caps := hcp.symm
  have hH : a.H = Hooks.guestHooksR (σ := σ) := hHa
  have hX : guestCtx.code.lookup = guestCode := guestCtx_code
  have hgr : a.sg.grows = true := by rw [← hsg']; rfl
  unfold scIte bScIte
  refine Inv.costP_ite ?_ ((Inv.costP_of_cost cost_skip).pre (fun _ _ h => h.1))
  refine Inv.CostP.pre (P := fun s => IG a A2 Γ Θ s ∧ LenL s.locals) ?_ (fun _ _ h => h.1)
  obtain ⟨cs, hmem, -, -, -, hcs⟩ := findSig_spec fs_a16
  have hAS : AllocSpec σ guestCtx (nm "alloc") .heap := allocSpec_alloc hX
  have hf := summ_funSpec (hT (nm "alloc") allocSig cs hmem)
  unfold scThen
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (InitECandidate.Solver.Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (hf.and hAS) ?_
  intro s hs ⟨⟨p, hh, ht, hl⟩, hLen⟩ vs hvs callee v st ⟨hR, hLc'⟩ _ hsh
  obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ := call_core ha hE hsg' hh ht hl hs fs_a16 hvs hcs hcE
    hR (by simp [Good]) (by simp [Abortive])
  obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
  have hav := avs_vok (C := a.C) hlen hvok; rw [← hE] at hav
  have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
  obtain ⟨Θ1, hp1, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
    (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh (nm "sl")
  have hvs' : vs = [.val (.word (BitVec.ofNat 64 16))] := by
    have := hvs; rw [evs_cons (ev_cw s 16) evs_nil] at this; exact (Option.some.inj this).symm
  obtain ⟨Ar, rfl⟩ := val_of_shapeEq_one' hsh
  have hord_p := heap_ord hh; have hord_q := heap_ord hh'; have hm0 : a.p0.Mono p := hh.2.2.1
  have hfb : FreshBuf Γ' p q' Ar 16 :=
    freshSz_sound (avs := argsA16.map (aev scE.C A2 chkFuel)) (rt := allocSig.ret) (n := 16) (by rfl) (hret _ rfl) hav
  have hB : BlkF Ar 16 Γ' q' := fun z hz => ⟨(hfb.2 z hz).2, fresh_alloc hord_p (hfb.2 z hz).1⟩
  have hnA : ∀ x : BitVec 64, Overlap Ar.toNat 16 x → ¬ a.p0.Allocated x.toNat := fun z hz =>
    MemSafe.fresh_not_alloc ha.hord0 hord_q (MemSafe.mono_trans hm0 hm) (fresh_mono hm0 (hfb.2 z hz).1)
  have hstat : heapBase ≤ Ar.toNat ∧ Ar.toNat + 16 ≤ heapEnd := by
    have hpt : ptrsOf (callEntryStateHOLFinite s callee) = some p := hh.2.1
    obtain ⟨-, -, p', hp', -, -, hvv⟩ := hLc' (by simp [Good]) _ p hvs' hpt hord_p
    obtain ⟨Ar', hAr', -, hlive, -⟩ := hvv _ rfl
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hAr'; subst hAr'
    have hp2 : p' = q' := Option.some.inj (hp'.symm.trans hh'.2.1); subst hp2
    simp only [Region.Live] at hlive; obtain ⟨b1, b2, -⟩ := hord_q
    have : (BitVec.ofNat 64 16).toNat = 16 := rfl; omega
  have hDis : ∀ (k : Nat) (td : TD) (qk : BitVec 64), A2.T[k]? = some (some td) →
      Θ1[k]? = some (qk, td.size) → ∀ x, Overlap qk.toNat td.size x → ¬ Overlap Ar.toNat 16 x := by
    intro k td qk hk hqk x hx hxb
    obtain ⟨q0, hq0, hok⟩ := ht.2 k td hk
    have h1 := prefix_getElem? hp1 hq0; rw [h1] at hqk
    simp only [Option.some.injEq, Prod.mk.injEq] at hqk; obtain ⟨rfl, -⟩ := hqk
    obtain ⟨p1, hp1', hordp, hL, -⟩ := hh.1
    have hpp : p1 = p := Option.some.inj (hp1'.symm.trans hh.2.1); subst hpp
    rcases hok.1 x hx with ⟨o, ho, k', hk', _, he⟩ | ⟨-, hal⟩
    · obtain ⟨hc, -⟩ := cell_toNat hord_p hL ho hk'
      refine (hfb.2 x hxb).2 ?_
      obtain ⟨o', ho', hb, -, hs'⟩ := hext o ho
      refine ⟨o', ho', ?_, ?_⟩
      · rw [he, hc]; unfold Obj.lo at *; rw [hb]; unfold Obj.HasSlot at hk'; omega
      · rw [he, hc]; unfold Obj.lo Obj.hi at *; rw [hb]; unfold Obj.HasSlot at hk'; omega
    · exact MemSafe.fresh_not_alloc hord_p hord_q hm (hfb.2 x hxb).1 hal
  obtain ⟨q1, hhh, htt, hll⟩ := hig1
  have hq1 : q1 = q' := Option.some.inj (hhh.2.1.symm.trans hh2.2.1); subst q1
  have hLen1 : LenL (setVarHOLFinite (nm "sl") (.val (.word Ar)) { st with locals := s.locals }).locals := by
    obtain ⟨n, hn, hb⟩ := hLen; exact ⟨n, by rw [lk_set_ne _ _ (by decide)]; exact hn, hb⟩
  have hsl1 := lk_set_self { st with locals := s.locals } (nm "sl") (.val (.word Ar))
  have hrng : Ar.toNat + 16 < 2 ^ 64 := Nat.lt_of_le_of_lt hstat.2 (by decide)
  refine Inv.CostP.pre (P := fun t => BlkI a Γ' q' Ar (fun _ => False) t ∧ CR a Γ' Θ1 q' Ar t) ?_
    (fun t _ ht' => by subst ht'; exact ⟨⟨hhh, hB, hnA, fun i hi => hi.elim⟩, htt, hll, hLen1, hsl1⟩)
  refine Inv.costP_seq (R := fun t => BlkI a Γ' q' Ar (fun i => False ∨ i = 0) t ∧ CR a Γ' Θ1 q' Ar t)
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · intro t ht' hp' htr hr
    have H := Frames.hoare_of_hoareG (st_blk (X := guestCtx) ha (R := CR a Γ' Θ1 q' Ar) (fun t mem h => cr_mem t mem h)
      (j := 0) hrng (fun i hi => hi.elim) (by omega)
      (fun s _ hcr w hw => by rw [ev_lw hcr.2.2.2] at hw; cases hw; simp)
      (fun s _ hcr v hv => by
        obtain ⟨u, hu, w, rfl, -⟩ := hcr.2.1 (nm "code") .top a3L_code
        rw [ev_lv, hu] at hv; cases hv; exact ⟨w, rfl, fun h => absurd h (by decide)⟩)) t ht' hp' htr
    rw [hr] at H; exact H.1 rfl
  refine Inv.costP_seq (R := fun t => BlkI a Γ' q' Ar (fun i => (False ∨ i = 0) ∨ i = 1) t ∧ CR a Γ' Θ1 q' Ar t)
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · intro t ht' hp' htr hr
    have H := Frames.hoare_of_hoareG (st_blk (X := guestCtx) ha (R := CR a Γ' Θ1 q' Ar) (fun t mem h => cr_mem t mem h)
      (j := 1) hrng (fun i hi => by rcases hi with (h | h) | h <;> first | exact h.elim | omega) (by omega)
      (fun s _ hcr w hw => by rw [ev_add2 (ev_lw hcr.2.2.2) (ev_cw _ 8)] at hw; cases hw; rfl)
      (fun s _ hcr v hv => by
        obtain ⟨n, hn, hb⟩ := hcr.2.2.1; rw [ev_lv, hn] at hv; cases hv; exact ⟨n, rfl, fun _ => hb⟩)) t ht' hp' htr
    rw [hr] at H; exact H.1 rfl
  intro t ht' ⟨⟨hh_t, hB_t, hnA_t, hmem_t⟩, hT3, hl3, _, hsl_t⟩ hg
  have hcnt : (rd t.memory (Ar + BitVec.ofNat 64 8)).toNat ≤ 2 ^ 32 := hmem_t 1 (Or.inr rfl) rfl
  obtain ⟨_, higA⟩ := adopt_sound ha hC hH hgr hh_t hT3 hl3 hB_t hnA_t hstat hfb.1 hsl_t hcnt hDis
  exact costP_call_chk ha hE hcE sc_fe_js
    (by rw [hCb, hHa]; exact M6.GetAcctG2.jset_cost_G (th := tHTc32) (by decide) (by decide)) _ Θ1 t ht' higA hg

def bKeccak65536 : Nat := M6.KeccakHspan.bKeccakM 65536
def bScTM6 : Nat := 1 + bGaM6 + ((1 + Tight2.QuickCuts.bAcctCopyFast + 0) + (0 + ((1 + HeapClear.bMSC + 0) + 0)))
def bSC65536 : Nat := 1 + 2 + ((1 + bKeccak65536 + 0) + (1 + Copy.Tiny.tinyCopy 32 + (bScIte + bScTM6)))

private theorem sc_body_65536 (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC MemSafe.Sc.scCaps) (hsg : a.sg = MemSafe.Sc.scSig) (hcp : a.caps = MemSafe.Sc.scCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (fun t => IG a MemSafe.Sc.Ai Γ Θ t ∧ LenL65536 t.locals)
      MemSafe.Sc.scBody bSC65536 := by
  open MemSafe.Sc MemSafe.MptH in
  have hE : scE.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H scE.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : scE.sg = a.sg := hsg.symm
  have hcE : scE.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  have hH : a.H = Hooks.guestHooksR (σ := σ) := hHa
  have hX : guestCtx.code.lookup = guestCode := guestCtx_code
  unfold MemSafe.Sc.scBody bSC65536
  refine costP_dcF ha hE hT hsg' hcE fs_a32
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)) LenL65536
    (lenL65536_set (x := nm "h") (by decide)) ?_ Γ Θ
  intro Γ Θ
  -- keccak256(code, code_len, h) with `code_len ≤ 65536`!
  refine Inv.costP_seq (R := fun t => ∃ Γ Θ, IG a A1 Γ Θ t ∧ LenL65536 t.locals) ?_ ?_ ?_
  · refine Inv.costP_callD (M6.KeccakHspan.keccak256_cost_M 65536 (by decide)) ?_
    · intro s _ ⟨hIG, n, hcl, hle⟩ vs hvs _
      obtain ⟨v1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
      obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      rw [ev_lw hcl] at h2; cases h2
      obtain ⟨_, -, -, hLoc⟩ := hIG
      obtain ⟨u1, hu1, P, rfl, -⟩ := hLoc (nm "code") .top (by decide)
      rw [ev_lv, hu1] at h1; cases h1
      have hHL : (A1.L.lookup (nm "h")).isSome = true := by decide
      obtain ⟨av3, hav3⟩ := Option.isSome_iff_exists.mp hHL
      obtain ⟨u3, hu3, hok3⟩ := hLoc (nm "h") av3 hav3
      obtain ⟨O, rfl⟩ : ∃ O, u3 = .val (.word O) := by
        cases av3 with
        | unk => exact absurd hav3 (by decide)
        | wide n =>
          have hnw : ∀ m, A1.L.lookup (nm "h") ≠ some (.wide m) := by
            have : (match A1.L.lookup (nm "h") with | some (.wide _) => false | _ => true) = true := by decide
            intro m hm; rw [hm] at this; cases this
          exact absurd hav3 (hnw n)
        | _ => obtain ⟨O, rfl, -⟩ := hok3; exact ⟨O, rfl⟩
      rw [ev_lv, hu3] at h3; cases h3
      exact ⟨P, n, O, rfl, hle⟩
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG (callx ha hE hT hsg' hcE fs_kc scE.sg.ret LenL65536 Γ Θ) s hs hp ht
    rw [hr] at H
    obtain ⟨⟨B, Γ', Θ', hB, -, hig⟩, hF⟩ := H
    cases hB; exact ⟨Γ', Θ', hig, hF rfl⟩
  intro s hs ⟨Γ1, Θ1, hP⟩ hg
  refine (?_ : Inv.CostP σ guestCtx (fun t => IG a A1 Γ1 Θ1 t ∧ LenL65536 t.locals) scEq _) s hs hP hg
  unfold scEq
  -- memeq(h, empty_code_hash, 32) via `Copy.Tiny.memeq_tiny (M := 32)`!
  obtain ⟨cs_me, hmem_me, -, -, -, hcs_me⟩ := findSig_spec fs_me
  have hfS_me := summ_funSpec (hT (nm "memeq") _ cs_me hmem_me)
  refine Band.costP_decCall (Copy.Tiny.memeq_tiny (M := 32) (by decide)) ?_ hfS_me ?_
  · intro u _ _ vs hvs _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨_, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  intro u hu ⟨hig, hFs⟩ vs hvs callee v st hR hst hsh
  obtain ⟨p, hh, ht, hl⟩ := hig
  obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ :=
    call_core ha hE hsg' hh ht hl hu fs_me hvs hcs_me hcE hR (by simp [Good]) (by simp [Abortive])
  obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hu) _ vs hvs
  have hav := avs_vok (C := a.C) hlen hvok; rw [← hE] at hav
  have hh2 := heap_congr (s := st) (t := { st with locals := u.locals }) ha.hH rfl rfl rfl rfl hh'
  obtain ⟨Θ', -, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
    (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh (nm "eq")
  refine Inv.CostP.pre (P := fun t => IG a A2 Γ' Θ' t ∧ LenL t.locals) ?_
    (fun t _ ht' => by subst ht'; exact ⟨hig1, lenL65536_to_lenL (lenL65536_set (x := nm "eq") (by decide) _ v hFs)⟩)
  -- `if eq == 0 { ... }`
  refine Inv.costP_seq (R := fun t => ∃ Γ Θ, IG a AjN Γ Θ t)
    (scIte_costP_m6 a ha hCb hHa hC hsg hcp Γ' Θ') ?_ ?_
  · intro s' hs' hp' ht' hr'
    have H := Frames.hoare_of_hoareG (ite_sound ha hE hT hsg' hcE hWS hH hX Γ' Θ') s' hs' hp' ht'
    rw [hr', oite_eq] at H
    obtain ⟨B, Γ2, Θ2, hB, -, hig2⟩ := H
    cases hB; exact ⟨Γ2, Θ2, hig2⟩
  intro s' hs' ⟨Γ2, Θ2, hP2⟩ hg'
  refine (?_ : Inv.CostP σ guestCtx (IG a tA0 Γ2 Θ2) scTail _) s' hs' hP2 hg'
  unfold scTail bScTM6
  refine costP_dc_cond ha hE hT hsg' hcE t_fe_ga
    (by rw [hCb, hHa]; exact get_account_cost_m6) ?_ Γ2 Θ2
  intro Γ3 Θ3
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := tCp) tA2_eq
    (fun _ _ => Inv.costP_of_cost (cost_call (Bh := 0) Tight2.QuickCuts.acct_copy_cost_fast
      (by intro _ _ _ _ h; cases h))) ?_ Γ3 Θ3
  intro Γ4 Θ4
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := tSt) tA3_eq
    (fun _ _ => Inv.costP_of_cost (cost_store _ _)) ?_ Γ4 Θ4
  intro Γ5 Θ5
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine costP_call_chk ha hE hcE t_fe_msc ?_ Γ5 Θ5
  rw [hCb, hHa]; exact HeapClear.msc_cost

theorem sc_cost_65536 : CondCost σ guestCtx guestC (HRd σ) (nm "set_code") MemSafe.Sc.scSig
    (fun vs s Γ => ReqOK MemSafe.Sc.scCaps s Γ ∧ CodeLen65536 vs) bSC65536 := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC MemSafe.Sc.scSig MemSafe.Sc.scCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "set_code") = some (MemSafe.Sc.scParams, MemSafe.Sc.scBody, .one) := by
    rw [guestCtx_code]; exact MemSafe.Sc.code_sc
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq, hlenOK⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) MemSafe.Sc.scSig MemSafe.Sc.scCaps vs s Γ p1') hF.hH hh MemSafe.Sc.scParams
    (by show MemSafe.Sc.scSig.params.length = MemSafe.Sc.scParams.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  have hLen : LenL65536 s.locals := by
    obtain ⟨n, hn, hb⟩ := hlenOK
    have h2 : 2 < vs.length := (List.getElem?_eq_some_iff.mp hn).1
    have hv2 : vs[2] = .val (.word n) := (List.getElem?_eq_some_iff.mp hn).2
    have := (hbind 2 (by simp [MemSafe.Sc.scParams]) h2).1
    rw [hv2] at this
    exact ⟨n, by rw [hloc]; exact this, hb⟩
  exact sc_body_65536 _ ha rfl rfl rfl rfl rfl Γ Θ s hs ⟨hig, hLen⟩ hgood

section cf65536
open InitECandidate.Solver.MemSafe.Helpers
variable {X : Ctx 64} {H : Hooks σ} {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {e0 : Obj}

private theorem hcf_tail_65536 (hF : FoldOK σ X guestC H) (hD : DrvCfg guestC H tEV tCK)
    (hsc : SumSpecA σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs)
      (PWtopM tEV tCK []) (fun _ _ _ _ _ _ => True))
    {Ba Bm Bsc : Nat} (ca : CalleeCost σ X (nm "alloc") Ba) (cm : Inv.CalleeCostP σ X (nm "memcpy") (fun vs _ => ∃ n : BitVec 64, vs[2]? = some (.val (.word n)) ∧ n.toNat ≤ 65536) Bm)
    (csc : CondCost σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen65536 vs) Bsc)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0) (he0 : EvRun tEV Γ0 s0 e0)
    (hsz0 : 280 ≤ e0.size) {Mw : BitVec 64} (hcf : CfOK guestC Γ0 s0.memory p0 Mw)
    (hJ0 : JrNZ s0) {Nn Cc : BitVec 64} :
    HC σ X (fun u => u.locals.lookup (nm "n") = some (.val (.word Nn)) ∧
        u.locals.lookup (nm "code") = some (.val (.word Cc)) ∧ Nn.toNat ≤ 65536 ∧
        u.locals.lookup (nm "msg") = some (.val (.word Mw)) ∧
        ∃ Γ, Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ u ∧ GS u.memory e0.base ≤ GS s0.memory e0.base)
      cfTail (QC H gw Γ0 s0 p0 e0) (1 + Ba + ((1 + Bm + 0) + ((1 + Bsc + 0) + 0))) := by
  have hH := hD.fc.hooks
  have hA : AllocG guestC := ⟨fun g hg => (hF.hAC g hg).1, fun g hg => (hF.hAC g hg).2⟩
  have hxA : NoExc σ X (nm "alloc") := HtabEntries.noExc_htabX hF.hX _ (by decide)
  have hxM : NoExc σ X (nm "memcpy") := HtabEntries.noExc_htabX hF.hX _ (by decide)
  have habrt : ∀ {r : PanSemResultExact 64}, (Good (some r) → (∃ v, r = .returned v) ∨ Abortive r) →
      MemSafe.Abn r → Abortive r := by
    intro r h hab
    rcases h (good_of_abn hab) with ⟨v, rfl⟩ | h
    · rcases hab with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
    · exact h
  refine hc_decCall (Pre := fun _ _ => True) (FunSpec.and (allocSpec_alloc hF.hX) (FunSpec.and hxA (Frames.funSpec_dom _)))
    (Inv.calleeCostP_of_calleeCost ca) (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s _ ⟨hn, hc, hN, hml, Γ, hT, hgs⟩ vs hvs callee v st ⟨hAl, _, hd, hbe⟩ _ _
    have hev : evs s [.op .add [lv (nm "n"), cw 8]] = some [.val (.word (Nn + BitVec.ofNat 64 8))] :=
      evs_cons (ev_add2 (lv_of rfl hn) (ev_cw s 8)) evs_nil
    rw [hev] at hvs
    cases hvs
    obtain ⟨p, hps, hmo0, -, -, ⟨q0, hq0, hord, hL, -⟩, -⟩ := id hT
    rw [hps] at hq0
    cases hq0
    have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p := by
      rw [show ptrsOf (callEntryStateHOLFinite s callee) = ptrsOf s from Frames.ptrsOf_congr rfl]; exact hps
    obtain ⟨hm, hgl, p', hp', hord', hmo, hret⟩ := hAl (by simp [Good]) _ p rfl hpe hord
    obtain ⟨q, rfl, hq8, hlive, hna⟩ := hret _ rfl
    have hN8 : (Nn + BitVec.ofNat 64 8).toNat = Nn.toNat + 8 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
    rw [hN8] at hlive hna
    have hT1 := trk_alloc hH hA hT rfl rfl hpe hm hgl hp' hord' hmo hd hbe
    have hblk : ∀ a, q.toNat ≤ a → a < q.toNat + Nn.toNat →
        ¬ InObj Γ a ∧ ¬ p0.Allocated a ∧ p'.Allocated a := fun a h1 h2 =>
      ⟨fun hio => hna a h1 (by omega) (allocated_of_inObj hL hio),
        notAlloc_mono hmo0 (hna a h1 (by omega)),
        Or.inl ⟨by have := hlive.1; omega, by have := hlive.2; omega⟩⟩
    refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h)
      (fun r t _ _ h => qc_locals hH h _)
    set u1 := setVarHOLFinite (nm "stored_code") (.val (.word q)) { st with locals := s.locals }
      with hu1
    have hT1' : Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ u1 := trk_congr hH hT1 rfl rfl rfl rfl
    have hgs1 : GS u1.memory e0.base ≤ GS s0.memory e0.base := by
      rw [show u1.memory = s.memory from hm]; exact hgs
    have hsq : u1.locals.lookup (nm "stored_code") = some (.val (.word q)) := lk_set_self _ _ _
    have hcq : u1.locals.lookup (nm "code") = some (.val (.word Cc)) :=
      (lk_set_ne _ _ (by decide)).trans hc
    have hnq : u1.locals.lookup (nm "n") = some (.val (.word Nn)) :=
      (lk_set_ne _ _ (by decide)).trans hn
    have hmq : u1.locals.lookup (nm "msg") = some (.val (.word Mw)) :=
      (lk_set_ne _ _ (by decide)).trans hml
    refine hc_seq (R := fun r u => (r = none ∧ u.locals = u1.locals ∧
        ∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' u ∧ GS u.memory e0.base ≤ GS s0.memory e0.base) ∨
        (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
      (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
    · refine hc_callD (FunSpec.and (Frames.sumSpec_rel (summ_memcpy hH tagSlots_guestC hF.hX hF.hal))
        (FunSpec.and hxM (Frames.funSpec_dom _))) cm (fun s' _ hs' vs hvs _ => by rw [hs'] at hvs; have hev : evs u1 [lv (nm "stored_code"), lv (nm "code"), lv (nm "n")] = some [.val (.word q), .val (.word Cc), .val (.word Nn)] := evs_cons (lv_of rfl hsq) (evs_cons (lv_of rfl hcq) (evs_cons (lv_of rfl hnq) evs_nil)); rw [hev] at hvs; cases hvs; exact ⟨Nn, rfl, hN⟩) ?_ ?_
      · intro s' _ hs' vs hvs callee v st2 ⟨hS, _, hd2, hbe2⟩ _
        rw [hs'] at hvs hS hd2 hbe2 ⊢
        have hev : evs u1 [lv (nm "stored_code"), lv (nm "code"), lv (nm "n")] =
            some [.val (.word q), .val (.word Cc), .val (.word Nn)] :=
          evs_cons (lv_of rfl hsq) (evs_cons (lv_of rfl hcq) (evs_cons (lv_of rfl hnq) evs_nil))
        rw [hev] at hvs
        cases hvs
        have hG1 := trk_G hT1'
        have hGe : G guestC H Γ (callEntryStateHOLFinite u1 callee) := (G_locFree hH u1 _ _).mpr hG1
        have hpu : ptrsOf u1 = some p' := by
          rw [show ptrsOf u1 = ptrsOf st from Frames.ptrsOf_congr rfl]; exact hp'
        have hpe1 : ptrsOf (callEntryStateHOLFinite u1 callee) = some p' := by
          rw [show ptrsOf (callEntryStateHOLFinite u1 callee) = ptrsOf u1 from Frames.ptrsOf_congr rfl]; exact hpu
        have hov : ∀ a, Overlap q.toNat (1 * Nn.toNat + 0) a → q.toNat ≤ a.toNat ∧ a.toNat < q.toNat + Nn.toNat :=
          fun a ⟨h8, h1, h2⟩ => ⟨by omega, by omega⟩
        have hargs : ArgsOK guestC Γ p' sigMemcpy.params
            [.val (.word q), .val (.word Cc), .val (.word Nn)] := by
          refine ⟨rfl, fun i pt w hpt hw => ?_⟩
          rcases i with _ | _ | _ | i <;> simp [sigMemcpy] at hpt hw <;> subst hpt <;> subst hw
          · exact ⟨q, Nn, rfl, rfl, fun a ha => Or.inr ⟨(hblk _ (hov a ha).1 (hov a ha).2).1,
              (hblk _ (hov a ha).1 (hov a ha).2).2.2⟩⟩
          · trivial
          · trivial
        obtain ⟨Γ', q1, q2, hc', -⟩ := hS (by simp [Good]) Γ hGe ⟨p', hpe1, hargs⟩ trivial
        have hq1 : q1 = p' := by have := hc'.1; rw [hpe1] at this; exact (Option.some.inj this).symm
        subst hq1
        have hT2 := trk_call hT1' hord0 hL0 rfl rfl hc' (fun g _ => by simp [sigMemcpy])
          (fun a ha => Or.inr (Or.inl (hblk _ (hov a (argCells_memcpy (gr := false) ha)).1
            (hov a (argCells_memcpy (gr := false) ha)).2).2.1)) (fun a _ h => h.elim) hd2 hbe2
        obtain ⟨e1, he1, hb1, ht1, hs1⟩ := trk_ext hT1' e0 he0.1
        obtain ⟨pp, -, hordp, hLp, -⟩ := id hG1
        have hac : ∀ a, ArgCells sigMemcpy.params [.val (.word q), .val (.word Cc), .val (.word Nn)] a →
            ¬ ProtCell guestC Γ a := by
          rintro a ha ⟨o, ho, k, hk, -, he⟩
          have hov' := hov a (argCells_memcpy (gr := false) ha)
          exact (hblk _ hov'.1 hov'.2).1 (by rw [he]; exact cell_in hordp hLp ho hk)
        have hgs2 := gs_keep hc' hGe hac he1 (ht1.trans he0.2.1) (le_trans hsz0 hs1) (fun _ _ h => h)
        rw [hb1] at hgs2
        exact Or.inl ⟨rfl, rfl, Γ', trk_congr hH hT2 rfl rfl rfl rfl, by
          show GS st2.memory e0.base ≤ _
          rw [hgs2]; exact hgs1⟩
      · intro s' _ _ vs _ callee r st2 ⟨_, hx, _⟩ _ habn
        refine Or.inr ⟨by simp, fun rr hrr hna => ?_⟩
        simp only [Option.some.injEq] at hrr
        subst hrr
        exact absurd (habrt hx habn) hna
    · refine hc_pre (P := fun u => u.locals = u1.locals ∧ ∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' u ∧
          GS u.memory e0.base ≤ GS s0.memory e0.base) ?_
        (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
      have preSC : ∀ s', s'.locals.lookup (nm "msg") = some (.val (.word Mw)) →
          s'.locals.lookup (nm "n") = some (.val (.word Nn)) →
          (∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' s' ∧
          GS s'.memory e0.base ≤ GS s0.memory e0.base) → ∀ vs,
          evs s' [lLoad "msg" 32, lv (nm "stored_code"), lv (nm "n")] = some vs → ∀ callee,
          ∃ Γ p, G guestC H Γ (callEntryStateHOLFinite s' callee) ∧
            ptrsOf (callEntryStateHOLFinite s' callee) = some p ∧
            ArgsOK guestC Γ p (sgSet gw).params vs ∧
            (JrNZ (callEntryStateHOLFinite s' callee) ∧ CodeLen65536 vs) := by
        intro s' hlm hln ⟨Γ', hT', hgs'⟩ vs hvs callee
        obtain ⟨v1, vs1, rfl, hv1, hvs1⟩ := evs_cons_inv hvs
        obtain ⟨v2, vs2, rfl, -, hvs2⟩ := evs_cons_inv hvs1
        obtain ⟨v3, vs3, rfl, hv3, hvs3⟩ := evs_cons_inv hvs2
        have hv3' : v3 = .val (.word Nn) := by
          rw [lv_of rfl hln] at hv3; exact (Option.some.inj hv3).symm
        subst hv3'
        have h3 : vs3 = [] := by
          have : evs s' ([] : List (ExpHOL 64)) = some [] := evs_nil
          rw [this] at hvs3; exact (Option.some.inj hvs3).symm
        subst h3
        have hv1' := ev_lLoad_eq hlm hv1
        subst hv1'
        have hGs := trk_G hT'
        have hGe : G guestC H Γ' (callEntryStateHOLFinite s' callee) := (G_locFree hH s' _ _).mpr hGs
        obtain ⟨pp, hpp, hordp, hLp, -⟩ := id hGs
        have hpe : ptrsOf (callEntryStateHOLFinite s' callee) = some pp := by
          rw [show ptrsOf (callEntryStateHOLFinite s' callee) = ptrsOf s' from Frames.ptrsOf_congr rfl]; exact hpp
        have hbuf : BufOK guestC Γ' pp (fld s'.memory Mw 32).toNat 20 := cf_buf hT' hord0 hL0 hcf hpp
        have hJs : JrNZ (callEntryStateHOLFinite s' callee) :=
          jrNZ_congr (s := s') rfl (trk_jrNZ hT' hJ0)
        exact ⟨Γ', pp, hGe, hpe, argsOK_set hbuf, hJs, Nn, rfl, by omega⟩
      have key : ∀ s', s'.locals.lookup (nm "msg") = some (.val (.word Mw)) →
          s'.locals.lookup (nm "n") = some (.val (.word Nn)) →
          (∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' s' ∧
          GS s'.memory e0.base ≤ GS s0.memory e0.base) → ∀ vs,
          evs s' [lLoad "msg" 32, lv (nm "stored_code"), lv (nm "n")] = some vs → ∀ callee r st3,
          SumRelA guestC H (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs) (PWtopM tEV tCK [])
            (fun _ _ _ _ _ _ => True) vs (callEntryStateHOLFinite s' callee) r st3 →
          st3.memaddrs = s'.memaddrs → st3.be = s'.be → Good (some r) → ¬ Abortive r →
          KC H gw Γ0 s0 p0 e0 st3 := by
        intro s' hlm hln ⟨Γ', hT', hgs'⟩ vs hvs callee r st3 hR hd3 hbe3 hg hna
        obtain ⟨v1, vs1, rfl, hv1, hvs1⟩ := evs_cons_inv hvs
        obtain ⟨v2, vs2, rfl, -, hvs2⟩ := evs_cons_inv hvs1
        obtain ⟨v3, vs3, rfl, hv3, hvs3⟩ := evs_cons_inv hvs2
        have hv3' : v3 = .val (.word Nn) := by
          rw [lv_of rfl hln] at hv3; exact (Option.some.inj hv3).symm
        subst hv3'
        have h3 : vs3 = [] := by
          have : evs s' ([] : List (ExpHOL 64)) = some [] := evs_nil
          rw [this] at hvs3; exact (Option.some.inj hvs3).symm
        subst h3
        have hv1' := ev_lLoad_eq hlm hv1
        subst hv1'
        have hGs := trk_G hT'
        have hGe : G guestC H Γ' (callEntryStateHOLFinite s' callee) := (G_locFree hH s' _ _).mpr hGs
        obtain ⟨pp, hpp, hordp, hLp, -⟩ := id hGs
        have hpe : ptrsOf (callEntryStateHOLFinite s' callee) = some pp := by
          rw [show ptrsOf (callEntryStateHOLFinite s' callee) = ptrsOf s' from Frames.ptrsOf_congr rfl]; exact hpp
        -- the target block (`BufOK 20`, the `buf 20` argument)
        have hbuf : BufOK guestC Γ' pp (fld s'.memory Mw 32).toNat 20 := cf_buf hT' hord0 hL0 hcf hpp
        have hJs : JrNZ (callEntryStateHOLFinite s' callee) :=
          jrNZ_congr (s := s') rfl (trk_jrNZ hT' hJ0)
        have hac : ∀ a, ArgCells (sgSet gw).params [.val (.word (fld s'.memory Mw 32)), v2, .val (.word Nn)] a →
            ¬ ProtCell guestC Γ' a := fun a ha => bufOK_noProt hordp hLp hbuf (argCells_set ha)
        obtain ⟨Γ'', q1, q2, hc3, -⟩ := hR hg hna Γ' hGe ⟨pp, hpe, argsOK_set hbuf⟩ ⟨hJs, Nn, rfl, by omega⟩
        have hq1 : q1 = pp := by have := hc3.1; rw [hpe] at this; exact (Option.some.inj this).symm
        subst hq1
        have hT3 := trkG_call (gw := gw) hT' hord0 hL0 rfl rfl hc3 (fun g _ h => h)
          (fun a ha => cf_argW hT' hbuf (argCells_set ha)) (by
            rintro a ⟨o, ho, k, hk, hpr, he⟩ hpw
            subst he
            have hnf : NoFrameCell tEV tCK Γ' (o.cell k) := by
              rcases hpw.1 with ⟨e, -, k', hk', -⟩ | h
              · simp at hk'
              · exact h
            have hnm : NoMsgCell Γ' (o.cell k) := hpw.2
            rcases cell_back hT' hord0 hL0 ho hk with ⟨o0, ho0, hb0, ht0, hk0⟩ | hfr
            · refine Or.inr (Or.inr (Or.inl ⟨⟨o0, ho0, k, hk0, by rw [ht0]; exact hpr,
                by unfold Obj.cell; rw [hb0]⟩, Or.inr ?_, ?_⟩))
              · intro x hx hxt ⟨hin1, hin2⟩
                obtain ⟨x', hx', hxb, hxt', hxs⟩ := trk_ext hT' x hx
                refine hnf x' hx' (by rw [hxt']; exact hxt) ⟨?_, ?_⟩
                · unfold Obj.lo at hin1 ⊢; rw [hxb]; exact hin1
                · unfold Obj.hi at hin2 ⊢; rw [hxb]; omega
              · intro x hx hxt ⟨hin1, hin2⟩
                obtain ⟨x', hx', hxb, hxt', hxs⟩ := trk_ext hT' x hx
                refine hnm x' hx' (by rw [hxt']; exact hxt) ⟨?_, ?_⟩
                · unfold Obj.lo at hin1 ⊢; rw [hxb]; exact hin1
                · unfold Obj.hi at hin2 ⊢; rw [hxb]; omega
            · exact Or.inr (Or.inl hfr)) hd3 hbe3
        obtain ⟨e1, he1, hb1, ht1, hs1⟩ := trk_ext hT' e0 he0.1
        have hgs3 := gs_keep hc3 hGe hac he1
          (ht1.trans he0.2.1) (le_trans hsz0 hs1) (by
            intro k hk h
            rcases h.1 with ⟨e, -, k', hk', -⟩ | h
            · simp at hk'
            · exact h e1 he1 (Or.inl (ht1.trans he0.2.1))
                (inO_cell hordp hLp he1 (k := 8 * k) (by rcases hk with rfl | rfl <;> omega)))
        rw [hb1] at hgs3
        exact ⟨Γ'', hT3, by rw [hgs3]; exact hgs'⟩
      refine hc_seq (R := fun r u => (r = none ∧ KC H gw Γ0 s0 p0 e0 u) ∨
          (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
        (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
      · refine hc_callD (FunSpec.and (sumSpecA_rel hsc) (Frames.funSpec_dom _)) csc
          (fun s' _ ⟨hl', hK⟩ vs hvs callee => preSC s' (by rw [hl']; exact hmq) (by rw [hl']; exact hnq) hK vs hvs callee) ?_ ?_
        · intro s' _ ⟨hl', hK⟩ vs hvs callee v st3 ⟨hR, hd3, hbe3⟩ _
          obtain ⟨Γ'', hT3, hgs3⟩ := key s' (by rw [hl']; exact hmq) (by rw [hl']; exact hnq) hK vs hvs callee _ st3 hR
            hd3 hbe3 (by simp [Good]) (not_abortive_ret v)
          exact Or.inl ⟨rfl, Γ'', trkG_congr hH hT3 rfl rfl rfl rfl, hgs3⟩
        · intro s' _ ⟨hl', hK⟩ vs hvs callee r st3 ⟨hR, hd3, hbe3⟩ _ habn
          refine Or.inr ⟨by simp, fun rr hrr hna => ?_⟩
          simp only [Option.some.injEq] at hrr
          subst hrr
          obtain ⟨Γ'', hT3, hgs3⟩ := key s' (by rw [hl']; exact hmq) (by rw [hl']; exact hnq) hK vs hvs callee _ st3 hR
            hd3 hbe3 (good_of_abn habn) hna
          exact ⟨Γ'', trkG_congr hH hT3 rfl rfl rfl rfl, hgs3⟩
      · refine hc_ret fun u _ h v _ rr _ _ => ?_
        rcases h with ⟨_, Γ'', hT3, hgs3⟩ | ⟨h, -⟩
        · exact ⟨Γ'', trkG_congr hH hT3 rfl rfl rfl rfl, hgs3⟩
        · exact absurd rfl h
  · intro s _ _ vs _ callee r st ⟨_, hx, _⟩ _ habn rr hrr hna
    simp only [Option.some.injEq] at hrr
    subst hrr
    exact absurd (habrt hx habn) hna



private theorem hcf_gas_65536 (hF : FoldOK σ X guestC H) (hD : DrvCfg guestC H tEV tCK)
    (hsc : SumSpecA σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs)
      (PWtopM tEV tCK []) (fun _ _ _ _ _ _ => True))
    {Bw Bcg Bcs Ba Bm Bsc : Nat} (cwo : CalleeCost σ X (nm "words_of") Bw)
    (ccg : CalleeCost σ X (nm "charge_gas") Bcg) (ccs : CalleeCost σ X (nm "charge_state_gas") Bcs)
    (ca : CalleeCost σ X (nm "alloc") Ba) (cm : Inv.CalleeCostP σ X (nm "memcpy") (fun vs _ => ∃ n : BitVec 64, vs[2]? = some (.val (.word n)) ∧ n.toNat ≤ 65536) Bm)
    (csc : CondCost σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen65536 vs) Bsc)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0) (he0 : EvRun tEV Γ0 s0 e0)
    (hsz0 : 280 ≤ e0.size) {Mw : BitVec 64} (hcf : CfOK guestC Γ0 s0.memory p0 Mw)
    (hJ0 : JrNZ s0) {Nn Cc : BitVec 64} :
    HC σ X (TP H Γ0 s0 p0 e0 Mw Nn Cc) cfGas (QC H gw Γ0 s0 p0 e0)
      (1 + Bw + ((1 + Bcg + 0) + ((1 + Bcs + 0) + (1 + Ba + ((1 + Bm + 0) + ((1 + Bsc + 0) + 0)))))) := by
  have hH := hD.fc.hooks
  refine hc_decCall (Pre := fun _ _ => True) (FunSpec.and (pure_words_of hF.hX) (Frames.funSpec_dom _))
    (Inv.calleeCostP_of_calleeCost cwo) (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s _ hs vs _ callee v st ⟨hR, hd, hbe⟩ _ _
    obtain ⟨hm, hg, v', hv', -⟩ := hR (by simp [Good])
    cases hv'
    refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h)
      (fun r t _ _ h => qc_locals hH h _)
    have hs3 : TP H Γ0 s0 p0 e0 Mw Nn Cc
        (setVarHOLFinite (nm "w") v { st with locals := s.locals }) := by
      obtain ⟨hn, hc, hN, hml, Γ, hT, hgs⟩ := hs
      exact ⟨(lk_set_ne _ _ (by decide)).trans hn, (lk_set_ne _ _ (by decide)).trans hc, hN,
        (lk_set_ne _ _ (by decide)).trans hml, Γ,
        trk_congr hH hT hm hg hd hbe, by rw [show (setVarHOLFinite (nm "w") v
          { st with locals := s.locals }).memory = s.memory from hm]; exact hgs⟩
    refine hc_pre (P := TP H Γ0 s0 p0 e0 Mw Nn Cc) ?_ (fun u _ hu => by rw [hu]; exact hs3)
    refine hc_seq (R := fun r u => (r = none ∧ TP H Γ0 s0 p0 e0 Mw Nn Cc u) ∨
        (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
      (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
    · refine hc_callD (Pre := fun _ _ => True) (FunSpec.and (charge_spec hF.hX) (Frames.funSpec_dom _))
        (Inv.calleeCostP_of_calleeCost ccg) (fun _ _ _ _ _ _ => trivial) ?_ ?_
      · intro s' _ hs' vs _ callee v st' ⟨hR, hd, hbe⟩ _
        obtain ⟨e, a, -, he, hg, hcase⟩ := hR (by simp [Good])
        obtain ⟨-, -, -, -, Γ, hT, -⟩ := id hs'
        rw [show gword (callEntryStateHOLFinite s' callee) nmEv = gword s' nmEv from rfl,
          trk_ev hT he0.2.2, Option.some.injEq] at he
        subst he
        rcases hcase with ⟨hr, -, -⟩ | ⟨-, hle, hm⟩
        · cases hr
        · have hmod : ModifiesOnly (fun a => ∃ k ∈ [8, 23], a = e0.base + BitVec.ofNat 64 (8 * k))
              s'.memory st'.memory := by
            rw [hm]
            exact modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _) ⟨8, by simp, rfl⟩ _)
              ⟨23, by simp, rfl⟩ _
          obtain ⟨Γ', hT', hgs'⟩ := tp_gas hD hord0 hL0 he0 hsz0 hs' (by simp [gasKs]) hmod hg hd hbe
            (by rw [hm]; exact gs_charge hle)
          obtain ⟨hn, hc, hN, hml, -⟩ := hs'
          exact Or.inl ⟨rfl, hn, hc, hN, hml, Γ', trk_congr hH hT' rfl rfl rfl rfl, hgs'⟩
      · intro s' _ hs' vs _ callee r st' ⟨hR, hd, hbe⟩ _ habn
        obtain ⟨e, a, -, -, hg, hcase⟩ := hR (good_of_abn habn)
        rcases hcase with ⟨-, -, hm⟩ | ⟨hr, -, -⟩
        · obtain ⟨-, -, -, -, Γ, hT, hgs⟩ := hs'
          exact Or.inr ⟨by simp, qc_of_trk (trk_congr hH hT hm hg hd hbe) (by
            show GS st'.memory e0.base ≤ _; rw [hm]; exact hgs)⟩
        · subst hr; rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
    · refine hc_pre (P := TP H Γ0 s0 p0 e0 Mw Nn Cc) ?_
        (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
      refine hc_seq (R := fun r u => (r = none ∧ TP H Γ0 s0 p0 e0 Mw Nn Cc u) ∨
          (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
        (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
      · refine hc_callD (Pre := fun _ _ => True) (FunSpec.and (csg_spec hF.hX) (Frames.funSpec_dom _))
          (Inv.calleeCostP_of_calleeCost ccs) (fun _ _ _ _ _ _ => trivial) ?_ ?_
        · intro s' _ hs' vs _ callee v st' ⟨hR, hd, hbe⟩ _
          obtain ⟨e, a, -, he, hg, hcase⟩ := hR (by simp [Good])
          obtain ⟨-, -, -, -, Γ, hT, -⟩ := id hs'
          rw [show gword (callEntryStateHOLFinite s' callee) nmEv = gword s' nmEv from rfl,
            trk_ev hT he0.2.2, Option.some.injEq] at he
          subst he
          have hgs := gs_csg hcase
          have hmod : ModifiesOnly (fun a => ∃ k ∈ [9, 8, 24], a = e0.base + BitVec.ofNat 64 (8 * k))
              s'.memory st'.memory := by
            rcases hcase with ⟨-, -, hm⟩ | ⟨-, -, -, hm⟩ | ⟨-, -, hr, -⟩
            · rw [hm]; exact modifiesOnly_upd (modifiesOnly_refl _ _) ⟨9, by simp, rfl⟩ _
            · rw [hm]
              unfold csgMem
              exact modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _)
                ⟨9, by simp, rfl⟩ _) ⟨8, by simp, rfl⟩ _) ⟨24, by simp, rfl⟩ _
            · cases hr
          obtain ⟨Γ', hT', hgs'⟩ := tp_gas hD hord0 hL0 he0 hsz0 hs' (by simp [gasKs]) hmod hg hd hbe hgs
          obtain ⟨hn, hc, hN, hml, -⟩ := hs'
          exact Or.inl ⟨rfl, hn, hc, hN, hml, Γ', trk_congr hH hT' rfl rfl rfl rfl, hgs'⟩
        · intro s' _ hs' vs _ callee r st' ⟨hR, hd, hbe⟩ _ habn
          obtain ⟨e, a, -, -, hg, hcase⟩ := hR (good_of_abn habn)
          rcases hcase with ⟨-, hr, -⟩ | ⟨-, -, hr, -⟩ | ⟨-, -, -, hm⟩
          · subst hr; rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
          · subst hr; rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
          · obtain ⟨-, -, -, -, Γ, hT, hgs⟩ := hs'
            exact Or.inr ⟨by simp, qc_of_trk (trk_congr hH hT hm hg hd hbe) (by
              show GS st'.memory e0.base ≤ _; rw [hm]; exact hgs)⟩
      · exact hc_pre (hcf_tail_65536 hF hD hsc ca cm csc hord0 hL0 he0 hsz0 hcf hJ0)
          (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
  · intro s _ _ vs _ callee r st ⟨hR, _⟩ _ habn
    obtain ⟨-, -, v', hv', -⟩ := hR (good_of_abn habn)
    subst hv'
    rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h



/-- **The body of `create_finish`.** -/
private theorem hcf_hoare_65536 (hF : FoldOK σ X guestC H) (hD : DrvCfg guestC H tEV tCK)
    (hsc : SumSpecA σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs)
      (PWtopM tEV tCK []) (fun _ _ _ _ _ _ => True))
    {Bw Bcg Bcs Ba Bm Bsc : Nat} (cwo : CalleeCost σ X (nm "words_of") Bw)
    (ccg : CalleeCost σ X (nm "charge_gas") Bcg) (ccs : CalleeCost σ X (nm "charge_state_gas") Bcs)
    (ca : CalleeCost σ X (nm "alloc") Ba) (cm : Inv.CalleeCostP σ X (nm "memcpy") (fun vs _ => ∃ n : BitVec 64, vs[2]? = some (.val (.word n)) ∧ n.toNat ≤ 65536) Bm)
    (csc : CondCost σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen65536 vs) Bsc)
    (hG0 : G guestC H Γ0 s0) (hp0 : ptrsOf s0 = some p0) (hord0 : p0.Ordered)
    (hL0 : Layout guestC p0 Γ0) (he0 : EvRun tEV Γ0 s0 e0) (hsz0 : 280 ≤ e0.size)
    {Mw : BitVec 64} (hMl : s0.locals.lookup (nm "msg") = some (.val (.word Mw)))
    (hcf : CfOK guestC Γ0 s0.memory p0 Mw) (hJ0 : JrNZ s0) :
    HC σ X (fun u => u = s0) cfBody (QC H gw Γ0 s0 p0 e0) (bCfBody Bw Bcg Bcs Ba Bm Bsc) := by
  have hH := hD.fc.hooks
  have hT0 : Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ0 s0 := trk_refl hG0 hp0
  refine hc_dec fun s1 _ hs1 v hv _ => ?_
  rw [hs1] at hv ⊢
  obtain ⟨Cc, rfl⟩ := ev_load_word hv
  refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h) (fun r t _ _ h => qc_locals hH h _)
  refine hc_dec fun s2 _ hs2 v2 hv2 _ => ?_
  rw [hs2] at hv2 ⊢
  obtain ⟨Nn, rfl⟩ := ev_load_word hv2
  refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h) (fun r t _ _ h => qc_locals hH h _)
  set u2 := setVarHOLFinite (nm "n") (.val (.word Nn))
    (setVarHOLFinite (nm "code") (.val (.word Cc)) s0) with hu2
  have hT2 : Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ0 u2 := trk_congr hH hT0 rfl rfl rfl rfl
  have hn2 : u2.locals.lookup (nm "n") = some (.val (.word Nn)) := lk_set_self _ _ _
  have hc2 : u2.locals.lookup (nm "code") = some (.val (.word Cc)) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hm2 : u2.locals.lookup (nm "msg") = some (.val (.word Mw)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hMl)
  have hq : ∀ u : State σ, u = u2 → ∀ r, QC H gw Γ0 s0 p0 e0 r (emptyLocalsHOLFinite u) := by
    intro u hu r
    subst hu
    exact qc_of_trk (trk_congr hH hT2 rfl rfl rfl rfl) (le_refl _)
  refine hc_seq (R := fun r u => (r = none ∧ u = u2) ∨ (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
    (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
  · refine hc_ite ?_ (hc_skip fun u _ ⟨hu, _⟩ => Or.inl ⟨rfl, hu⟩)
    refine hc_ite ?_ (hc_skip fun u _ ⟨⟨hu, _⟩, _⟩ => Or.inl ⟨rfl, hu⟩)
    exact hc_raise fun u _ ⟨⟨hu, _⟩, _⟩ v _ => Or.inr ⟨by simp, hq u hu _⟩
  · refine hc_pre (P := fun u => u = u2) ?_
      (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
    refine hc_seq (R := fun r u => (r = none ∧ u = u2 ∧ Nn.toNat ≤ 65536) ∨
        (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
      (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
    · refine hc_ite (hc_raise fun u _ ⟨hu, _⟩ v _ => Or.inr ⟨by simp, hq u hu _⟩) ?_
      refine hc_skip fun u _ ⟨hu, hc⟩ => Or.inl ⟨rfl, hu, ?_⟩
      rw [hu] at hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_cw] at hx
      rw [lv_of rfl hn2] at hy
      cases hx; cases hy
      have := lower_false hxy
      simpa using this
    · refine hc_pre (hcf_gas_65536 hF hD hsc cwo ccg ccs ca cm csc hord0 hL0 he0 hsz0 hcf hJ0 (Nn := Nn) (Cc := Cc)) ?_
      intro u _ h
      rcases h with ⟨-, hu, hN⟩ | ⟨h, -⟩
      · rw [hu]; exact ⟨hn2, hc2, hN, hm2, Γ0, hT2, le_refl _⟩
      · exact absurd rfl h



end cf65536

/-- `create_finish` bound with `n ≤ 65536`: **`54.55B`** (down from `152.47B`!). -/
def bCf65536 : Nat := bCfBody 2 0 1 2 (Copy.Tiny.tinyCopy 65536) bSC65536

theorem cf_condCost_65536 :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "create_finish") (sgA 2 [Hooks.gJn])
      (CfPre guestC tEV) bCf65536 := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hD := Hooks.drvCfg_guestHooksR (σ := σ)
  have hsc := Frames.setCode_guestR (σ := σ)
  have cwo : CalleeCost σ guestCtx (nm "words_of") 2 := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have ccg : CalleeCost σ guestCtx (nm "charge_gas") 0 := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have ccs : CalleeCost σ guestCtx (nm "charge_state_gas") 1 := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have ca : CalleeCost σ guestCtx (nm "alloc") 2 := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have cm : Inv.CalleeCostP σ guestCtx (nm "memcpy")
      (fun vs _ => ∃ n : BitVec 64, vs[2]? = some (.val (.word n)) ∧ n.toNat ≤ 65536)
      (Copy.Tiny.tinyCopy 65536) :=
    Copy.Bound.memcpy_bound (M := 65536) (by decide) guestCtx_code
  have csc : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "set_code") (sgSet [Hooks.gJn])
      (fun vs s _ => JrNZ s ∧ CodeLen65536 vs) bSC65536 := by
    intro vs body callee rs hl
    refine (sc_cost_65536 (σ := σ) vs body callee rs hl).pre ?_
    intro s _ ⟨hloc, Γ, p, hG, hp, ha, hJ, hL⟩
    exact ⟨hloc, Γ, p, hG, hp, ha, Frames.reqOK_jrs Frames.setCaps_g hG hJ, hL⟩
  rintro vs body callee rs hl s0 hs ⟨hloc, Γ0, p0, hG0, hp0, -, ⟨e0, he0⟩, hJ0, hcf0⟩ hg
  rw [hF.hX] at hl
  obtain ⟨rfl, -, A, B, rfl, hshA, -, hlA, -⟩ := lookupCode_two code_cf (by decide) hl
  obtain ⟨Mw, rfl⟩ := val_of_shapeEq_one hshA
  have hMl : s0.locals.lookup (nm "msg") = some (.val (.word Mw)) := by rw [hloc]; exact hlA
  have hcf := hcf0 Mw rfl p0 hp0
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0
  cases hq0
  have hsz0 : 280 ≤ e0.size := by
    have := (hL0.1 e0 he0.1).2.2.2.1; rw [he0.2.1] at this; exact this
  exact (hcf_hoare_65536 hF hD hsc cwo ccg ccs ca cm csc hG0 hp0 hord0 hL0 he0 hsz0 hMl hcf hJ0).2 s0 hs rfl hg

#eval ("tlPM6", tlPM6)
#eval ("bGaM6", bGaM6)
#eval ("bSC65536", bSC65536)
#eval ("bCf65536", bCf65536)

end InitECandidate.Solver.M6.CfFast65536

#print axioms InitECandidate.Solver.M6.CfFast65536.cf_condCost_65536
