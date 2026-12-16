# redball_tracker

DE1-SoC(Cyclone V) + OV7670 카메라로 **빨간 공을 찾아 팬틸트 서보 2개로 따라가는** Verilog 프로젝트.  
VGA 모니터로 카메라 영상 / 빨강 마스크 / 무게중심(초록 십자)을 확인할 수 있음.

## 모듈 구조

| 파일 | 모듈 | 클럭 | 역할 |
|---|---|---|---|
| `rtl/cam_tracker_top.v` | cam_tracker_top | – | 최상위. 50MHz→25MHz 분주(XCLK, VGA 픽셀클럭), 모듈 연결 |
| `rtl/sccb_config.v` | sccb_config | 50MHz | SCCB로 카메라 레지스터 설정 (FSM). 3초 자동 조정 후 잠금 |
| `rtl/ov7670_regs.v` | ov7670_regs | – | 레지스터 ROM (VGA, RGB565, CLKRC=00, 노출 잠금) |
| `rtl/cam_capture.v` | cam_capture | PCLK | 바이트→RGB565 픽셀, x/y 좌표, 빨강 판정 |
| `rtl/red_centroid.v` | red_centroid | PCLK | 추적 창(직전 무게중심 ±100px) 안 빨강 픽셀의 무게중심 (FSM, 28클럭 순차 나눗셈) |
| `rtl/track_ctrl.v` | track_ctrl | 50MHz | CDC(토글 동기화) + 오차에 따라 서보 각도 갱신, 놓치면 정면 복귀 |
| `rtl/servo_pwm.v` | servo_pwm | 50MHz | 각도 → 50Hz PWM (SG90) |
| `rtl/vga_debug.v` | vga_debug | PCLK 쓰기 / 50MHz 읽기 | 320×240 더블 버퍼 디버그 화면 (VSYNC 기준 교체) |
| `constraints/cam_tracker.sdc` | – | – | 타이밍 제약 (CLOCK_50, cam_pclk) |
| `quartus/cam_tracker_top.qsf`, `.qpf` | – | – | Quartus 프로젝트 / 핀 설정 (소스 경로는 `../../SIM/redred/` 기준) |
| `sim/*.v` | – | – | Icarus Verilog 테스트벤치 |
| `docs/cam_tracker_structure.html` | – | – | 모듈 구조도 (브라우저로 열기) |

## 스위치 / LED (DE1-SoC)

| 입출력 | 의미 |
|---|---|
| KEY0 | 리셋 → 카메라 재설정, 3초 뒤 노출/화이트밸런스 잠금 (이때 카메라가 실험 장면을 보고 있어야 함) |
| SW0 | 1 = 서보 추적 동작 |
| SW1 | 0 = 카메라 영상, 1 = 빨강 마스크 |
| LEDR0 / 1 / 2 | cfg_done / track_en / found |

## 현재 상태 (2026-12-15)

- 빨간 공 인식: 노출 자동 조정을 3초 뒤 잠근 이후 안정적으로 동작
- 카메라 프레임 속도: CLKRC=00, PLL 바이패스 → 약 15.6fps
- 서보 추적: 팬 방향 반전(PAN_INV=1) 수정, 팬/틸트 스텝·범위 분리, 놓치면 정면 복귀
- 다음: 카메라를 팬틸트에 제대로 장착한 뒤 각도 범위를 노트북 화면 안으로 좁히기

## 핀 배치 (OV7670)

| 헤더 | 물리 핀 | 신호 |
|---|---|---|
| GPIO1 | 13, 15, 17, 19, 21, 23, 25, 27 (홀수 줄) | SIOC, VSYNC, PCLK, D7, D5, D3, D1, RESET |
| GPIO0 | 14, 16, 18, 20, 22, 24, 26, 28 (짝수 줄) | SIOD, HREF, XCLK, D6, D4, D2, D0, PWDN |
| GPIO0 | 29 / 30 | 카메라 3.3V / GND |
| GPIO0 | 31 / 32 | 서보 pan / tilt 신호 |

## 시뮬레이션

```sh
cd sim
iverilog -g2005 -o t tb_track.v ../rtl/cam_capture.v ../rtl/red_centroid.v ../rtl/track_ctrl.v && vvp t
iverilog -g2005 -o s tb_sccb.v ../rtl/sccb_config.v ../rtl/ov7670_regs.v && vvp s
```

## 주요 조정 파라미터

- `cam_capture.v` : `R_MIN`, `G_MAX`, `B_MAX` (빨강 판정)
- `red_centroid.v` : `MIN_COUNT`, `WIN`(추적 창 반폭), `LOST_N`(몇 프레임 놓치면 전체 검색)
- `track_ctrl.v` : `DZ`, `BIG`, `P_STEP_S`/`P_STEP_B`, `T_STEP_S`/`T_STEP_B`, `P_MIN`/`P_MAX`, `T_MIN`/`T_MAX`, `LOST_FR`(복귀 시작 프레임), `PAN_INV`/`TILT_INV`
- `ov7670_regs.v` : `11`(프레임 속도), `1E`(반전), 57·58번(노출 잠금)
