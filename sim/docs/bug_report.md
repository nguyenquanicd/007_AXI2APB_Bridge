# AXI2APB Bridge - Bug Report

| Item | Value |
|---|---|
| Document | `sim/docs/bug_report.md` |
| IP | AXI2APB Bridge, `m_axi2apb_bridge`, commit `6c798c4d7179025f0ae1c8bf89ee5a12a9686cb7` |
| Version | 0.2 |
| Date | 2026-12-18 |
| Status | Bản phân tích chờ quyết định của kỹ sư |
| Author | AI-generated, Codex (GPT-6) |
| Companion documents | [Báo cáo review](verification_report.md), [log kiểm tra tĩnh](../../review/axi2apb_static_checks.txt) |

**How to read this report.** Danh sách tập trung theo R-310. Các mục review tĩnh mô tả đường đi của tín hiệu hoặc mâu thuẫn trong tài liệu. Kỹ sư điền quyết định, tên, ngày và kết quả xử lý.

## 1. Index

| Bug ID | Title | Severity | Classification | Proposed action | Engineer Confirmation | Status |
|---|---|---|---|---|---|---|
| BUG-001 | Địa chỉ APB của beat ghi đi trước dữ liệu một beat | High | RTL defect | Fix RTL | Fix RTL | Closed |
| BUG-002 | Quy tắc cập nhật ưu tiên AR/AW sau giao dịch không tranh chấp | Medium | Specification ambiguity | Need more info | Pending | Open |
| BUG-003 | ID width ngoài miền hợp lệ vẫn elaboration thành công | Medium | RTL defect | Fix RTL | Fix RTL | Closed |
| BUG-004 | Nhiều waveform APB mâu thuẫn với điều kiện hoàn thành | Medium | Specification defect | Update document | Pending | Open |
| BUG-005 | Waveform AXI minh họa payload hoặc VALID đổi trước handshake | Medium | Specification defect | Update document | Pending | Open |
| BUG-006 | RTL rule checker báo 16 lỗi COM-13 | Medium | RTL defect | Fix RTL | Fix RTL | Closed |

## 2. Summary

| Item | Count |
|---|---:|
| Bugs | 6 |
| Critical | 0 |
| High | 1 |
| Medium | 5 |
| Low | 0 |
| Pending confirmation | 3 |
| Engineer confirmed | 3 |
| Closed | 3 |

## 3. Bugs

### BUG-001 Địa chỉ APB của beat ghi đi trước dữ liệu một beat

