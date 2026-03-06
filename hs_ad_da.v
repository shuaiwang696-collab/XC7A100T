//****************************************Copyright (c)***********************************//
//原子哥在线教学平台：www.yuanzige.com
//技术支持：http://www.openedv.com/forum.php
//淘宝店铺：https://zhengdianyuanzi.tmall.com
//关注微信公众平台微信号："正点原子"，免费获取ZYNQ & FPGA & STM32 & LINUX资料。
//版权所有，盗版必究。
//Copyright(C) 正点原子 2023-2033
//All rights reserved
//----------------------------------------------------------------------------------------
// File name:           hs_ad_da
// Created by:          正点原子
// Created date:        2023年2月16日14:20:02
// Version:             V1.1
// Descriptions:        高速AD/DA实验 + LCD波形显示
//
//----------------------------------------------------------------------------------------
//****************************************************************************************//

module hs_ad_da(
    input                 sys_clk     ,  //系统时钟
    input                 sys_rst_n   ,  //系统复位，低电平有效
    //DA芯片接口
    output                da_clk      ,  //DAC驱动时钟
    output    [7:0]       da_data     ,  //输出给DA的数据
    //AD芯片接口
    input     [7:0]       ad_data     ,  //AD输入数据
    //模拟输入电压超出量程标志(本次试验未用到)
    input                 ad_otr      ,  //0:在量程范围 1:超出量程
    output                ad_clk     ,  //ADC驱动时钟
    //LCD接口
    output                lcd_de      ,  //LCD 数据使能信号
    output                lcd_hs      ,  //LCD 行同步信号
    output                lcd_vs      ,  //LCD 场同步信号
    output                lcd_bl      ,  //LCD 背光控制信号
    output                lcd_pclk    ,  //LCD 像素时钟
    output                lcd_rst     ,  //LCD 复位
    inout        [23:0]   lcd_rgb      //LCD RGB888颜色数据
);

//wire define
wire      [7:0]    rd_addr       ;       //ROM读地址
wire      [7:0]    rd_data       ;       //ROM读出的数据
wire               clk_50m       ;       //50MHz时钟
wire               clk_25m       ;       //25MHz时钟
wire               clk_25m_deg120;       //相位偏移120的25MHz时钟
wire               locked        ;       //pll时钟锁定信号
wire               rst_n         ;       //复位信号，低有效

//用于LCD的25MHz时钟(与RAM写时钟同步)
wire               lcd_25m_clk;

//RAM相关信号 - 双缓冲机制
//RAM0 信号
wire               ram0_wr_en     ;       //RAM0写使能
wire               ram0_wr_we     ;       //RAM0写使能
wire               ram0_rd_en     ;       //RAM0读使能
wire      [9:0]    ram0_wr_addr   ;       //RAM0写地址(10位)
wire      [7:0]    ram0_wr_data   ;       //RAM0写数据
wire      [9:0]    ram0_rd_addr   ;       //RAM0读地址(10位)
wire      [7:0]    ram0_rd_data   ;       //RAM0读数据

//RAM1 信号
wire               ram1_wr_en     ;       //RAM1写使能
wire               ram1_wr_we     ;       //RAM1写使能
wire               ram1_rd_en     ;       //RAM1读使能
wire      [9:0]    ram1_wr_addr   ;       //RAM1写地址(10位)
wire      [7:0]    ram1_wr_data   ;       //RAM1写数据
wire      [9:0]    ram1_rd_addr   ;       //RAM1读地址(10位)
wire      [7:0]    ram1_rd_data   ;       //RAM1读数据

//当前选择的 RAM (0 或 1)
reg        ram_select;     // 0: 写入RAM0，读取RAM1; 1: 写入RAM1，读取RAM0
reg        capture_done;   // 采集完成标志

//RAM 读地址和数据（输出给显示模块）
wire      [9:0]    ram_rd_addr   ;       //RAM读地址
wire      [7:0]    ram_rd_data   ;       //RAM读数据

//波形采样点数 - 固定为800点（适配屏幕宽度）
wire [9:0] sample_points = 10'd800;

//LCD相关信号
wire      [15:0]   lcd_id        ;       //LCD屏ID
wire               lcd_clk_out   ;       //LCD像素时钟输出
wire      [10:0]   pixel_xpos    ;       //当前像素点横坐标
wire      [10:0]   pixel_ypos    ;       //当前像素点纵坐标
wire      [10:0]   h_disp        ;       //LCD屏水平分辨率
wire      [10:0]   v_disp        ;       //LCD屏垂直分辨率
wire      [23:0]   pixel_data    ;       //像素数据
wire      [23:0]   lcd_rgb_o     ;       //输出的像素数据
wire      [23:0]   lcd_rgb_i     ;       //输入的像素数据
wire                data_req      ;       //LCD像素数据请求信号

//*****************************************************
//**                    main code
//*****************************************************

