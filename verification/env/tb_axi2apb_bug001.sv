/*
 * Project      : VLSIT Common RTL library
 * Description  : Directed testbench for BUG-001 (APB write address must belong to the same beat
 *                as PWDATA/PSTRB). Testcases selected with +TEST=<name>:
 *                  T_WR_INCR2   INCR 2 beats at 0x2000, size 4 B, APB always ready (bug scenario)
 *                  T_WR_WRAP4   WRAP 4 beats at 0x200C, size 4 B, wraps to 0x2000
 *                  T_WR_FIXED2  FIXED 2 beats at 0x3000 (address must stay constant)
 *                  T_WR_INCR4K  INCR 2 beats ending at the 4 KiB boundary (0x2FF8), APB wait states
 *                  T_RD_INCR2   INCR 2-beat read at 0x2000 (neighbor: read path unchanged)
 *                Prints "TEST <name> PASS" or "TEST <name> FAIL (<n> errors)".
 *                A PASS ends with $finish (exit status 0); a FAIL or timeout ends with
 *                $fatal(1, ...) so the simulator exits with a nonzero status (BUG-008).
 */
`timescale 1ns/1ps

module tb_axi2apb_bug001;

  localparam int ID_W = 4;

  logic             clk = 1'b0;
  logic             rst_n = 1'b0;
  always #5 clk = ~clk;

  // AXI
  logic [ID_W-1:0]  awid = '0;
  logic [31:0]      awaddr = '0;
  logic [7:0]       awlen = '0;
  logic [2:0]       awsize = '0;
  logic [1:0]       awburst = '0;
  logic [3:0]       awcache = '0;
  logic [2:0]       awprot = '0;
  logic             awvalid = 1'b0;
  logic             awready;
  logic [31:0]      wdata = '0;
  logic [3:0]       wstrb = '0;
  logic             wlast = 1'b0;
  logic             wvalid = 1'b0;
  logic             wready;
  logic [ID_W-1:0]  bid;
  logic [1:0]       bresp;
  logic             bvalid;
  logic             bready = 1'b0;
  logic [ID_W-1:0]  arid = '0;
  logic [31:0]      araddr = '0;
  logic [7:0]       arlen = '0;
  logic [2:0]       arsize = '0;
  logic [1:0]       arburst = '0;
  logic [3:0]       arcache = '0;
  logic [2:0]       arprot = '0;
  logic             arvalid = 1'b0;
  logic             arready;
  logic [ID_W-1:0]  rid;
  logic [31:0]      rdata;
  logic [1:0]       rresp;
  logic             rlast;
  logic             rvalid;
  logic             rready = 1'b0;

  // APB
  logic [31:0]      paddr;
  logic             pwrite;
  logic [31:0]      pwdata;
  logic [3:0]       pstrb;
  logic [2:0]       pprot;
  logic             psel;
  logic             penable;
  logic             pready;
  logic [31:0]      prdata;
  logic             pslverr = 1'b0;

  m_axi2apb_bridge #(.PARA_AXI_ID_W(ID_W)) u_dut (
    .i_clk_axi(clk), .i_rst_n_axi(rst_n),
    .i_axi_awid(awid), .i_axi_awaddr(awaddr), .i_axi_awlen(awlen), .i_axi_awsize(awsize),
    .i_axi_awburst(awburst), .i_axi_awcache(awcache), .i_axi_awprot(awprot),
    .i_axi_awvalid(awvalid), .o_axi_awready(awready),
    .i_axi_wdata(wdata), .i_axi_wstrb(wstrb), .i_axi_wlast(wlast), .i_axi_wvalid(wvalid),
    .o_axi_wready(wready), .o_axi_bid(bid), .o_axi_bresp(bresp), .o_axi_bvalid(bvalid),
    .i_axi_bready(bready),
    .i_axi_arid(arid), .i_axi_araddr(araddr), .i_axi_arlen(arlen), .i_axi_arsize(arsize),
    .i_axi_arburst(arburst), .i_axi_arcache(arcache), .i_axi_arprot(arprot),
    .i_axi_arvalid(arvalid), .o_axi_arready(arready),
    .o_axi_rid(rid), .o_axi_rdata(rdata), .o_axi_rresp(rresp), .o_axi_rlast(rlast),
    .o_axi_rvalid(rvalid), .i_axi_rready(rready),
    .o_apb_paddr(paddr), .o_apb_pwrite(pwrite), .o_apb_pwdata(pwdata), .o_apb_pstrb(pstrb),
    .o_apb_pprot(pprot), .o_apb_psel(psel), .o_apb_penable(penable),
    .i_apb_pready(pready), .i_apb_prdata(prdata), .i_apb_pslverr(pslverr)
  );

  // ---------------------------------------------------------------- APB completer
  int unsigned wait_states = 0;
  int unsigned wait_cnt = 0;
  assign pready = penable && (wait_cnt >= wait_states);
  assign prdata = {paddr[15:0], 16'hA5A5};
  always @(posedge clk) begin
    if (!(psel && penable) || pready) wait_cnt <= 0;
    else wait_cnt <= wait_cnt + 1;
  end

  // ---------------------------------------------------------------- expected stream
  logic [31:0] exp_addr [0:31];
  logic [31:0] exp_data [0:31];
  logic [3:0]  exp_strb [0:31];
  logic        exp_wr   [0:31];
  int unsigned n_exp = 0;
  int unsigned n_obs = 0;
  int unsigned errors = 0;

  // APB protocol and payload checks at each completed transfer.
  always @(posedge clk) begin
    if (rst_n && psel && penable && pready) begin
      if (n_obs >= n_exp) begin
        $display("ERROR %0t: unexpected APB transfer PADDR=%h PWRITE=%0b", $time, paddr, pwrite);
        errors++;
      end else begin
        if (paddr !== exp_addr[n_obs] || pwrite !== exp_wr[n_obs] ||
            (exp_wr[n_obs] && (pwdata !== exp_data[n_obs] || pstrb !== exp_strb[n_obs]))) begin
          $display("ERROR %0t: APB #%0d got PADDR=%h PWRITE=%0b PWDATA=%h PSTRB=%b; exp PADDR=%h PWRITE=%0b PWDATA=%h PSTRB=%b",
                   $time, n_obs, paddr, pwrite, pwdata, pstrb,
                   exp_addr[n_obs], exp_wr[n_obs], exp_data[n_obs], exp_strb[n_obs]);
          errors++;
        end else begin
          $display("INFO  %0t: APB #%0d PADDR=%h PWRITE=%0b PWDATA=%h PSTRB=%b OK",
                   $time, n_obs, paddr, pwrite, pwdata, pstrb);
        end
      end
      n_obs++;
    end
  end

  task automatic expect_apb(input logic [31:0] a, input logic w, input logic [31:0] d,
                            input logic [3:0] s);
    exp_addr[n_exp] = a; exp_wr[n_exp] = w; exp_data[n_exp] = d; exp_strb[n_exp] = s;
    n_exp++;
  endtask

  // ---------------------------------------------------------------- AXI write driver
  task automatic axi_write(input logic [31:0] addr, input logic [7:0] len,
                           input logic [1:0] burst, input logic [31:0] data [0:15],
                           input logic [3:0] strb [0:15]);
    @(negedge clk);
    awid = 4'h5; awaddr = addr; awlen = len; awsize = 3'd2; awburst = burst;
    awcache = 4'd0; awprot = 3'd0; awvalid = 1'b1;
    do @(posedge clk); while (!awready);
    @(negedge clk); awvalid = 1'b0;
    for (int i = 0; i <= len; i++) begin
      wdata = data[i]; wstrb = strb[i]; wlast = (i == len); wvalid = 1'b1;
      do @(posedge clk); while (!wready);
      @(negedge clk); wvalid = 1'b0; wlast = 1'b0;
    end
    bready = 1'b1;
    do @(posedge clk); while (!bvalid);
    if (bresp !== 2'b00 || bid !== 4'h5) begin
      $display("ERROR %0t: BRESP=%b BID=%h", $time, bresp, bid); errors++;
    end
    @(negedge clk); bready = 1'b0;
  endtask

  task automatic axi_read(input logic [31:0] addr, input logic [7:0] len);
    logic [15:0] exp_rd;
    @(negedge clk);
    arid = 4'h3; araddr = addr; arlen = len; arsize = 3'd2; arburst = 2'd1;
    arcache = 4'd0; arprot = 3'd0; arvalid = 1'b1;
    do @(posedge clk); while (!arready);
    @(negedge clk); arvalid = 1'b0; rready = 1'b1;
    for (int i = 0; i <= len; i++) begin
      do @(posedge clk); while (!rvalid);
      exp_rd = addr[15:0] + 4 * i;
      if (rdata !== {exp_rd, 16'hA5A5} || rresp !== 2'b00 ||
          rlast !== (i == len)) begin
        $display("ERROR %0t: R beat %0d RDATA=%h RRESP=%b RLAST=%b", $time, i, rdata, rresp, rlast);
        errors++;
      end
    end
    @(negedge clk); rready = 1'b0;
  endtask

  // ---------------------------------------------------------------- testcases
  string test_name;
  logic [31:0] d [0:15];
  logic [3:0]  s [0:15];
  initial begin
    if (!$value$plusargs("TEST=%s", test_name)) test_name = "T_WR_INCR2";
    for (int i = 0; i < 16; i++) begin d[i] = 32'h1111_0000 + i; s[i] = 4'b1111; end
    repeat (3) @(posedge clk);
    rst_n = 1'b1;

    if (test_name == "T_WR_INCR2") begin
        d[0] = 32'hAAAA_0000; s[0] = 4'b1111;
        d[1] = 32'hBBBB_0004; s[1] = 4'b0101;
        expect_apb(32'h2000, 1'b1, d[0], s[0]);
        expect_apb(32'h2004, 1'b1, d[1], s[1]);
        axi_write(32'h2000, 8'd1, 2'd1, d, s);
    end else if (test_name == "T_WR_WRAP4") begin
        expect_apb(32'h200C, 1'b1, d[0], s[0]);
        expect_apb(32'h2000, 1'b1, d[1], s[1]);
        expect_apb(32'h2004, 1'b1, d[2], s[2]);
        expect_apb(32'h2008, 1'b1, d[3], s[3]);
        axi_write(32'h200C, 8'd3, 2'd2, d, s);
    end else if (test_name == "T_WR_FIXED2") begin
        expect_apb(32'h3000, 1'b1, d[0], s[0]);
        expect_apb(32'h3000, 1'b1, d[1], s[1]);
        axi_write(32'h3000, 8'd1, 2'd0, d, s);
    end else if (test_name == "T_WR_INCR4K") begin
        wait_states = 2;
        expect_apb(32'h2FF8, 1'b1, d[0], s[0]);
        expect_apb(32'h2FFC, 1'b1, d[1], s[1]);
        axi_write(32'h2FF8, 8'd1, 2'd1, d, s);
    end else if (test_name == "T_RD_INCR2") begin
        expect_apb(32'h2000, 1'b0, '0, '0);
        expect_apb(32'h2004, 1'b0, '0, '0);
        axi_read(32'h2000, 8'd1);
    end else begin
      $display("ERROR unknown test %s", test_name); errors++;
    end

    repeat (5) @(posedge clk);
    if (n_obs != n_exp) begin
      $display("ERROR: %0d APB transfers observed, %0d expected", n_obs, n_exp); errors++;
    end
    if (errors == 0) begin
      $display("TEST %s PASS", test_name);
      $finish;
    end else begin
      $display("TEST %s FAIL (%0d errors)", test_name, errors);
      $fatal(1, "TEST %s FAIL", test_name);
    end
  end

  initial begin
    #20000;
    $display("TEST %s FAIL (timeout)", test_name);
    $fatal(1, "TEST %s FAIL (timeout)", test_name);
  end

endmodule