| Field | Value |
|---|---|
| ID | BUG-001 |
| Title | Địa chỉ APB của beat ghi đi trước dữ liệu một beat |
| Level | review |
| Found by | Đối chiếu OP-002 và WF-005 với đường AW/W → APB. |
| Testcase | Review tĩnh CFG-BASE, lần ghi INCR hai beat, AWADDR=0x2000, AWSIZE=2, AWLEN=1, WSTRB=1111/0101, APB luôn ready. |
| Seed | not random |
| Log | Chưa có log mô phỏng. Xem bằng chứng review tĩnh. |
| Reproduction | Đọc `rtl/m_axi2apb_wr_seq.sv:294,336,346` và `rtl/m_axi2apb_apb_ctrl.sv:268` theo thứ tự cạnh clock. Không chạy mô phỏng. |
| Symptom | Trace tĩnh suy ra PADDR=0x2004 rồi 0x2008 trong khi WDATA/WSTRB vẫn thuộc hai beat ban đầu. Có thể ghi nhầm thanh ghi và vẫn nhận OKAY. WRAP cũng bị xoay địa chỉ một beat; FIXED giữ nguyên địa chỉ. |
| Expected | `spec/AXI2APB_Bridge_Design_Specification.md:308`, `:338` và `spec/figures/wf-005.json` quy định mỗi beat ghi dùng địa chỉ của chính beat đó. Ví dụ phải ra 0x2000 rồi 0x2004. [Arm IHI 0022H.c §A3.4](https://documentation-service.arm.com/static/602a9df190ee6824a1e02b98#page=51). |
| Root-cause analysis | `rtl/m_axi2apb_wr_seq.sv:346` chốt dữ liệu và strobe đồng thời cập nhật `reg_wr_addr` ở dòng 350. Ở trạng thái REQ, `o_req_addr` tại dòng 294 đã phản ánh địa chỉ mới. APB controller chốt giá trị đó tại `rtl/m_axi2apb_apb_ctrl.sv:268`. |
| Evidence | Mô phỏng iverilog 13 với `verification/env/tb_axi2apb_bug001.sv`, ledger `bug_fix/BUG-001/runs.json`. RTL cũ: B001-BEF-01 T_WR_INCR2 FAIL (PADDR 0x2004/0x2008), B001-BEF-02 T_WR_WRAP4 FAIL, B001-BEF-04 T_WR_INCR4K FAIL (beat 2 ghi vào 0x3000, ra ngoài trang 4 KiB), B001-BEF-03 T_WR_FIXED2 PASS, B001-BEF-05 T_RD_INCR2 PASS. RTL đã sửa: B001-AFT-01..05 đều PASS. |
| Classification | RTL defect |
| Confidence | FACT (kiểm tra mã nguồn, dữ liệu hình hoặc kết quả tool) |
| Severity | High |
| Proposed action | Fix RTL — Giữ địa chỉ hiện tại đến khi request APB của beat đã được chốt, hoặc chốt địa chỉ cùng WDATA/WSTRB. Sau G0/G1, dùng INCR hai beat, WRAP qua biên và một beat sát biên 4 KiB để ghi nhận fail-before và pass-after. |
| Conclusion | Đây là rủi ro sai địa chỉ ghi ngoại vi dù AXI báo thành công. |
| Engineer Confirmation | Fix RTL |
| Engineer | Designer (confirmed in chat, 2026-12-18) |
| Date | 2026-12-18 |
| Resolution | `rtl/m_axi2apb_wr_seq.sv` `p_ff_wr_state`: bỏ cập nhật `reg_wr_addr` khi bắt tay W (WDAT); địa chỉ chỉ tiến khi REQ được APB controller nhận (`i_req_ready`). Cặp fail-before/pass-after: B001-BEF-01→B001-AFT-01, B001-BEF-02→B001-AFT-02, B001-BEF-04→B001-AFT-04. Lint Verilator ID_W=1/4/16 không có warning mới. Kế hoạch: `bug_fix/BUG-001/fix_plan.md`. Commit: `9d6a26c` (nhánh `fix/bug-001`). |
| Status | Closed |

### BUG-002 Quy tắc cập nhật ưu tiên AR/AW sau giao dịch không tranh chấp

| Field | Value |
|---|---|
| ID | BUG-002 |
| Title | Quy tắc cập nhật ưu tiên AR/AW sau giao dịch không tranh chấp |
| Level | review |
| Found by | Đối chiếu REQ-FUNC-003 và §10.4 với thanh ghi ưu tiên. |
| Testcase | CFG-BASE, reset, hoàn thành một ghi khi chỉ AW pending, sau đó đưa AR và AW cùng pending. |
| Seed | not random |
| Log | Chưa có log mô phỏng. Xem bằng chứng review tĩnh. |
| Reproduction | Đọc `spec/AXI2APB_Bridge_Design_Specification.md:118,372` và `rtl/m_axi2apb_apb_ctrl.sv:225`. Không chạy mô phỏng. |
| Symptom | RTL giữ ưu tiên AR sau giao dịch AW đơn lẻ, nên AR thắng lần tranh chấp kế tiếp. Đảo bit theo nghĩa đen của REQ-FUNC-003 sẽ cho AW thắng. |
| Expected | REQ-FUNC-003 dùng cụm “flip the next tie preference after each completed transaction”. §10.4 gọi là round-robin nhưng thiếu ví dụ có giao dịch đơn lẻ trước lần tie. |
| Root-cause analysis | `spec/AXI2APB_Bridge_Design_Specification.md:118` chưa làm rõ quan hệ giữa đổi ưu tiên và loại giao dịch đã xong. `rtl/m_axi2apb_apb_ctrl.sv:229` đặt ưu tiên cho hướng đối diện với giao dịch vừa hoàn thành. |
| Evidence | Trace tĩnh từ reset và hai nhánh cập nhật ưu tiên; chưa có waveform thực thi. |
| Classification | Specification ambiguity |
| Confidence | INFERENCE (hai cách hiểu, hành vi mã nguồn đã đối chiếu) |
| Severity | Medium |
| Proposed action | Need more info — Chốt một quy tắc. Sau khi yêu cầu rõ, kiểm tra cả AW-only → tie và AR-only → tie, cùng tie đầu sau reset. Sửa RTL hoặc câu REQ-FUNC-003 theo quyết định của chủ spec. |
| Conclusion | Hai cách hiểu đều cho AR thắng tie đầu sau reset, nhưng có thể cho kết quả khác khi trước đó chỉ có một hướng pending. |
| Engineer Confirmation | Pending |
| Engineer |  |
| Date |  |
| Resolution |  |
| Status | Open |

### BUG-003 ID width ngoài miền hợp lệ vẫn elaboration thành công

| Field | Value |
|---|---|
| ID | BUG-003 |
| Title | ID width ngoài miền hợp lệ vẫn elaboration thành công |
| Level | review |
| Found by | Slang 12.0.0+545f88b2e, sweep tham số 0, 1, 4, 16, 17. |
| Testcase | `PARA_AXI_ID_W=0` và `17` trên top m_axi2apb_bridge, không seed. |
| Seed | not random |
| Log | `review/axi2apb_static_checks.txt:14` |
| Reproduction | Từ `rtl/`, chạy `slang.exe --top m_axi2apb_bridge -G PARA_AXI_ID_W=0 -f filelist.f`, lặp lại với 17. Xem tool log để lấy đường dẫn executable và các giá trị đối chứng. |
| Symptom | Slang trả exit 0 cho cả 0 và 17, giống ba giá trị hợp lệ. |
| Expected | `spec/AXI2APB_Bridge_Design_Specification.md:296` yêu cầu elaboration error ngoài 1–16. |
| Root-cause analysis | `rtl/m_axi2apb_bridge.sv:15` khai báo tham số trực tiếp và dùng nó trong port tại dòng 22 rồi truyền xuống các sequencer tại dòng 102 và 135. Top không kiểm tra miền giá trị. |
| Evidence | Trước sửa: slang exit 0 với PARA_AXI_ID_W=0/1/4/16/17. Sau sửa (`bug_fix/BUG-003/slang_after_id*.log`): 0 và 17 lỗi `unknown module 'm_axi2apb_illegal_para_axi_id_w'`, 1/4/16 exit 0; Verilator báo MODMISSING với 0/17; yosys `read_slang` với 17 báo lỗi. |
| Classification | RTL defect |
| Confidence | FACT (kiểm tra mã nguồn, dữ liệu hình hoặc kết quả tool) |
| Severity | Medium |
| Proposed action | Fix RTL — Đặt kiểm tra miền tham số ở boundary cấu hình và xác nhận cơ chế gây lỗi trên frontend được dự án chọn. Sweep 0/1/4/16/17 phải giữ pass ở giá trị hợp lệ và fail ở 0/17. |
| Conclusion | Cấu hình ngoài contract có thể đi qua khâu elaboration. |
| Engineer Confirmation | Fix RTL |
| Engineer | Designer (confirmed in chat, 2026-12-18) |
| Date | 2026-12-18 |
| Resolution | `rtl/m_axi2apb_bridge.sv`: thêm `LPARA_ID_W_MIN/MAX` và nhánh generate `gen_illegal_id_w` khởi tạo module cố ý không tồn tại khi tham số ngoài 1–16. Không dùng `$error` vì quy tắc P14 cấm system task trong RTL thiết kế; cách này dừng ở mọi frontend, kể cả khi định nghĩa `VLSIT_SYNTHESIS`. Phương án B do kỹ sư chọn ngày 2026-12-18. Hồi quy chức năng: B001-BEF-01→B001-AFT-01. Commit: `9d6a26c` (nhánh `fix/bug-001`). |
| Status | Closed |

### BUG-004 Nhiều waveform APB mâu thuẫn với điều kiện hoàn thành

| Field | Value |
|---|---|
| ID | BUG-004 |
| Title | Nhiều waveform APB mâu thuẫn với điều kiện hoàn thành |
| Level | review |
| Found by | Đối chiếu §6.2, §10.3 và các nguồn WaveJSON. |
| Testcase | Review tĩnh các cột WaveJSON. Đánh chỉ số cột từ 0. |
| Seed | not random |
| Log | Chưa có log mô phỏng. Xem bằng chứng review tĩnh. |
| Reproduction | Đọc các chuỗi `o_apb_psel`, `o_apb_penable`, `o_apb_pwrite` trong `spec/figures/wf-*.json` rồi đối chiếu từng cột. |
| Symptom | WF-002/003/004/005/006/009/010/011/014 có cột PENABLE=1 và PSEL=0. WF-007 đổi PWRITE từ 0 ở setup sang 1 ở access. |
| Expected | `spec/AXI2APB_Bridge_Design_Specification.md:194` và `:368` yêu cầu PSEL=1 ở cả setup và access. PWRITE giữ nguyên giữa hai pha. [Arm IHI 0024D §§3.1, 3.3](https://documentation-service.arm.com/static/60d5b505677cf7536a55c245#page=20). |
| Root-cause analysis | `spec/figures/wf-002.json:36` hạ PSEL ngay khi PENABLE được bật ở dòng 40. Mẫu lặp ở các hình nêu trên. `spec/figures/wf-007.json:19` chỉ bật PWRITE khi access bắt đầu. |
| Evidence | Ví dụ WF-002 cột 4 có PSEL=0/PENABLE=1. WF-007 cột 1 có PSEL=1/PENABLE=0/PWRITE=0, cột 2 có PSEL=1/PENABLE=1/PWRITE=1. Đây là dữ liệu hình minh họa. |
| Classification | Specification defect |
| Confidence | FACT (kiểm tra mã nguồn, dữ liệu hình hoặc kết quả tool) |
| Severity | Medium |
| Proposed action | Update document — Chỉnh WaveJSON và render lại SVG đồng bộ. Duyệt lại từng cặp setup/access và mỗi điểm có PREADY/PSLVERR được lấy mẫu. |
| Conclusion | Các hình hiện tại có thể dẫn đến checker hoặc BFM hiểu sai điều kiện giao dịch APB. |
| Engineer Confirmation | Pending |
| Engineer |  |
| Date |  |
| Resolution |  |
| Status | Open |

### BUG-005 Waveform AXI minh họa payload hoặc VALID đổi trước handshake

| Field | Value |
|---|---|
| ID | BUG-005 |
| Title | Waveform AXI minh họa payload hoặc VALID đổi trước handshake |
| Level | review |
| Found by | Đối chiếu REQ-IF-001/009 với WaveJSON. |
| Testcase | Review tĩnh WF-008 và WF-011, đánh chỉ số cột từ 0. |
| Seed | not random |
| Log | Chưa có log mô phỏng. Xem bằng chứng review tĩnh. |
| Reproduction | Đọc `spec/figures/wf-008.json` nhóm B và `spec/figures/wf-011.json` nhóm W, đối chiếu từng cột VALID/READY. |
| Symptom | WF-008 đưa BID về x đúng cột BVALID/BREADY cùng cao. WF-011 hạ WVALID trước điểm mà WREADY có thể nhận beat. |
| Expected | `spec/AXI2APB_Bridge_Design_Specification.md:119,127,214` yêu cầu handshake chỉ khi VALID và READY cùng cao và payload ổn định đến lúc handshake. [Arm IHI 0022H.c §A3.2](https://documentation-service.arm.com/static/602a9df190ee6824a1e02b98#page=42). |
| Root-cause analysis | `spec/figures/wf-008.json:41` kết thúc BID tại cột 8, khi handshake B diễn ra. `spec/figures/wf-011.json:11,15` cho WVALID=0 tại cột 6 khi WREADY=1. |
| Evidence | Chuỗi WaveJSON là mẫu minh họa. WF-011 không có cột mà WVALID/WREADY cùng cao. |
| Classification | Specification defect |
| Confidence | FACT (kiểm tra mã nguồn, dữ liệu hình hoặc kết quả tool) |
| Severity | Medium |
| Proposed action | Update document — Giữ BID đến qua handshake B và giữ WVALID/payload đến handshake W. Duyệt lại các hình bằng quy tắc bắt cặp VALID/READY. |
| Conclusion | Cần sửa trước khi dùng các hình làm ví dụ viết driver và checker. |
| Engineer Confirmation | Pending |
| Engineer |  |
| Date |  |
| Resolution |  |
| Status | Open |

### BUG-006 RTL rule checker báo 16 lỗi COM-13

| Field | Value |
|---|---|
| ID | BUG-006 |
| Title | RTL rule checker báo 16 lỗi COM-13 |
| Level | review |
| Found by | VLSIT RTL rule checker hiện có tại skill vlsit-rtl-generator. |
| Testcase | Review lint bốn tệp RTL đang active, không seed. |
| Seed | not random |
| Log | `review/axi2apb_static_checks.txt:74` |
| Reproduction | Từ thư mục IP, chạy `python C:/Users/PC/.agents/skills/vlsit-rtl-generator/scripts/vlsit_rtl_check.py check rtl`. |
| Symptom | Tool báo 16 ERROR cùng mã COM-13, exit 1. Đây là lỗi tuân thủ quy tắc coding. |
| Expected | `spec/AXI2APB_Bridge_Design_Specification.md:591` yêu cầu báo hoặc xử lý phát hiện lint và không có waiver riêng cho IP. |
| Root-cause analysis | `rtl/m_axi2apb_rd_seq.sv:198` và `rtl/m_axi2apb_wr_seq.sv:194` là các trường hợp gán cùng đích qua các nhánh độc lập. Các khối tuần tự cập nhật state/data cũng bị tool đánh dấu. Xem từng vị trí trong log. |
| Evidence | `vlsit_rtl_check.py check rtl` (skill vlsit-rtl-generator mới nhất): trước sửa 16 ERROR COM-13 (`bug_fix/BUG-006/rule_before.log`), sau sửa 0 ERROR, 0 WARN, RESULT: PASS (`bug_fix/BUG-006/rule_after.log`). `vlsit_param_elab_check.py` 0 finding. Tương đương hành vi kiểm tra bằng 5 testcase B001-AFT-01..05 PASS; chưa chạy công cụ equivalence hình thức. |
| Classification | RTL defect |
| Confidence | FACT (kiểm tra mã nguồn, dữ liệu hình hoặc kết quả tool) |
| Severity | Medium |
| Proposed action | Fix RTL — Chọn cách diễn đạt điều kiện hoặc ưu tiên phù hợp với hành vi đã duyệt, rồi chạy lại cùng checker và đánh giá tương đương ở những nhánh bị sửa. |
| Conclusion | Đã xác nhận kết quả checker. Cần đánh giá hành vi riêng nếu sửa cấu trúc điều kiện. |
| Engineer Confirmation | Fix RTL |
| Engineer | Designer (confirmed in chat, 2026-12-18) |
| Date | 2026-12-18 |
| Resolution | `p_com_aw_check`/`p_com_ar_check`: thêm `w_aw_burst_valid`/`w_ar_burst_valid` gán trong case burst, `w_*_valid` gán một lần bằng biểu thức bitwise (COM-09). `p_ff_wr_state`/`p_ff_rd_state`: gộp các `if` độc lập thành một `case` theo trạng thái FSM (các trạng thái loại trừ nhau nên hành vi không đổi). Hồi quy chức năng: B001-BEF-01→B001-AFT-01, B001-BEF-02→B001-AFT-02, B001-BEF-04→B001-AFT-04. Rà thủ công: xung `reg_*_rsp_valid` trong `m_axi2apb_apb_ctrl.sv` hợp lệ theo R-100(c), không sửa. Commit: `9d6a26c` (nhánh `fix/bug-001`). |
| Status | Closed |

## 4. Closing rules

- `Fix RTL` ghi commit cùng run fail-before và pass-after.
- `Update document` ghi tài liệu và phiên bản mới.
- `Ignore (waive)` ghi waiver, lý do, rủi ro và điều kiện mở lại.
- `Need more info` giữ trạng thái Open và ghi câu hỏi cùng người được hỏi.
