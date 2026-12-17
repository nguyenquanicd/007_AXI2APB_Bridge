# Fix plan: BUG-001, BUG-003, BUG-006 (AXI2APB Bridge)

Date: 2026-12-18. RTL base: submodule commit `6c798c4`. Status: **waiting for engineer approval**.
All three bugs are `Engineer Confirmation = Pending` in `sim/docs/bug_report.md`; the
`intake` gate (R-003) returned exit 4 for each. No RTL has been edited.

## 1. Reproduction (unmodified RTL)

| Run ID | Test | Config | Result | Evidence |
|---|---|---|---|---|
| B001-BEF-01 | T_WR_INCR2 | ID_W=4 | **FAIL** | PADDR 0x2004/0x2008, expected 0x2000/0x2004 |
| B001-BEF-02 | T_WR_WRAP4 | ID_W=4 | **FAIL** | PADDR 0x2000,04,08,0C; expected 0x200C,00,04,08 |
| B001-BEF-03 | T_WR_FIXED2 | ID_W=4 | PASS | FIXED holds the address, so the shift is invisible |
| B001-BEF-04 | T_WR_INCR4K | ID_W=4, 2 APB wait states | **FAIL** | beat 2 written to **0x3000**, outside the burst's 4 KiB page |
| B001-BEF-05 | T_RD_INCR2 | ID_W=4 | PASS | read path is correct |

Testbench: `verification/env/tb_axi2apb_bug001.sv` (new, iverilog -g2012). Logs: `before_*.log`.

BUG-003: `slang --top m_axi2apb_bridge -G PARA_AXI_ID_W={0,1,4,16,17} -f filelist.f` → exit 0 for all
five values (0 and 17 must fail).

BUG-006: `vlsit_rtl_check.py check rtl` (latest generator skill, identical in .claude/.agents/.dsh)
→ 16 ERROR COM-13, exit 1 (`BUG-006/rule_before.log`).

Baseline Verilator lint (`verilator_bin --lint-only -Wall`, ID_W=1/4/16): one warning,
UNUSEDSIGNAL `i_axi_wlast` (intentional, DEC-017).

## 2. Root cause

**BUG-001** — `rtl/m_axi2apb_wr_seq.sv:346-350`: on the W handshake (state WDAT) the same clock edge
captures WDATA/WSTRB **and** advances `reg_wr_addr <= w_wr_nxt_addr`. In state REQ,
`o_req_addr` (`:294`) already shows the *next* beat's address, and `m_axi2apb_apb_ctrl.sv:270`
latches it with the *current* beat's data. Every INCR/WRAP write beat goes to the address of
the following beat. The read sequencer (`rd_seq.sv:384`) advances after the R handshake and is correct.

xref `reg_wr_addr`: decl 1; assigns `:326` (reset), `:338` (AW load), `:350` (advance);
read in `p_com_wr_addr` (`:211-238`) and `o_req_addr` (`:294`). No other module reads it.

**BUG-003** — `rtl/m_axi2apb_bridge.sv:15` declares `PARA_AXI_ID_W` with no range check.

**BUG-006** — COM-13 (latest rule text, §COM-13/P37): a signal assigned by more than one
independent top-level statement in one process.
- `rd_seq.sv` `p_com_ar_check`: `w_ar_valid` (burst case + 3 independent `if`).
- `rd_seq.sv` `p_ff_rd_state`: `reg_rd_data`, `reg_rd_resp`, `reg_rd_beats_left`, `reg_rd_addr`.
- `wr_seq.sv` `p_com_aw_check`: `w_aw_valid`.
- `wr_seq.sv` `p_ff_wr_state`: `reg_wr_beats_left`, `reg_wr_addr`, `reg_wr_err`.
- Manual review of `apb_ctrl.sv:258-259` (pulse `reg_*_rsp_valid <= 1'b0` then conditional set):
  **not a violation** — generator `rule.md` R-100(c) prescribes this pulse form. No change.

## 3. Requirement clauses (R-007)

| Clause | Verdict |
|---|---|
| OP-002: APB write per beat, INCR/WRAP follow AXI address rules | Covered: T_WR_INCR2, T_WR_WRAP4 |
| OP-002: FIXED holds address | Covered: T_WR_FIXED2 (regression guard) |
| OP-002: PADDR word aligned, WSTRB→PSTRB unchanged | Covered: all write tests check PSTRB (0101 in INCR2) |
| 4 KiB: no access outside the accepted burst | Newly found: T_WR_INCR4K (beat leaks to 0x3000) |
| OP-002: wait states extend latency only | Covered: T_WR_INCR4K with 2 APB wait states |
| OP-001 read address progression | Covered as neighbor: T_RD_INCR2 |
| §8 PARA_AXI_ID_W 1–16, invalid = elaboration error | Covered: slang sweep 0/1/4/16/17 |
| DEC-015 lint/rule findings fixed, no waiver | Covered: rule checker + Verilator after the fix |

