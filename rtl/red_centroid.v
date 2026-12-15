// ============================================================================
// red_centroid.v   (v2 : 추적 창(ROI) 추가)   (PCLK 도메인)
//   누적 : 빨강 픽셀 중 "추적 창 안"에 있는 것만 sum_x, sum_y, count 에 더함
//   추적 창 : 직전 프레임 무게중심 ±WIN 픽셀 사각형
//            - 아직 못 찾았거나(LOST) 놓친 상태면 창 = 화면 전체
//            - 찾으면 다음 프레임부터 그 주변만 봄 -> 멀리 있는 다른 빨간 물체 무시
//            - 창 안에서 LOST_N 프레임 연속 못 찾으면 다시 화면 전체 검색
//   FSM  : IDLE --frame_end--> DIV(28클럭) --> DONE --> IDLE
//
//   비트폭 : count <= 307,200 (19bit), sum_x <= 639*307,200 (28bit)
// ============================================================================
module red_centroid #(
    parameter [18:0] MIN_COUNT = 19'd200,  // 이보다 적으면 "대상 없음"
    parameter [9:0]  WIN       = 10'd100,  // 추적 창 반폭 (픽셀)
    parameter [3:0]  LOST_N    = 4'd3      // 연속 몇 프레임 놓치면 전체 검색으로
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       pix_valid,
    input  wire       is_red,
    input  wire [9:0] x,
    input  wire [8:0] y,
    input  wire       frame_end,
    output reg  [9:0] cx,
    output reg  [8:0] cy,
    output reg        found,
    output reg        res_toggle,
    output reg        locked        // 1 = 추적 창 사용 중
);
    // ---------------- 추적 창 ----------------
    reg  [9:0] win_cx;
    reg  [8:0] win_cy;
    reg  [3:0] miss;

    wire [10:0] xw  = {1'b0, x};
    wire [10:0] yw  = {2'b00, y};
    wire [10:0] wcx = {1'b0, win_cx};
    wire [10:0] wcy = {2'b00, win_cy};
    wire [10:0] W   = {1'b0, WIN};
    wire in_win = !locked ||
                  ((xw + W >= wcx) && (xw <= wcx + W) &&
                   (yw + W >= wcy) && (yw <= wcy + W));

    // ---------------- 누적기 ----------------
    reg [27:0] acc_x, acc_y;
    reg [18:0] acc_n;

    // ---------------- 나눗셈 ----------------
    localparam [1:0] S_IDLE = 2'd0,
                     S_DIV  = 2'd1,
                     S_DONE = 2'd2;
    reg [1:0]  state;

    reg [27:0] dvd_x, dvd_y;
    reg [27:0] q_x,   q_y;
    reg [18:0] rem_x, rem_y;
    reg [18:0] dvs;
    reg [4:0]  it;

    wire [19:0] tx = {rem_x, dvd_x[27]};
    wire [19:0] ty = {rem_y, dvd_y[27]};
    wire        gx = (tx >= {1'b0, dvs});
    wire        gy = (ty >= {1'b0, dvs});
    wire [19:0] sx = tx - {1'b0, dvs};
    wire [19:0] sy = ty - {1'b0, dvs};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_x <= 28'd0; acc_y <= 28'd0; acc_n <= 19'd0;
            state <= S_IDLE;
            dvd_x <= 28'd0; dvd_y <= 28'd0;
            q_x   <= 28'd0; q_y   <= 28'd0;
            rem_x <= 19'd0; rem_y <= 19'd0;
            dvs   <= 19'd1; it    <= 5'd0;
            cx    <= 10'd320; cy  <= 9'd240;
            found <= 1'b0;  res_toggle <= 1'b0;
            locked <= 1'b0; win_cx <= 10'd320; win_cy <= 9'd240; miss <= 4'd0;
        end else begin
            // ---- 누적 (창 안의 빨강만) ----
            if (frame_end) begin
                acc_x <= 28'd0;
                acc_y <= 28'd0;
                acc_n <= 19'd0;
            end else if (pix_valid && is_red && in_win) begin
                acc_x <= acc_x + {18'd0, x};
                acc_y <= acc_y + {19'd0, y};
                acc_n <= acc_n + 19'd1;
            end

            // ---- FSM ----
            case (state)
            S_IDLE:
                if (frame_end) begin
                    if (acc_n >= MIN_COUNT) begin
                        dvd_x <= acc_x;  dvd_y <= acc_y;
                        dvs   <= acc_n;
                        rem_x <= 19'd0;  rem_y <= 19'd0;
                        q_x   <= 28'd0;  q_y   <= 28'd0;
                        it    <= 5'd0;
                        state <= S_DIV;
                    end else begin
                        found      <= 1'b0;
                        res_toggle <= ~res_toggle;
                        // 놓침 처리
                        if (locked) begin
                            if (miss + 4'd1 >= LOST_N) begin
                                locked <= 1'b0;
                                miss   <= 4'd0;
                            end else begin
                                miss <= miss + 4'd1;
                            end
                        end
                    end
                end

            S_DIV: begin
                rem_x <= gx ? sx[18:0] : tx[18:0];
                rem_y <= gy ? sy[18:0] : ty[18:0];
                q_x   <= {q_x[26:0], gx};
                q_y   <= {q_y[26:0], gy};
                dvd_x <= dvd_x << 1;
                dvd_y <= dvd_y << 1;
                it    <= it + 5'd1;
                if (it == 5'd27) state <= S_DONE;
            end

            S_DONE: begin
                cx         <= q_x[9:0];
                cy         <= q_y[8:0];
                found      <= 1'b1;
                res_toggle <= ~res_toggle;
                // 다음 프레임은 이 주변만 봄
                win_cx     <= q_x[9:0];
                win_cy     <= q_y[8:0];
                locked     <= 1'b1;
                miss       <= 4'd0;
                state      <= S_IDLE;
            end

            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
