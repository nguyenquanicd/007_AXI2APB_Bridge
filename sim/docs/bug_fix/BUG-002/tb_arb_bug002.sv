`timescale 1ns/1ps
// Scratch check for BUG-002: which of AR/AW wins a tie after each sequence of spec section 10.4.
module tb_arb_bug002;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  logic [3:0] awid = 4'h1, arid = 4'h2;
  logic [31:0] awaddr = 32'h100, araddr = 32'h200, wdata = 32'h5;
  logic awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
  logic awready, wready, bvalid, arready, rvalid, rlast;
  logic [3:0] bid, rid; logic [1:0] bresp, rresp; logic [31:0] rdata;
  logic [31:0] paddr, pwdata; logic pwrite, psel, penable; logic [3:0] pstrb; logic [2:0] pprot;
  m_axi2apb_bridge #(.PARA_AXI_ID_W(4)) u_dut (
    .i_clk_axi(clk), .i_rst_n_axi(rst_n),
    .i_axi_awid(awid), .i_axi_awaddr(awaddr), .i_axi_awlen(8'd0), .i_axi_awsize(3'd2),
    .i_axi_awburst(2'd1), .i_axi_awcache(4'd0), .i_axi_awprot(3'd0), .i_axi_awvalid(awvalid),
    .o_axi_awready(awready), .i_axi_wdata(wdata), .i_axi_wstrb(4'hF), .i_axi_wlast(1'b1),
    .i_axi_wvalid(wvalid), .o_axi_wready(wready), .o_axi_bid(bid), .o_axi_bresp(bresp),
    .o_axi_bvalid(bvalid), .i_axi_bready(bready),
    .i_axi_arid(arid), .i_axi_araddr(araddr), .i_axi_arlen(8'd0), .i_axi_arsize(3'd2),
    .i_axi_arburst(2'd1), .i_axi_arcache(4'd0), .i_axi_arprot(3'd0), .i_axi_arvalid(arvalid),
    .o_axi_arready(arready), .o_axi_rid(rid), .o_axi_rdata(rdata), .o_axi_rresp(rresp),
    .o_axi_rlast(rlast), .o_axi_rvalid(rvalid), .i_axi_rready(rready),
    .o_apb_paddr(paddr), .o_apb_pwrite(pwrite), .o_apb_pwdata(pwdata), .o_apb_pstrb(pstrb),
    .o_apb_pprot(pprot), .o_apb_psel(psel), .o_apb_penable(penable),
    .i_apb_pready(penable), .i_apb_prdata(32'h0), .i_apb_pslverr(1'b0));

  int errors = 0;
  time t_aw, t_ar;

  task automatic do_write();
    @(negedge clk); awvalid = 1;
    do @(posedge clk); while (!awready);
    t_aw = $time;
    @(negedge clk); awvalid = 0; wvalid = 1;
    do @(posedge clk); while (!wready);
    @(negedge clk); wvalid = 0; bready = 1;
    do @(posedge clk); while (!bvalid);
    @(negedge clk); bready = 0;
  endtask

  task automatic do_read();
    @(negedge clk); arvalid = 1;
    do @(posedge clk); while (!arready);
    t_ar = $time;
    @(negedge clk); arvalid = 0; rready = 1;
    do @(posedge clk); while (!rvalid);
    @(negedge clk); rready = 0;
  endtask

  // Raise AR and AW in the same cycle, finish both, report which address handshake came first.
  task automatic tie(input string label, input string exp);
    string got;
    fork
      do_write();
      do_read();
    join
    got = (t_ar < t_aw) ? "AR" : "AW";
    $display("%-48s next tie grants %s (expected %s) %s", label, got, exp, (got == exp) ? "OK" : "MISMATCH");
    if (got != exp) errors++;
  endtask

  // Spec row 4: tie granted to AR; AW keeps waiting; when the read completes AR is raised
  // again, so AR and AW are both pending at the next arbitration.
  task automatic tie_ar_then_reraise(input string exp);
    string got;
    @(negedge clk); arvalid = 1; awvalid = 1;
    do @(posedge clk); while (!arready);
    if (awready) begin $display("ERROR: AW accepted at the first tie"); errors++; end
    @(negedge clk); arvalid = 0; rready = 1;
    do @(posedge clk); while (!rvalid);
    @(negedge clk); rready = 0; arvalid = 1;   // AW still pending: tie at the next IDLE
    forever begin
      @(posedge clk);
      if (arready) begin got = "AR"; break; end
      if (awready) begin got = "AW"; break; end
    end
    $display("%-48s next tie grants %s (expected %s) %s",
             "Tie granted to AR, read completes, then a tie", got, exp, (got == exp) ? "OK" : "MISMATCH");
    if (got != exp) errors++;
    // Drain whichever transaction was granted, then the other one.
    @(negedge clk);
    if (got == "AW") begin
      awvalid = 0; wvalid = 1; do @(posedge clk); while (!wready);
      @(negedge clk); wvalid = 0; bready = 1; do @(posedge clk); while (!bvalid);
      @(negedge clk); bready = 0;
      do @(posedge clk); while (!arready);
      @(negedge clk); arvalid = 0; rready = 1; do @(posedge clk); while (!rvalid);
      @(negedge clk); rready = 0;
    end else begin
      arvalid = 0; rready = 1; do @(posedge clk); while (!rvalid);
      @(negedge clk); rready = 0;
      do @(posedge clk); while (!awready);
      @(negedge clk); awvalid = 0; wvalid = 1; do @(posedge clk); while (!wready);
      @(negedge clk); wvalid = 0; bready = 1; do @(posedge clk); while (!bvalid);
      @(negedge clk); bready = 0;
    end
  endtask

  task automatic reset();
    @(negedge clk); rst_n = 0; repeat (3) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
  endtask

  initial begin
    reset(); tie("First tie after reset", "AR");
    reset(); do_write(); tie("AW alone, write completes, then a tie", "AR");
    reset(); do_read();  tie("AR alone, read completes, then a tie", "AW");
    reset(); tie("Tie (AR), both complete, then a tie", "AR");
    reset(); tie_ar_then_reraise("AW");
    if (errors == 0) $display("RESULT: PASS"); else $display("RESULT: FAIL (%0d)", errors);
    $finish;
  end
  initial begin #100000; $display("RESULT: FAIL (timeout)"); $finish; end
endmodule
