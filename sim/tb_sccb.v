`timescale 1ns/1ps
module tb_sccb;
  reg clk=0, rst_n=0; always #10 clk=~clk;
  wire sioc, siod, done;
  pullup(siod);
  sccb_config dut(.clk(clk),.rst_n(rst_n),.sioc(sioc),.siod(siod),.done(done));
  reg [27:0] sh; integer n=0, writes=0; reg inframe=0;
  // START: siod falls while sioc high ; STOP: siod rises while sioc high
  always @(negedge siod) if (sioc===1) begin inframe=1; n=0; sh=0; end
  always @(posedge siod) if (sioc===1 && inframe) begin
      inframe=0; writes=writes+1;
      if (writes<=4 || writes>=53) $display("write %0d: bits=%0d  id=%h reg=%h val=%h  dc=%b%b%b", writes, n, sh[27:20], sh[18:11], sh[9:2], sh[19], sh[10], sh[1]);
  end
  always @(posedge sioc) if (inframe) begin sh={sh[26:0], siod}; n=n+1; end
  initial begin #100 rst_n=1; wait(done); $display("done at %0t ms, total writes=%0d", $time/1000000, writes); $finish; end
endmodule
