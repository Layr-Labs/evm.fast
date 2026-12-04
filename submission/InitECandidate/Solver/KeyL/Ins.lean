import InitECandidate.Solver.KeyL.CostK
import InitECandidate.Solver.KeyL.Cpl
import InitECandidate.Solver.Copy.Zero
import InitECandidate.Solver.MemSafe.Entry
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay

/-!
# Trie insertion helpers with short keys

`node_new_branch` (`memzero(nd, 144)`, `Copy.memzero_small`), then `_create_branch_from_two_leaves` /
`_split_extension` replayed over the walk table, and `_insert_into_leaf(node, rk, rl, …)` under `rl ≤ 4096`
(`memeq` under `el == rl`, `common_prefix_length` with `bl = rl`) by `costK`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyL
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

/-- The conditional prices (callee, argument index, price). -/
def tcl0 : List ((String × Nat) × Nat) :=
  [(("memeq", 2), eqP), (("common_prefix_length", 3), cplP), (("memzero", 1), Copy.smallCopy),
   (("memcpy", 2), Copy.smallCopy)]

def tCof (l : List ((String × Nat) × Nat)) (f : MlS) (i : Nat) : Option Nat :=
  (l.find? fun p => decide (nm p.1.1 = f) && decide (p.1.2 = i)).map (·.2)

def TclOk (l : List ((String × Nat) × Nat)) : Prop :=
  ∀ p ∈ l, Inv.CalleeCostP σ guestCtx (nm p.1.1) (PreI p.1.2) p.2

theorem tCof_sound {l : List ((String × Nat) × Nat)} (hl : TclOk (σ := σ) l) :
    ∀ f i B, tCof l f i = some B → Inv.CalleeCostP σ guestCtx f (PreI i) B := by
  intro f i B h
  unfold tCof at h
  obtain ⟨p, hp, rfl⟩ := Option.map_eq_some_iff.mp h
  have hm := List.mem_of_find?_eq_some hp
  have hc := List.find?_some hp
  simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
  obtain ⟨rfl, rfl⟩ := hc
  exact hl p hm

theorem tcl0_ok : TclOk (σ := σ) tcl0 := by
  intro p hp
  simp only [tcl0, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl | rfl
  · exact memeq_small
  · exact cpl_small
  · exact Copy.memzero_small guestCtx_code
  · exact Copy.memcpy_small guestCtx_code

/-- An installed function without facts. -/
theorem calleeK_true {tU : MlS → Option Nat} {tC : MlS → Nat → Option Nat} (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i B, tC f i = some B → Inv.CalleeCostP σ guestCtx f (PreI i) B)
    {p : ShardPair} (hv : PairValid p) {B : Nat} (hc : costK tU tC [] p.2.2 = some B) :
    CalleeCost σ guestCtx p.1 B := by
  refine Inv.calleeCost_of_costP_true fun vs body callee rs hl => ?_
  obtain ⟨ret, hcode⟩ := hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen hcode hl
  exact Inv.CostP.pre (costK_sound tU tC htU htC _ [] B hc) (fun _ _ _ f hf => by simp at hf)

/-- An installed function whose parameter `i` (named `x`) is the one fact. -/
theorem calleeK_arg {tU : MlS → Option Nat} {tC : MlS → Nat → Option Nat} (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i B, tC f i = some B → Inv.CalleeCostP σ guestCtx f (PreI i) B)
    {p : ShardPair} (hv : PairValid p) {i : Nat} {x : MlS} (hx : (p.2.1[i]?).map Prod.fst = some x)
    {B : Nat} (hc : costK tU tC [.v x] p.2.2 = some B) :
    Inv.CalleeCostP σ guestCtx p.1 (PreI i) B := by
  intro vs body callee rs hl
  obtain ⟨ret, hcode⟩ := hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen hcode hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  have hi : i < vs.length := by
    rcases Nat.lt_or_ge i vs.length with h | h
    · exact h
    · rw [List.getElem?_eq_none h] at hN; cases hN
  have hip : i < p.2.1.length := by rw [hlen]; exact hi
  obtain ⟨hb, -⟩ := hbind i hip hi
  rw [List.getElem?_eq_getElem hip] at hx
  simp only [Option.map_some, Option.some.injEq] at hx
  rw [hx] at hb
  rw [List.getElem?_eq_getElem hi] at hN
  refine costK_sound tU tC htU htC _ [.v x] B hc s hs ?_ hg
  intro f hf
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
  subst hf
  intro v hv
  change s.locals.lookup x = _ at hv
  rw [hloc, hb, hN] at hv
  cases hv
  exact ⟨N, rfl, hle⟩

/-! ## The tables -/

def tU0 (g : MlS) : Option Nat := Walk.HChunk.hd22.1.lookup g

def pNnb : ShardPair := declPair Guest.Software.guestFn_node_new_branch

theorem nnb_cost : CalleeCost σ guestCtx (nm "node_new_branch") 16392 :=
  calleeK_true (σ := σ) (p := pNnb) Walk.HChunk.hd22_sound.1 (tCof_sound tcl0_ok)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 258) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def st0 : TblState := overrideCost Walk.HChunk.hd22 (nm "node_new_branch") 16392
def st1 : TblState := ThirdNamedCostReplay.replayNamed ["_create_branch_from_two_leaves", "_split_extension"] st0

theorem st1_sound : StateSound σ guestCtx st1 :=
  ThirdNamedCostReplay.replayNamed_sound _ (overrideCost_sound Walk.HChunk.hd22_sound nnb_cost)

def tU1 (g : MlS) : Option Nat := st1.1.lookup g

def pIil : ShardPair := declPair Guest.Software.guestFn__insert_into_leaf

theorem iil_cost : Inv.CalleeCostP σ guestCtx (nm "_insert_into_leaf") (PreI 2) 36894 :=
  calleeK_arg (σ := σ) (p := pIil) st1_sound.1 (tCof_sound tcl0_ok)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 273) (by decide)) ⟨_, rfl⟩)
    (x := nm "rl") (by decide_cbv) (by decide_cbv)

def tcl1 : List ((String × Nat) × Nat) := (("_insert_into_leaf", 2), 36894) :: tcl0

theorem tcl1_ok : TclOk (σ := σ) tcl1 := by
  intro p hp
  simp only [tcl1, List.mem_cons] at hp
  rcases hp with rfl | hp
  · exact iil_cost
  · exact tcl0_ok p hp


end InitECandidate.Solver.KeyL
