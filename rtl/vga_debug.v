// ============================================================================
// vga_debug.v   (v5 : 더블 버퍼링 - 티어링 제거, VSYNC 기준 교체)
//   버퍼 2개 (각 320x240) :
//     카메라는 wbuf 에 쓰고, 프레임 경계(wr_frame = cam_capture 의 frame_end)에서 버퍼를 바꿈
//     모니터는 "다 써진 버퍼"(done_buf)만 읽음. 바꾸는 시점은 모니터 프레임 시작
//     -> 모니터 한 화면에 두 프레임이 섞이지 않음
//   저장 : 짝수 x, 짝수 y 픽셀 -> 320x240, 16bit {is_red, R5, G6, B 상위 4bit}
//   disp_mode 0  : 카메라 영상 (실제 색)
//   disp_mode 1  : 빨강 마스크
//   오버레이     : 화면 중심 파란 십자, 무게중심 초록 십자(found 일 때)
//
//   RAM : 16bit x 76,800 x 2 = 약 2.46Mbit
//   ※ v5 에서 포트 wr_frame 추가 -> top 에서 frame_end 연결 필요
//   ※ 무게중심 계산은 이 모듈과 무관하게 640x480 전체 픽셀로 함
// ============================================================================
module vga_debug (
    input  wire        clk,         // 50MHz
    input  wire        rst_n,
    input  wire        clk25,       // top 의 25MHz 토글 신호
    // 쓰기 포트 (카메라)
    input  wire        pclk,
    input  wire        wr_en,
    input  wire        wr_frame,    // 프레임 경계 1클럭 펄스 (VSYNC 상승엣지)
    input  wire [9:0]  wr_x,
    input  wire [8:0]  wr_y,
    input  wire [16:0] wr_data,     // {is_red, RGB565}
    // 표시 옵션
    input  wire        disp_mode,
    input  wire [9:0]  cx,
    input  wire [8:0]  cy,
    input  wire        found,
    // VGA
    output reg  [7:0]  VGA_R,
    output reg  [7:0]  VGA_G,
    output reg  [7:0]  VGA_B,
    output wire        VGA_CLK,
    output reg         VGA_HS,
    output reg         VGA_VS,
    output reg         VGA_BLANK_N,
    output wire        VGA_SYNC_N
);
    // ---------------- 640x480@60 타이밍 ----------------
    localparam H_VIS = 640, H_FP = 16, H_SYNC = 96, H_BP = 48, H_TOT = 800;
    localparam V_VIS = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33, V_TOT = 525;

    // ================= 쓰기 쪽 (PCLK) =================
    (* ramstyle = "M10K, no_rw_check" *) reg [15:0] mem0 [0:76799];
    (* ramstyle = "M10K, no_rw_check" *) reg [15:0] mem1 [0:76799];

    // 저장 데이터 : {is_red, R[4:0], G[5:0], B[4:1]}
    wire [15:0] wdat  = {wr_data[16], wr_data[15:5], wr_data[4:1]};

    // 주소 = (y/2)*320 + (x/2)
    wire [7:0]  wy2   = wr_y[8:1];
    wire [8:0]  wx2   = wr_x[9:1];
    wire [16:0] waddr = ({9'd0, wy2} << 8) + ({9'd0, wy2} << 6) + {8'd0, wx2};
    wire        we_ok = wr_en && !wr_x[0] && !wr_y[0];

    // 버퍼 관리 : 프레임 경계가 오면 지금까지 쓰던 버퍼가 완성된 것
    reg  wbuf;       // 카메라가 지금 쓰는 버퍼
    reg  done_buf;   // 가장 최근에 완성된 버퍼

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            wbuf     <= 1'b0;
            done_buf <= 1'b1;
        end else if (wr_frame) begin
            done_buf <= wbuf;
            wbuf     <= ~wbuf;
        end
    end

    always @(posedge pclk)
        if (we_ok && !wbuf) mem0[waddr] <= wdat;

    always @(posedge pclk)
        if (we_ok &&  wbuf) mem1[waddr] <= wdat;

    // ================= 읽기 쪽 (50MHz) =================
    reg  [9:0]  hcnt, vcnt;
    wire        vis   = (hcnt < H_VIS) && (vcnt < V_VIS);
    wire [8:0]  ry2   = vcnt[9:1];
    wire [8:0]  rx2   = hcnt[9:1];
    wire [16:0] raddr = vis ? (({8'd0, ry2} << 8) + ({8'd0, ry2} << 6) + {8'd0, rx2}) : 17'd0;

    // done_buf 를 50MHz 로 동기화 (1bit, FF 2단)
    reg [1:0] done_sync;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) done_sync <= 2'b11;
        else        done_sync <= {done_sync[0], done_buf};

    reg rbuf;        // 모니터가 이번 화면에 읽는 버퍼 (화면 시작에서만 바뀜)

    reg [15:0] q0, q1;
    always @(posedge clk) begin
        q0 <= mem0[raddr];
        q1 <= mem1[raddr];
    end
    wire [15:0] q  = rbuf ? q1 : q0;

    wire [4:0] qr = q[14:10];
    wire [5:0] qg = q[9:4];
    wire [4:0] qb = {q[3:0], 1'b0};

    // ---------------- 픽셀 클럭 ----------------
    wire pix_en = clk25;
    assign VGA_CLK    = clk25;
    assign VGA_SYNC_N = 1'b0;

    // ---------------- 오버레이 ----------------
    wire [9:0] cyw = {1'b0, cy};
    wire cross_target = found && (
           ((hcnt + 10'd1 >= cx)  && (hcnt <= cx + 10'd1)  && (vcnt + 10'd20 >= cyw) && (vcnt <= cyw + 10'd20)) ||
           ((vcnt + 10'd1 >= cyw) && (vcnt <= cyw + 10'd1) && (hcnt + 10'd20 >= cx)  && (hcnt <= cx + 10'd20)) );
    wire cross_center =
           ((hcnt == 10'd320) && (vcnt >= 10'd230) && (vcnt <= 10'd250)) ||
           ((vcnt == 10'd240) && (hcnt >= 10'd310) && (hcnt <= 10'd330));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            hcnt <= 10'd0; vcnt <= 10'd0;
            rbuf <= 1'b1;
            VGA_R <= 8'd0; VGA_G <= 8'd0; VGA_B <= 8'd0;
            VGA_HS <= 1'b1; VGA_VS <= 1'b1; VGA_BLANK_N <= 1'b0;
        end else if (pix_en) begin
            VGA_HS      <= ~((hcnt >= H_VIS + H_FP) && (hcnt < H_VIS + H_FP + H_SYNC));
            VGA_VS      <= ~((vcnt >= V_VIS + V_FP) && (vcnt < V_VIS + V_FP + V_SYNC));
            VGA_BLANK_N <= vis;

            if (!vis) begin
                VGA_R <= 8'd0; VGA_G <= 8'd0; VGA_B <= 8'd0;
            end else if (cross_target) begin
                VGA_R <= 8'd0;   VGA_G <= 8'd255; VGA_B <= 8'd0;
            end else if (cross_center) begin
                VGA_R <= 8'd0;   VGA_G <= 8'd128; VGA_B <= 8'd255;
            end else if (disp_mode) begin
                VGA_R <= q[15] ? 8'd255 : 8'd0;
                VGA_G <= 8'd0;
                VGA_B <= 8'd0;
            end else begin
                VGA_R <= {qr, qr[4:2]};
                VGA_G <= {qg, qg[5:4]};
                VGA_B <= {qb, qb[4:2]};
            end

            if (hcnt == H_TOT - 1) begin
                hcnt <= 10'd0;
                if (vcnt == V_TOT - 1) begin
                    vcnt <= 10'd0;
                    rbuf <= done_sync[1];   // 새 화면 시작 : 가장 최근 완성 버퍼로 교체
                end else begin
                    vcnt <= vcnt + 10'd1;
                end
            end else begin
                hcnt <= hcnt + 10'd1;
            end
        end
    end
endmodule
