import InitECandidate.Solver.Divm.HitDec
import InitECandidate.Solver.Spec.StateRestore
import InitECandidate.Solver.Spec.Inv.HtabCode
import InitECandidate.Solver.Tight.Find

/-!
# `state_restore`'s journal loop, bounded by the memory domain

```
fun 1 state_restore(1 snap) {
  while journal_n >+ snap { journal_n = journal_n - 1; var r = journal + journal_n * 32; var t = lds 1 r; … } }
```

A completed iteration decremented the global `journal_n` to `J - 1` and then loaded `journal + (J - 1) · 32`, a mapped
address. The callees `htab_set` / `htab_del` write neither `journal_n` (`Spec.htab_gwClosed`) nor `journal`
(`htab_gwClosedJ`, the same footprint check), so the next iteration's address is `32` lower.
`cost_while_hitA_dec` (an address-function form of `Divm.cost_while_hit_dec`) then bounds the loop by `2^35 + 9`
iterations instead of `2^64`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Restore
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec

variable {σ : Type}

/-- Loops whose completed iterations hit an address `w` and move the next address to `w - k`. -/
theorem cost_while_hitA_dec {c : ExpHOL 64} {body : ProgHOL 64} {B k : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64))
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t guestCtx → Completes t body →
      ∃ w, addr t = some w ∧ Hit guestCtx.memaddrs w ∧
        addr (evaluateHOLFiniteState t body).2 = some (w - BitVec.ofNat 64 k)) :
    Cost σ guestCtx (.while c body) ((2 ^ 35 + 9) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  let Lw := L + alignSlack 64
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (w - lo).toNat + 1 else 0
    | none => 0
  refine Cost.mono (cost_while μ Lw hb (fun s _ _ => ?_) ?_) ?_
  · simp only [μ]; split
    · split <;> omega
    · omega
  · intro s hs _ _ hexit
    obtain ⟨w, hw, hm, hw1⟩ := hacc (decClockHOLFinite s) hs hexit
    have hoff := hit_offset hdom hLs hm
    rw [hdecA] at hw
    simp only [μ, hw, hw1]
    rw [if_pos hoff]
    split
    · rename_i hlt
      have e : w - BitVec.ofNat 64 k - lo = (w - lo) - BitVec.ofNat 64 k := by
        rw [BitVec.sub_sub, BitVec.sub_sub, BitVec.add_comm (BitVec.ofNat 64 k) lo]
      by_cases hge : k ≤ (w - lo).toNat
      · rw [e, BitVec.toNat_sub_of_le (by rw [BitVec.le_def, hkN]; exact hge), hkN]
        omega
      · exfalso
        rw [e, BitVec.toNat_sub, hkN] at hlt
        have := (w - lo).isLt
        rw [Nat.mod_eq_of_lt (by omega)] at hlt
        omega
    · omega
  · exact Nat.mul_le_mul_right _ (by simp only [Lw]; rw [hsl]; omega)

/-! ## `journal` is not written by the htab functions -/

def jr : MlS := nm "journal"

theorem htabFns_checkJ : htabFns.all (fun e => gwFreeB jr htabNames e.2.2.1) = true := by
  decide_cbv

theorem htab_gwClosedJ : GwClosed jr htabNames guestCode := by
  intro f hf ps b rs hcode
  have hmem : f ∈ htabNames := List.contains_iff_mem.mp hf
  obtain ⟨e, he, rfl⟩ := List.mem_map.mp hmem
  have hv := htabFns_valid e he
  rw [hv] at hcode
  have hb : e.2.2.1 = b := by
    have := Option.some.inj hcode
    rw [this]
  rw [← hb]
  exact List.all_eq_true.mp htabFns_checkJ e he

/-- Both journal globals survive a call of an htab function. -/
theorem funSpec_jj {f : MlS} (hf : htabNames.contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t => t.globals.lookup jn = s.globals.lookup jn ∧
      t.globals.lookup jr = s.globals.lookup jr) :=
  FunSpec.and (funSpec_gw (gwClosed_X (X := guestCtx) guestCtx_code) hf)
    (funSpec_gw (by rw [guestCtx_code]; exact htab_gwClosedJ) hf)

/-! ## The restore address -/

def rAddr (s : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match s.globals.lookup jr, s.globals.lookup jn with
  | some (.val (.word R)), some (.val (.word J)) => some (R + (J - 1) * 32)
  | _, _ => none

theorem rAddr_of {s : PanSemStateFiniteExact 64 σ} {R J : BitVec 64}
    (hR : s.globals.lookup jr = some (.val (.word R))) (hJ : s.globals.lookup jn = some (.val (.word J))) :
    rAddr s = some (R + (J - 1) * 32) := by
  unfold rAddr; rw [hR, hJ]

theorem load_hit0 {s : PanSemStateFiniteExact 64 σ} {x : MlS} {X : BitVec 64} {v : ValueHOL 64}
    (hx : s.locals.lookup x = some (.val (.word X)))
    (h : ev s (.load .one (lv x)) = some v) : s.memaddrs X := by
  have ha : ev s (lv x) = some (.val (.word X)) := hx
  simp only [ev, evalHOLExact] at h ha
  split at h
  · split at h
    · rename_i w hw
      rw [ha] at hw
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      subst hw
      rw [memLoadHOLExact] at h
      split at h
      · rename_i hd
        simpa using hd
      · simp at h
    · simp at h
  · simp at h

/-- The globals after the declarations: what the calls must keep. -/
def GK (R J : BitVec 64) (u : PanSemStateFiniteExact 64 σ) : Prop :=
  u.globals.lookup jr = some (.val (.word R)) ∧ u.globals.lookup jn = some (.val (.word (J - 1)))

theorem tail_keeps (R J : BitVec 64) {P : PanSemStateFiniteExact 64 σ → Prop} (hP : ∀ u, P u → GK R J u)
    (e : ExpHOL 64) (a1 a2 : List (ExpHOL 64)) :
    Hoare σ guestCtx P (.ite e (callD (nm "htab_set") a1) (callD (nm "htab_del") a2))
      (fun r u => r = none ∨ r = some .continue → GK R J u) := by
  have hset := funSpec_jj (σ := σ) htab_set_mem
  have hdel := funSpec_jj (σ := σ) htab_del_mem
  refine hoare_ite ?_ ?_
  · exact hoare_callD hset fun u _ ⟨hu, _⟩ _ _ callee _ st hR _ _ => by
      obtain ⟨h1, h2⟩ := hP u hu
      exact ⟨hR.2.trans h1, hR.1.trans h2⟩
  · exact hoare_callD hdel fun u _ ⟨hu, _⟩ _ _ callee _ st hR _ _ => by
      obtain ⟨h1, h2⟩ := hP u hu
      exact ⟨hR.2.trans h1, hR.1.trans h2⟩

/-- A completed iteration from `s0` hit `rAddr s0` and leaves `rAddr` 32 lower. -/
theorem restore_iter (s0 : PanSemStateFiniteExact 64 σ) :
    Hoare σ guestCtx (fun s => s = s0) restoreLoopBody
      (fun r u => r = none ∨ r = some .continue → ∃ R J : BitVec 64,
        s0.globals.lookup jr = some (.val (.word R)) ∧ s0.globals.lookup jn = some (.val (.word J)) ∧
        Hit guestCtx.memaddrs (R + (J - 1) * 32) ∧ GK R J u) := by
  unfold restoreLoopBody
  refine hoare_seq (R := fun r u => r = none ∧ ∃ J : BitVec 64,
      s0.globals.lookup jn = some (.val (.word J)) ∧ u.globals.lookup jn = some (.val (.word (J - 1))) ∧
      u.globals.lookup jr = s0.globals.lookup jr ∧ u.memaddrs = s0.memaddrs) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assignK fun s _ hs v hv _ => ?_
    subst hs
    obtain ⟨x, y, hx, hy, he⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv hv
    rw [ev_cw] at hy
    cases hy
    have hx' : s.globals.lookup jn = some (.val (.word x)) := hx
    refine ⟨rfl, x, hx', ?_, ?_, rfl⟩
    · rw [he]; exact lookup_update_self _ _ _
    · exact lookup_update_ne _ _ (by decide)
  · refine hoare_dec fun s1 hs1 ⟨_, J, hJ0, hJ1, hR1, _⟩ v1 hv1 _ => ?_
    obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hv1
    obtain ⟨c, d, hc, hd, hcd⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hb
    rw [ev_cw] at hd
    cases hd
    subst hab
    have ha' : s1.globals.lookup jr = some (.val (.word a)) := ha
    have hc' : s1.globals.lookup jn = some (.val (.word c)) := hc
    rw [hJ1] at hc'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hc'
    subst hc'
    have ha0 : s0.globals.lookup jr = some (.val (.word a)) := hR1 ▸ ha'
    refine hoare_dec fun s2 hs2 hs2e v2 hv2 _ => ?_
    subst hs2e
    have hmem := load_hit0 (lk_set_self _ _ _) hv2
    have hhit : Hit guestCtx.memaddrs (a + (J - 1) * 32) := by
      have hctx := hs2.2.1
      have : (setVarHOLFinite (nm "r") (.val (.word (a + b))) s1).memaddrs = guestCtx.memaddrs := hctx
      refine Or.inl ?_
      rw [← this]
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hcd
      rw [hcd] at hmem
      exact hmem
    refine hoare_dec fun s3 _ hs3e _ _ _ => ?_
    subst hs3e
    refine hoare_conseq (tail_keeps a J (P := fun u => u = setVarHOLFinite (nm "key") _
        (setVarHOLFinite (nm "t") v2 (setVarHOLFinite (nm "r") _ s1))) ?_ _ _ _)
      (fun _ _ h => h) ?_
    · rintro u rfl
      exact ⟨ha', hJ1⟩
    · intro r u _ _ h hr
      exact ⟨a, J, ha0, hJ0, hhit, h hr⟩

theorem restore_acc (t : PanSemStateFiniteExact 64 σ) (ht : InCtx t guestCtx) (hc : Completes t restoreLoopBody) :
    ∃ w, rAddr t = some w ∧ Hit guestCtx.memaddrs w ∧
      rAddr (evaluateHOLFiniteState t restoreLoopBody).2 = some (w - BitVec.ofNat 64 32) := by
  have htr : Tracked (evaluateHOLFiniteState t restoreLoopBody).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  obtain ⟨R, J, hR, hJ, hhit, hg1, hg2⟩ := restore_iter (σ := σ) t t ht rfl htr hc
  refine ⟨R + (J - 1) * 32, rAddr_of hR hJ, hhit, ?_⟩
  rw [rAddr_of hg1 hg2]
  congr 1
  have e1 : (J - 1 - 1) * 32 = 32 * (J - 1) - 32 * 1 := by
    rw [BitVec.mul_comm, BitVec.mul_sub]
  rw [e1, BitVec.mul_comm 32 (J - 1), BitVec.sub_eq_add_neg ((J - 1) * 32),
    BitVec.sub_eq_add_neg (R + (J - 1) * 32), BitVec.add_assoc]
  rfl

abbrev setP : Nat := 36893490140283929150
abbrev delP : Nat := 18446744211148505127
abbrev restoreP2 : Nat := (2 ^ 35 + 9) * (0 + max (1 + setP + 0) (1 + delP + 0) + 1) + 0

theorem restore_cost2 : CalleeCost σ guestCtx (nm "state_restore") restoreP2 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one code_state_restore hl
  have hset : CalleeCost σ guestCtx (nm "htab_set") setP := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
  have hdel : CalleeCost σ guestCtx (nm "htab_del") delP := InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)
  have hb : Cost σ guestCtx restoreLoopBody (0 + max (1 + setP + 0) (1 + delP + 0)) :=
    cost_seq (cost_assign _ _ _) (cost_dec (cost_dec (cost_dec (cost_ite
      (cost_call (Bh := 0) hset (by intro _ _ _ _ h; cases h))
      (cost_call (Bh := 0) hdel (by intro _ _ _ _ h; cases h))))))
  exact cost_seq (cost_while_hitA_dec (c := restoreCond) rAddr (k := 32) (by decide) (by decide) hb
    (fun _ => rfl) restore_acc) (cost_return _)

end InitECandidate.Solver.Restore

#print axioms InitECandidate.Solver.Restore.restore_cost2
