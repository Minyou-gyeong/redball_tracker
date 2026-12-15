// ============================================================================
// red_centroid.v   (PCLK 도메인)
//   누적 : 빨강 픽셀마다 sum_x += x, sum_y += y, count += 1   (FSM과 무관하게 항상)
//   FSM  : IDLE --frame_end--> DIV(28클럭, 순차 나눗셈) --> DONE --> IDLE
//          count < MIN_COUNT 이면 나눗셈 생략, found=0 으로 결과만 갱신
//   결과 갱신마다 res_toggle 반전 -> 50MHz 도메인에서 동기화해서 읽음
//
//   비트폭 : count <= 307,200 (19bit), sum_x <= 639*307,200 (28bit)
// ============================================================================
module red_centroid #(
    parameter [18:0] MIN_COUNT = 19'd200   // 이보다 적으면 "대상 없음"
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
    output reg        res_toggle
);
    // ---------------- 누적기 ----------------
    reg [27:0] acc_x, acc_y;
    reg [18:0] acc_n;

    // ---------------- 나눗셈 ----------------
    localparam [1:0] S_IDLE = 2'd0,
                     S_DIV  = 2'd1,
                     S_DONE = 2'd2;
    reg [1:0]  state;

    reg [27:0] dvd_x, dvd_y;     // 피제수 (왼쪽으로 밀어내며 한 비트씩 사용)
    reg [27:0] q_x,   q_y;       // 몫
    reg [18:0] rem_x, rem_y;     // 나머지
    reg [18:0] dvs;              // 제수 = count
    reg [4:0]  it;

    // restoring division 한 단계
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
        end else begin
            // ---- 누적 (frame_end 에서 초기화) ----
            if (frame_end) begin
                acc_x <= 28'd0;
                acc_y <= 28'd0;
                acc_n <= 19'd0;
            end else if (pix_valid && is_red) begin
                acc_x <= acc_x + {18'd0, x};
                acc_y <= acc_y + {19'd0, y};
                acc_n <= acc_n + 19'd1;
            end

            // ---- FSM ----
            case (state)
            S_IDLE:
                if (frame_end) begin
                    if (acc_n >= MIN_COUNT) begin
                        dvd_x <= acc_x;  dvd_y <= acc_y;   // 초기화 전 값이 래치됨
                        dvs   <= acc_n;
                        rem_x <= 19'd0;  rem_y <= 19'd0;
                        q_x   <= 28'd0;  q_y   <= 28'd0;
                        it    <= 5'd0;
                        state <= S_DIV;
                    end else begin
                        found      <= 1'b0;
                        res_toggle <= ~res_toggle;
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
                state      <= S_IDLE;
            end

            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
