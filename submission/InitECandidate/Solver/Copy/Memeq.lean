import InitECandidate.Solver.Copy.Tail
import InitECandidate.Solver.Improvements.BoundedEqual

/-!
# `memeq` with strided word loops and a 7-step byte tail

`stepsKB i K p`: `p` keeps `i` until its final `i = i + K` (`Steps … (· + K)`, `stepsKB_sound`). `noBrkB`: no
`break`. The generic tail (`l3_exitG`, `tail_costG`) and the strided loop (`cost_while_addrD`) price `memeq` at
`⌈L/32⌉ + 2⌈L/8⌉ + 7` (`memeq_costT`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.CopyS
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

def stepsKB (i : MlS) (K : Nat) : ProgHOL 64 → Bool
  | .assign .local j (.op .add [.var .local j', .const k]) =>
      decide (j = i) && decide (j' = i) && decide (k = BitVec.ofNat 64 K)
  | .seq a b => keepsB i a && noContB a && stepsKB i K b
  | _ => false

theorem stepsKB_sound (i : MlS) (K : Nat) (p : ProgHOL 64) (h : stepsKB i K p = true) :
    Steps σ i (· + BitVec.ofNat 64 K) p := by
  induction p using stepsKB.induct with
  | case1 j j' k =>
      simp only [stepsKB, Bool.and_eq_true, decide_eq_true_eq] at h
      obtain ⟨⟨rfl, rfl⟩, rfl⟩ := h
      exact steps_addK _ K
  | case2 a b ihb =>
      simp only [stepsKB, Bool.and_eq_true] at h
      exact steps_seq_right (keepsB_sound i a h.1.1) (noContB_sound a h.1.2) (ihb h.2)
  | case3 p h1 h2 =>
      unfold stepsKB at h
      split at h
      · exact (h1 _ _ _ rfl).elim
      · exact (h2 _ _ rfl).elim
      · cases h

theorem noBrk_return (e : ExpHOL 64) : NoBrk σ (.return e) := by noBrkLeaf
theorem noBrk_skip : NoBrk σ (.skip : ProgHOL 64) := by noBrkLeaf

theorem noBrk_ite {c : ExpHOL 64} {a b : ProgHOL 64} (ha : NoBrk σ a) (hb : NoBrk σ b) :
    NoBrk σ (.ite c a b) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]
  dsimp only
  split
  · split
    · exact hb s
    · exact ha s
  · simp

def noBrkB : ProgHOL 64 → Bool
  | .seq a b => noBrkB a && noBrkB b
  | .ite _ a b => noBrkB a && noBrkB b
  | .return _ => true
  | .skip => true
  | .assign .local _ _ => true
  | .store _ _ => true
  | .storeByte _ _ => true
  | _ => false

theorem noBrkB_sound : ∀ p : ProgHOL 64, noBrkB p = true → NoBrk σ p
  | .seq a b, h => by
      simp only [noBrkB, Bool.and_eq_true] at h
      exact noBrk_seq (noBrkB_sound a h.1) (noBrkB_sound b h.2)
  | .ite _ a b, h => by
      simp only [noBrkB, Bool.and_eq_true] at h
      exact noBrk_ite (noBrkB_sound a h.1) (noBrkB_sound b h.2)
  | .return e, _ => noBrk_return e
  | .skip, _ => noBrk_skip
  | .assign .local n e, _ => noBrk_assign n e
  | .store a v, _ => noBrk_store a v
  | .storeByte a v, _ => noBrk_storeByte a v
  | .assign .global _ _, h | .break, h | .continue, h | .tick, h | .annot _ _, h | .primitive _ _ _, h
  | .store32 _ _, h | .extCall _ _ _ _ _, h | .raise _ _, h
  | .shMemLoad _ _ _ _, h | .shMemStore _ _ _, h | .while _ _, h | .call _ _ _, h
  | .dec _ _ _ _, h | .decCall _ _ _ _ _, h => by simp [noBrkB] at h

theorem l3_exitG {body : ProgHOL 64} (hnb : NoBrk σ body) :
    Hoare σ guestCtx (fun _ => True) (.while (geK nN iN 8) body)
      (fun r t => r = none → ev t (geK nN iN 8) = some (.val (.word 0))) := by
  refine hoare_while (fun _ _ => trivial) ?_ (fun s _ _ h _ => h)
  intro s _ _ _
  refine ⟨fun _ => trivial, fun _ => trivial, fun h => absurd h (hnb s), fun v h hn => ?_⟩
  rw [h] at hn; cases hn

theorem tail_costG {body : ProgHOL 64} {B : Nat} (hst : Steps σ iN (· + BitVec.ofNat 64 1) body)
    (hkn : Keeps σ nN body) (hb : Cost σ guestCtx body B) :
    Inv.CostP σ guestCtx TI (.while (ltN iN nN) body) (7 * (B + 1)) := by
  refine AcceptedExactWhileCost.costP_while_exact tμ 7 (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost hb) ?_ ?_ ?_ ?_
  · intro s _ ⟨⟨I, N, hi, hn, hle⟩, hc⟩ _ hexit
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    have hlt := InitECandidate.Solver.Spec.lower_true hxy
    have hstep := hst s I hi (by rcases hexit with h | h <;> simp [h])
    refine ⟨I + BitVec.ofNat 64 1, N, hstep, ?_, ?_⟩
    · rw [hkn s (by rcases hexit with h | h <;> simp [LoopExit, h])]; exact hn
    · rw [BitVec.toNat_add, BitVec.toNat_ofNat]
      have := N.isLt
      omega
  · intro s _ ⟨I, N, hi, hn, hle⟩ _
    simp only [tμ, hi, hn]
    omega
  · intro s _ ⟨I, N, hi, hn, hle⟩ hc
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    have hlt := InitECandidate.Solver.Spec.lower_true hxy
    simp only [tμ, hi, hn]
    omega
  · intro k s _ ⟨⟨I, N, hi, hn, hle⟩, hc, hk⟩ _ hexit
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    have hlt := InitECandidate.Solver.Spec.lower_true hxy
    have hstep := hst s I hi (by rcases hexit with h | h <;> simp [h])
    have hn' := hkn s (by rcases hexit with h | h <;> simp [LoopExit, h])
    simp only [tμ, hi, hn] at hk
    simp only [tμ, hstep, hn', hn]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]
    have := N.isLt
    omega

/-- `memeq`'s strided compare loops. -/
theorem eqLoopD {x c : ExpHOL 64} (word : Bool) {rest : ProgHOL 64} {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 4096)
    (hStep : stepsKB (nm "i") K (.seq (neRet x (if word then ldw (addI (nm "b")) else .loadByte (addI (nm "b")))) rest) = true)
    (hKeep : baseKeptB (lv (nm "b")) (.seq (neRet x (if word then ldw (addI (nm "b")) else .loadByte (addI (nm "b")))) rest) = true)
    (hz : CompactCostReplay.price ([],[],[]) (.seq (neRet x (if word then ldw (addI (nm "b")) else .loadByte (addI (nm "b")))) rest) = some 0) :
    Cost σ guestCtx (.while c (.seq (neRet x (if word then ldw (addI (nm "b")) else .loadByte (addI (nm "b")))) rest)) (sK K) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, _⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by omega
  have hbody := CompactCostReplay.program_cost (σ := σ) stateSound_empty hz
  refine Cost.mono (cost_while_addrD (addrOf (lv (nm "b")) (nm "i")) lo (L + alignSlack 64) K hK
    (by rw [alignSlack_64] at hLs ⊢; omega) hbody (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hg := seq_completes (noContB_sound _ (by rfl)) hc
    have hEval : ∃ v, ev t (.cmp .notEqual x (if word then ldw (addI (nm "b")) else .loadByte (addI (nm "b")))) = some v := by
      unfold neRet at hg
      rw [evaluateHOLFiniteState_eq_evaluate_def] at hg
      dsimp only at hg
      split at hg
      · exact ⟨_, by assumption⟩
      · contradiction
    obtain ⟨_, hv⟩ := hEval
    obtain ⟨_,_,_,hy,_⟩ := ev_cmp_inv hv
    have hhit : ∃ w, ev t (addI (nm "b")) = some (.val (.word w)) ∧ Hit t.memaddrs w := by
      cases word with
      | false =>
        obtain ⟨w,hw,hit⟩ := ev_loadByte_hit hy
        exact ⟨w,hw,hit⟩
      | true =>
        obtain ⟨w,hw,hd,_⟩ := ev_load_one hy
        exact ⟨w,hw,Or.inl hd⟩
    obtain ⟨w,haddr,hh⟩ := hhit
    have hw := eval_addr _ (by decide : isBase (nm "i") (lv (nm "b") : ExpHOL 64) = true) haddr
    refine ⟨w, hw, hit_offset hdom hLs (ht.2.1 ▸ hh), ?_⟩
    have hv := hw
    unfold addrOf at hv
    cases hidx : wordLocal t (nm "i") with
    | none => rw [hidx] at hv; split at hv <;> simp_all
    | some v =>
      have hlocal := wordLocal_some hidx
      have hn := stepsKB_sound (σ := σ) _ _ _ hStep t v hlocal hc
      exact addrOf_step hw hlocal hn (baseKept hKeep hc)
  · have : (L + alignSlack 64 + K - 1) / K ≤ (Lw + K - 1) / K :=
      Nat.div_le_div_right (by unfold Lw; omega)
    rw [Nat.zero_add, Nat.mul_one]
    exact Nat.add_le_add_right this 1

theorem freeC {p : ProgHOL 64} (h : CompactCostReplay.price ([],[],[]) p = some 0) :
    Cost σ guestCtx p 0 := CompactCostReplay.program_cost stateSound_empty h

theorem memeq_bodyT : Cost σ guestCtx memeqBody copyPriceT := by
  unfold memeqBody
  refine cost_dec (cost_seq (Bp := sK 32 + sK 8) (Bq := sK 8 + (7 + 0)) ?_ ?_)
  · apply Cost.mono (cost_ite (Ba := sK 32 + sK 8) (Bb := 0) ?_ cost_skip) (by rw [Nat.max_zero])
    refine cost_seq (Bp := 0) (Bq := sK 32 + sK 8) (freeC (by decide_cbv)) ?_
    refine cost_seq (Bp := 0) (Bq := sK 32 + sK 8) (freeC (by decide_cbv)) ?_
    refine cost_seq (Bp := 0) (Bq := sK 32 + sK 8) (freeC (by decide_cbv)) ?_
    exact cost_seq (Bp := sK 32) (Bq := sK 8) (eqLoopD true (by decide) (by decide) (by decide) (by decide) (by decide_cbv))
      (eqLoopD true (by decide) (by decide) (by decide) (by decide) (by decide_cbv))
  · refine Inv.cost_of_costP_true (Inv.costP_seq (R := TI)
      (Inv.costP_of_cost (eqLoopD false (by decide) (by decide) (by decide) (by decide) (by decide_cbv))) ?_
      (Inv.costP_seq (R := fun _ => True)
        ((tail_costG (stepsKB_sound _ _ _ (by decide)) (keepsB_sound _ _ (by decide)) (freeC (by decide_cbv))).mono (by decide))
        (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))))
    exact hoare_post (hoare_conseq (l3_exitG (noBrkB_sound _ (by decide))) (fun _ _ _ => trivial) (fun _ _ _ _ h => h))
      (fun r t _ _ h hr => ti_of_exit (h hr))

theorem memeq_costT : CalleeCost σ guestCtx (nm "memeq") copyPriceT := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := lookupCode_some lookup
  rw [guestCtx_code, code_memeq] at hc
  have eq : actual = memeqBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [eq]
  exact memeq_bodyT

end InitECandidate.Solver.CopyS

#print axioms InitECandidate.Solver.CopyS.memeq_costT
