// ============================================================================
// sccb_config.v
//   전원 인가 후 ov7670_regs ROM의 (레지스터주소, 값) 목록을 SCCB로 순서대로 씀
//   한 번의 쓰기 = START + [0x42][X] + [주소][X] + [값][X] + STOP  (총 27bit)
//     X = 9번째 비트(don't care) : SIOD를 놓아줌(Z)
//   SIOC 100kHz, 한 비트를 4개 phase(쿼터 틱)로 나눠서 처리
//
//   FSM : PWRUP -> LOAD -> START -> BIT(x27) -> STOP -> GAP -> LOAD ... -> DONE
//                    \-> DELAY (ROM에 16'hFFF0 이면 10ms, 16'hFFF1 이면 3초 대기)
// ============================================================================
module sccb_config #(
    parameter integer CLK_HZ  = 50_000_000,
    parameter integer SCCB_HZ = 100_000
)(
    input  wire clk,
    input  wire rst_n,
    output reg  sioc,
    inout  wire siod,
    output reg  done
);
    localparam integer QDIV   = CLK_HZ / (SCCB_HZ * 4);   // 125
    localparam integer WAIT10 = CLK_HZ / 100;             // 10ms
    localparam integer WAIT3S = CLK_HZ * 3;               // 3초 (자동 조정 안정화)

    localparam [2:0] S_PWRUP = 3'd0,
                     S_LOAD  = 3'd1,
                     S_START = 3'd2,
                     S_BIT   = 3'd3,
                     S_STOP  = 3'd4,
                     S_GAP   = 3'd5,
                     S_DELAY = 3'd6,
                     S_DONE  = 3'd7;

    reg [2:0]  state;
    reg [7:0]  idx;        // ROM 인덱스
    reg [27:0] wcnt;       // 대기 카운터
    reg [27:0] dly;        // 이번 DELAY 길이
    reg [7:0]  qcnt;       // 쿼터 틱 분주
    reg [1:0]  phase;
    reg [4:0]  bitcnt;
    reg [26:0] sh_data;    // 보낼 27bit
    reg [26:0] sh_oe;      // 1=구동, 0=놓기(Z)
    reg        sd_out, sd_oe;

    assign siod = sd_oe ? sd_out : 1'bz;

    wire [15:0] rom;
    ov7670_regs u_rom (.addr(idx), .data(rom));

    wire qtick = (qcnt == QDIV - 1);
    always @(posedge clk or negedge rst_n)
        if (!rst_n) qcnt <= 8'd0;
        else        qcnt <= qtick ? 8'd0 : qcnt + 8'd1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state   <= S_PWRUP;
            idx     <= 8'd0;
            wcnt    <= 28'd0;
            dly     <= 28'd0;
            phase   <= 2'd0;
            bitcnt  <= 5'd0;
            sh_data <= 27'd0;
            sh_oe   <= 27'd0;
            sioc    <= 1'b1;
            sd_out  <= 1'b1;
            sd_oe   <= 1'b1;
            done    <= 1'b0;
        end else begin
            case (state)
            // 카메라 전원/XCLK 안정화 대기
            S_PWRUP:
                if (wcnt == WAIT10 - 1) begin wcnt <= 28'd0; state <= S_LOAD; end
                else wcnt <= wcnt + 28'd1;

            // ROM 한 줄 읽기
            S_LOAD: begin
                if (rom == 16'hFFFF) begin
                    state <= S_DONE;
                end else if (rom == 16'hFFF0) begin
                    wcnt  <= 28'd0;
                    dly   <= WAIT10 - 1;
                    state <= S_DELAY;
                end else if (rom == 16'hFFF1) begin
                    wcnt  <= 28'd0;
                    dly   <= WAIT3S - 1;
                    state <= S_DELAY;
                end else begin
                    sh_data <= {8'h42, 1'b1, rom[15:8], 1'b1, rom[7:0], 1'b1};
                    sh_oe   <= {8'hFF, 1'b0, 8'hFF,     1'b0, 8'hFF,    1'b0};
                    phase   <= 2'd0;
                    bitcnt  <= 5'd0;
                    state   <= S_START;
                end
            end

            // START : SIOC=1 인 동안 SIOD 1->0
            S_START: if (qtick) begin
                case (phase)
                    2'd0: begin sioc <= 1'b1; sd_oe <= 1'b1; sd_out <= 1'b1; end
                    2'd1: sd_out <= 1'b0;
                    2'd2: sioc   <= 1'b0;
                    2'd3: state  <= S_BIT;
                endcase
                phase <= phase + 2'd1;
            end

            // 비트 전송 : SIOC=0 일 때 데이터 바꾸고, SIOC=1 동안 유지
            S_BIT: if (qtick) begin
                case (phase)
                    2'd0: begin sd_out <= sh_data[26]; sd_oe <= sh_oe[26]; end
                    2'd1: sioc <= 1'b1;
                    2'd2: sioc <= 1'b1;
                    2'd3: begin
                        sioc    <= 1'b0;
                        sh_data <= sh_data << 1;
                        sh_oe   <= sh_oe   << 1;
                        bitcnt  <= bitcnt + 5'd1;
                        if (bitcnt == 5'd26) state <= S_STOP;
                    end
                endcase
                phase <= phase + 2'd1;
            end

            // STOP : SIOC=1 인 동안 SIOD 0->1
            S_STOP: if (qtick) begin
                case (phase)
                    2'd0: begin sd_oe <= 1'b1; sd_out <= 1'b0; end
                    2'd1: sioc   <= 1'b1;
                    2'd2: sd_out <= 1'b1;
                    2'd3: begin wcnt <= 28'd0; state <= S_GAP; end
                endcase
                phase <= phase + 2'd1;
            end

            // 다음 쓰기 전 잠깐 쉼 (~20us)
            S_GAP:
                if (wcnt == 28'd1000) begin idx <= idx + 8'd1; state <= S_LOAD; end
                else wcnt <= wcnt + 28'd1;

            // 대기 (COM7 리셋 직후 10ms / 자동 조정 안정화 3초)
            S_DELAY:
                if (wcnt == dly) begin idx <= idx + 8'd1; state <= S_LOAD; end
                else wcnt <= wcnt + 28'd1;

            S_DONE: done <= 1'b1;
            endcase
        end
    end
endmodule
