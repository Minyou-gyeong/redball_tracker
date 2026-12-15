// ============================================================================
// ov7670_regs.v  :  {레지스터 주소, 값} ROM
//   VGA 640x480, RGB565 출력
//   공개적으로 널리 쓰이는 OV7670 VGA/RGB565 설정표를 바탕으로 함
//   16'hFFF0 = 10ms 대기,  16'hFFF1 = 3초 대기,  16'hFFFF = 목록 끝
// ============================================================================
module ov7670_regs (
    input  wire [ 7:0] addr,
    output reg  [15:0] data
);
    always @(*) begin
        case (addr)
            8'd0: data = 16'h12_80;  // COM7   소프트 리셋
            8'd1: data = 16'hFF_F0;  //        10ms 대기
            8'd2: data = 16'h12_04;  // COM7   VGA, RGB 출력
            8'd3: data = 16'h11_00;  // CLKRC  내부클럭 = XCLK/2 (PCLK 낮춤, 점퍼선에 안전)
            8'd4: data = 16'h0C_00;  // COM3   스케일링 끔
            8'd5: data = 16'h3E_00;  // COM14  PCLK 스케일링 끔
            8'd6: data = 16'h8C_00;  // RGB444 끔
            8'd7: data = 16'h04_00;  // COM1
            8'd8: data = 16'h40_D0;  // COM15  출력범위 00~FF, RGB565
            8'd9: data = 16'h3A_04;  // TSLB
            8'd10: data = 16'h14_38;  // COM9   AGC 상한
            8'd11: data = 16'h4F_B3;  // MTX1   색 변환 행렬
            8'd12: data = 16'h50_B3;  // MTX2
            8'd13: data = 16'h51_00;  // MTX3
            8'd14: data = 16'h52_3D;  // MTX4
            8'd15: data = 16'h53_A7;  // MTX5
            8'd16: data = 16'h54_E4;  // MTX6
            8'd17: data = 16'h58_9E;  // MTXS
            8'd18: data = 16'h3D_C0;  // COM13  감마, UV 자동조정
            8'd19: data = 16'h17_11;  // HSTART  (수평 창 : 140 ~ 780 = 640)
            8'd20: data = 16'h18_61;  // HSTOP
            8'd21: data = 16'h32_A4;  // HREF
            8'd22: data = 16'h19_03;  // VSTART  (수직 창 : 14 ~ 494 = 480)
            8'd23: data = 16'h1A_7B;  // VSTOP
            8'd24: data = 16'h03_0A;  // VREF
            8'd25: data = 16'h0E_61;  // COM5
            8'd26: data = 16'h0F_4B;  // COM6
            8'd27: data = 16'h16_02;
            8'd28: data = 16'h1E_07;  // MVFP   bit5=좌우반전, bit4=상하반전 (지금은 둘 다 끔)
            8'd29: data = 16'h21_02;
            8'd30: data = 16'h22_91;
            8'd31: data = 16'h29_07;
            8'd32: data = 16'h33_0B;
            8'd33: data = 16'h35_0B;
            8'd34: data = 16'h37_1D;
            8'd35: data = 16'h38_71;
            8'd36: data = 16'h39_2A;
            8'd37: data = 16'h3C_78;  // COM12
            8'd38: data = 16'h4D_40;
            8'd39: data = 16'h4E_20;
            8'd40: data = 16'h69_00;  // GFIX
            8'd41: data = 16'h6B_0A;  // DBLV   내부 PLL 바이패스
            8'd42: data = 16'h74_10;
            8'd43: data = 16'h8D_4F;
            8'd44: data = 16'h8E_00;
            8'd45: data = 16'h8F_00;
            8'd46: data = 16'h90_00;
            8'd47: data = 16'h91_00;
            8'd48: data = 16'h96_00;
            8'd49: data = 16'h9A_00;
            8'd50: data = 16'hB0_84;
            8'd51: data = 16'hB1_0C;
            8'd52: data = 16'hB2_0E;
            8'd53: data = 16'hB3_82;
            8'd54: data = 16'hB8_0A;
            8'd55: data = 16'h13_E7;  // COM8   자동 노출/게인/화이트밸런스 켜기
            8'd56: data = 16'h6F_9F;  // AWBCTR0 화이트밸런스 방식
            // ---- 자동 조정 잠금 ----
            //   3초 동안 자동 노출/게인/화이트밸런스로 장면에 맞춘 뒤, 그 값으로 고정
            //   잠그기 싫으면 아래 두 줄을 지우면 됨 (계속 자동 조정)
            8'd57: data = 16'hFF_F1;  //        3초 대기 (이때 카메라가 실험 장면을 보고 있어야 함)
            8'd58: data = 16'h13_E0;  // COM8   AGC/AWB/AEC 끄기 -> 현재 값 유지
            default: data = 16'hFF_FF;  // 끝
        endcase
    end
endmodule
