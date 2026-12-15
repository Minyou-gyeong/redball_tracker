`timescale 1ns/1ps
module tb_track;
  reg pclk=0, clk=0, rst_n=0, vsync=0, href=0; reg [7:0] d=0;
  always #20 pclk=~pclk; always #10 clk=~clk;
  wire [9:0] px; wire [8:0] py; wire [15:0] pixel; wire pv, ir, fe;
  cam_capture cap(.pclk(pclk),.rst_n(rst_n),.vsync(vsync),.href(href),.d(d),.x(px),.y(py),.pixel(pixel),.pix_valid(pv),.is_red(ir),.frame_end(fe));
  wire [9:0] cx; wire [8:0] cy; wire found, tg;
  red_centroid cen(.clk(pclk),.rst_n(rst_n),.pix_valid(pv),.is_red(ir),.x(px),.y(py),.frame_end(fe),.cx(cx),.cy(cy),.found(found),.res_toggle(tg));
  wire [9:0] cxs; wire [8:0] cys; wire fs; wire [7:0] ap, at;
  track_ctrl trk(.clk(clk),.rst_n(rst_n),.enable(1'b1),.cx_in(cx),.cy_in(cy),.found_in(found),.res_toggle(tg),.cx(cxs),.cy(cys),.found(fs),.angle_pan(ap),.angle_tilt(at));
  integer f,l,b, X0,Y0, npix;
  task frame(input integer x0, input integer y0, input integer w);
    begin
      @(negedge pclk) vsync=1; repeat(3*1568) @(negedge pclk); vsync=0;
      repeat(17*1568) @(negedge pclk);
      for (l=0;l<480;l=l+1) begin
        for (b=0;b<1280;b=b+1) begin
          @(negedge pclk); href=1;
          if ((b/2)>=x0 && (b/2)<x0+w && l>=y0 && l<y0+w) d = (b%2==0)? 8'hD1 : 8'h46; // R26 G10 B6
          else d = 8'hFF;
        end
        @(negedge pclk); href=0; d=8'h00; repeat(287) @(negedge pclk);
      end
      repeat(10*1568) @(negedge pclk);
    end
  endtask
  initial begin
    #100 rst_n=1;
    frame(400,100,60);       // red square x 400..459, y 100..159
    frame(100,300,40);       // x 100..139, y 300..339
    frame(0,0,0);            // no red -> pulse vsync to close frame 2
    @(negedge pclk) vsync=1; repeat(100) @(negedge pclk); vsync=0;
    repeat(500) @(posedge pclk);
    $finish;
  end
  always @(posedge pclk) if (cen.state==2) $display("[%0t] centroid cx=%0d cy=%0d (count=%0d)", $time, cen.q_x[9:0], cen.q_y[8:0], cen.dvs);
  always @(posedge pclk) if (fe && cen.state==0 && cen.acc_n < 200) $display("[%0t] frame_end: no target (count=%0d)", $time, cen.acc_n);
  always @(posedge clk) if (trk.upd) $display("[%0t] track: cx=%0d cy=%0d found=%0d  pan=%0d tilt=%0d (before update)", $time, cxs, cys, fs, ap, at);
endmodule
