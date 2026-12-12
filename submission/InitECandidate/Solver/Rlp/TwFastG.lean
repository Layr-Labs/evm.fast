import InitECandidate.Solver.Rlp.TwFast
import InitECandidate.Solver.Rlp.HdrFast
import InitECandidate.Solver.MemSafe.Loc.Lookup
import InitECandidate.Solver.Band.RootPre
import InitECandidate.Solver.MemSafe.Rec.WireR

/-!
# Heap-bounded `trie_walk` and `trie_lookup` under `G` (`Rlp/TwFastG.lean`)

Under `G guestC guestHooksR Γ s` and `NullOrNd (Band.NdOf Γ) root`:
- `MemSafe.Loc.walk_body` maintains `WI (Band.NdOf Γ) M be NB NL`, so every node visited by
  `trie_walk` belongs to `Band.NdOf Γ` (with `M` fixed).
- Every zero-length extension step (`zQ` with `M v = 2`) visits a `tNEXT` object `o ∈ Γ` of size
  `≥ 56` inside `[heapBase, heapEnd)` (`251,658,240` bytes).
- By disjointness of `Layout`, `v ↦ (v.toNat - heapBase) / 56` is injective on zero-length
  extension nodes in `Band.NdOf Γ` into `Fin extCap` (`extCap = 4,493,897`).
- Thus `trie_walk` executes at most `(64 * (extCap + 2) + (extCap + 1) + 1) * (twLBFast + 1)
  ≈ 26.58B` ticks (down from `203.3T`, **`7,650×`** smaller!).