//通过系统复位信号和PLL时钟锁定信号来产生一个新的复位信号
assign   rst_n = sys_rst_n & locked ;
assign   ad_clk = clk_25m ;
assign   lcd_pclk = clk_25m ;  //使用25MHz作为LCD时钟,与RAM写时钟同步

//pll
clk_wiz_0 u_clk_wiz_0(
    .clk_out1  (clk_50m       ),
    .clk_out2  (clk_25m       ),
    .clk_out3  (clk_25m_deg120),
    .locked    (locked        ),
    .clk_in1   (sys_clk       )
    );

//DA数据发送
da_wave_send u_da_wave_send(
    .clk         (clk_50m  ),
    .rst_n       (rst_n    ),
    .rd_data     (rd_data  ),
    .rd_addr     (rd_addr  ),
    .da_clk      (da_clk   ),
    .da_data     (da_data  )
    );

//ROM存储波形
rom_256x8b  u_rom_256x8b (
    .clka  (clk_50m),    // input wire clka
    .addra (rd_addr),    // input wire [7 : 0] addra
    .douta (rd_data)     // output wire [7 : 0] douta
    );

//AD数据写入RAM - 双缓冲机制
//使用10位地址,可以存储1024个采样点
// --- 修改后的触发采样逻辑 ---
reg        ram_wr_busy;      // 采样忙标志：1表示正在录制，0表示等待触发
reg        ram_wr_en_reg;    // RAM写使能寄存器
reg [9:0]  ram_wr_addr_reg;  // RAM写地址寄存器
reg [7:0]  ad_data_d0;       // AD数据打一拍，用于检测跳变
reg [21:0] auto_trig_cnt;    // 自动触发计数器
localparam AUTO_TRIG_LIMIT = 22'd2499999; // ~0.1s @25MHz

// 触发阈值定义（增加迟滞避免噪声干扰）
localparam TRIG_HIGH = 8'd135; // 高阈值
localparam TRIG_LOW  = 8'd120; // 低阈值

// 1. 数据打拍，用于捕捉上升沿
always @(posedge clk_25m) begin
    ad_data_d0 <= ad_data;
end

