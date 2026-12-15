// ============================================================================
// servo_pwm.v
//   주기 20ms(50Hz), 펄스폭 = MIN_PULSE + angle * PER_DEG
//   기본값 : 0도 = 0.5ms, 180도 = 약 2.5ms  (SG90)
//   펄스폭은 주기 시작 때만 갱신 -> 중간에 각도가 바뀌어도 글리치 없음
//   ※ 이미 만든 서보 모듈이 있으면 (angle 입력 -> pwm 출력) 형태로 바꿔 끼워도 됨
// ============================================================================
module servo_pwm #(
    parameter integer PERIOD    = 1_000_000,  // 20ms @ 50MHz
    parameter integer MIN_PULSE = 25_000,     // 0.5ms
    parameter integer PER_DEG   = 556         // (2.5ms-0.5ms)/180도
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] angle,     // 0 ~ 180
    output reg        pwm
);
    reg [19:0] cnt;
    reg [19:0] width;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt   <= 20'd0;
            width <= MIN_PULSE + 90 * PER_DEG;
            pwm   <= 1'b0;
        end else begin
            if (cnt == PERIOD - 1) begin
                cnt   <= 20'd0;
                width <= MIN_PULSE + angle * PER_DEG;
            end else begin
                cnt <= cnt + 20'd1;
            end
            pwm <= (cnt < width);
        end
    end
endmodule
