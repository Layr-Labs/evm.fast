import InitECandidate.Solver.KeyF.Fin
import InitECandidate.Solver.Fe.Dbl
import InitECandidate.Solver.ModB.Hold
import InitECandidate.Solver.Improvements.AcceptedBitLengthReturn

/-!
# `ecp_mul(fld, out, pt, n)` with `fld ∈ {1, 2}`

The double-and-add loop runs `i <+ len` with `len = u256_bit_length(n) ≤ 256`; its body prices `ecp_add` / `ecp_double` under
`fld ∈ {1, 2}` (`costC`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.ModB (LF Hold)

variable {σ : Type}

abbrev addP : Nat := 36893489934125511865

theorem ecp_add_c : Inv.CalleeCostP σ guestCtx (nm "ecp_add") PreF addP :=
  callee_of code_ecp_add ⟨by decide, rfl⟩
    (costC_sound tU tC2 tU_sound tC2_sound b_ecp_add addP (by decide_cbv))

/-- A `PreB 0 2` price (first argument a word `≤ 2`) serves under `PreF`. -/
theorem preF_of {f : MlS} {B : Nat} (h : Inv.CalleeCostP σ guestCtx f (InitECandidate.Solver.KeyF.PreB 0 2) B) :
    Inv.CalleeCostP σ guestCtx f PreF B := by
  intro vs body callee rs hl s hs ⟨hloc, F, hF, _, h2⟩ hg
  exact h vs body callee rs hl s hs ⟨hloc, F, hF, h2⟩ hg

/-- `ecp_add` / `ecp_double` with `fld ≤ 2` from the `costF` table (`KeyF.cF`). -/
theorem ecp_add_k : Inv.CalleeCostP σ guestCtx (nm "ecp_add") PreF 1311881 :=
  preF_of (InitECandidate.Solver.KeyF.tCL_sound InitECandidate.Solver.KeyF.cF_ok _ _ _ _ (by decide_cbv))
theorem ecp_double_k : Inv.CalleeCostP σ guestCtx (nm "ecp_double") PreF 585353 :=
  preF_of (InitECandidate.Solver.KeyF.tCL_sound InitECandidate.Solver.KeyF.cF_ok _ _ _ _ (by decide_cbv))

def listA : List (MlS × Nat) := (nm "ecp_add", 1311881) :: (nm "ecp_double", 585353) :: (nm "ecp_add", addP) :: listD

theorem listA_ok : ListOk σ listA := by
  intro p hp
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ecp_add_k
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ecp_double_k
  rcases List.mem_cons.mp hp with rfl | hp
  · exact ecp_add_c
  · exact listD_ok p hp

def tC3 (g : MlS) : Option Nat := listA.lookup g

theorem tC3_sound : ∀ f B, tC3 f = some B → Inv.CalleeCostP σ guestCtx f PreF B := lookup_ok listA_ok

def fF (v : Option (ValueHOL 64)) : Prop := ∃ F : BitVec 64, v = some (.val (.word F)) ∧ 1 ≤ F.toNat ∧ F.toNat ≤ 2

theorem f12_of {L : LF} (hm : (fldN, fF) ∈ L) {s : PanSemStateFiniteExact 64 σ} (h : Hold L s) : F12 s := by
  obtain ⟨F, hF, h1, h2⟩ := InitECandidate.Solver.ModB.lk_of_hold hm h
  exact ⟨F, hF, h1, h2⟩

def mLoopB : ProgHOL 64 := match b_ecp_mul with
  | .dec _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.seq _ (.seq _
      (.decCall _ _ _ _ (.dec _ _ _ (.seq (.while _ b) _)))))))) => b
  | p => p
def mTail : ProgHOL 64 := match b_ecp_mul with
  | .dec _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.decCall _ _ _ _ (.seq _ (.seq _
      (.decCall _ _ _ _ (.dec _ _ _ (.seq _ t)))))))) => t
  | p => p

def L2 : LF := [(nm "len", ModexpLocalRules.smallNat 256), (fldN, fF)]