// 2. 采样控制逻辑
always @(posedge clk_25m or negedge rst_n) begin
    if(!rst_n) begin
        ram_wr_en_reg   <= 1'b0;
        ram_wr_addr_reg <= 10'd0;
        ram_wr_busy     <= 1'b0;
        ram_select     <= 1'b0;  // 复位时选择 RAM0 写入
        capture_done    <= 1'b0;
        auto_trig_cnt   <= 22'd0;
    end
    else begin
        // 只有在不忙且当前缓存已处理完的情况下才允许触发
        if (!ram_wr_busy && !capture_done) begin
            if ((ad_data > TRIG_HIGH) && (ad_data_d0 <= TRIG_LOW)) begin
                ram_wr_busy     <= 1'b1;     // 开启忙标志
                ram_wr_en_reg   <= 1'b1;     // 开始写入 RAM
                ram_wr_addr_reg <= 10'd0;    // 从地址 0 开始写
            end
            else begin
                ram_wr_en_reg <= 1'b0;       // 其他时间不写入
            end
        end
        else if (ram_wr_busy) begin
            // 写满 sample_points 个点
            if (ram_wr_addr_reg < sample_points - 10'd1) begin
                ram_wr_addr_reg <= ram_wr_addr_reg + 1'b1;
                ram_wr_en_reg   <= 1'b1;
            end
            else begin
                ram_wr_busy     <= 1'b0; // 采集完成，释放忙标志
                ram_wr_en_reg   <= 1'b0; // 关闭写入，等待下一次触发
                capture_done    <= 1'b1; // 标记采集已完成，等待帧同步切换
            end
        end
        
        // 自动触发计数器：在非采样期间累加，防止永远不触发
        if (!ram_wr_busy && !capture_done) begin
            if (auto_trig_cnt < AUTO_TRIG_LIMIT)
                auto_trig_cnt <= auto_trig_cnt + 1'b1;
            else begin
                // 超时自动触发采样
                ram_wr_busy     <= 1'b1;
                ram_wr_en_reg   <= 1'b1;
                ram_wr_addr_reg <= 10'd0;
                auto_trig_cnt   <= 22'd0;
            end
        end else begin
            auto_trig_cnt <= 22'd0;
        end

        // 帧同步切换逻辑：在 LCD 的数据请求（active area）之外（垂直/水平空白）且采集完成后切换缓冲
        // 使用 data_req 为低表示处于空白区，避免在显示活动区切换导致乱场
        if (!data_req && capture_done && !ram_wr_busy) begin
            ram_select   <= ~ram_select;
            capture_done <= 1'b0;
        end
    end
end

//双缓冲选择逻辑：根据 ram_select 选择写入哪个 RAM
assign ram0_wr_en   = ram_select ? 1'b0 : ram_wr_en_reg;
assign ram0_wr_we   = ram_select ? 1'b0 : ram_wr_en_reg;
assign ram0_wr_addr = ram_select ? 10'd0 : ram_wr_addr_reg;
assign ram0_wr_data = ad_data;

assign ram1_wr_en   = ram_select ? ram_wr_en_reg : 1'b0;
assign ram1_wr_we   = ram_select ? ram_wr_en_reg : 1'b0;
assign ram1_wr_addr = ram_select ? ram_wr_addr_reg : 10'd0;
assign ram1_wr_data = ad_data;

//双缓冲选择逻辑：根据 ram_select 选择从哪个 RAM 读取
// 建议读使能也受控，或者保持常开但确保 IP 配置一致
assign ram0_rd_en   = 1'b1; 
assign ram0_rd_addr = ram_rd_addr;

assign ram1_rd_en   = 1'b1; 
assign ram1_rd_addr = ram_rd_addr;

//输出 RAM 读数据
assign ram_rd_data  = ram_select ? ram0_rd_data : ram1_rd_data; // 保持一致

//双端口RAM0 - 使用blk_mem_gen_0 IP核
//读写端口都使用25MHz同步时钟
blk_mem_gen_0 u_blk_mem_gen_0 (
    .clka   (clk_25m      ), // input wire clka
    .ena    (ram0_wr_en   ), // input wire ena
    .wea    (ram0_wr_we    ), // input wire [0 : 0] wea
    .addra  (ram0_wr_addr  ), // input wire [9 : 0] addra
    .dina   (ram0_wr_data  ), // input wire [7 : 0] dina
    .clkb   (clk_25m      ), // input wire clkb
    .enb    (ram0_rd_en    ), // input wire enb
    .addrb  (ram0_rd_addr  ), // input wire [9 : 0] addrb
    .doutb  (ram0_rd_data  )  // output wire [7 : 0] doutb
);

//双端口RAM1 - 使用blk_mem_gen_1 IP核
//读写端口都使用25MHz同步时钟
ram_1 ram_1 (
    .clka   (clk_25m      ), // input wire clka
    .ena    (ram1_wr_en   ), // input wire ena
    .wea    (ram1_wr_we    ), // input wire [0 : 0] wea
    .addra  (ram1_wr_addr  ), // input wire [9 : 0] addra
    .dina   (ram1_wr_data  ), // input wire [7 : 0] dina
    .clkb   (clk_25m      ), // input wire clkb
    .enb    (ram1_rd_en    ), // input wire enb
    .addrb  (ram1_rd_addr  ), // input wire [9 : 0] addrb
    .doutb  (ram1_rd_data  )  // output wire [7 : 0] doutb
);

//RAM读控制 - 根据LCD的X坐标读取RAM数据
//只在采样点数范围内读取有效数据，其他区域保持地址0
assign ram_rd_addr = (pixel_xpos < sample_points) ? pixel_xpos[9:0] : 10'd0;

//像素数据方向切换
assign lcd_rgb = lcd_de ? lcd_rgb_o : {24{1'bz}};
assign lcd_rgb_i = lcd_rgb;

//读LCD ID模块
rd_id u_rd_id(
    .clk          (sys_clk  ),
    .rst_n        (rst_n    ),
    .lcd_rgb      (lcd_rgb_i),
    .lcd_id       (lcd_id   )
);

//LCD显示模块 - 显示波形
lcd_display_waveform u_lcd_display(
    .lcd_pclk       (clk_25m      ),  //使用25MHz时钟
    .rst_n          (rst_n      ),
    .pixel_xpos     (pixel_xpos ),
    .pixel_ypos     (pixel_ypos ),
    .h_disp         (h_disp     ),
    .v_disp         (v_disp     ),
    .ram_rd_data    (ram_rd_data),
    .pixel_data     (pixel_data )
);

//LCD驱动模块
lcd_driver u_lcd_driver(
    .lcd_pclk      (clk_25m      ),  //使用25MHz时钟
    .rst_n         (rst_n      ),
    .lcd_id        (lcd_id     ),
    .pixel_data    (pixel_data ),
    .pixel_xpos    (pixel_xpos ),
    .pixel_ypos    (pixel_ypos ),
    .h_disp        (h_disp     ),
    .v_disp        (v_disp     ),
    .data_req      ( data_req  ),

    .lcd_de        (lcd_de     ),
    .lcd_hs        (lcd_hs     ),
    .lcd_vs        (lcd_vs     ),
    .lcd_bl        (lcd_bl     ),
    .lcd_rst       (lcd_rst    ),
    .lcd_rgb       (lcd_rgb_o  )
);

//ILA采集AD数据
//ila_0  ila_0 (
//    .clk        (clk_25m        ), // input wire clk
//    .probe0     (ad_otr         ), // input wire [0:0]  probe0
//    .probe1     (ad_data        )  // input wire [7:0]  probe1
//    );

endmodule
