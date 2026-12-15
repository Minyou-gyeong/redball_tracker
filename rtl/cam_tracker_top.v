// ============================================================================
// cam_tracker_top.v
//   OV7670(VGA 640x480, RGB565) -> 빨간 객체 무게중심 -> 팬틸트 서보 2개 추적
//   + VGA 모니터 디버그 화면 (카메라 영상 / 빨강 마스크 + 십자선)
//   Target : DE1-SoC (CLOCK_50)
// ----------------------------------------------------------------------------
// 클럭 도메인
//   CLOCK_50 : sccb_config, track_ctrl, servo_pwm, vga_debug(읽기)
//   cam_pclk : cam_capture, red_centroid, vga_debug(쓰기)
//   두 도메인 사이 : res_toggle 2단 동기화(track_ctrl) + 듀얼클럭 RAM(vga_debug)
// ============================================================================
module cam_tracker_top (
    input  wire        CLOCK_50,
    input  wire        rst_n,        // KEY[0] (누르면 리셋, active-low)
    input  wire        track_en,     // SW[0] : 1이면 서보 추적 동작
    input  wire        disp_mode,    // SW[1] : 0=카메라 영상, 1=빨강 마스크

    // ---- OV7670 ----
    input  wire        cam_pclk,
    input  wire        cam_vsync,
    input  wire        cam_href,
    input  wire [7:0]  cam_d,
    output wire        cam_xclk,
    output wire        cam_sioc,
    inout  wire        cam_siod,
    output wire        cam_reset,    // active-low 리셋 -> 1 고정
    output wire        cam_pwdn,     // power down     -> 0 고정

    // ---- 서보 ----
    output wire        pwm_pan,      // 서보1 : 좌우
    output wire        pwm_tilt,     // 서보2 : 상하

    // ---- VGA (DE1-SoC ADV7123) ----
    output wire [7:0]  VGA_R,
    output wire [7:0]  VGA_G,
    output wire [7:0]  VGA_B,
    output wire        VGA_CLK,
    output wire        VGA_HS,
    output wire        VGA_VS,
    output wire        VGA_BLANK_N,
    output wire        VGA_SYNC_N,

    // ---- 상태 LED ----
    output wire [2:0]  led           // {found, track_en, cfg_done}
);

    // ------------------------------------------------------------------
    // 50MHz -> 25MHz (XCLK, VGA 픽셀클럭 겸용)
    // ------------------------------------------------------------------
    reg clk25;
    always @(posedge CLOCK_50 or negedge rst_n)
        if (!rst_n) clk25 <= 1'b0;
        else        clk25 <= ~clk25;

    assign cam_xclk  = clk25;
    assign cam_reset = 1'b1;
    assign cam_pwdn  = 1'b0;

    // ------------------------------------------------------------------
    // 1) 카메라 레지스터 설정 (SCCB)
    // ------------------------------------------------------------------
    wire cfg_done;
    sccb_config u_cfg (
        .clk   (CLOCK_50),
        .rst_n (rst_n),
        .sioc  (cam_sioc),
        .siod  (cam_siod),
        .done  (cfg_done)
    );

    // ------------------------------------------------------------------
    // 2) 캡처 : 바이트 2개 -> 픽셀, x/y 카운트, 빨강 판정
    // ------------------------------------------------------------------
    wire [9:0]  px;
    wire [8:0]  py;
    wire [15:0] pixel;
    wire        pix_valid, is_red, frame_end;

    cam_capture u_cap (
        .pclk      (cam_pclk),
        .rst_n     (rst_n),
        .vsync     (cam_vsync),
        .href      (cam_href),
        .d         (cam_d),
        .x         (px),
        .y         (py),
        .pixel     (pixel),
        .pix_valid (pix_valid),
        .is_red    (is_red),
        .frame_end (frame_end)
    );

    // ------------------------------------------------------------------
    // 3) 무게중심 (PCLK 도메인)
    // ------------------------------------------------------------------
    wire [9:0] cx_p;
    wire [8:0] cy_p;
    wire       found_p, res_toggle;

    red_centroid u_cen (
        .clk        (cam_pclk),
        .rst_n      (rst_n),
        .pix_valid  (pix_valid),
        .is_red     (is_red),
        .x          (px),
        .y          (py),
        .frame_end  (frame_end),
        .cx         (cx_p),
        .cy         (cy_p),
        .found      (found_p),
        .res_toggle (res_toggle)
    );

    // ------------------------------------------------------------------
    // 4) 추적 제어 (50MHz 도메인, 입력부에서 CDC)
    // ------------------------------------------------------------------
    wire [9:0] cx_s;
    wire [8:0] cy_s;
    wire       found_s;
    wire [7:0] ang_pan, ang_tilt;

    track_ctrl u_trk (
        .clk        (CLOCK_50),
        .rst_n      (rst_n),
        .enable     (track_en & cfg_done),
        .cx_in      (cx_p),
        .cy_in      (cy_p),
        .found_in   (found_p),
        .res_toggle (res_toggle),
        .cx         (cx_s),
        .cy         (cy_s),
        .found      (found_s),
        .angle_pan  (ang_pan),
        .angle_tilt (ang_tilt)
    );

    // ------------------------------------------------------------------
    // 5) 서보 PWM x2
    // ------------------------------------------------------------------
    servo_pwm u_pan  (.clk(CLOCK_50), .rst_n(rst_n), .angle(ang_pan),  .pwm(pwm_pan));
    servo_pwm u_tilt (.clk(CLOCK_50), .rst_n(rst_n), .angle(ang_tilt), .pwm(pwm_tilt));

    // ------------------------------------------------------------------
    // 6) VGA 디버그 화면
    //    저장 : 320x240, 픽셀당 17bit {is_red, RGB565 원본}
    // ------------------------------------------------------------------
    vga_debug u_vga (
        .clk         (CLOCK_50),
        .rst_n       (rst_n),
        .clk25       (clk25),
        .pclk        (cam_pclk),
        .wr_en       (pix_valid),
        .wr_frame    (frame_end),
        .wr_x        (px),
        .wr_y        (py),
        .wr_data     ({is_red, pixel}),
        .disp_mode   (disp_mode),
        .cx          (cx_s),
        .cy          (cy_s),
        .found       (found_s),
        .VGA_R       (VGA_R),
        .VGA_G       (VGA_G),
        .VGA_B       (VGA_B),
        .VGA_CLK     (VGA_CLK),
        .VGA_HS      (VGA_HS),
        .VGA_VS      (VGA_VS),
        .VGA_BLANK_N (VGA_BLANK_N),
        .VGA_SYNC_N  (VGA_SYNC_N)
    );

    assign led = {found_s, track_en, cfg_done};

endmodule
