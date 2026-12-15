// ============================================================================
// track_ctrl.v   (50MHz 도메인)   v1.5
//   1) CDC : res_toggle 을 3단 FF로 동기화, 바뀐 순간 cx/cy/found 래치
//            (cx/cy 는 한 프레임 동안 안 바뀌므로 이 시점엔 안정됨)
//   2) 제어 : 오차 = 무게중심 - 화면중심   (화면중심 = 카메라가 지금 보는 곳)
//            |오차| <= DZ        : 그대로
//            DZ < |오차| <= BIG  : STEP_S 만큼 이동
//            |오차| > BIG        : STEP_B 만큼 이동
//      팬/틸트 스텝과 각도 범위를 따로 설정 (틸트는 작게, 좁게)
//   3) 놓쳤을 때 : LOST_FR 프레임 연속 못 찾으면 프레임당 1도씩 INIT(정면)으로 복귀
//                 -> 벽을 보고 멈춰 있지 않고 노트북 쪽으로 돌아와 다시 찾음
//   방향이 반대로 움직이면 PAN_INV / TILT_INV 를 1로
//   (v1 과 포트 동일 -> top 수정 없음)
// ============================================================================
module track_ctrl #(
    parameter integer       CX0      = 320,
    parameter integer       CY0      = 240,
    parameter integer       DZ       = 20,
    parameter integer       BIG      = 120,
    // ---- 팬 (좌우) ----
    parameter         [7:0] P_STEP_S = 8'd1,
    parameter         [7:0] P_STEP_B = 8'd2,    // v1: 3 -> 2 (오버슈트 줄이기)
    parameter         [7:0] P_MIN    = 8'd20,
    parameter         [7:0] P_MAX    = 8'd160,
    // ---- 틸트 (상하) ----
    parameter         [7:0] T_STEP_S = 8'd1,
    parameter         [7:0] T_STEP_B = 8'd1,    // 틸트는 큰 오차여도 1도
    parameter         [7:0] T_MIN    = 8'd70,   // 보수적 범위 (아래쪽 확인 후 조정)
    parameter         [7:0] T_MAX    = 8'd120,
    // ---- 공통 ----
    parameter         [7:0] A_INIT   = 8'd90,   // 시작 각도 = 복귀 각도
    parameter         [7:0] LOST_FR  = 8'd15,   // 몇 프레임 못 찾으면 복귀 시작 (15.6fps 기준 약 1초)
    parameter               PAN_INV  = 1'b1,
    parameter               TILT_INV = 1'b0
) (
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
    reg         [ 2:0] tg;
    wire               new_res = tg[2] ^ tg[1];
    reg                upd;

    // ---------------- 오차 / 스텝 ----------------
    wire signed [11:0] ex = $signed({2'b00, cx}) - CX0;
    wire signed [11:0] ey = $signed({3'b000, cy}) - CY0;
    wire        [11:0] ax = ex[11] ? -ex : ex;
    wire        [11:0] ay = ey[11] ? -ey : ey;

    wire        [ 7:0] stx = (ax <= DZ) ? 8'd0 : (ax <= BIG) ? P_STEP_S : P_STEP_B;
    wire        [ 7:0] sty = (ay <= DZ) ? 8'd0 : (ay <= BIG) ? T_STEP_S : T_STEP_B;

    wire               dec_x = ex[11] ^ PAN_INV;  // 1이면 각도 감소
    wire               dec_y = ey[11] ^ TILT_INV;

    // ---------------- 놓침 카운터 ----------------
    reg         [ 7:0] lost_cnt;
    wire               homing = (lost_cnt >= LOST_FR);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tg         <= 3'd0;
            upd        <= 1'b0;
            cx         <= CX0;
            cy         <= CY0;
            found      <= 1'b0;
            angle_pan  <= A_INIT;
            angle_tilt <= A_INIT;
            lost_cnt   <= 8'd0;
        end else begin
            tg  <= {tg[1:0], res_toggle};
            upd <= 1'b0;

            if (new_res) begin
                cx    <= cx_in;
                cy    <= cy_in;
                found <= found_in;
                upd   <= 1'b1;
            end

            // 새 결과가 들어온 다음 클럭에 한 번만 갱신 (프레임당 1번)
            if (upd && enable) begin
                if (found) begin
                    lost_cnt <= 8'd0;

                    if (dec_x) angle_pan <= (angle_pan >= P_MIN + stx) ? angle_pan - stx : P_MIN;
                    else angle_pan <= (angle_pan + stx <= P_MAX) ? angle_pan + stx : P_MAX;

                    if (dec_y) angle_tilt <= (angle_tilt >= T_MIN + sty) ? angle_tilt - sty : T_MIN;
                    else angle_tilt <= (angle_tilt + sty <= T_MAX) ? angle_tilt + sty : T_MAX;
                end else begin
                    if (!homing) lost_cnt <= lost_cnt + 8'd1;

                    // 오래 못 찾으면 정면(A_INIT)으로 1도씩 복귀
                    if (homing) begin
                        if (angle_pan > A_INIT) angle_pan <= angle_pan - 8'd1;
                        else if (angle_pan < A_INIT) angle_pan <= angle_pan + 8'd1;
                        if (angle_tilt > A_INIT) angle_tilt <= angle_tilt - 8'd1;
                        else if (angle_tilt < A_INIT) angle_tilt <= angle_tilt + 8'd1;
                    end
                end
            end
        end
    end
endmodule
