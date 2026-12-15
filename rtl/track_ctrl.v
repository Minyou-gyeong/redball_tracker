// ============================================================================
// track_ctrl.v   (50MHz 도메인)
//   1) CDC : res_toggle 을 3단 FF로 동기화, 바뀐 순간 cx/cy/found 래치
//            (cx/cy 는 한 프레임 동안 안 바뀌므로 이 시점엔 안정됨)
//   2) 제어 : 오차 = 무게중심 - 화면중심
//            |오차| <= DZ        : 그대로
//            DZ < |오차| <= BIG  : STEP_S 만큼 이동
//            |오차| > BIG        : STEP_B 만큼 이동
//            각도는 A_MIN ~ A_MAX 로 제한
//   방향이 반대로 움직이면 PAN_INV / TILT_INV 를 1로
// ============================================================================
module track_ctrl #(
    parameter integer CX0    = 320,
    parameter integer CY0    = 240,
    parameter integer DZ     = 20,
    parameter integer BIG    = 120,
    parameter [7:0]   STEP_S = 8'd1,
    parameter [7:0]   STEP_B = 8'd3,
    parameter [7:0]   A_MIN  = 8'd20,
    parameter [7:0]   A_MAX  = 8'd160,
    parameter [7:0]   A_INIT = 8'd90,
    parameter         PAN_INV  = 1'b0,
    parameter         TILT_INV = 1'b0
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       enable,
    input  wire [9:0] cx_in,
    input  wire [8:0] cy_in,
    input  wire       found_in,
    input  wire       res_toggle,
    output reg  [9:0] cx,
    output reg  [8:0] cy,
    output reg        found,
    output reg  [7:0] angle_pan,
    output reg  [7:0] angle_tilt
);
    // ---------------- CDC ----------------
    reg  [2:0] tg;
    wire       new_res = tg[2] ^ tg[1];
    reg        upd;

    // ---------------- 오차 / 스텝 ----------------
    wire signed [11:0] ex = $signed({2'b00, cx}) - CX0;
    wire signed [11:0] ey = $signed({3'b000, cy}) - CY0;
    wire [11:0] ax = ex[11] ? -ex : ex;
    wire [11:0] ay = ey[11] ? -ey : ey;

    wire [7:0] stx = (ax <= DZ) ? 8'd0 : (ax <= BIG) ? STEP_S : STEP_B;
    wire [7:0] sty = (ay <= DZ) ? 8'd0 : (ay <= BIG) ? STEP_S : STEP_B;

    wire dec_x = ex[11] ^ PAN_INV;   // 1이면 각도 감소
    wire dec_y = ey[11] ^ TILT_INV;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tg         <= 3'd0;
            upd        <= 1'b0;
            cx         <= CX0;
            cy         <= CY0;
            found      <= 1'b0;
            angle_pan  <= A_INIT;
            angle_tilt <= A_INIT;
        end else begin
            tg  <= {tg[1:0], res_toggle};
            upd <= 1'b0;

            if (new_res) begin
                cx    <= cx_in;
                cy    <= cy_in;
                found <= found_in;
                upd   <= 1'b1;
            end

            // 새 결과가 들어온 다음 클럭에 한 번만 갱신
            if (upd && enable && found) begin
                if (dec_x) angle_pan  <= (angle_pan  >= A_MIN + stx) ? angle_pan  - stx : A_MIN;
                else       angle_pan  <= (angle_pan  + stx <= A_MAX) ? angle_pan  + stx : A_MAX;

                if (dec_y) angle_tilt <= (angle_tilt >= A_MIN + sty) ? angle_tilt - sty : A_MIN;
                else       angle_tilt <= (angle_tilt + sty <= A_MAX) ? angle_tilt + sty : A_MAX;
            end
        end
    end
endmodule
