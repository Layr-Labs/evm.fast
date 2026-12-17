import InitECandidate.Solver.Bnm.HitDiv
import InitECandidate.Solver.Copy.Tail
import InitECandidate.Solver.SortAddr.Final
import InitECandidate.Solver.SortAddr.FastE

/-!
# Fast `htab_keys` and `sorted_keys32` (stride-8 domain bound + `CopyS.memcpy_costT`)

Every completed iteration of `htab_keys`'s loop loads `order + i * 8` (`var leaf = lds 1 (order + i * 8)`),
so `Bnm.cost_while_hit_div` (`k = 8`) bounds the loop to `(2 ^ 35 + 8) / 8 + 2 = 4,294,967,299` iterations
instead of `2 ^ 64 + 1`. Combined with `CopyS.memcpy_costT` (`9,663,676,429`), this drops:
- `htab_keys`: `2.535 × 10^30 → 4.15 × 10^19` (`61 billion×` smaller!)
- `sorted_keys32`: `2.535 × 10^30 → 4.15 × 10^19` (`61 billion×` smaller!)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def hkLoopBody : ProgHOL 64 :=
  .dec (nm "leaf") .one (.load .one (.op .add [lv (nm "order"), .panop .mul [lv (nm "i"), cw 8]]))
    (.seq (callD (nm "memcpy")
        [.op .add [lv (nm "out"), .panop .mul [lv (nm "i"), lv (nm "stride")]],
         .op .add [lv (nm "keys"), .panop .mul [lv (nm "leaf"), lv (nm "stride")]],
         lv (nm "stride")])
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))

def hkBody : ProgHOL 64 :=
  .dec (nm "stride") .one (.load .one (.op .add [lv (nm "t"), cw 8]))
    (.dec (nm "n") .one (.load .one (.op .add [lv (nm "t"), cw 24]))
      (.decCall (nm "out") .one (nm "alloc") [.op .add [.panop .mul [lv (nm "n"), lv (nm "stride")], cw 8]]
        (.dec (nm "keys") .one (.load .one (.op .add [lv (nm "t"), cw 32]))
          (.dec (nm "order") .one (.load .one (.op .add [lv (nm "t"), cw 48]))
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) hkLoopBody)
                (.return (.rstruct [lv (nm "out"), lv (nm "n")]))))))))

theorem code_htab_keys : guestCode (nm "htab_keys") =
    some ([(nm "t", .one)], hkBody, .comb [.one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_htab_keys =
      (nm "htab_keys", [(nm "t", .one)], hkBody, .comb [.one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 144) (by decide)) ⟨_, rfl⟩ h

theorem hkBody_hits : HitsAt (σ := σ) (nm "order") (nm "i") 8 hkLoopBody := by
  intro t ht hc
  unfold hkLoopBody at hc
  obtain ⟨v, hv, -⟩ := TxAl.dec_completes hc
  obtain ⟨w, hw, hm, -⟩ := ev_load_one hv
  obtain ⟨R, I, hR, hI, hW⟩ := stride_inv hw
  refine ⟨R, I, hR, hI, ?_⟩
  rw [← hW]
  exact Or.inl (ht.2.1 ▸ hm)

abbrev hkIterP : Nat := (1 + 9663676429 + 0) + 0
abbrev hkPriceFast : Nat := 1 + 2 + (((2 ^ 35 + 8) / 8 + 2) * (hkIterP + 1) + 0)

theorem htab_keys_cost_fast : CalleeCost σ guestCtx (nm "htab_keys") hkPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_htab_keys] at hc
  have body : actual = hkBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold hkBody hkPriceFast
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)
  have hIter : Cost σ guestCtx hkLoopBody hkIterP :=
    cost_dec (cost_seq (cost_call (Bh := 0) CopyS.memcpy_costT (by intro _ _ _ _ h; cases h))
      (cost_assign _ _ _))
  have hLoop := cost_while_hit_div (c := .cmp .less (lv (nm "i")) (lv (nm "n")))
    (base := nm "order") (i := nm "i") (k := 8)
    (by decide) (by decide) hIter hkBody_hits (by decide_cbv) (by decide_cbv)
  exact cost_dec (cost_dec (cost_decCall hAlloc
    (cost_dec (cost_dec (cost_dec (cost_seq hLoop (cost_return _)))))))

abbrev sortedKeys32PriceFast : Nat := 1 + hkPriceFast + ((1 + SortAddr.FastE.sortPriceE 32 32) + 0)

theorem sorted_keys32_cost_fast : CalleeCost σ guestCtx (nm "sorted_keys32") sortedKeys32PriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, SortAddr.code_keys] at hc
  have body : actual = SortAddr.keysBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact cost_decCall htab_keys_cost_fast
    (cost_seq (SortAddr.FastE.sortCall_costE (Emin := 32) (M := 32) (by decide) (by decide) le_rfl le_rfl) (cost_return _))

#eval ("hkPriceFast", hkPriceFast)
#eval ("sortedKeys32PriceFast", sortedKeys32PriceFast)
#print axioms htab_keys_cost_fast
#print axioms sorted_keys32_cost_fast

end InitECandidate.Solver.Bnm