## 4. Proposed change (minimal)

### BUG-001 + COM-13 in `m_axi2apb_wr_seq.sv` `p_ff_wr_state`
Replace the four independent `if` statements by **one `case (reg_fsm_wr_current_state)`**:

| State | Condition | Updates |
|---|---|---|
| IDLE | `i_gnt_wr && i_axi_awvalid` | load id/addr/len/size/burst/prot/beats_left/err (unchanged) |
| WDAT | `i_axi_wvalid` | data, strb, beats_left−1 — **no address update any more** |
| REQ | `i_req_ready` | **`reg_wr_addr <= w_wr_nxt_addr`** (advance after the APB controller latched it) |
| WAIT | `i_rsp_valid && i_rsp_err` | `reg_wr_err <= 1` |
| DRAIN | `i_axi_wvalid` | beats_left−1 |
| default | — | hold |

The states are mutually exclusive, so all other updates are cycle-identical to today.

### COM-13 in `p_com_aw_check` / `p_com_ar_check`
Add `w_aw_burst_valid` (`w_ar_burst_valid`) assigned only in the burst `case`; then one assignment
`w_aw_valid = w_aw_burst_valid && (size ≤ 2) && cache ∈ {0,1} && !w_aw_cross_4k`. Same function.

### COM-13 in `m_axi2apb_rd_seq.sv` `p_ff_rd_state`
One `case (reg_fsm_rd_current_state)`: IDLE (load), WAIT (data/resp from APB), RESP (beats−1, addr
advance), ERR (beats−1, addr advance, data 0, SLVERR), default hold. Same cycle behavior.

### BUG-003 in `m_axi2apb_bridge.sv` — mechanism needs an engineer decision
`$error` in design RTL is rejected by the latest rules (P14; checker ERROR). Trials on a scratch copy:

| Option | Rule checker | slang 0/17 (sim) | with `VLSIT_SYNTHESIS` (synth/lint/LEC) |
|---|---|---|---|
| A. `` `ifndef VLSIT_SYNTHESIS `` generate `if` + `$error` (SCP-03) | clean, 1 WARN R-027 | fail (good) | **passes — not caught** |
| B. generate `if` that instantiates non-existent `m_axi2apb_illegal_para_axi_id_w` | clean | fail: "unknown module m_axi2apb_illegal_para_axi_id_w" | fail (good) |
| C. Reclassify to Update document: range is an integrator obligation checked by a verification-side checker | n/a | n/a | n/a (R-004 approval needed) |

Recommended: B (the only option that enforces the spec §8 clause in every flow without breaking P14).

## 5. Side effects and risk

| Item | Risk |
|---|---|
| Address advance moves from W handshake to APB request acceptance | Low. Only `o_req_addr` reads it while busy; REQ holds until `i_req_ready`, so PADDR is stable through setup/access. After the last beat `reg_wr_addr` holds a stale next address — never used, reloaded by the next AW. |
| COM-13 restructures | Low. Pure re-expression with mutually exclusive state conditions; checked by the 5 tests + rule checker. No formal equivalence tool is in the repo (not run). |
| ID-width check | Low. Only affects illegal parameter values. |
| Timing | No new logic depth on paths; `w_wr_nxt_addr` now loads under REQ instead of WDAT. |

## 6. Verification (≤ 5 testcases, R-013)

The same five testcases above, after the fix: all must PASS (fail-before/pass-after pairs for
T_WR_INCR2, T_WR_WRAP4, T_WR_INCR4K). Plus: rule checker → 0 COM-13; Verilator lint ID_W=1/4/16 →
no new warning vs baseline; slang sweep → 0 and 17 fail, 1/4/16 pass.

## 7. Documents

- `sim/docs/bug_report.md`: Evidence, Resolution, Status, index, summary, version 0.2 for BUG-001/003/006.
- `README.md`: the line "`rtl/` passes the VLSIT rule checker with zero warnings" is false today;
  update it and mention the new directed testbench.
- Specification: no clause changes — the spec already states the correct behavior (§8, OP-002).

## 8. Files to change

`rtl/m_axi2apb_wr_seq.sv`, `rtl/m_axi2apb_rd_seq.sv`, `rtl/m_axi2apb_bridge.sv`, `verification/env/tb_axi2apb_bug001.sv` (new), `README.md`,
`sim/docs/bug_report.md`. No other RTL copy exists in the IP folder.

## 9. Out of scope

BUG-002 (spec ambiguity, Need more info), BUG-004/005 (waveform document defects, Update document).
