# Quartus TimeQuest 제약
create_clock -name clk50 -period 20.000 [get_ports CLOCK_50]
create_clock -name pclk  -period 40.000 [get_ports cam_pclk]
derive_clock_uncertainty

# 두 클럭은 서로 무관 (CDC 는 설계에서 처리)
set_clock_groups -asynchronous -group {clk50} -group {pclk}
