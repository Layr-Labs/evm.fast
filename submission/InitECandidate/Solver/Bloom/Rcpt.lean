import InitECandidate.Solver.Bnm.El3
import InitECandidate.Solver.Bnm.RlpPutFast
import InitECandidate.Solver.Bloom.Cost
import InitECandidate.Solver.MemSafe.Rcpt.Main6
import InitECandidate.Solver.MemSafe.Ini.Kec
import InitECandidate.Solver.MemSafe.Ptx.PtFin
import InitECandidate.Solver.AddrDec.Receipt
import InitECandidate.Solver.Spec.Mpt.Fill.Cost
import InitECandidate.Solver.Walk.HFind23

/-!
# `encode_receipt` under the receipt precondition

At the `encode_receipt` call of `process_transaction` the memory-safety walk has `G`, the allocator pointers
and `LogsK` (`Ptx.HypRcpt`'s antecedent, `RPre`). From these (`renv_of`): the keccak sponge and pad are
writable `Γ` cells, so no log-list cell lies in them; every log-list cell lies below the heap pointer or above
the heap. The body up to `logs_bloom(logs, bloom)` writes only cells in `[hp, heapEnd)` (`logs_encoded_bound`
is pure, the receipt header byte and `rlp_encode_word` write the fresh buffer), so `Bloom.BPre` holds at the
`logs_bloom` call and its conditional price `bloomPrice3` applies (`rcpt_costP`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bloom
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd Overlap ModifiesOnly gword Mem
  G Gam WCell SCell)
open InitECandidate.Solver.Spec.Mpt.Leaves (KOK KIn)
open InitECandidate.Solver.MemSafe.Rcpt (lgN lgP lgArr lgRec lgNt PCc Agree LogsK BndB)

variable {σ : Type}

/-- The G-free entry facts of `encode_receipt`. -/
structure REnv (s : St σ) (Lg ks kp : BitVec 64) (p0 : Ptrs) : Prop where
  kok : KOK s ks kp
  ptrs : ptrsOf s = some p0
  ord : p0.Ordered
  pcc : ∀ c, PCc s.memory Lg c → (c.toNat + 8 ≤ p0.hp ∨ heapEnd ≤ c.toNat) ∧ (c.toNat % 8 = 0 → ¬ KIn ks kp c)
  bnd : BndB s.memory Lg

theorem wcell_of_scell {Γ : Gam} {a : BitVec 64} (h : SCell MemSafe.Types.guestC Γ a) :
    WCell MemSafe.Types.guestC Γ a := by
  obtain ⟨o, ho, k, hk, hs, rfl⟩ := h
  exact ⟨o, ho, k, hk, by rw [hs]; decide, rfl⟩

theorem renv_of {s : St σ} {Γ : Gam} {h0 : Nat} {p : Ptrs} {Lg : BitVec 64}
    (hG : G MemSafe.Types.guestC (MemSafe.Ptx.HR σ) Γ s) (hp : ptrsOf s = some p) (hh0 : h0 ≤ p.hp)
    (hLK : LogsK Γ p s.memory h0 Lg) : ∃ ks kp, REnv s Lg ks kp p := by
  have hG0 := hG
  obtain ⟨p0, hp0, hord, hL, -⟩ := hG0
  have hpp : p0 = p := Option.some.inj (hp0.symm.trans hp)
  subst hpp
  obtain ⟨ks, kp, W, hK⟩ := MemSafe.Ini.ks_of_G hG
  have hse : scratchEnd < 2 ^ 63 := by decide
  refine ⟨ks, kp, ⟨⟨hK.gks, hK.gkp, hK.ks8, hK.kp8, by have := hK.ksb; omega, by have := hK.kpb; omega⟩,
    hp, hord, fun c hc => ?_, ⟨fun i hi => MemSafe.Rcpt.logsK_bounds hLK hi, hLK.2.2.2.2⟩⟩⟩
  have hok := MemSafe.Rcpt.pcc_ok hLK hord hh0 hL hc
  refine ⟨by rcases hok.1 with h | h <;> omega, fun h8 hin => hok.2.2 ?_⟩
  rcases hin with ⟨h1, h2⟩ | ⟨h1, h2⟩
  · exact wcell_of_scell (hK.cks c ⟨h8, by omega, h2⟩)
  · exact wcell_of_scell (hK.ckp c ⟨h8, by omega, h2⟩)

/-! ## The heap facts along the prefix -/

/-- What a returning `alloc(n)` call gives (from `AllocSpec`). -/
def AllocSpecPost (s t : St σ) (n : BitVec 64) (v : ValueHOL 64) : Prop :=
  ∀ p, ptrsOf s = some p → p.Ordered →
    t.memory = s.memory ∧ (∀ g, g ≠ MemSafe.gHeap → t.globals.lookup g = s.globals.lookup g) ∧
      ∃ p', ptrsOf t = some p' ∧ p'.Ordered ∧ p.Mono p' ∧
        ∃ q, v = .val (.word q) ∧ q.toNat % 8 = 0 ∧ MemSafe.Region.Live p' .heap q.toNat n.toNat ∧
          ∀ a, q.toNat ≤ a → a < q.toNat + n.toNat → ¬ p.Allocated a

theorem allocPost {s t : St σ} {n : BitVec 64} {v : ValueHOL 64}
    (h : (fun vs s r t => Good (some r) → ∀ n p, vs = [.val (.word n)] →
      ptrsOf s = some p → p.Ordered →
      t.memory = s.memory ∧ (∀ g, g ≠ MemSafe.Region.heap.global → t.globals.lookup g = s.globals.lookup g) ∧
      ∃ p', ptrsOf t = some p' ∧ p'.Ordered ∧ p.Mono p' ∧
        ∀ v, r = .returned v → ∃ q, v = .val (.word q) ∧ q.toNat % 8 = 0 ∧
          MemSafe.Region.heap.Live p' q.toNat n.toNat ∧ ∀ a, q.toNat ≤ a → a < q.toNat + n.toNat →
            ¬ p.Allocated a : List (ValueHOL 64) → St σ → PanSemResultExact 64 → St σ → Prop)
      [.val (.word n)] s (.returned v) t) : AllocSpecPost s t n v := by
  intro p hp hord
  obtain ⟨hm, hg, p', hp', hord', hmono, hret⟩ := h (by simp [Good]) n p rfl hp hord
  exact ⟨hm, hg, p', hp', hord', hmono, hret v rfl⟩


/-- Globals other than `heap_ptr` (by lookup) as at `s`, memory as at `s` outside `[p0.hp, heapEnd)`, allocator
pointers ordered and above `p0`. -/
def MI (s : St σ) (p0 : Ptrs) (t : St σ) : Prop :=
  (∀ g, g ≠ MemSafe.gHeap → t.globals.lookup g = s.globals.lookup g) ∧
  ModifiesOnly (fun a => p0.hp ≤ a.toNat ∧ a.toNat < heapEnd) s.memory t.memory ∧
  ∃ p', ptrsOf t = some p' ∧ p'.Ordered ∧ p0.hp ≤ p'.hp

theorem gword_ne_heap {s t : St σ} (h : ∀ g, g ≠ MemSafe.gHeap → t.globals.lookup g = s.globals.lookup g)
    {g : MlS} (hg : g ≠ MemSafe.gHeap) : gword t g = gword s g := by
  unfold gword; rw [h g hg]

theorem benv_of {s u : St σ} {Lg ks kp : BitVec 64} {p0 pu : Ptrs} {q : BitVec 64}
    (hR : REnv s Lg ks kp p0) (hM : MI s p0 u) (hq1 : p0.hp ≤ q.toNat) (hq2 : q.toNat + 256 ≤ heapEnd)
    (hpu : ptrsOf u = some pu) (hord : pu.Ordered) (hpu0 : p0.hp ≤ pu.hp) :
    BEnv u u.memory Lg q ks kp pu := by
  have hag : Agree s.memory u.memory Lg := fun c hc => hM.2.1 c (by
    rintro ⟨h1, h2⟩; rcases (hR.pcc c hc).1 with h | h <;> omega)
  have hhe : heapEnd < 2 ^ 40 := by decide
  obtain ⟨k1, k2, k3, k4, k5, k6⟩ := hR.kok
  refine ⟨⟨by rw [gword_ne_heap hM.1 (by decide)]; exact k1, by rw [gword_ne_heap hM.1 (by decide)]; exact k2,
    k3, k4, k5, k6⟩, hpu, hord, by omega, fun c hc h8 => ?_, fun i hi => ?_, ?_⟩
  · have hc' := MemSafe.Rcpt.pcc_back hag hc
    obtain ⟨hb, hk⟩ := hR.pcc c hc'
    refine ⟨hk h8, ?_, ?_⟩
    · rintro ⟨-, h1, h2⟩; rcases hb with h | h <;> omega
    · rintro ⟨h1, h2⟩; rcases hb with h | h <;> omega
  · rw [MemSafe.Rcpt.lgN_congr hag] at hi
    rw [MemSafe.Rcpt.lgNt_congr hag hi]
    exact (hR.bnd.1 i hi).1
  · rw [MemSafe.Rcpt.lgN_congr hag]; exact hR.bnd.2

theorem mi_frame {s t t' : St σ} {p0 : Ptrs} (h : MI s p0 t) (hg : ∀ g, t'.globals.lookup g = t.globals.lookup g)
    (hm : ModifiesOnly (fun a => p0.hp ≤ a.toNat ∧ a.toNat < heapEnd) t.memory t'.memory) : MI s p0 t' := by
  obtain ⟨h1, h2, p', hp', h3⟩ := h
  exact ⟨fun g hne => (hg g).trans (h1 g hne), h2.trans hm, p', by rw [ptrsOf_congr hg]; exact hp', h3⟩

theorem mi_eq {s t t' : St σ} {p0 : Ptrs} (h : MI s p0 t) (hg : t'.globals = t.globals)
    (hm : t'.memory = t.memory) : MI s p0 t' :=
  mi_frame h (fun g => by rw [hg]) (fun a _ => by rw [hm])

/-- After `alloc(n)` (`n > 0`) from a state with `MI`: `MI` again, and the block `q` is aligned, at or above
`p0.hp`, and `q + n` is at most the new heap pointer. -/
theorem mi_alloc {s t st : St σ} {p0 : Ptrs} {n : BitVec 64} {v : ValueHOL 64} (h : MI s p0 t) (hn : 0 < n.toNat)
    (hR : AllocSpecPost t st n v) :
    MI s p0 st ∧ ∃ (q : BitVec 64) (p' : Ptrs), v = .val (.word q) ∧ q.toNat % 8 = 0 ∧ p0.hp ≤ q.toNat ∧
      ptrsOf st = some p' ∧ p'.Ordered ∧ p0.hp ≤ p'.hp ∧ q.toNat + n.toNat ≤ p'.hp := by
  obtain ⟨h1, h2, pt, hpt, hord, hle⟩ := h
  obtain ⟨hm, hg, p', hp', hord', hmono, hret⟩ := hR pt hpt hord
  obtain ⟨q, rfl, hq8, ⟨hq1, hq2⟩, hfr⟩ := hret
  have hq : pt.hp ≤ q.toNat := by
    have := hfr q.toNat (Nat.le_refl _) (by omega)
    unfold Ptrs.Allocated at this
    omega
  refine ⟨⟨fun g hne => (hg g hne).trans (h1 g hne), by rw [hm]; exact h2, p', hp', hord', by
    have := hmono.1; omega⟩, q, p', rfl, hq8, by omega, hp', hord', by have := hmono.1; omega, hq2⟩

/-! ## The walk -/

open AcceptedCostOverrideRules in
def stR : TblState := overrideCost InitECandidate.Solver.Walk.HChunk.hd23I (nm "encode_logs") InitECandidate.Solver.Bnm.elPrice3
def tbR (g : MlS) : Option Nat := stR.1.lookup g

open AcceptedCostOverrideRules in
theorem tbR_sound : TblSound σ guestCtx tbR :=
  (overrideCost_sound InitECandidate.Solver.Walk.HChunk.hd23I_sound InitECandidate.Solver.Bnm.el_cost3).1

abbrev rcptTail : Nat := 74149762441590670253896
abbrev rcptPrice3 : Nat :=
  1 + 18446744073709551617 + (1 + 2 + (0 + (0 + (21 + (0 + (1 + 2 + ((1 + bloomPrice3 + 0) +
    rcptTail)))))))

theorem lk_upd_ne {m : Lc} {x y : MlS} {v : ValueHOL 64} (h : x ≠ y) : (m.update (x, v)).lookup y = m.lookup y :=
  lookup_update_ne _ _ h

theorem hcA {σ : Type} : CalleeCost σ guestCtx (nm "alloc") 2 :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)

theorem erBloom_costP {s : St σ} {Lg ks kp : BitVec 64} {p0 : Ptrs} (hR : REnv s Lg ks kp p0) {L0 : Lc}
    (hlg : L0.lookup MemSafe.Aw.logsN = some (.val (.word Lg))) :
    Inv.CostP σ guestCtx (fun t => MI s p0 t ∧ t.locals = L0) MemSafe.Aw.erBloom
      (1 + 2 + ((1 + bloomPrice3 + 0) + rcptTail)) := by
  have hhe : heapEnd < 2 ^ 40 := by decide
  unfold MemSafe.Aw.erBloom
  refine Spec.Mpt.costP_decCall hcA (MemSafe.allocSpec_alloc guestCtx_code)
    fun t _ ⟨hMI, hl⟩ vs hvs c v st hR2 _ => ?_
  rw [evs_cons (ev_cw _ 256) evs_nil] at hvs
  cases hvs
  obtain ⟨hMI', q, p', rfl, hq8, hq0, hp', hord', hp0', hq2⟩ :=
    mi_alloc (mi_eq hMI rfl rfl) (by decide) (allocPost hR2)
  have h256 : (BitVec.ofNat 64 256).toNat = 256 := by decide
  rw [h256] at hq2
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD bloom_costP ?_) hoare_triv
    (Inv.costP_of_cost (CallLd.costG_sound tbR_sound (B := rcptTail) (by decide_cbv)))
  intro u _ hu vs' hvs' c'
  subst u
  obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs'
  have hlg' : (setVarHOLFinite MemSafe.Aw.bloomN (.val (.word q)) { st with locals := t.locals }).locals.lookup
      MemSafe.Aw.logsN = some (.val (.word Lg)) := by
    rw [lk_set_ne _ _ (by decide)]; simp only; rw [hl]; exact hlg
  rw [ev_lw hlg'] at ha
  rw [ev_lw (lk_set_self _ _ _)] at hb
  cases ha; cases hb
  exact ⟨Lg, q, ks, kp, p', rfl, benv_of hR (mi_eq hMI' rfl rfl) hq0 (by have := hord'.2.1; omega) hp' hord' hp0'⟩

/-- A byte store at `P = B + 10` (`B` aligned, in `[p0.hp, heapEnd - 416]`) keeps `MI`. -/
theorem hoare_stb {s t5 : St σ} {p0 : Ptrs} {P : BitVec 64} {B : Nat} {k : Nat}
    (hp : t5.locals.lookup MemSafe.Aw.pN = some (.val (.word P))) (hP : P.toNat = B + 10) (hB8 : B % 8 = 0)
    (hB0 : p0.hp ≤ B) (hBE : B + 416 ≤ heapEnd) {Pre : St σ → Prop} (hPre : ∀ t, Pre t → t = t5)
    (hMI : MI s p0 t5) :
    Hoare σ guestCtx Pre (.storeByte (lv MemSafe.Aw.pN) (cw k))
      (fun r t => r = none ∧ MI s p0 t ∧ t.locals = t5.locals) := by
  refine Spec.Inv.hoare_storeByte fun t _ hpre w x mem hw _ hmem => ?_
  have ht := hPre t hpre
  subst ht
  rw [ev_lw hp] at hw
  cases hw
  obtain ⟨-, rfl⟩ := Spec.Inv.storeByte_eq hmem
  have hA : (panByteAlignHOL P).toNat = B + 8 := by
    rw [MemSafe.Helpers.byteAlign_toNat, hP]; omega
  refine ⟨rfl, mi_frame hMI (fun _ => rfl) (fun a ha => ?_), rfl⟩
  have hne : a ≠ panByteAlignHOL P := by
    rintro rfl; exact ha ⟨by omega, by omega⟩
  exact Spec.Inv.upd_ne hne

def erMid : ProgHOL 64 :=
  .seq (.ite (.cmp .notEqual (lv MemSafe.Aw.succN) (cw 0))
      (.seq (.storeByte (lv MemSafe.Aw.pN) (cw 1)) (.assign .local (nm "w") (cw 1)))
      (.seq (.storeByte (lv MemSafe.Aw.pN) (cw 128)) (.assign .local (nm "w") (cw 1))))
    (.seq (.assign .local MemSafe.Aw.pN (.op .add [lv MemSafe.Aw.pN, lv (nm "w")]))
      (.seq (MemSafe.Aw.callW (nm "rlp_encode_word") [lv MemSafe.Aw.pN, lv MemSafe.Aw.cgN])
        (.seq (.assign .local MemSafe.Aw.pN (.op .add [lv MemSafe.Aw.pN, lv (nm "w")])) MemSafe.Aw.erBloom)))

abbrev midPrice : Nat := 0 + (0 + (21 + (0 + (1 + 2 + ((1 + bloomPrice3 + 0) + rcptTail)))))

theorem mid_costP {s t5 : St σ} {Lg CG ks kp : BitVec 64} {p0 : Ptrs} (hR : REnv s Lg ks kp p0)
    {P : BitVec 64} {B : Nat} (hMI : MI s p0 t5)
    (hp : t5.locals.lookup MemSafe.Aw.pN = some (.val (.word P))) (hP : P.toNat = B + 10) (hB8 : B % 8 = 0)
    (hB0 : p0.hp ≤ B) (hBE : B + 416 ≤ heapEnd)
    (hlg : t5.locals.lookup MemSafe.Aw.logsN = some (.val (.word Lg)))
    (hcg : t5.locals.lookup MemSafe.Aw.cgN = some (.val (.word CG))) :
    Inv.CostP σ guestCtx (fun t => t = t5) erMid midPrice := by
  have hhe : heapEnd < 2 ^ 40 := by decide
  have hse : heapEnd + 64 ≤ scratchEnd := by decide
  unfold erMid
  -- the receipt status byte
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ t.locals = t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1))))
    (Inv.costP_of_cost (CallLd.costG_sound tbR_sound (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_ite ?_ ?_ <;>
    · refine hoare_seq (hoare_stb hp hP hB8 hB0 hBE (fun t h => h.1) hMI) (fun r _ _ hr _ h => absurd h.1 hr) ?_
      refine hoare_assign fun t _ ⟨_, hMI', hl'⟩ v hv _ => ?_
      rw [ev_cw] at hv
      cases hv
      intro _
      exact ⟨mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  -- p = p + w
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ t.locals = (t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
      (MemSafe.Aw.pN, .val (.word (P + BitVec.ofNat 64 1))))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun t _ ⟨hMI', hl'⟩ v hv _ => ?_
    have h1 : t.locals.lookup MemSafe.Aw.pN = some (.val (.word P)) := by
      rw [hl', lk_upd_ne (by decide)]; exact hp
    have h2 : t.locals.lookup (nm "w") = some (.val (.word (BitVec.ofNat 64 1))) := by
      rw [hl']; exact lookup_update_self _ _ _
    rw [ev_add2 (ev_lw h1) (ev_lw h2)] at hv
    cases hv
    intro _
    exact ⟨mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  -- w = rlp_encode_word(p, cumulative_gas)
  have hP1 : (P + BitVec.ofNat 64 1).toNat = B + 11 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ ∃ v, t.locals =
      ((t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
        (MemSafe.Aw.pN, .val (.word (P + BitVec.ofNat 64 1)))).update (nm "w", v))
    (Inv.costP_of_cost (cost_call (Bh := 0) InitECandidate.Solver.Bnm.RlpPutFast.rlp_encode_word_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
  · refine hoare_callA (MemSafe.Helpers.footRet_rlp_encode_word guestCtx_code MemSafe.Helpers.alignedDom_guestCtx)
      fun t _ ⟨hMI', hl'⟩ vs hvs c v st hR' _ _ => ?_
    intro _
    have h1 : t.locals.lookup MemSafe.Aw.pN = some (.val (.word (P + BitVec.ofNat 64 1))) := by
      rw [hl']; exact lookup_update_self _ _ _
    have h2 : t.locals.lookup MemSafe.Aw.cgN = some (.val (.word CG)) := by
      rw [hl', lk_upd_ne (by decide), lk_upd_ne (by decide)]; exact hcg
    obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs
    rw [ev_lw h1] at ha
    rw [ev_lw h2] at hb
    cases ha; cases hb
    have hwl := MemSafe.Helpers.wordLen_le CG.isLt
    obtain ⟨hg, hmo, -⟩ := hR' (by simp [Good])
      ⟨P + BitVec.ofNat 64 1, by simp [MemSafe.argW, MemSafe.wordOf], fun W hW => by
        simp [MemSafe.argW, MemSafe.wordOf] at hW
        subst hW
        omega⟩
    refine ⟨mi_frame hMI' (fun g => by simp only [setKvarHOLFinite, setVarHOLFinite]; rw [hg]; rfl)
      (fun a ha => ?_), v, by simp only [setKvarHOLFinite, setVarHOLFinite]; rw [hl']; rfl⟩
    apply hmo
    rintro ⟨D, W, hD, hW, h8, h1', h2'⟩
    simp [MemSafe.argW, MemSafe.wordOf] at hD hW
    subst hD hW
    exact ha ⟨by omega, by omega⟩
  -- p = p + w
  refine Inv.costP_seq (R := fun t => ∃ v v', MI s p0 t ∧ t.locals =
      (((t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
        (MemSafe.Aw.pN, .val (.word (P + BitVec.ofNat 64 1)))).update (nm "w", v)).update (MemSafe.Aw.pN, v'))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun t _ ⟨hMI', v, hl'⟩ v' _ _ => ?_
    intro _
    exact ⟨v, v', mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  refine Inv.costP_exists fun v => Inv.costP_exists fun v' => ?_
  refine erBloom_costP hR ?_
  rw [lk_upd_ne (by decide), lk_upd_ne (by decide), lk_upd_ne (by decide), lk_upd_ne (by decide)]
  exact hlg

theorem rcpt_body_costP {s : St σ} {Lg CG ks kp : BitVec 64} {p0 : Ptrs} (hR : REnv s Lg ks kp p0)
    (hlg : s.locals.lookup MemSafe.Aw.logsN = some (.val (.word Lg)))
    (hcg : s.locals.lookup MemSafe.Aw.cgN = some (.val (.word CG))) :
    Inv.CostP σ guestCtx (fun t => t = s) MemSafe.Aw.erBody rcptPrice3 := by
  have hcL : CalleeCost σ guestCtx (nm "logs_encoded_bound") 18446744073709551617 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  have hcA : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  have hMI0 : MI s p0 s := ⟨fun _ _ => rfl, fun _ _ => rfl, p0, hR.ptrs, hR.ord, Nat.le_refl _⟩
  have hS : MemSafe.Rcpt.Sk s.memory Lg (lgN s.memory Lg) ≤ 2 ^ 56 :=
    MemSafe.Rcpt.sk_small hR.bnd.2 (fun i hi => MemSafe.Rcpt.lgWb_le _ _ _ (hR.bnd.1 i hi).1 (hR.bnd.1 i hi).2)
      (Nat.le_refl _)
  have hhe : heapEnd < 2 ^ 40 := by decide
  unfold MemSafe.Aw.erBody
  -- bound = logs_encoded_bound(logs)
  refine Spec.Mpt.costP_decCall hcL (MemSafe.Rcpt.funSpec_bound guestCtx_code)
    fun s1 _ hs1 vs1 hvs1 c1 v1 st1 hR1 _ => ?_
  subst s1
  rw [evs_cons (ev_lw hlg) evs_nil] at hvs1
  cases hvs1
  obtain ⟨hg1, hm1, hv1⟩ := hR1 (by simp [Good]) Lg (by simp [MemSafe.argW, MemSafe.wordOf]) hR.bnd
  have hv1' := hv1 v1 rfl
  have e1 : (callEntryStateHOLFinite s c1).memory = s.memory := rfl
  rw [e1] at hv1'
  subst hv1'
  have hMI1 : MI s p0 st1 := mi_eq hMI0 hg1 hm1
  -- buf = alloc(bound + 400)
  refine Spec.Mpt.costP_decCall hcA (MemSafe.allocSpec_alloc guestCtx_code)
    fun s2 _ hs2 vs2 hvs2 c2 v2 st2 hR2 _ => ?_
  subst s2
  rw [evs_cons (ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 400)) evs_nil] at hvs2
  cases hvs2
  have hn : (BitVec.ofNat 64 (16 + MemSafe.Rcpt.Sk s.memory Lg (lgN s.memory Lg)) + BitVec.ofNat 64 400).toNat =
      416 + MemSafe.Rcpt.Sk s.memory Lg (lgN s.memory Lg) := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat]; omega
  obtain ⟨hMI2, B, p1, rfl, hB8, hB0, hp1, hord1, hp10, hB1⟩ :=
    mi_alloc (mi_eq hMI1 rfl rfl) (by omega) (allocPost hR2)
  rw [hn] at hB1
  have hpe := hord1.2.1
  refine Inv.costP_dec fun t3 _ ht3 v3 hv3 _ => ?_
  subst t3
  rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 1)] at hv3
  cases hv3
  refine Inv.costP_dec fun t4 _ ht4 v4 hv4 _ => ?_
  subst t4
  rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 9)] at hv4
  cases hv4
  refine Inv.costP_dec fun t5 _ ht5 v5 hv5 _ => ?_
  subst t5
  rw [ev_cw] at hv5
  cases hv5
  have hP : (B + BitVec.ofNat 64 1 + BitVec.ofNat 64 9).toNat = B.toNat + 10 := by
    rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat]; omega
  exact mid_costP hR (mi_eq hMI2 rfl rfl)
    (by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _) hP hB8 hB0 (by omega)
    (by simp (config := { decide := true }) only [setVarHOLFinite, lookup_update_ne, ne_eq, not_false_eq_true]
        exact hlg)
    (by simp (config := { decide := true }) only [setVarHOLFinite, lookup_update_ne, ne_eq, not_false_eq_true]
        exact hcg)

end InitECandidate.Solver.Bloom

namespace InitECandidate.Solver.Bloom
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (ptrsOf Ptrs G Gam)
open InitECandidate.Solver.MemSafe.Rcpt (LogsK)

/-- The receipt precondition (as established at the call in `process_transaction`). -/
def RPre {σ : Type} (vs : List (ValueHOL 64)) (s : St σ) : Prop :=
  ∃ (Γ : Gam) (h0 : Nat) (p : Ptrs) (logs : BitVec 64), G MemSafe.Types.guestC (MemSafe.Ptx.HR σ) Γ s ∧
    ptrsOf s = some p ∧ h0 ≤ p.hp ∧ MemSafe.argW vs 3 = some logs ∧ LogsK Γ p s.memory h0 logs

theorem rcpt_costP {σ : Type} : Inv.CalleeCostP σ guestCtx (nm "encode_receipt") RPre rcptPrice3 := by
  intro vs bd callee rs hl s hs ⟨hloc, Γ, h0, p, Lg, hG, hp, hh0, harg, hLK⟩
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, B0, C0, D0, rfl, hA', hB', hC', hD', hla, hlb, hlc, hld⟩ :=
    MemSafe.Bn.lookupCode_four MemSafe.Aw.code_encode_receipt (by decide) hl
  obtain ⟨CG, rfl⟩ := val_of_shapeEq_one hC'
  obtain ⟨Lg', rfl⟩ := val_of_shapeEq_one hD'
  simp only [MemSafe.argW, MemSafe.wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero,
    Option.some.injEq] at harg
  subst harg
  obtain ⟨ks, kp, hRE⟩ := renv_of hG hp hh0 hLK
  exact rcpt_body_costP hRE (by rw [hloc]; exact hld) (by rw [hloc]; exact hlc) s hs rfl

#print axioms rcpt_costP

end InitECandidate.Solver.Bloom
