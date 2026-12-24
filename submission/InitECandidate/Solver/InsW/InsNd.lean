import InitECandidate.Solver.KeyL.InsNode
import InitECandidate.Solver.Band.RootPre
import InitECandidate.Solver.Spec.Inv.BePreserved

/-!
# `_mpt_insert_node` under disjoint heap-resident trie nodes (`NdShape` + `NdDisj` + `KeyNib`)

In a `G` state at `mpt_set`, the trie node set `Nd = NdOf Γ` satisfies `NdShape M₀ Nd HP`
(`HP ≤ heapEnd`) and `NdDisj M₀ Nd`, and the nibble key `(K, KL)` satisfies `KeyNib be₀ M₀ K KL Lv`
with `(KL - Lv).toNat ≤ 64`.

Every descending iteration of `_mpt_insert_node` only zeroes the hash cache `N + 8, N + 16, N + 24`
of the visited node `N ∈ Nd`. By `NdDisj`, those cache cells are disjoint from every node's tag
(`a`), extension `prefix_len` (`a + 40`), extension child (`a + 48`), and branch children
(`a + 32 + 8i`, `i < 16`). Thus every node's structure cells remain equal to `M₀` throughout the
descent, and the next visited node stays in `NullOrNd Nd`.

Any step that does not decrease `(KL - Lv).toNat` must be an extension node `N ∈ Nd` with
`M₀ N = 2` and `M₀ (N + 40) = 0`, stepping deterministically along `N ↦ nxt M₀ N`. Because
extension nodes have size `≥ 56` and lie pairwise disjointly in `[heapBase, heapEnd)`, there are
at most `Emax = (heapEnd - heapBase) / 56 = 4,493,897` such nodes. By pigeonhole, a run of
`Emax + 1` consecutive zero-prefix extension nodes repeats a node and therefore never terminates
(`InsDoomedD`). Thus the loop terminates in at most `insMbD + 1 = 292,103,437` iterations, giving
`priceD = 10,778,032,618,414` (down from `InsW.priceW ≈ 8.71 × 10^25`).
-/

set_option autoImplicit false
set_option maxHeartbeats 8000000
set_option maxRecDepth 100000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.InsW
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.Spec.Mpt
open InitECandidate.Solver.MemSafe (rd heapBase heapEnd NullSafe)

variable {σ : Type} {X : Ctx 64}

/-! ## Structural agreement and preservation under `memAfter` -/

/-- Every node in `Nd` keeps its tag, extension length/child, and branch children equal to `M₀`. -/
def AgreesCore (M₀ : Mem) (Nd : BitVec 64 → Prop) (M : Mem) : Prop :=
  ∀ a, Nd a →
    M a = M₀ a ∧
    (M₀ a = .word 2 → M (a + 40) = M₀ (a + 40) ∧ M (a + 48) = M₀ (a + 48)) ∧
    (M₀ a = .word 3 → ∀ i : Nat, i < 16 → M (slot a i) = M₀ (slot a i))

theorem agreesCore_refl (M₀ : Mem) (Nd : BitVec 64 → Prop) : AgreesCore M₀ Nd M₀ :=
  fun _ _ => ⟨rfl, fun _ => ⟨rfl, rfl⟩, fun _ _ _ => rfl⟩

private theorem add_ne_cache {M₀ : Mem} {Nd : BitVec 64 → Prop} {HP : Nat}
    (hHP : HP ≤ heapEnd) (hSh : NdShape M₀ Nd HP) (hDj : NdDisj M₀ Nd)
    {N a : BitVec 64} (hN : Nd N) (ha : Nd a) {d : Nat}
    (hd : d < nsz (rd M₀ a)) (hd8 : d ≠ 8) (hd16 : d ≠ 16) (hd24 : d ≠ 24) :
    a + BitVec.ofNat 64 d ≠ N + 8 ∧
    a + BitVec.ofNat 64 d ≠ N + 16 ∧
    a + BitVec.ofNat 64 d ≠ N + 24 := by
  have hE : heapEnd < 2 ^ 63 := by decide
  obtain ⟨hNlo, hNhi, -, -, -⟩ := hSh N hN
  obtain ⟨halo, hahi, -, -, -⟩ := hSh a ha
  have hNsz := nsz_ge (rd M₀ N)
  have hasz := nsz_le (rd M₀ a)
  have hN8 : (N + 8 : BitVec 64).toNat = N.toNat + 8 := by
    rw [show (N + 8 : BitVec 64) = N + BitVec.ofNat 64 8 from rfl, BitVec.toNat_add, BitVec.toNat_ofNat]
    omega
  have hN16 : (N + 16 : BitVec 64).toNat = N.toNat + 16 := by
    rw [show (N + 16 : BitVec 64) = N + BitVec.ofNat 64 16 from rfl, BitVec.toNat_add, BitVec.toNat_ofNat]
    omega
  have hN24 : (N + 24 : BitVec 64).toNat = N.toNat + 24 := by
    rw [show (N + 24 : BitVec 64) = N + BitVec.ofNat 64 24 from rfl, BitVec.toNat_add, BitVec.toNat_ofNat]
    omega
  have had : (a + BitVec.ofNat 64 d).toNat = a.toNat + d := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]
    omega
  by_cases hEq : a = N
  · subst hEq
    refine ⟨fun h => ?_, fun h => ?_, fun h => ?_⟩ <;>
    · have := congrArg BitVec.toNat h; omega
  · rcases hDj N a hN ha (Ne.symm hEq) with hsep | hsep <;>
    · refine ⟨fun h => ?_, fun h => ?_, fun h => ?_⟩ <;>
      · have := congrArg BitVec.toNat h; omega

theorem agreesCore_memAfter {M₀ M : Mem} {Nd : BitVec 64 → Prop} {HP : Nat}
    (hHP : HP ≤ heapEnd) (hSh : NdShape M₀ Nd HP) (hDj : NdDisj M₀ Nd)
    (hAg : AgreesCore M₀ Nd M) {N S : BitVec 64} (hN : Nd N)
    (hS : S ≠ 0 → M S = .word N) : AgreesCore M₀ Nd (memAfter M N S) := by
  have keepAt : ∀ (a : BitVec 64) (ha : Nd a) (d : Nat),
      d < nsz (rd M₀ a) → d ≠ 8 → d ≠ 16 → d ≠ 24 →
      memAfter M N S (a + BitVec.ofNat 64 d) = M (a + BitVec.ofNat 64 d) := by
    intro a ha d hd hd8 hd16 hd24
    by_contra hne
    obtain ⟨-, hloc⟩ := memAfter_change_at hS _ hne
    obtain ⟨h1, h2, h3⟩ := add_ne_cache hHP hSh hDj hN ha hd hd8 hd16 hd24
    rcases hloc with h | h | h
    · exact h1 h
    · exact h2 h
    · exact h3 h
  intro a ha
  obtain ⟨h0, hext, hbr⟩ := hAg a ha
  refine ⟨?_, fun h2 => ?_, fun h3 i hi => ?_⟩
  · have := keepAt a ha 0 (by have := nsz_ge (rd M₀ a); omega) (by omega) (by omega) (by omega)
    simpa [h0] using this
  · have hrd : rd M₀ a = 2 := by unfold rd; rw [h2]
    have hnsz : nsz (rd M₀ a) = 56 := by rw [hrd, nsz_2]
    obtain ⟨h40, h48⟩ := hext h2
    refine ⟨?_, ?_⟩
    · have := keepAt a ha 40 (by omega) (by omega) (by omega) (by omega)
      rw [show (a + 40 : BitVec 64) = a + BitVec.ofNat 64 40 from rfl, this, ← show (a + 40 : BitVec 64) = a + BitVec.ofNat 64 40 from rfl, h40]
    · have := keepAt a ha 48 (by omega) (by omega) (by omega) (by omega)
      rw [show (a + 48 : BitVec 64) = a + BitVec.ofNat 64 48 from rfl, this, ← show (a + 48 : BitVec 64) = a + BitVec.ofNat 64 48 from rfl, h48]
  · have hrd : rd M₀ a = 3 := by unfold rd; rw [h3]
    have hnsz : nsz (rd M₀ a) = 176 := by rw [hrd, nsz_3]
    have := keepAt a ha (32 + 8 * i) (by omega) (by omega) (by omega) (by omega)
    unfold slot
    rw [this, ← slot, hbr h3 i hi]

theorem heapZ_memAfter {M : Mem} {N S : BitVec 64} (hS : S ≠ 0 → M S = .word N) :
    HeapZ M (memAfter M N S) := by
  intro a _
  by_cases h : memAfter M N S a = M a
  · exact Or.inl h
  · exact Or.inr (memAfter_change hS a h)

/-! ## Branch step: `slot = slot N idx` with `idx < 16`, and `M N = .word 3` -/