- Combined with `Rlp.HdrFast.k2n_callee_hspan` (`314.6M` vs `68.7B`), `trie_lookup` under
  `G ∧ NullOrNd (Band.NdOf Γ) root` costs `tlPFastG ≈ 26.89B` (**`7,560×`** smaller!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp.TwFastG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Loc
open InitECandidate.Solver.Spec.Mpt (NullOrNd NdClosed byteOf nsz nsz_ge)
open InitECandidate.Solver.Band (NdOf node_facts ndClosed_of_G)
open InitECandidate.Solver.Rlp InitECandidate.Solver.Rlp.TwFast

variable {σ : Type}

/-! ## 1. General injective-rank pigeonhole for `runLenG` -/

theorem runLen_full_fin {Q : BitVec 64 → Bool} {G : BitVec 64 → BitVec 64}
    {f : BitVec 64 → Nat} {K : Nat}
    (hf : ∀ v, Q v = true → f v < K)
    (hinj : ∀ v w, Q v = true → Q w = true → f v = f w → v = w)
    (v : BitVec 64) (h : runLenG Q G (K + 1) v = K + 1) :
    runLenG Q G (K + 1) (G v) = K + 1 := by
  have hall := (runLenG_eq_iff Q G (K + 1) v).mp h
  rw [runLenG_eq_iff]
  intro m hm
  rw [iterG_succ']
  by_cases hlast : m + 1 < K + 1
  · exact hall (m + 1) hlast
  · have hm' : m + 1 = K + 1 := by omega
    rw [hm']
    have hKpos : 1 ≤ K := by
      have := hf _ (hall 0 (by omega))
      omega
    obtain ⟨a, b, hab, hb, he⟩ := pigeon_nat K
      (fun m => if m ≤ K then f (iterG G m v) else 0)
      (fun m => by
        split
        · exact hf _ (hall m (by omega))
        · omega)
    simp only [if_pos (show a ≤ K by omega), if_pos hb] at he
    have he' : iterG G a v = iterG G b v :=
      hinj _ _ (hall a (by omega)) (hall b (by omega)) he
    have hK : K + 1 = (K + 1 - b) + b := by omega
    have e1 : iterG G ((K + 1 - b) + b) v = iterG G ((K + 1 - b) + a) v := by
      rw [iterG_add, iterG_add, he']
    rw [hK, e1]
    exact hall _ (by omega)

/-! ## 2. `extCap`: at most `4,493,897` `tNEXT` objects in `Γ` -/

def extCap : Nat := (heapEnd - heapBase) / 56

open Classical in
noncomputable def zQNd (Nd : BitVec 64 → Prop) (D : BitVec 64 → Prop)
    (M : BitVec 64 → HolWordLab 64) (v : BitVec 64) : Bool :=
  decide (Nd v ∧ zQ D M v = true)

theorem zQNd_true {Nd : BitVec 64 → Prop} {D : BitVec 64 → Prop}
    {M : BitVec 64 → HolWordLab 64} {v : BitVec 64}
    (h : zQNd Nd D M v = true) : Nd v ∧ zQ D M v = true := by
  classical
  simpa [zQNd] using h

theorem zQNd_mk {Nd : BitVec 64 → Prop} {D : BitVec 64 → Prop}
    {M : BitVec 64 → HolWordLab 64} {v : BitVec 64}
    (h1 : Nd v) (h2 : zQ D M v = true) : zQNd Nd D M v = true := by
  classical
  simp [zQNd, h1, h2]

theorem ext_rank_bound {Γ : Gam} {s0 : State σ} {M : Mem}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0)
    (hNF : NodeFrame (NdOf Γ) s0.memory M) :
    (∀ v, zQNd (NdOf Γ) guestCtx.memaddrs M v = true → (v.toNat - heapBase) / 56 < extCap) ∧
    (∀ v w, zQNd (NdOf Γ) guestCtx.memaddrs M v = true →
      zQNd (NdOf Γ) guestCtx.memaddrs M w = true →
      (v.toNat - heapBase) / 56 = (w.toNat - heapBase) / 56 → v = w) := by
  have hE : heapEnd < 2 ^ 62 := by decide
  have h56_of : ∀ v, zQNd (NdOf Γ) guestCtx.memaddrs M v = true →
      ∃ o ∈ Γ, o.base = v ∧ heapBase ≤ o.base.toNat ∧ o.base.toNat + 56 ≤ heapEnd ∧ 56 ≤ o.size := by
    intro v hv
    obtain ⟨⟨o, ho, rfl, hnt⟩, hz⟩ := zQNd_true hv
    have hm2 : M o.base = .word (BitVec.ofNat 64 2) := by
      classical
      simp only [zQ, decide_eq_true_eq] at hz
      exact hz.2.2.1
    obtain ⟨p, -, hord, hlo, hhi, hk⟩ := node_facts hG ho hnt
    have hpE : p.hp ≤ heapEnd := hord.2.1
    have hnsz : 0 < nsz (rd s0.memory o.base) := by have := nsz_ge (rd s0.memory o.base); omega
    have hM0 : M o.base = s0.memory o.base :=
      hNF o.base ⟨o, ho, rfl, hnt⟩ o.base le_rfl (by omega)
    have hrd2 : rd s0.memory o.base = 2 := by
      unfold rd; rw [← hM0, hm2]; rfl
    rcases hk with ⟨-, hr, -⟩ | ⟨-, hr, -⟩ | ⟨-, -, hsz, -⟩ | ⟨-, hr, -⟩
    · exact absurd (hr.symm.trans hrd2) (by decide)
    · exact absurd (hr.symm.trans hrd2) (by decide)
    · exact ⟨o, ho, rfl, hlo, by omega, hsz⟩
    · exact absurd (hr.symm.trans hrd2) (by decide)
  obtain ⟨p, -, -, hLay, -⟩ := id hG
  refine ⟨?_, ?_⟩
  · intro v hv
    obtain ⟨o, -, rfl, hlo, hhi, -⟩ := h56_of v hv
    have hsp : heapEnd - heapBase = 251658240 := by decide
    have hec : extCap = 4493897 := by decide
    omega
  · intro v w hv hw heq
    obtain ⟨o1, ho1, rfl, hlo1, hhi1, hsz1⟩ := h56_of v hv
    obtain ⟨o2, ho2, rfl, hlo2, hhi2, hsz2⟩ := h56_of w hw
    by_cases hne : o1 = o2
    · rw [hne]
    · exfalso
      obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.mp ho1
      obtain ⟨j, hj, rfl⟩ := List.mem_iff_getElem.mp ho2
      have hij : i ≠ j := fun h => hne (by subst h; rfl)
      have hdisj := hLay.2 i j hi hj hij
      unfold Obj.lo Obj.hi at hdisj
      omega

/-! ## 3. Heap-bounded `trie_walk` under `G` (`twPFastG ≈ 26.58B`) -/

abbrev twPFastG : Nat := (64 * (extCap + 1 + 1) + (extCap + 1) + 1) * (twLBFast + 1) + 0

theorem tw_while_costG {Γ : Gam} {s0 : State σ} {M : Mem} {be : Bool} {NB NL : BitVec 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0)
    (hNF : NodeFrame (NdOf Γ) s0.memory M)
    (hNL : NL.toNat ≤ 64)
    (hNib : ∀ j, j < NL.toNat → byteOf M be (NB + BitVec.ofNat 64 j) < 16) :
    Spec.CostP σ guestCtx
      (fun s => twA guestCtx.memaddrs s ≤ 64 ∧ WI (NdOf Γ) M be NB NL s)
      (.while twCond twLoopBody)
      ((64 * (extCap + 1 + 1) + (extCap + 1) + 1) * (twLBFast + 1)) := by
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
  have hbody : Inv.CostP σ guestCtx (fun s => InvI s ∧ CondTrue s twCond) twLoopBody twLBFast :=
    Inv.CostP.pre twBody_costP_fast (fun s _ ⟨⟨_, hwi⟩, _⟩ => hTI s hwi)
  have hwi_clk : ∀ s : PanSemStateFiniteExact 64 σ, WI (NdOf Γ) M be NB NL s →
      WI (NdOf Γ) M be NB NL (decClockHOLFinite s) := fun _ h => h
  refine costP_while_doomedP InvI μ (64 * (extCap + 1 + 1) + (extCap + 1)) Doomed
    hbody (fun s ⟨h1, h2⟩ => ⟨h1, hwi_clk s h2⟩) ?_ ?_ ?_
  · intro s _ ⟨hA, _⟩ _ _
    have h2 : runLenG Q (zG M) (extCap + 1) (wl s (nm "node")) ≤ extCap + 1 :=
      runLenG_le _ _ _ _
    have := Nat.mul_le_mul_right (extCap + 2) hA
    dsimp only [μ]
    omega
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
      have h2 : runLenG Q (zG M) (extCap + 1) (wl t (nm "node")) ≤ extCap + 1 :=
        runLenG_le _ _ _ _
      have := Nat.mul_le_mul_right (extCap + 2) (Nat.succ_le_of_lt hlt)
      rw [Nat.succ_mul] at this
      refine ⟨⟨by omega, hwi'⟩, ?_⟩
      dsimp only [μ]
      omega
    · rw [hA0] at hAt
      have hV' : s.locals.lookup (nm "node") = some (.val (.word V)) := hV
      obtain ⟨N0, POS0, hW0, hle0, hNd0⟩ := id hwi
      have hVeq : V = N0 := by
        have h1 := hV'.symm.trans hW0.1
        simpa using h1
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
      have hnotfull : runLenG Q (zG M) (extCap + 1) V ≠ extCap + 1 :=
        fun h => hnd ⟨hs, hwi, V, hV', h⟩
      have hR0 : runLenG Q (zG M) (extCap + 1) V =
          runLenG Q (zG M) extCap (zG M V) + 1 := by
        simp only [runLenG, hQV, if_true]
      have hle := runLenG_le Q (zG M) extCap (zG M V)
      have hR1 := runLenG_succ_of_lt Q (zG M) extCap (zG M V) (by omega)
      refine ⟨⟨by rw [hAt]; exact hA, hwi'⟩, ?_⟩
      dsimp only [μ]
      rw [hAt, wl_of hV', wl_of hn', hR1, hR0]
      omega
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
      rw [show wordCmpHOL .notEqual V (BitVec.ofNat 64 0) = true by
        simp [wordCmpHOL]; exact hV0] at this
      exact this
    refine ⟨hcond, fun hg => ?_⟩
    have hd := tw_doom guestCtx_code M V hQ' (decClockHOLFinite s) hs ⟨hM0, hV⟩ hg
    obtain ⟨hr, hm, hn⟩ := hd
    have hwb := walk_body guestCtx_code hNS hCl hNib (decClockHOLFinite s) hs
      ⟨hwi_clk s hwi, Spec.condTrue_decClock.mpr hcond⟩ (by rw [hr]; simp [Tracked])
    refine ⟨Or.inl hr, inCtx_eval (s := decClockHOLFinite s) hs twLoopBody, hwb.1 hr,
      zG M V, hn, runLen_full_fin hfB hfInj V hfull⟩

def TwPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ s0 N NB NL, vs = [.val (.word N), .val (.word NB), .val (.word NL)] ∧
    G guestC (guestHooksR (σ := σ)) Γ s0 ∧
    NodeFrame (NdOf Γ) s0.memory s.memory ∧
    NullOrNd (NdOf Γ) N ∧ NL.toNat ≤ 64 ∧
    (∀ j, j < NL.toNat → byteOf s.memory s.be (NB + BitVec.ofNat 64 j) < 16)

theorem tw_callee_fastG : Inv.CalleeCostP σ guestCtx (nm "trie_walk") TwPreG twPFastG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hAl, hBl, hCl⟩ :=
    lookupCode_three code_trie_walk (by decide) (by decide) (by decide) hl
  unfold twBody twPFastG
  refine Inv.costP_dec fun s _ ⟨hloc, Γ, s0, N, NB, NL, hvs, hG, hNF, hNd, hNL, hNib⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hw := tw_while_costG (σ := σ) hG hNF hNL hNib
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
  unfold twA
  rw [wl_of hnl, wl_of hpos]
  refine (cnt_le_n _ _ _).trans ?_
  simpa using hNL

/-! ## 4. Heap-bounded `trie_lookup` under `G` (`tlPFastG ≈ 26.89B`) -/

def TlPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ s0 N H, vs = [.val (.word N), .val (.word H)] ∧
    G guestC (guestHooksR (σ := σ)) Γ s0 ∧
    NodeFrame (NdOf Γ) s0.memory s.memory ∧
    MemSafe.St2.NibSep s (NdOf Γ) ∧
    NullOrNd (NdOf Γ) N

abbrev tlPFastG : Nat := (1 + Rlp.HdrFast.bK2nHspan + 0) + (1 + twPFastG + 0)

theorem tl_callee_fastG : Inv.CalleeCostP σ guestCtx (nm "trie_lookup") TlPreG tlPFastG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hAl, hBl⟩ :=
    lookupCode_two code_trie_lookup (by decide) hl
  intro s hs ⟨hloc, Γ, s0, N, H, hvs, hG, hNF0, hSep, hNd⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  obtain ⟨O, hgO, hO8, hOb1, hOb2, hsep⟩ := hSep
  have hE : heapEnd < 2 ^ 62 := by decide
  have hSE : heapEnd ≤ scratchEnd := by decide
  have hgl : s.globals.lookup (nm "mpt_nib_scratch") = some (.val (.word O)) :=
    AllocImpl.lookup_of_gword hgO
  have hlr : s.locals.lookup (nm "root") = some (.val (.word N)) := by rw [hloc]; exact hAl
  have hlk : s.locals.lookup (nm "key_hash32") = some (.val (.word H)) := by rw [hloc]; exact hBl
  suffices hC : Inv.CostP σ guestCtx (fun t => t = s) MemSafe.Loc.tlBody tlPFastG from
    hC s hs rfl hg
  unfold MemSafe.Loc.tlBody tlPFastG
  refine Inv.costP_seq (R := fun t => t.globals = s.globals ∧ t.locals = s.locals ∧
      NodeFrame (NdOf Γ) s0.memory t.memory ∧ Band4.NibOK t.memory s.be O 64 ∧ t.be = s.be) ?_ ?_ ?_
  · refine Inv.costP_callD Rlp.HdrFast.k2n_callee_hspan ?_
    rintro u _ rfl vs' hvs' _
    obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  · refine hoare_callD ((MemSafe.Helpers.foot_key_to_nibbles guestCtx_code).and
        (Band4.ret_key_to_nibbles guestCtx_code)) ?_
    rintro u _ rfl vs' hvs' callee w st ⟨hfoot, hret⟩ _ _
    rw [evs_cons (ev_lw hlk) (evs_cons (ev_cw _ 32) (evs_cons (by rw [ev_gv]; exact hgl) evs_nil))] at hvs'
    simp only [Option.some.injEq] at hvs'
    subst hvs'
    have hON : O.toNat + 2 * (BitVec.ofNat 64 32).toNat < 2 ^ 64 := by
      simp only [BitVec.toNat_ofNat]; omega
    obtain ⟨hgs, hm⟩ := hfoot (by simp [Good]) ⟨O, BitVec.ofNat 64 32, rfl, rfl, Or.inr (by
      simp only [BitVec.toNat_ofNat]; omega)⟩
    obtain ⟨hbe, hnib⟩ := hret _ _ _ rfl hON w rfl
    refine ⟨hgs, rfl, ?_, hnib, hbe⟩
    have hnf1 : NodeFrame (NdOf Γ) u.memory st.memory :=
      nodeFrame_of_sep hO8 hsep (hm.mono fun a ⟨D, N', hD, hN', hov⟩ => by
        simp [MemSafe.argW, MemSafe.wordOf] at hD hN'
        subst hD; subst hN'; simpa using hov)
    intro a ha c hc1 hc2
    have htag : rd u.memory a = rd s0.memory a :=
      rd_nf hNF0 ha le_rfl (by have := nsz_ge (rd s0.memory a); omega)
    rw [hnf1 a ha c hc1 (by rw [htag]; exact hc2), hNF0 a ha c hc1 hc2]
  · refine Inv.costP_call tw_callee_fastG ?_ (fun _ _ _ _ h => by cases h)
    rintro t _ ⟨hgs, hl2, hnf, hnib, hbe⟩ vs' hvs' _
    have hglt : t.globals.lookup (nm "mpt_nib_scratch") = some (.val (.word O)) := by rw [hgs]; exact hgl
    have hlrt : t.locals.lookup (nm "root") = some (.val (.word N)) := by rw [hl2]; exact hlr
    rw [evs_cons (ev_lw hlrt) (evs_cons (by rw [ev_gv]; exact hglt) (evs_cons (ev_cw _ 64) evs_nil))] at hvs'
    simp only [Option.some.injEq] at hvs'
    subst hvs'
    exact ⟨Γ, s0, N, O, BitVec.ofNat 64 64, rfl, hG, hnf, hNd, by decide, fun j hj => by
      have := hnib j (by simpa using hj)
      show byteOf t.memory t.be _ < 16
      rw [hbe]; exact this⟩

#eval ("extCap", extCap)
#eval ("twPFastG", twPFastG)
#eval ("tlPFastG", tlPFastG)

end InitECandidate.Solver.Rlp.TwFastG

#print axioms InitECandidate.Solver.Rlp.TwFastG.tw_callee_fastG
#print axioms InitECandidate.Solver.Rlp.TwFastG.tl_callee_fastG