theorem loop_c : Inv.CostP σ guestCtx (Hold L2) (.dec (nm "i") .one (cw 0)
    (.seq (.while (.cmp .lower (.var .local (nm "i")) (.var .local (nm "len"))) mLoopB) mTail))
    ((256 + 1) * (1897238 + 1) + 137438953510) := by
  refine Inv.costP_dec fun s _ h v hv _ => Inv.CostP.pre (P := fun t => Hold L2 t ∧ ∃ w : BitVec 64,
      t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 256) ?_ (fun t _ ht => ?_)
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (InitECandidate.Solver.Walk.cost_guest_costAH (p := mTail) (by decide_cbv)))
    refine InitECandidate.Solver.Divm.costP_while_inc_lowerV (I := Hold L2) (C := 256) (by decide) (fun s h => h)
      (Inv.CostP.pre (costC_sound tU tC3 tU_sound tC3_sound mLoopB 1897238 (by decide_cbv))
        (fun s _ h => f12_of (by simp [L2]) h.1)) ?_ (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) ?_
    · intro s _ ⟨h, _⟩ _ hn
      exact InitECandidate.Solver.ModB.hold_keep (by decide_cbv) hn h
    · intro s h z hz
      obtain ⟨N, hN, hN2⟩ := InitECandidate.Solver.ModB.lk_of_hold (L := L2) (x := nm "len")
        (F := ModexpLocalRules.smallNat 256) (by simp [L2]) h
      rw [hN] at hz
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hz
      subst hz; exact hN2
  · subst ht
    rw [ev_cw] at hv; cases hv
    exact ⟨InitECandidate.Solver.ModB.hold_set (by decide_cbv) _ h, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩


theorem tcU {f : MlS} {B : Nat} (h : tU f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (tU_sound (σ := σ)) h

theorem callU {f : MlS} {B : Nat} (h : CalleeCost σ guestCtx f B) (args : List (ExpHOL 64)) :
    Cost σ guestCtx (.call (some (none, none)) f args) (1 + B + 0) :=
  cost_call (Bh := 0) h (by intro _ _ _ _ h; cases h)

theorem e_emul : b_ecp_mul = .dec (nm "psz") .one (.panop .mul [cw 3, .panop .mul [.var .local (nm "fld"), cw 32]])
    (.decCall (nm "mark") .one (nm "heap_mark") [] (.decCall (nm "acc") .one (nm "alloc") [.var .local (nm "psz")]
      (.decCall (nm "base") .one (nm "alloc") [.var .local (nm "psz")]
        (.seq (.call (some (none, none)) (nm "ecp_set_inf") [.var .local (nm "fld"), .var .local (nm "acc")])
          (.seq (.call (some (none, none)) (nm "memcpy") [.var .local (nm "base"), .var .local (nm "pt"), .var .local (nm "psz")])
            (.decCall (nm "len") .one (nm "u256_bit_length") [.var .local (nm "n")]
              (.dec (nm "i") .one (cw 0)
                (.seq (.while (.cmp .lower (.var .local (nm "i")) (.var .local (nm "len"))) mLoopB) mTail)))))))) := rfl

theorem mul_body : Inv.CostP σ guestCtx (Hold [(fldN, fF)]) b_ecp_mul (2 ^ 40) := by
  rw [e_emul]
  exact Inv.CostP.mono
    (InitECandidate.Solver.ModB.decK (by decide_cbv)
    (InitECandidate.Solver.ModB.decCallK (by decide_cbv) (tcU (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (InitECandidate.Solver.ModB.decCallK (by decide_cbv) (tcU (f := nm "alloc") (B := 2) (by decide_cbv))
    (InitECandidate.Solver.ModB.decCallK (by decide_cbv) (tcU (f := nm "alloc") (B := 2) (by decide_cbv))
    (InitECandidate.Solver.ModB.seqK (callU (tcU (f := nm "ecp_set_inf") (B := 412316860530) (by decide_cbv)) _) (by decide_cbv)
    (InitECandidate.Solver.ModB.seqK (callU (tcU (f := nm "memcpy") (B := 137438953508) (by decide_cbv)) _) (by decide_cbv)
    (InitECandidate.Solver.ModB.decCallA (F := ModexpLocalRules.smallNat 256) (by decide_cbv)
      (tcU (f := nm "u256_bit_length") (B := 4) (by decide_cbv))
      (AcceptedBitLengthReturn.funSpec_u256_bit_length_le guestCtx_code)
      (fun s _ vs _ callee v st hR => by
        obtain ⟨N, hN, hN2⟩ := hR v rfl
        exact ⟨N, by rw [hN], hN2⟩)
      loop_c)))))))
    (by decide)

theorem ecp_mul_c : Inv.CalleeCostP σ guestCtx (nm "ecp_mul") PreF (2 ^ 40) :=
  callee_of code_ecp_mul ⟨by decide, rfl⟩ (Inv.CostP.pre mul_body (fun s _ ⟨F, hF, h1, h2⟩ => by
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    subst hp
    exact ⟨F, hF, h1, h2⟩))

#print axioms ecp_mul_c

end InitECandidate.Solver.Fe