private theorem hoare_br_slot_inner (hC : X.code.lookup = guestCode) {M : Mem}
    {N K KL Lv : BitVec 64} {be : Bool} (hN0 : N ≠ 0) :
    Hoare σ X
      (fun s => s.locals.lookup (nm "node") = some (.val (.word N)) ∧
        s.locals.lookup (nm "key") = some (.val (.word K)) ∧
        s.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        s.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
        s.memory = M ∧ M N ≠ .word 2 ∧
        KeyNib be M K KL Lv ∧ s.be = be ∧ GoZ s)
      insMain
      (fun r t => r = none → t.locals.lookup go_ = some (.val (.word 1)) →
        (∃ w : BitVec 64, t.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
          ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
        M N ≠ .word 0 ∧ M N ≠ .word 1) := by
  unfold insMain
  refine hoare_ite ?_ ?_
  · rintro s hs ⟨⟨hN, -⟩, w, hw, hw0⟩
    exfalso
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lw hN] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    exact hN0 (by simpa [wordCmpHOL] using hxy)
  · rintro s hs ⟨⟨hN, hK, hKL, hLv, hmem0, hne2, hKN, hbe, hgo⟩, -⟩
    have H : Hoare σ X (fun u => u = s) insNode
        (fun r t => r = none → t.locals.lookup go_ = some (.val (.word 1)) →
          (∃ w : BitVec 64, t.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
            ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
          M N ≠ .word 0 ∧ M N ≠ .word 1) := by
      unfold insNode
      refine hoare_dec fun s0 _ hs0 vk hvk _ => ?_
      subst s0
      obtain ⟨wN, hwN, -, rfl⟩ := ev_load_one hvk
      rw [ev_add_cw hN 0] at hwN; cases hwN
      have hNzero : N + BitVec.ofNat 64 0 = N := by simp
      rw [hNzero, hmem0]
      refine hoare_conseq (P := fun u => u = setVarHOLFinite (nm "k") (.val (M N)) s)
        (Q := fun r t => r = none → t.locals.lookup go_ = some (.val (.word 1)) →
          (∃ w : BitVec 64, t.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
            ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
          M N ≠ .word 0 ∧ M N ≠ .word 1) ?_
        (fun _ _ h => h)
        (fun r t _ _ h hr hgo1 => ?_)
      · refine hoare_guard_seq (funRet_mpt_fail hC) ?_
        refine hoare_seq (R := fun r t => r = none ∧
            t.locals.lookup (nm "node") = some (.val (.word N)) ∧
            t.locals.lookup (nm "key") = some (.val (.word K)) ∧
            t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
            t.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
            t.locals.lookup (nm "k") = some (.val (M N)) ∧
            t.locals.lookup go_ = some (.val (.word 0)) ∧
            M N ≠ .word 0 ∧
            KeyNib be t.memory K KL Lv ∧ t.be = be) ?_
          (fun _ _ _ hr _ h => absurd h.1 hr) ?_
        · refine hoare_callD ((funSpec_node_invalidate hC).and (funSpec_be0 _))
            fun t _ ⟨ht, hc0⟩ vs' hvs' callee v st ⟨hR, hbe'⟩ _ => ?_
          subst ht
          have hkt : (setVarHOLFinite (nm "k") (.val (M N)) s).locals.lookup (nm "k") =
              some (.val (M N)) := lk_set_self _ _ _
          have hne0 : M N ≠ .word 0 := by
            obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
            rw [ev_lv, hkt] at ha; rw [ev_cw] at hb
            cases hb
            simp only [Option.some.injEq, ValueHOL.val.injEq] at ha
            have hneq := equal_false hab
            intro e; rw [e] at ha; exact hneq (HolWordLab.word.inj ha).symm
          obtain ⟨N', hN', hmem, -⟩ := hR v rfl
          have hn1 : (setVarHOLFinite (nm "k") (.val (M N)) s).locals.lookup (nm "node") =
              some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hN
          rw [evs_cons (ev_lw hn1) evs_nil] at hvs'
          simp only [Option.some.injEq] at hvs'
          rw [← hvs'] at hN'
          simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hN'
          subst hN'
          refine ⟨rfl, hn1, by rw [lk_set_ne _ _ (by decide)]; exact hK,
            by rw [lk_set_ne _ _ (by decide)]; exact hKL,
            by rw [lk_set_ne _ _ (by decide)]; exact hLv, hkt,
            by rw [lk_set_ne _ _ (by decide)]; exact hgo, hne0, ?_, hbe'.trans hbe⟩
          show KeyNib be st.memory K KL Lv
          rw [hmem]
          show KeyNib be (zero3 s.memory N) K KL Lv
          rw [hmem0]
          exact keyNib_heapZ (heapZ_zero3 _ _) hKN
        · unfold insKinds
          refine hoare_ite ?_ (hoare_ite ?_ ?_)
          · -- k == 1: insLeaf keeps go = 0
            refine hoare_post (hoare_term (F := GoZ) kp_insLeaf (fun _ h => h.1.2.2.2.2.2.2.1)) ?_
            intro r t _ _ h hr hgo1
            rcases h with ⟨-, hg0⟩ | ⟨v, hv⟩
            · rcases hg0 with hg0 | hg0 <;> (rw [hg0] at hgo1; simp at hgo1)
            · rw [hv] at hr; cases hr
          · -- k == 2: impossible since M N ≠ .word 2
            rintro t _ ⟨⟨⟨-, -, -, -, -, hk, -, -⟩, _⟩, w, hw, hw0⟩
            exfalso
            obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
            rw [ev_lv, hk] at hx; rw [ev_cw] at hy; cases hy
            have heq := equal_true hxy
            simp only [Option.some.injEq, ValueHOL.val.injEq] at hx
            exact hne2 (hx.trans (congrArg HolWordLab.word heq))
          · -- branch
            rintro t ht ⟨⟨⟨-, hn, hk, hkl, hlv, hkt, hgot, hne0, hKNt, hbet⟩, hc1⟩, -⟩
            have hne1 : M N ≠ .word 1 := by
              obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc1
              rw [ev_lv, hkt] at ha; rw [ev_cw] at hb; cases hb
              simp only [Option.some.injEq, ValueHOL.val.injEq] at ha
              have hneq := equal_false hab
              intro e; rw [e] at ha; exact hneq (HolWordLab.word.inj ha).symm
            have Hbr : Hoare σ X (fun z => z = t) insBranch
                (fun r z => r = none → z.locals.lookup go_ = some (.val (.word 1)) →
                  (∃ w : BitVec 64, z.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
                    ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
                  M N ≠ .word 0 ∧ M N ≠ .word 1) := by
              unfold insBranch
              refine hoare_ite ?_ ?_
              · -- level == klen: insBrEnd keeps go = 0
                refine hoare_post (hoare_term (F := GoZ) kp_insBrEnd (fun z hz => by rw [hz.1]; exact hgot)) ?_
                intro r u _ _ h hr hgo1
                rcases h with ⟨-, hg0⟩ | ⟨v, hv⟩
                · rcases hg0 with hg0 | hg0 <;> (rw [hg0] at hgo1; simp at hgo1)
                · rw [hv] at hr; cases hr
              · -- insBrDesc
                rintro u hu ⟨hu', hcEq⟩
                subst u
                have hlt : Lv.toNat < KL.toNat := by
                  obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hcEq
                  rw [ev_lw hlv] at ha; rw [ev_lw hkl] at hb; cases ha; cases hb
                  have hneq := equal_false hab
                  have hle := hKNt.1
                  have : Lv.toNat ≠ KL.toNat := fun e => hneq (BitVec.eq_of_toNat_eq e)
                  omega
                have Hdesc : Hoare σ X (fun z => z = t) insBrDesc
                    (fun r z => r = none → z.locals.lookup go_ = some (.val (.word 1)) →
                      (∃ w : BitVec 64, z.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
                        ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
                      M N ≠ .word 0 ∧ M N ≠ .word 1) := by
                  unfold insBrDesc
                  refine hoare_dec fun u1 _ hu1 vidx hvidx _ => ?_
                  subst u1
                  obtain ⟨idx, rfl, hidx16⟩ := ev_keyByte hk hlv hKNt hbet hlt hvidx
                  have hns : Hoare σ X (fun z => z = setVarHOLFinite (nm "idx") (.val (.word idx)) t)
                      (.seq (.assign .local (nm "r") (lv (nm "node")))
                        (.seq (.assign .local (nm "next_node") (.load .one childAddr))
                          (.seq (.assign .local (nm "next_slot") childAddr)
                            (.seq (.assign .local (nm "next_level") (.op .add [lv (nm "level"), cw 1]))
                              (.assign .local (nm "go") (cw 1))))))
                      (fun r z => r = none →
                        z.locals.lookup (nm "next_slot") = some (.val (.word (slot N idx.toNat)))) := by
                    have hA : N + (BitVec.ofNat 64 32 + idx * BitVec.ofNat 64 8) = slot N idx.toNat := by
                      unfold slot
                      have e1 : BitVec.ofNat 64 (32 + 8 * idx.toNat) =
                          BitVec.ofNat 64 32 + idx * BitVec.ofNat 64 8 := by
                        apply BitVec.eq_of_toNat_eq
                        simp only [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat]
                        omega
                      rw [e1]
                    refine hoare_seq (R := fun r z => r = none ∧
                        z.locals.lookup (nm "node") = some (.val (.word N)) ∧
                        z.locals.lookup (nm "idx") = some (.val (.word idx)))
                      (hoare_assign fun z _ hz v _ _ => by
                        subst hz
                        exact ⟨rfl, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn,
                          by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _⟩)
                      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                    refine hoare_seq (R := fun r z => r = none ∧
                        z.locals.lookup (nm "node") = some (.val (.word N)) ∧
                        z.locals.lookup (nm "idx") = some (.val (.word idx)))
                      (hoare_assign fun z _ ⟨_, h1, h2⟩ v _ _ =>
                        ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact h1,
                          by rw [lk_set_ne _ _ (by decide)]; exact h2⟩)
                      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                    refine hoare_seq (R := fun r z => r = none ∧
                        z.locals.lookup (nm "next_slot") = some (.val (.word (slot N idx.toNat))))
                      (hoare_assign fun z _ ⟨_, h1, h2⟩ v hv _ => by
                        have hca : ev z childAddr = some (.val (.word (slot N idx.toNat))) := by
                          rw [← hA]
                          exact ev_add3 (ev_lw h1) (ev_cw _ 32) (ev_mul2 (ev_lw h2) (ev_cw _ 8))
                        rw [hca] at hv; cases hv
                        exact ⟨rfl, lk_set_self _ _ _⟩)
                      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                    refine hoare_seq (R := fun r z => r = none ∧
                        z.locals.lookup (nm "next_slot") = some (.val (.word (slot N idx.toNat))))
                      (hoare_assign fun z _ ⟨_, hns'⟩ v _ _ =>
                        ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact hns'⟩)
                      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                    refine hoare_assign fun z _ ⟨_, hns'⟩ v _ _ _ => by
                      rw [lk_set_ne _ _ (by decide)]; exact hns'
                  refine hoare_conseq hns (fun _ _ h => h) ?_
                  intro r z _ _ hz hr _
                  refine ⟨⟨slot N idx.toNat, ?_, idx.toNat, hidx16, rfl⟩, hne0, hne1⟩
                  show (z.locals.resVarEq (nm "idx", _)).lookup (nm "next_slot") = _
                  rw [lookup_resVarEq_ne _ _ (by decide)]
                  exact hz hr
                exact Hdesc t hu rfl
            exact Hbr t ht rfl
      · have hgo1' : t.locals.lookup go_ = some (.val (.word 1)) := by
          change (t.locals.resVarEq (nm "k", _)).lookup go_ = _ at hgo1
          rwa [lookup_resVarEq_ne _ _ (by decide)] at hgo1
        obtain ⟨⟨w, hw, idx, hidx, rfl⟩, hne0, hne1⟩ := h hr hgo1'
        refine ⟨⟨slot N idx, ?_, idx, hidx, rfl⟩, hne0, hne1⟩
        show (t.locals.resVarEq (nm "k", _)).lookup (nm "next_slot") = _
        rw [lookup_resVarEq_ne _ _ (by decide)]
        exact hw
    exact H s hs rfl

/-- On a branch step (`M N ≠ 2`) under `KeyNib`, a descending iteration sets `slot = slot N idx`
for some `idx < 16`, and `M N ∉ {0, 1}`. -/
theorem ins_branch_info (hC : X.code.lookup = guestCode) {M : Mem} {N K KL Lv : BitVec 64}
    {be : Bool} (hN0 : N ≠ 0) :
    Hoare σ X
      (fun s => s.locals.lookup (nm "node") = some (.val (.word N)) ∧
        s.locals.lookup (nm "key") = some (.val (.word K)) ∧
        s.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        s.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
        s.memory = M ∧ M N ≠ .word 2 ∧
        KeyNib be M K KL Lv ∧ s.be = be)
      insLoopBody
      (fun r t => r = none → t.locals.lookup go_ = some (.val (.word 1)) →
        (∃ idx : Nat, idx < 16 ∧ t.locals.lookup (nm "slot") = some (.val (.word (slot N idx)))) ∧
        M N ≠ .word 0 ∧ M N ≠ .word 1) := by
  have hQres : ∀ {y : MlS}, y ≠ go_ → y ≠ nm "slot" → ∀ old (r : Option (PanSemResultExact 64))
      (t : PanSemStateFiniteExact 64 σ),
      (r = none → t.locals.lookup go_ = some (.val (.word 1)) →
        (∃ idx : Nat, idx < 16 ∧ t.locals.lookup (nm "slot") = some (.val (.word (slot N idx)))) ∧
        M N ≠ .word 0 ∧ M N ≠ .word 1) →
      (r = none → ({ t with locals := t.locals.resVarEq (y, old) }).locals.lookup go_ = some (.val (.word 1)) →
        (∃ idx : Nat, idx < 16 ∧
          ({ t with locals := t.locals.resVarEq (y, old) }).locals.lookup (nm "slot") = some (.val (.word (slot N idx)))) ∧
        M N ≠ .word 0 ∧ M N ≠ .word 1) := by
    intro y hy1 hy2 old r t h hr hg
    have hg' : t.locals.lookup go_ = some (.val (.word 1)) := by
      change (t.locals.resVarEq (y, old)).lookup go_ = _ at hg
      rwa [lookup_resVarEq_ne _ _ hy1] at hg
    obtain ⟨⟨idx, hi, hsl⟩, hne0, hne1⟩ := h hr hg'
    refine ⟨⟨idx, hi, ?_⟩, hne0, hne1⟩
    show (t.locals.resVarEq (y, old)).lookup (nm "slot") = _
    rw [lookup_resVarEq_ne _ _ hy2]
    exact hsl
  have hsetP : ∀ {y : MlS}, y ≠ nm "node" → y ≠ nm "key" → y ≠ nm "klen" → y ≠ nm "level" →
      ∀ v (s : PanSemStateFiniteExact 64 σ),
      (s.locals.lookup (nm "node") = some (.val (.word N)) ∧
        s.locals.lookup (nm "key") = some (.val (.word K)) ∧
        s.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        s.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
        s.memory = M ∧ M N ≠ .word 2 ∧ KeyNib be M K KL Lv ∧ s.be = be) →
      ((setVarHOLFinite y v s).locals.lookup (nm "node") = some (.val (.word N)) ∧
        (setVarHOLFinite y v s).locals.lookup (nm "key") = some (.val (.word K)) ∧
        (setVarHOLFinite y v s).locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        (setVarHOLFinite y v s).locals.lookup (nm "level") = some (.val (.word Lv)) ∧
        (setVarHOLFinite y v s).memory = M ∧ M N ≠ .word 2 ∧
        KeyNib be M K KL Lv ∧ (setVarHOLFinite y v s).be = be) := by
    intro y h1 h2 h3 h4 v s ⟨hn, hk, hkl, hlv, hm0, hne2, hkn, hbe⟩
    exact ⟨by rw [lk_set_ne _ _ h1]; exact hn, by rw [lk_set_ne _ _ h2]; exact hk,
      by rw [lk_set_ne _ _ h3]; exact hkl, by rw [lk_set_ne _ _ h4]; exact hlv, hm0, hne2, hkn, hbe⟩
  let P0 : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    s.locals.lookup (nm "node") = some (.val (.word N)) ∧
    s.locals.lookup (nm "key") = some (.val (.word K)) ∧
    s.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
    s.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
    s.memory = M ∧ M N ≠ .word 2 ∧ KeyNib be M K KL Lv ∧ s.be = be
  unfold insLoopBody
  refine hoare_dec fun s0 _ hp0 v0 _ _ => hoare_conseq (P := P0) ?_
    (fun t _ ht => by subst ht; exact hsetP (y := nm "r") (by decide) (by decide) (by decide) (by decide) v0 s0 hp0)
    (fun r t _ _ h => hQres (by decide) (by decide) _ r t h)
  refine hoare_dec fun s1 _ hp1 v1 _ _ => hoare_conseq (P := P0) ?_
    (fun t _ ht => by subst ht; exact hsetP (y := nm "next_node") (by decide) (by decide) (by decide) (by decide) v1 s1 hp1)
    (fun r t _ _ h => hQres (by decide) (by decide) _ r t h)
  refine hoare_dec fun s2 _ hp2 v2 _ _ => hoare_conseq (P := P0) ?_
    (fun t _ ht => by subst ht; exact hsetP (y := nm "next_slot") (by decide) (by decide) (by decide) (by decide) v2 s2 hp2)
    (fun r t _ _ h => hQres (by decide) (by decide) _ r t h)
  refine hoare_dec fun s3 _ hp3 v3 _ _ => hoare_conseq (P := P0) ?_
    (fun t _ ht => by subst ht; exact hsetP (y := nm "next_level") (by decide) (by decide) (by decide) (by decide) v3 s3 hp3)
    (fun r t _ _ h => hQres (by decide) (by decide) _ r t h)
  unfold insInner
  refine hoare_seq (R := fun r t => r = none ∧
      t.locals.lookup (nm "node") = some (.val (.word N)) ∧
      t.locals.lookup (nm "key") = some (.val (.word K)) ∧
      t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
      t.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
      t.memory = M ∧ M N ≠ .word 2 ∧ KeyNib be M K KL Lv ∧ t.be = be ∧ GoZ t)
    (hoare_assign fun s _ hp v hv _ => by
      rw [ev_cw] at hv; cases hv
      have h' := hsetP (y := go_) (by decide) (by decide) (by decide) (by decide) (.val (.word 0)) s hp
      exact ⟨rfl, h'.1, h'.2.1, h'.2.2.1, h'.2.2.2.1, h'.2.2.2.2.1, h'.2.2.2.2.2.1,
        h'.2.2.2.2.2.2.1, h'.2.2.2.2.2.2.2, lk_set_self _ _ _⟩)
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_seq (R := fun r t => r = none → t.locals.lookup go_ = some (.val (.word 1)) →
      (∃ w : BitVec 64, t.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
        ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
      M N ≠ .word 0 ∧ M N ≠ .word 1)
    (hoare_pre (hoare_br_slot_inner hC hN0) fun _ _ h => h.2)
    (fun r _ _ hr _ _ hr' => absurd hr' hr) ?_
  unfold insTail
  refine hoare_seq (R := fun r t => r = none → t.locals.lookup go_ = some (.val (.word 1)) →
      (∃ w : BitVec 64, t.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
        ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
      M N ≠ .word 0 ∧ M N ≠ .word 1) ?_
    (fun r _ _ hr _ _ hr' => absurd hr' hr) ?_
  · refine Spec.hoare_ite ?_ ?_
    · -- `result = r` keeps `go` and `next_slot`
      refine hoare_assign fun s _ ⟨hp, _⟩ v _ _ _ hgo1 => by
        have hgo1' : s.locals.lookup go_ = some (.val (.word 1)) := by
          rwa [lk_set_ne _ _ (by decide)] at hgo1
        obtain ⟨⟨w0, hw0', idx, hi, rfl⟩, hne0, hne1⟩ := hp rfl hgo1'
        exact ⟨⟨slot N idx, by rw [lk_set_ne _ _ (by decide)]; exact hw0', idx, hi, rfl⟩, hne0, hne1⟩
    · -- `store slot r` does not modify locals
      intro s _ ⟨hp, _⟩ ht
      cases hs' : evaluateHOLFiniteState s (.store (lv (nm "slot")) (lv (nm "r"))) with
      | mk r t =>
        have hloc : r = none → t.locals = s.locals := by
          intro hr'
          have := hs'
          rw [evaluateHOLFiniteState_eq_evaluate_def] at this
          dsimp only at this
          split at this
          · split at this
            · split at this
              · simp only [Prod.mk.injEq] at this
                rw [← this.2]
              · simp [hr'] at this
            · simp [hr'] at this
          · simp [hr'] at this
        intro hr' hgo1
        have hl := hloc hr'
        rw [hl] at hgo1 ⊢
        exact hp rfl hgo1
  · -- `node = next_node; slot = next_slot; level = next_level`
    refine hoare_seq (R := fun r t => r = none ∧
        (t.locals.lookup go_ = some (.val (.word 1)) →
          (∃ w : BitVec 64, t.locals.lookup (nm "next_slot") = some (.val (.word w)) ∧
            ∃ idx : Nat, idx < 16 ∧ w = slot N idx) ∧
          M N ≠ .word 0 ∧ M N ≠ .word 1))
      (hoare_assign fun u _ hpu v _ _ => ⟨rfl, fun hgo1 => by
        have hgo1' : u.locals.lookup go_ = some (.val (.word 1)) := by
          rwa [lk_set_ne _ _ (by decide)] at hgo1
        obtain ⟨⟨w0, hw0', idx, hi, rfl⟩, hne0, hne1⟩ := hpu rfl hgo1'
        exact ⟨⟨slot N idx, by rw [lk_set_ne _ _ (by decide)]; exact hw0', idx, hi, rfl⟩, hne0, hne1⟩⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_seq (R := fun r t => r = none ∧
        (t.locals.lookup go_ = some (.val (.word 1)) →
          (∃ idx : Nat, idx < 16 ∧ t.locals.lookup (nm "slot") = some (.val (.word (slot N idx)))) ∧
          M N ≠ .word 0 ∧ M N ≠ .word 1))
      (hoare_assign fun u _ ⟨_, hpu⟩ v hv _ => ⟨rfl, fun hgo1 => by
        have hgo1' : u.locals.lookup go_ = some (.val (.word 1)) := by
          rwa [lk_set_ne _ _ (by decide)] at hgo1
        obtain ⟨⟨w0, hw0', idx, hi, rfl⟩, hne0, hne1⟩ := hpu hgo1'
        rw [ev_lv, hw0'] at hv; cases hv
        exact ⟨⟨idx, hi, lk_set_self _ _ _⟩, hne0, hne1⟩⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_assign fun u _ ⟨_, hpu⟩ v _ _ _ hgo1 => by
      have hgo1' : u.locals.lookup go_ = some (.val (.word 1)) := by
        rwa [lk_set_ne _ _ (by decide)] at hgo1
      obtain ⟨⟨idx, hi, hsl⟩, hne0, hne1⟩ := hpu hgo1'
      exact ⟨⟨idx, hi, by rw [lk_set_ne _ _ (by decide)]; exact hsl⟩, hne0, hne1⟩

/-! ## Zero-prefix extension run `rhoD` and pigeonhole over `Emax` -/

/-- Upper bound on the number of disjoint extension nodes (`size ≥ 56`) in `[heapBase, heapEnd)`. -/
def Emax : Nat := (heapEnd - heapBase) / 56

theorem emax_val : Emax = 4493897 := by decide

open Classical in
/-- `N` is a zero-prefix extension node of `Nd` in `M₀`. -/
noncomputable def ext0B (M₀ : Mem) (Nd : BitVec 64 → Prop) (N : BitVec 64) : Bool :=
  decide (Nd N ∧ M₀ N = .word 2 ∧ M₀ (N + 40) = .word 0)

theorem ext0B_iff {M₀ : Mem} {Nd : BitVec 64 → Prop} {N : BitVec 64} :
    ext0B M₀ Nd N = true ↔ Nd N ∧ M₀ N = .word 2 ∧ M₀ (N + 40) = .word 0 := by
  classical
  unfold ext0B; simp

/-- Remaining zero-prefix extension run from node `N` in fixed memory `M₀`, capped by `Emax + 1`. -/
noncomputable def rhoD (M₀ : Mem) (Nd : BitVec 64 → Prop) (N : BitVec 64) : Nat :=
  runLenG (width := 64) (ext0B M₀ Nd) (nxt M₀) (Emax + 1) N

theorem iterG_closedD {M₀ : Mem} {Nd : BitVec 64 → Prop} {HP : Nat}
    (hHP : HP ≤ heapEnd) (hSh : NdShape M₀ Nd HP) (hDj : NdDisj M₀ Nd)
    (v : BitVec 64) (h : ∀ m ≤ Emax, ext0B M₀ Nd (iterG (nxt M₀) m v) = true) :
    ext0B M₀ Nd (iterG (nxt M₀) (Emax + 1) v) = true := by
  have hpos : 0 < Emax := by rw [emax_val]; omega
  have hbucket : ∀ m ≤ Emax, ((iterG (nxt M₀) m v).toNat - heapBase) / 56 < Emax := by
    intro m hm
    obtain ⟨hNd, hM2, -⟩ := ext0B_iff.mp (h m hm)
    obtain ⟨hlo, hhi, -, -, -⟩ := hSh _ hNd
    have hrd : rd M₀ (iterG (nxt M₀) m v) = 2 := by unfold rd; rw [hM2]
    rw [hrd, nsz_2] at hhi
    have hE : heapEnd - heapBase = 251658240 := by decide
    have hEm := emax_val
    omega
  obtain ⟨a, b, hab, hb, he⟩ := pigeon_nat Emax
    (fun m => if m ≤ Emax then ((iterG (nxt M₀) m v).toNat - heapBase) / 56 else 0)
    (by intro m; split
        · rename_i hm; exact hbucket m hm
        · exact hpos)
  simp only [if_pos (show a ≤ Emax by omega), if_pos hb] at he
  have he' : iterG (nxt M₀) a v = iterG (nxt M₀) b v := by
    by_contra hne
    obtain ⟨hNa, hM2a, -⟩ := ext0B_iff.mp (h a (by omega))
    obtain ⟨hNb, hM2b, -⟩ := ext0B_iff.mp (h b hb)
    obtain ⟨hloa, -, -, -, -⟩ := hSh _ hNa
    obtain ⟨hlob, -, -, -, -⟩ := hSh _ hNb
    have hrda : rd M₀ (iterG (nxt M₀) a v) = 2 := by unfold rd; rw [hM2a]
    have hrdb : rd M₀ (iterG (nxt M₀) b v) = 2 := by unfold rd; rw [hM2b]
    have hsep := hDj _ _ hNa hNb hne
    rw [hrda, hrdb, nsz_2] at hsep
    omega
  have hK : Emax + 1 = (Emax + 1 - b) + b := by omega
  have e1 : iterG (nxt M₀) ((Emax + 1 - b) + b) v = iterG (nxt M₀) ((Emax + 1 - b) + a) v := by
    rw [iterG_add (nxt M₀) v (Emax + 1 - b) b, iterG_add (nxt M₀) v (Emax + 1 - b) a, he']
  rw [hK, e1]
  exact h _ (by omega)

theorem runLenD_full_step {M₀ : Mem} {Nd : BitVec 64 → Prop} {HP : Nat}
    (hHP : HP ≤ heapEnd) (hSh : NdShape M₀ Nd HP) (hDj : NdDisj M₀ Nd)
    (v : BitVec 64) (h : rhoD M₀ Nd v = Emax + 1) :
    rhoD M₀ Nd (nxt M₀ v) = Emax + 1 := by
  unfold rhoD at h ⊢
  have hall := (runLenG_eq_iff (ext0B M₀ Nd) (nxt M₀) _ v).mp h
  rw [runLenG_eq_iff]
  intro m hm
  rw [iterG_succ']
  by_cases hlast : m + 1 < Emax + 1
  · exact hall (m + 1) hlast
  · have : m + 1 = Emax + 1 := by omega
    rw [this]
    exact iterG_closedD hHP hSh hDj v (fun m hm => hall m (by omega))

/-! ## Invariant, measure, doomed states, decrease -/

def InvD (M₀ : Mem) (Nd : BitVec 64 → Prop) (be : Bool) (K KL : BitVec 64)
    (s : PanSemStateFiniteExact 64 σ) : Prop :=
  InsIW s ∧
  (wl s go_ ≠ 0 →
    AgreesCore M₀ Nd s.memory ∧
    s.locals.lookup (nm "key") = some (.val (.word K)) ∧
    s.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
    s.be = be ∧
    NullOrNd Nd (wl s (nm "node")) ∧
    KeyNib be s.memory K KL (wl s (nm "level")))

def InsDoomedD (M₀ : Mem) (Nd : BitVec 64 → Prop) (X : Ctx 64)
    (s : PanSemStateFiniteExact 64 σ) : Prop :=
  InCtx s X ∧ InsI s ∧ AgreesCore M₀ Nd s.memory ∧
  (∃ g : BitVec 64, s.locals.lookup go_ = some (.val (.word g)) ∧ g ≠ 0) ∧
  ∃ N : BitVec 64, s.locals.lookup (nm "node") = some (.val (.word N)) ∧
    rhoD M₀ Nd N = Emax + 1

open Classical in
noncomputable def insMuD (M₀ : Mem) (Nd : BitVec 64 → Prop)
    (s : PanSemStateFiniteExact 64 σ) : Nat :=
  if wl s go_ = 0 then 0 else if NZ s then
    2 + (wl s (nm "klen") - wl s (nm "level")).toNat * (Emax + 2) +
      rhoD M₀ Nd (wl s (nm "node"))
  else 1

def insMbD : Nat := 2 + 64 * (Emax + 2) + (Emax + 1)

theorem insMuD_le {M₀ : Mem} {Nd : BitVec 64 → Prop} {be : Bool} {K KL : BitVec 64}
    {s : PanSemStateFiniteExact 64 σ} (hI : InvD M₀ Nd be K KL s) :
    insMuD M₀ Nd s ≤ insMbD := by
  classical
  unfold insMuD insMbD
  split
  · omega
  rename_i hgo
  split
  · have hA := hI.1.2 hgo
    have hR : rhoD M₀ Nd (wl s (nm "node")) ≤ Emax + 1 := runLenG_le _ _ _ _
    have hm := Nat.mul_le_mul_right (Emax + 2) hA
    omega
  · omega

/-- A node in `Nd` has nonzero base (since `heapBase > 0`). -/
private theorem nd_ne_zero {M₀ : Mem} {Nd : BitVec 64 → Prop} {HP : Nat}
    (hSh : NdShape M₀ Nd HP) {N : BitVec 64} (hN : Nd N) : N ≠ 0 := by
  have hlo := (hSh N hN).1
  intro h; subst h
  have : heapBase = 2701131776 := rfl
  simp at hlo; omega

/-- If `rd M a ≠ 0` then `M a = .word (rd M a)`. -/
private theorem mem_eq_word_of_rd_ne_zero {M : Mem} {a : BitVec 64} (_h : rd M a ≠ 0) :
    M a = .word (rd M a) := by
  unfold rd
  cases hM : M a with
  | word w => rfl

/-- **The doomed step**: from a full zero-prefix extension run, every good iteration stays doomed. -/
theorem ins_doomD (hC : X.code.lookup = guestCode)
    (hinv : CalleeEscFree σ X (nm "node_invalidate"))
    (hcpl : CalleeEscFree σ X (nm "common_prefix_length"))
    {M₀ : Mem} {Nd : BitVec 64 → Prop} {HP : Nat}
    (hHP : HP ≤ heapEnd) (hSh : NdShape M₀ Nd HP) (hDj : NdDisj M₀ Nd)
    (s : PanSemStateFiniteExact 64 σ) (hd : InsDoomedD M₀ Nd X s) :
    CondTrue s goCond ∧
      (Good (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).1 →
        ((evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).1 = none ∨
          (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).1 = some .continue) ∧
        InsDoomedD M₀ Nd X (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).2) := by
  obtain ⟨hs, hI, hAg, ⟨g, hg, hg0⟩, N, hN, hfull⟩ := hd
  refine ⟨cond_of_go hg hg0, fun hgood => ?_⟩
  have hall := (runLenG_eq_iff (width := 64) (ext0B M₀ Nd) (nxt M₀) _ N).mp hfull
  have hpos : 0 < Emax := by rw [emax_val]; omega
  obtain ⟨hNd0, hM2, hM40⟩ := ext0B_iff.mp (hall 0 (by omega))
  obtain ⟨hNd1, -, -⟩ := ext0B_iff.mp (hall 1 (by omega))
  have hN0 : N ≠ 0 := nd_ne_zero hSh hNd0
  obtain ⟨hAg0, hAgExt, -⟩ := hAg N hNd0
  have hsM2 : s.memory N = .word 2 := hAg0.trans hM2
  have hsM40 : s.memory (N + 40) = .word 0 := (hAgExt hM2).1.trans hM40
  have hs' : InCtx (decClockHOLFinite s) X := hs
  have hquiet := ins_quiet (σ := σ) hC hinv hcpl hN0 hsM2 hsM40 (decClockHOLFinite s) hs'
    ⟨hN, rfl⟩ hgood
  obtain ⟨hr, hgo1⟩ := hquiet
  refine ⟨Or.inl hr, ?_⟩
  have hstep := ins_step (σ := σ) (X := X) hC (vn := s.locals.lookup (nm "node"))
    (vs := s.locals.lookup (nm "slot")) (vl := s.locals.lookup (nm "level"))
    (vk := s.locals.lookup (nm "klen")) (M := s.memory) (decClockHOLFinite s) hs'
    ⟨⟨rfl, rfl, rfl, rfl⟩, rfl⟩ (by rw [hr]; trivial)
  generalize ht' : (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).2 = t at hstep hgo1 ⊢
  rcases hstep with ⟨-, hp⟩ | ⟨v, hv⟩
  swap
  · rw [hr] at hv; cases hv
  rcases hp with hz' | hdp
  · rw [hz'] at hgo1
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hgo1
    exact absurd hgo1 (by decide)
  obtain ⟨N₁, S₁, Lv, K, off, pl, e1, e2, -, -, -, hgo', -, -, hsl', hn', hm', hcase⟩ := hdp
  rw [hN] at e1
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at e1
  subst e1
  have hIs := hI.resolve_left (not_goZ_of_cond (cond_of_go hg hg0))
  have hMS : S₁ ≠ 0 → s.memory S₁ = .word N := fun hS => hIs S₁ N e2 hN hS hN0
  obtain ⟨hoff, -, -, -⟩ : off = 48 ∧ s.memory N = .word 2 ∧ s.memory (N + 40) = .word pl ∧
      pl.toNat ≤ (K - Lv).toNat := by
    rcases hcase with ⟨_, _, h2⟩ | h
    · exact absurd hsM2 h2
    · exact h
  subst hoff
  have hIt : InsI t := by
    refine Or.inr fun S' N' h1 h2 h3 h4 => ?_
    rw [hsl'] at h1; rw [hn'] at h2
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h1 h2
    subst h1
    rw [hm']
    unfold memAfter
    by_cases hS0 : S₁ = 0
    · rw [if_pos hS0]; exact h2
    · rw [if_neg hS0]
      unfold upd
      by_cases hSa : N + 48 = S₁
      · rw [if_pos hSa]
        rcases zero3_cases s.memory N (N + 48) with h | h
        · rw [h, hSa, hMS hS0] at h2
          rw [HolWordLab.word.injEq] at h2
          rw [h2]
        · rw [h] at h2
          exact absurd (HolWordLab.word.inj h2).symm h4
      · rw [if_neg hSa]; exact h2
  have hAg' : AgreesCore M₀ Nd t.memory := by
    rw [hm']; exact agreesCore_memAfter hHP hSh hDj hAg hNd0 hMS
  have hnxt_eq : s.memory (N + 48) = .word (nxt M₀ N) := by
    rw [(hAgExt hM2).2]
    unfold nxt
    cases h48 : M₀ (N + 48) with
    | word w => rfl
  refine ⟨?_, hIt, hAg', ⟨1, hgo', by decide⟩, nxt M₀ N, ?_, ?_⟩
  · rw [← ht']; exact inCtx_eval hs' _
  · rw [hn', zero3_48, hnxt_eq]
  · exact runLenD_full_step hHP hSh hDj N hfull

/-- **The decrease** under `InvD`. -/
theorem ins_decD (hC : X.code.lookup = guestCode) (hNS : NullSafe X)
    {M₀ : Mem} {Nd : BitVec 64 → Prop} {HP : Nat} {be : Bool} {K0 KL0 : BitVec 64}
    (hHP : HP ≤ heapEnd) (hSh : NdShape M₀ Nd HP) (hDj : NdDisj M₀ Nd) (k : Nat) :
    Hoare σ X
      (fun s => InvD M₀ Nd be K0 KL0 s ∧ ¬ InsDoomedD M₀ Nd X s ∧
        CondTrue s goCond ∧ insMuD M₀ Nd s = k)
      insLoopBody
      (fun r t => r = none ∨ r = some .continue → InvD M₀ Nd be K0 KL0 t ∧ insMuD M₀ Nd t < k) := by
  classical
  intro s hs ⟨⟨⟨hI, hA0⟩, hAct⟩, hnd, hc, hk⟩ ht hexit
  have hgo := wl_go_ne hc
  obtain ⟨hAg, hKey, hKlen, hbe, hNodeN, hKN⟩ := hAct hgo
  have hstep := ins_step (σ := σ) (X := X) hC (vn := s.locals.lookup (nm "node"))
    (vs := s.locals.lookup (nm "slot")) (vl := s.locals.lookup (nm "level"))
    (vk := s.locals.lookup (nm "klen")) (M := s.memory) s hs ⟨⟨rfl, rfl, rfl, rfl⟩, rfl⟩ ht
  have hIs := hI.resolve_left (not_goZ_of_cond hc)
  have hbe' : (evaluateHOLFiniteState s insLoopBody).2.be = be :=
    (Spec.Inv.be_preserved s insLoopBody).trans hbe
  have hKey' : (evaluateHOLFiniteState s insLoopBody).2.locals.lookup (nm "key") =
      some (.val (.word K0)) := by
    have := keepsB_sound (σ := σ) (nm "key") insLoopBody (by decide_cbv) s
      (by rcases hexit with h | h <;> simp [LoopExit, h])
    rw [this]; exact hKey
  rcases hstep with ⟨hr0, hp⟩ | ⟨v, hv⟩
  swap
  · rcases hexit with h | h <;> rw [hv] at h <;> cases h
  generalize ht' : (evaluateHOLFiniteState s insLoopBody).2 = t at hp hbe' hKey' ⊢
  rcases hp with hz | hd
  · -- terminal
    have h0 : wl t go_ = 0 := by rw [wl_of hz]
    refine ⟨⟨⟨Or.inl hz, fun h => absurd h0 h⟩, fun h => absurd h0 h⟩, ?_⟩
    have hk1 : 1 ≤ k := by rw [← hk]; unfold insMuD; rw [if_neg hgo]; split <;> omega
    unfold insMuD; rw [if_pos h0]; omega
  obtain ⟨N, S, Lv, K, off, pl, e1, e2, e3, e4, hN, hgo1, hk', hl', hsl', hn', hm', hcase⟩ := hd
  have hKe : K = KL0 := by
    rw [hKlen] at e4
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at e4
    exact e4.symm
  subst hKe
  have hMS : S ≠ 0 → s.memory S = .word N := fun hS => hIs S N e2 e1 hS hN
  have hNhit : X.memaddrs N := hoare_node_hit (σ := σ) (X := X) hN s hs e1 ht
  have hNd : Nd N := by
    rw [wl_of e1] at hNodeN
    rcases hNodeN with hlt | hndN
    · exact absurd (hNS N hNhit) (by omega)
    · exact hndN
  have hwk0 : wl s (nm "klen") = K := wl_of e4
  have hwl0 : wl s (nm "level") = Lv := wl_of e3
  rw [hwl0] at hKN
  -- `InsI t`
  have hIt : InsI t := by
    refine Or.inr fun S' N' h1 h2 h3 h4 => ?_
    rw [hsl'] at h1; rw [hn'] at h2
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h1 h2
    subst h1
    rw [hm']
    unfold memAfter
    by_cases hS0 : S = 0
    · rw [if_pos hS0]; exact h2
    · rw [if_neg hS0]
      unfold upd
      by_cases hSa : N + off = S
      · rw [if_pos hSa]
        rcases zero3_cases s.memory N (N + off) with h | h
        · rw [h, hSa, hMS hS0] at h2
          rw [HolWordLab.word.injEq] at h2
          rw [h2]
        · rw [h] at h2
          exact absurd (HolWordLab.word.inj h2).symm h4
      · rw [if_neg hSa]; exact h2
  have hA : (K - (Lv + pl)).toNat + pl.toNat = (K - Lv).toNat ∧
      (Lv + pl).toNat = Lv.toNat + pl.toNat ∧ (Lv + pl).toNat ≤ K.toNat := by
    have hle := hKN.1
    rcases hcase with ⟨hLK, rfl, -⟩ | ⟨-, -, -, hpl⟩
    · have hlt : Lv.toNat < K.toNat := by
        have : Lv.toNat ≠ K.toNat := fun e => hLK (BitVec.eq_of_toNat_eq e)
        omega
      refine ⟨by bv_omega, by bv_omega, by bv_omega⟩
    · refine ⟨by bv_omega, by bv_omega, by bv_omega⟩
  have hAg' : AgreesCore M₀ Nd t.memory := by
    rw [hm']; exact agreesCore_memAfter hHP hSh hDj hAg hNd hMS
  have hKN' : KeyNib be t.memory K0 K (Lv + pl) := by
    have hZ : HeapZ s.memory t.memory := by rw [hm']; exact heapZ_memAfter hMS
    exact keyNib_mono (keyNib_heapZ hZ hKN) (by omega) hA.2.2
  -- Next node is in `NullOrNd Nd`
  have hNextNd : NullOrNd Nd (wl t (nm "node")) := by
    obtain ⟨hAg0, hAgExt, hAgBr⟩ := hAg N hNd
    obtain ⟨-, -, htag3, hExtChild, hBrChild⟩ := hSh N hNd
    rcases hcase with ⟨-, -, hne2⟩ | ⟨rfl, hM2, -, -⟩
    · -- Branch case: get `slot N idx` with `idx < 16` and `s.memory N ∉ {0, 1}`
      have hbr := ins_branch_info (σ := σ) (X := X) (M := s.memory) hC hN s hs
        ⟨e1, hKey, e4, e3, rfl, hne2, hKN, hbe⟩ ht
      rw [ht'] at hbr
      obtain ⟨⟨idx, hidx16, hsl_br⟩, hne0, hne1⟩ := hbr hr0 hgo1
      rw [hsl'] at hsl_br
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hsl_br
      have hM3 : M₀ N = .word 3 := by
        cases hM : M₀ N with
        | word w =>
          have hrd : rd M₀ N = w := by unfold rd; rw [hM]
          rw [hrd] at htag3
          have hne0' : w ≠ 0 := fun e => hne0 (hAg0.trans (by rw [hM, e]))
          have hne1' : w ≠ 1 := fun e => hne1 (hAg0.trans (by rw [hM, e]))
          have hne2' : w ≠ 2 := fun e => hne2 (hAg0.trans (by rw [hM, e]))
          have hw3 : w = 3 := by
            apply BitVec.eq_of_toNat_eq
            have h0 : w.toNat ≠ 0 := fun e => hne0' (BitVec.eq_of_toNat_eq e)
            have h1 : w.toNat ≠ 1 := fun e => hne1' (BitVec.eq_of_toNat_eq e)
            have h2 : w.toNat ≠ 2 := fun e => hne2' (BitVec.eq_of_toNat_eq e)
            have h3t : (3 : BitVec 64).toNat = 3 := rfl
            omega
          rw [hw3]
      have hzero_br : zero3 s.memory N (slot N idx) = s.memory (slot N idx) := by
        obtain ⟨h1, h2, h3⟩ := add_ne_cache hHP hSh hDj hNd hNd
          (d := 32 + 8 * idx)
          (by have hrd : rd M₀ N = 3 := by { unfold rd; rw [hM3] }; rw [hrd, nsz_3]; omega)
          (by omega) (by omega) (by omega)
        exact zero3_of_ne h1 h2 h3
      rw [hsl_br, hzero_br, hAgBr hM3 idx hidx16] at hn'
      have hchild : NullOrNd Nd (rd M₀ (slot N idx)) := hBrChild (by unfold rd; rw [hM3]) idx hidx16
      have hwlN : wl t (nm "node") = rd M₀ (slot N idx) := by
        unfold wl rd
        rw [hn']
      rw [hwlN]; exact hchild
    · -- Extension case: `off = 48`, `s.memory N = .word 2`
      have hM2₀ : M₀ N = .word 2 := hAg0.symm.trans hM2
      rw [zero3_48, (hAgExt hM2₀).2] at hn'
      have hchild : NullOrNd Nd (rd M₀ (N + 48)) := hExtChild (by unfold rd; rw [hM2₀])
      have hwlN : wl t (nm "node") = rd M₀ (N + 48) := by
        unfold wl rd
        rw [hn']
      rw [hwlN]; exact hchild
  refine ⟨⟨⟨hIt, fun _ => ?_⟩, fun _ => ⟨hAg', hKey', hk', hbe', hNextNd, by rw [wl_of hl']; exact hKN'⟩⟩, ?_⟩
  · rw [wl_of hk', wl_of hl']
    have := hA0 hgo
    rw [hwk0, hwl0] at this
    omega
  -- Measure decrease
  have hNZs : NZ s := ⟨N, e1, hN⟩
  have hks : k = 2 + (K - Lv).toNat * (Emax + 2) + rhoD M₀ Nd N := by
    rw [← hk]; unfold insMuD; rw [if_neg hgo, if_pos hNZs, hwk0, hwl0, wl_of e1]
  have hgo1' : wl t go_ ≠ 0 := by rw [wl_of hgo1]; decide
  by_cases hNZt : NZ t
  swap
  · unfold insMuD; rw [if_neg hgo1', if_neg hNZt]; omega
  have hkt : insMuD M₀ Nd t = 2 + (K - (Lv + pl)).toNat * (Emax + 2) +
      rhoD M₀ Nd (wl t (nm "node")) := by
    unfold insMuD; rw [if_neg hgo1', if_pos hNZt, wl_of hk', wl_of hl']
  rw [hkt, hks]
  have hR' : rhoD M₀ Nd (wl t (nm "node")) ≤ Emax + 1 := runLenG_le _ _ _ _
  by_cases hpl0 : 0 < pl.toNat
  · have hlt : (K - (Lv + pl)).toNat < (K - Lv).toNat := by omega
    have hmul : (K - (Lv + pl)).toNat * (Emax + 2) + (Emax + 2) ≤
        (K - Lv).toNat * (Emax + 2) := by
      rw [← Nat.succ_mul]; exact Nat.mul_le_mul_right _ hlt
    omega
  -- `pl = 0`: extension step with zero segment
  have hplz : pl.toNat = 0 := by omega
  have hAeq : (K - (Lv + pl)).toNat = (K - Lv).toNat := by omega
  rw [hAeq]
  obtain ⟨rfl, hM2, hM40, -⟩ : off = 48 ∧ s.memory N = .word 2 ∧ s.memory (N + 40) = .word pl ∧
      pl.toNat ≤ (K - Lv).toNat := by
    rcases hcase with ⟨_, rfl, _⟩ | h
    · simp at hplz
    · exact h
  have hpl_eq : pl = 0 := BitVec.eq_of_toNat_eq (by simpa using hplz)
  subst hpl_eq
  obtain ⟨hAg0, hAgExt, -⟩ := hAg N hNd
  have hM2₀ : M₀ N = .word 2 := hAg0.symm.trans hM2
  have hM40₀ : M₀ (N + 40) = .word 0 := (hAgExt hM2₀).1.symm.trans hM40
  have hq : ext0B M₀ Nd N = true := ext0B_iff.mpr ⟨hNd, hM2₀, hM40₀⟩
  have hltR : rhoD M₀ Nd N < Emax + 1 := by
    have hle : rhoD M₀ Nd N ≤ Emax + 1 := runLenG_le _ _ _ _
    have hne : rhoD M₀ Nd N ≠ Emax + 1 := fun h =>
      hnd ⟨hs, hI, hAg, go_of_cond hc, N, e1, h⟩
    omega
  have hstepR : rhoD M₀ Nd (nxt M₀ N) + 1 = rhoD M₀ Nd N :=
    runLenW_step (Q := ext0B M₀ Nd) (G := nxt M₀) (N := Emax) hq hltR
  have hnode_eq : wl t (nm "node") = nxt M₀ N := by
    rw [zero3_48, (hAgExt hM2₀).2] at hn'
    unfold wl nxt
    rw [hn']
  rw [hnode_eq]
  omega

/-! ## Conditional cost of `_mpt_insert_node` under `InsPreNd` (with nonempty extension prefix `ExtPos`) -/

noncomputable def insMuPos (s : PanSemStateFiniteExact 64 σ) : Nat := by
  classical
  exact if wl s go_ = 0 then 0
    else if NZ s then 2 + (wl s (nm "klen") - wl s (nm "level")).toNat
    else 1

theorem insMuPos_le {M₀ : Mem} {Nd : BitVec 64 → Prop} {be : Bool} {K0 KL0 : BitVec 64}
    {s : PanSemStateFiniteExact 64 σ} (hI : InvD M₀ Nd be K0 KL0 s) :
    insMuPos s ≤ 66 := by
  classical
  unfold insMuPos
  by_cases hgo : wl s go_ = 0
  · rw [if_pos hgo]; omega
  · rw [if_neg hgo]
    by_cases hnz : NZ s
    · rw [if_pos hnz]
      have hA := hI.1.2 hgo
      omega
    · rw [if_neg hnz]; omega

theorem ins_decPos (hC : X.code.lookup = guestCode) (hNS : NullSafe X)
    {M₀ : Mem} {Nd : BitVec 64 → Prop} {HP : Nat} {be : Bool} {K0 KL0 : BitVec 64}
    (hHP : HP ≤ heapEnd) (hSh : NdShape M₀ Nd HP) (hDj : NdDisj M₀ Nd)
    (hExtPos : ∀ a, Nd a → M₀ a = .word 2 → M₀ (a + 40) ≠ .word 0) (k : Nat) :
    Hoare σ X
      (fun s => InvD M₀ Nd be K0 KL0 s ∧ CondTrue s goCond ∧ insMuPos s = k)
      insLoopBody
      (fun r t => r = none ∨ r = some .continue → InvD M₀ Nd be K0 KL0 t ∧ insMuPos t < k) := by
  classical
  intro s hs ⟨⟨⟨hI, hA0⟩, hAct⟩, hc, hk⟩ ht hexit
  have hgo := wl_go_ne hc
  obtain ⟨hAg, hKey, hKlen, hbe, hNodeN, hKN⟩ := hAct hgo
  have hstep := ins_step (σ := σ) (X := X) hC (vn := s.locals.lookup (nm "node"))
    (vs := s.locals.lookup (nm "slot")) (vl := s.locals.lookup (nm "level"))
    (vk := s.locals.lookup (nm "klen")) (M := s.memory) s hs ⟨⟨rfl, rfl, rfl, rfl⟩, rfl⟩ ht
  have hIs := hI.resolve_left (not_goZ_of_cond hc)
  have hbe' : (evaluateHOLFiniteState s insLoopBody).2.be = be :=
    (Spec.Inv.be_preserved s insLoopBody).trans hbe
  have hKey' : (evaluateHOLFiniteState s insLoopBody).2.locals.lookup (nm "key") =
      some (.val (.word K0)) := by
    have := keepsB_sound (σ := σ) (nm "key") insLoopBody (by decide_cbv) s
      (by rcases hexit with h | h <;> simp [LoopExit, h])
    rw [this]; exact hKey
  rcases hstep with ⟨hr0, hp⟩ | ⟨v, hv⟩
  swap
  · rcases hexit with h | h <;> rw [hv] at h <;> cases h
  generalize ht' : (evaluateHOLFiniteState s insLoopBody).2 = t at hp hbe' hKey' ⊢
  rcases hp with hz | hd
  · -- terminal
    have h0 : wl t go_ = 0 := by rw [wl_of hz]
    refine ⟨⟨⟨Or.inl hz, fun h => absurd h0 h⟩, fun h => absurd h0 h⟩, ?_⟩
    have hk1 : 1 ≤ k := by rw [← hk]; unfold insMuPos; rw [if_neg hgo]; split <;> omega
    unfold insMuPos; rw [if_pos h0]; omega
  obtain ⟨N, S, Lv, K, off, pl, e1, e2, e3, e4, hN, hgo1, hk', hl', hsl', hn', hm', hcase⟩ := hd
  have hKe : K = KL0 := by
    rw [hKlen] at e4
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at e4
    exact e4.symm
  subst hKe
  have hMS : S ≠ 0 → s.memory S = .word N := fun hS => hIs S N e2 e1 hS hN
  have hNhit : X.memaddrs N := hoare_node_hit (σ := σ) (X := X) hN s hs e1 ht
  have hNd : Nd N := by
    rw [wl_of e1] at hNodeN
    rcases hNodeN with hlt | hndN
    · exact absurd (hNS N hNhit) (by omega)
    · exact hndN
  have hwk0 : wl s (nm "klen") = K := wl_of e4
  have hwl0 : wl s (nm "level") = Lv := wl_of e3
  rw [hwl0] at hKN
  have hIt : InsI t := by
    refine Or.inr fun S' N' h1 h2 h3 h4 => ?_
    rw [hsl'] at h1; rw [hn'] at h2
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h1 h2
    subst h1
    rw [hm']
    unfold memAfter
    by_cases hS0 : S = 0
    · rw [if_pos hS0]; exact h2
    · rw [if_neg hS0]
      unfold upd
      by_cases hSa : N + off = S
      · rw [if_pos hSa]
        rcases zero3_cases s.memory N (N + off) with h | h
        · rw [h, hSa, hMS hS0] at h2
          rw [HolWordLab.word.injEq] at h2
          rw [h2]
        · rw [h] at h2
          exact absurd (HolWordLab.word.inj h2).symm h4
      · rw [if_neg hSa]; exact h2
  have hA : (K - (Lv + pl)).toNat + pl.toNat = (K - Lv).toNat ∧
      (Lv + pl).toNat = Lv.toNat + pl.toNat ∧ (Lv + pl).toNat ≤ K.toNat := by
    have hle := hKN.1
    rcases hcase with ⟨hLK, rfl, -⟩ | ⟨-, -, -, hpl⟩
    · have hlt : Lv.toNat < K.toNat := by
        have : Lv.toNat ≠ K.toNat := fun e => hLK (BitVec.eq_of_toNat_eq e)
        omega
      refine ⟨by bv_omega, by bv_omega, by bv_omega⟩
    · refine ⟨by bv_omega, by bv_omega, by bv_omega⟩
  have hAg' : AgreesCore M₀ Nd t.memory := by
    rw [hm']; exact agreesCore_memAfter hHP hSh hDj hAg hNd hMS
  have hKN' : KeyNib be t.memory K0 K (Lv + pl) := by
    have hZ : HeapZ s.memory t.memory := by rw [hm']; exact heapZ_memAfter hMS
    exact keyNib_mono (keyNib_heapZ hZ hKN) (by omega) hA.2.2
  have hNextNd : NullOrNd Nd (wl t (nm "node")) := by
    obtain ⟨hAg0, hAgExt, hAgBr⟩ := hAg N hNd
    obtain ⟨-, -, htag3, hExtChild, hBrChild⟩ := hSh N hNd
    rcases hcase with ⟨-, -, hne2⟩ | ⟨rfl, hM2, -, -⟩
    · have hbr := ins_branch_info (σ := σ) (X := X) (M := s.memory) hC hN s hs
        ⟨e1, hKey, e4, e3, rfl, hne2, hKN, hbe⟩ ht
      rw [ht'] at hbr
      obtain ⟨⟨idx, hidx16, hsl_br⟩, hne0, hne1⟩ := hbr hr0 hgo1
      rw [hsl'] at hsl_br
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hsl_br
      have hM3 : M₀ N = .word 3 := by
        cases hM : M₀ N with
        | word w =>
          have hrd : rd M₀ N = w := by unfold rd; rw [hM]
          rw [hrd] at htag3
          have hne0' : w ≠ 0 := fun e => hne0 (hAg0.trans (by rw [hM, e]))
          have hne1' : w ≠ 1 := fun e => hne1 (hAg0.trans (by rw [hM, e]))
          have hne2' : w ≠ 2 := fun e => hne2 (hAg0.trans (by rw [hM, e]))
          have hw3 : w = 3 := by
            apply BitVec.eq_of_toNat_eq
            have h0 : w.toNat ≠ 0 := fun e => hne0' (BitVec.eq_of_toNat_eq e)
            have h1 : w.toNat ≠ 1 := fun e => hne1' (BitVec.eq_of_toNat_eq e)
            have h2 : w.toNat ≠ 2 := fun e => hne2' (BitVec.eq_of_toNat_eq e)
            have h3t : (3 : BitVec 64).toNat = 3 := rfl
            omega
          rw [hw3]
      have hzero_br : zero3 s.memory N (slot N idx) = s.memory (slot N idx) := by
        obtain ⟨h1, h2, h3⟩ := add_ne_cache hHP hSh hDj hNd hNd
          (d := 32 + 8 * idx)
          (by have hrd : rd M₀ N = 3 := by { unfold rd; rw [hM3] }; rw [hrd, nsz_3]; omega)
          (by omega) (by omega) (by omega)
        exact zero3_of_ne h1 h2 h3
      rw [hsl_br, hzero_br, hAgBr hM3 idx hidx16] at hn'
      have hchild : NullOrNd Nd (rd M₀ (slot N idx)) := hBrChild (by unfold rd; rw [hM3]) idx hidx16
      have hwlN : wl t (nm "node") = rd M₀ (slot N idx) := by unfold wl rd; rw [hn']
      rw [hwlN]; exact hchild
    · have hM2₀ : M₀ N = .word 2 := hAg0.symm.trans hM2
      rw [zero3_48, (hAgExt hM2₀).2] at hn'
      have hchild : NullOrNd Nd (rd M₀ (N + 48)) := hExtChild (by unfold rd; rw [hM2₀])
      have hwlN : wl t (nm "node") = rd M₀ (N + 48) := by unfold wl rd; rw [hn']
      rw [hwlN]; exact hchild
  refine ⟨⟨⟨hIt, fun _ => ?_⟩, fun _ => ⟨hAg', hKey', hk', hbe', hNextNd, by rw [wl_of hl']; exact hKN'⟩⟩, ?_⟩
  · rw [wl_of hk', wl_of hl']
    have := hA0 hgo
    rw [hwk0, hwl0] at this
    omega
  -- Measure strictly decreases because `pl.toNat > 0` ALWAYS!
  have hNZs : NZ s := ⟨N, e1, hN⟩
  have hks : k = 2 + (K - Lv).toNat := by
    rw [← hk]; unfold insMuPos; rw [if_neg hgo, if_pos hNZs, hwk0, hwl0]
  have hgo1' : wl t go_ ≠ 0 := by rw [wl_of hgo1]; decide
  by_cases hNZt : NZ t
  swap
  · unfold insMuPos; rw [if_neg hgo1', if_neg hNZt]; omega
  have hkt : insMuPos t = 2 + (K - (Lv + pl)).toNat := by
    unfold insMuPos; rw [if_neg hgo1', if_pos hNZt, wl_of hk', wl_of hl']
  rw [hkt, hks]
  by_cases hpl0 : 0 < pl.toNat
  · omega
  · exfalso
    have hplz : pl.toNat = 0 := by omega
    obtain ⟨rfl, hM2, hM40, -⟩ : off = 48 ∧ s.memory N = .word 2 ∧ s.memory (N + 40) = .word pl ∧
        pl.toNat ≤ (K - Lv).toNat := by
      rcases hcase with ⟨_, rfl, _⟩ | h
      · simp at hplz
      · exact h
    have hpl_eq : pl = 0 := BitVec.eq_of_toNat_eq (by simpa using hplz)
    subst hpl_eq
    obtain ⟨hAg0, hAgExt, -⟩ := hAg N hNd
    have hM2₀ : M₀ N = .word 2 := hAg0.symm.trans hM2
    have hM40₀ : M₀ (N + 40) = .word 0 := (hAgExt hM2₀).1.symm.trans hM40
    exact hExtPos N hNd hM2₀ hM40₀

def InsPreNd (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (N K KL Lv : BitVec 64) (Nd : BitVec 64 → Prop) (HP : Nat),
    vs[0]? = some (.val (.word N)) ∧
    vs[1]? = some (.val (.word K)) ∧
    vs[2]? = some (.val (.word KL)) ∧
    vs[3]? = some (.val (.word Lv)) ∧
    (KL - Lv).toNat ≤ 64 ∧
    HP ≤ heapEnd ∧
    NdShape s.memory Nd HP ∧
    NdDisj s.memory Nd ∧
    NullOrNd Nd N ∧
    KeyNib s.be s.memory K KL Lv ∧
    (∀ a, Nd a → s.memory a = .word 2 → s.memory (a + 40) ≠ .word 0)

abbrev priceD : Nat := (66 + 1) * (36897 + 1)

theorem insert_cost_nd : Inv.CalleeCostP σ guestCtx (nm "_mpt_insert_node") InsPreNd priceD := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen code_mpt_insert_node hl
  intro s hs ⟨hloc, N, K, KL, Lv, Nd, HP, hN0, hK0, hKL0, hLv0, hA, hHP, hSh, hDj, hRoot, hKN, hExtPos⟩ hg
  have h0 : 0 < vs.length := by rcases vs with _ | _ <;> simp_all
  have h1 : 1 < vs.length := by rcases vs with _ | ⟨_, _ | _⟩ <;> simp_all
  have h2 : 2 < vs.length := by rcases vs with _ | ⟨_, _ | ⟨_, _ | _⟩⟩ <;> simp_all
  have h3 : 3 < vs.length := by rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | _⟩⟩⟩ <;> simp_all
  have hn : s.locals.lookup (nm "node") = some (.val (.word N)) := by
    rw [hloc]
    have := (hbind 0 (by rw [hlen]; exact h0) h0).1
    rw [List.getElem?_eq_getElem h0] at hN0; simp only [Option.some.injEq] at hN0
    rw [← hN0]; exact this
  have hkey : s.locals.lookup (nm "key") = some (.val (.word K)) := by
    rw [hloc]
    have := (hbind 1 (by rw [hlen]; exact h1) h1).1
    rw [List.getElem?_eq_getElem h1] at hK0; simp only [Option.some.injEq] at hK0
    rw [← hK0]; exact this
  have hklen : s.locals.lookup (nm "klen") = some (.val (.word KL)) := by
    rw [hloc]
    have := (hbind 2 (by rw [hlen]; exact h2) h2).1
    rw [List.getElem?_eq_getElem h2] at hKL0; simp only [Option.some.injEq] at hKL0
    rw [← hKL0]; exact this
  have hlv : s.locals.lookup (nm "level") = some (.val (.word Lv)) := by
    rw [hloc]
    have := (hbind 3 (by rw [hlen]; exact h3) h3).1
    rw [List.getElem?_eq_getElem h3] at hLv0; simp only [Option.some.injEq] at hLv0
    rw [← hLv0]; exact this
  set M₀ := s.memory
  set be := s.be
  have hloop : CostP σ guestCtx (InvD M₀ Nd be K KL) (.while goCond insLoopBody) priceD := by
    have hinv : Inv.CostP σ guestCtx (InvD M₀ Nd be K KL) (.while goCond insLoopBody) priceD := by
      refine Inv.costP_while (I := InvD M₀ Nd be K KL) insMuPos 66
        (fun _ h => h) (fun _ => rfl)
        (fun t ht h hgood => KeyL.insBody_cost t ht (KeyL.fl_of_insIW h.1.1 h.2) hgood) ?_ ?_ ?_
      · intro t ht ⟨hI, hc⟩ htr hexit
        exact (ins_decPos guestCtx_code MemSafe.nullSafe_guestCtx hHP hSh hDj hExtPos (insMuPos t)
          t ht ⟨hI, hc, rfl⟩ htr hexit).1
      · intro t _ hI _
        exact insMuPos_le hI
      · intro k t ht ⟨hI, hc, hk⟩ htr hexit
        exact (ins_decPos guestCtx_code MemSafe.nullSafe_guestCtx hHP hSh hDj hExtPos k
          t ht ⟨hI, hc, hk⟩ htr hexit).2
    exact fun t ht hI hg => ⟨hinv t ht hI hg, inCtx_eval ht _⟩
  have main : CostP σ guestCtx (fun t => t.locals.lookup (nm "node") = some (.val (.word N)) ∧
      t.locals.lookup (nm "key") = some (.val (.word K)) ∧
      t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
      t.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
      t.memory = M₀ ∧ t.be = be) insBody priceD := by
    unfold insBody
    refine costP_dec (P' := fun t => t.locals.lookup (nm "node") = some (.val (.word N)) ∧
        t.locals.lookup (nm "key") = some (.val (.word K)) ∧
        t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        t.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
        t.memory = M₀ ∧ t.be = be) ?_
      (fun t _ ⟨h1, h2, h3, h4, h5, h6⟩ _ _ _ =>
        ⟨by rw [lk_set_ne _ _ (by decide)]; exact h1,
         by rw [lk_set_ne _ _ (by decide)]; exact h2,
         by rw [lk_set_ne _ _ (by decide)]; exact h3,
         by rw [lk_set_ne _ _ (by decide)]; exact h4, h5, h6⟩)
    refine costP_dec (P' := fun t => t.locals.lookup (nm "slot") = some (.val (.word 0)) ∧
        t.locals.lookup (nm "node") = some (.val (.word N)) ∧
        t.locals.lookup (nm "key") = some (.val (.word K)) ∧
        t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        t.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
        t.memory = M₀ ∧ t.be = be) ?_
      (fun t _ ⟨h1, h2, h3, h4, h5, h6⟩ v hv _ => by
        rw [ev_cw] at hv; cases hv
        exact ⟨lk_set_self _ _ _,
         by rw [lk_set_ne _ _ (by decide)]; exact h1,
         by rw [lk_set_ne _ _ (by decide)]; exact h2,
         by rw [lk_set_ne _ _ (by decide)]; exact h3,
         by rw [lk_set_ne _ _ (by decide)]; exact h4, h5, h6⟩)
    refine costP_dec (P' := InvD M₀ Nd be K KL) ?_
      (fun t _ ⟨hs0, h1, h2, h3, h4, h5, h6⟩ v _ _ => ?_)
    · have := costP_seq_cost hloop (cost_return (σ := σ) (X := guestCtx) (lv (nm "result")))
      simpa using this
    · have h1' : (setVarHOLFinite (nm "go") v t).locals.lookup (nm "node") = some (.val (.word N)) := by
        rw [lk_set_ne _ _ (by decide)]; exact h1
      have h2' : (setVarHOLFinite (nm "go") v t).locals.lookup (nm "key") = some (.val (.word K)) := by
        rw [lk_set_ne _ _ (by decide)]; exact h2
      have h3' : (setVarHOLFinite (nm "go") v t).locals.lookup (nm "klen") = some (.val (.word KL)) := by
        rw [lk_set_ne _ _ (by decide)]; exact h3
      have h4' : (setVarHOLFinite (nm "go") v t).locals.lookup (nm "level") = some (.val (.word Lv)) := by
        rw [lk_set_ne _ _ (by decide)]; exact h4
      refine ⟨⟨Or.inr fun S' N' e1 _ e3 _ => ?_, fun _ => by rw [wl_of h3', wl_of h4']; exact hA⟩,
        fun _ => ⟨by show AgreesCore M₀ Nd t.memory; rw [h5]; exact agreesCore_refl M₀ Nd,
          h2', h3', h6, by rw [wl_of h1']; exact hRoot,
          by rw [wl_of h4']; show KeyNib be t.memory K KL Lv; rw [h5]; exact hKN⟩⟩
      rw [lk_set_ne _ _ (by decide), hs0] at e1
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at e1
      exact absurd e1.symm e3
  exact (main s hs ⟨hn, hkey, hklen, hlv, rfl, rfl⟩ hg).1

#eval ("priceD", priceD)
#print axioms insert_cost_nd

end InitECandidate.Solver.InsW
