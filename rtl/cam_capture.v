// ============================================================================
// cam_capture.v   (PCLK 도메인)
//   - VSYNC 상승엣지 : 프레임 경계 -> frame_end 1클럭 펄스, x=y=0
//   - HREF=1 동안    : 바이트 2개 -> RGB565 픽셀 1개, x+1
//   - HREF 하강엣지   : y+1, x=0
//   - 픽셀 완성 시 빨강 판정(is_red)까지 같이 출력
// ============================================================================
module cam_capture #(
    parameter integer H_ACT = 640,
    parameter integer V_ACT = 480,
    // 빨강 판정 임계값 (실제 화면 보고 조정)
    parameter [4:0] R_MIN = 5'd18,  // R(0~31)   이 이상
    parameter [4:0] G_MAX = 5'd12,  // G/2(0~31) 이 이하
    parameter [4:0] B_MAX = 5'd12   // B(0~31)   이 이하
)(
    input  wire        pclk,
    input  wire        rst_n,
    input  wire        vsync,
    input  wire        href,
    input  wire [7:0]  d,
    output reg  [9:0]  x,
    output reg  [8:0]  y,
    output reg  [15:0] pixel,
    output reg         pix_valid,
    output reg         is_red,
    output reg         frame_end
);
    // 입력 레지스터 (핀 -> 플립플롭)
    reg       vsync_r, vsync_d, href_r, href_d;
    reg [7:0] d_r;

    reg       byte_sel;   // 0: 첫 바이트 차례, 1: 둘째 바이트 차례
    reg [7:0] hi;         // 첫 바이트 보관
    reg [9:0] x_cnt;
    reg [8:0] y_cnt;

    wire [15:0] pix_w = {hi, d_r};
    wire [4:0]  R = pix_w[15:11];
    wire [5:0]  G = pix_w[10:5];
    wire [4:0]  B = pix_w[4:0];
    wire        red_w = (R >= R_MIN) && (G[5:1] <= G_MAX) && (B <= B_MAX);

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            vsync_r <= 1'b0; vsync_d <= 1'b0;
            href_r  <= 1'b0; href_d  <= 1'b0;
            d_r     <= 8'd0;
            byte_sel<= 1'b0;
            hi      <= 8'd0;
            x_cnt   <= 10'd0;
            y_cnt   <= 9'd0;
            x       <= 10'd0;
            y       <= 9'd0;
            pixel   <= 16'd0;
            pix_valid <= 1'b0;
            is_red  <= 1'b0;
            frame_end <= 1'b0;
        end else begin
            vsync_r <= vsync;   vsync_d <= vsync_r;
            href_r  <= href;    href_d  <= href_r;
            d_r     <= d;

            pix_valid <= 1'b0;
            frame_end <= 1'b0;

            if (vsync_r && !vsync_d) begin
                // 새 프레임 시작 = 이전 프레임 끝
                frame_end <= 1'b1;
                x_cnt     <= 10'd0;
                y_cnt     <= 9'd0;
                byte_sel  <= 1'b0;
            end else if (href_r) begin
                if (!byte_sel) begin
                    hi       <= d_r;
                    byte_sel <= 1'b1;
                end else begin
                    byte_sel  <= 1'b0;
                    pixel     <= pix_w;
                    is_red    <= red_w;
                    x         <= x_cnt;
                    y         <= y_cnt;
                    pix_valid <= (x_cnt < H_ACT) && (y_cnt < V_ACT);
                    if (x_cnt != 10'h3FF) x_cnt <= x_cnt + 10'd1;
                end
            end else if (href_d) begin
                // HREF 하강엣지 : 한 줄 끝
                x_cnt    <= 10'd0;
                byte_sel <= 1'b0;
                if (y_cnt != 9'h1FF) y_cnt <= y_cnt + 9'd1;
            end
        end
    end
endmodule
