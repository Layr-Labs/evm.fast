import InitECandidate.Solver.MemSafe.PtC.Eq7

/-!
# PtC: literal `cbd` evaluation shard 8
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedSimpArgs false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

theorem cbk_129 : cbd ptS129 = 23733929865699719988 := by
  rw [ptS129, cbd, cbk_131, cbk_130] <;> omega

theorem cbk_128 : cbd ptS128 = 23733929865699719988 := by
  rw [ptS128, cbd, cbk_129]

theorem cbk_127 : cbd ptS127 = 82291469875 := by
  rw [ptS127]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_create_ether] <;> omega

theorem cbk_126 : cbd ptS126 = 23733929865699719988 := by
  rw [ptS126, cbd, cbk_128]

theorem cbk_125 : cbd ptS125 = 82291469875 := by
  rw [ptS125]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_create_ether] <;> omega

theorem cbk_124 : cbd ptS124 = 23733929947991189863 := by
  rw [ptS124, cbd, cbk_127, cbk_126] <;> omega

theorem cbk_123 : cbd ptS123 = 23733930030282659738 := by
  rw [ptS123, cbd, cbk_125, cbk_124] <;> omega

theorem cbk_122 : cbd ptS122 = 23733930030282659756 := by
  rw [ptS122, cbd, tblVal_fee_mul, cbk_123] <;> omega

theorem cbk_121 : cbd ptS121 = 23733930030282659757 := by
  rw [ptS121, cbd, tblVal_u256_sub, cbk_122] <;> omega

theorem cbk_120 : cbd ptS120 = 23733930030282659775 := by
  rw [ptS120, cbd, tblVal_fee_mul, cbk_121] <;> omega

theorem cbk_119 : cbd ptS119 = 23733930030282659775 := by
  rw [ptS119, cbd, cbk_120]

theorem cbk_118 : cbd ptS118 = 23733930030282659776 := by
  rw [ptS118, cbd, tblVal_max, cbk_119] <;> omega

end InitECandidate.Solver.MemSafe.PtC
