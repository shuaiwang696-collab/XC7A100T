//****************************************Copyright (c)***********************************//
//原子哥在线教学平台：www.yuanzige.com
//技术支持：http://www.openedv.com/forum.php
//淘宝店铺：https://zhengdianyuanzi.tmall.com
//关注微信公众平台微信号："正点原子"，免费获取ZYNQ & FPGA & STM32 & LINUX资料。
//版权所有，盗版必究。
//Copyright(C) 正点原子 2023-2033
//All rights reserved
//----------------------------------------------------------------------------------------
// File name:           lcd_display_waveform
// Created by:          正点原子
// Created date:        2026年2月3日14:20:00
// Version:             V1.0
// Descriptions:        LCD波形显示模块 - 显示AD采集的波形(美化版)
//
//----------------------------------------------------------------------------------------
//****************************************************************************************//

module lcd_display_waveform(
    input                lcd_pclk,    //时钟
    input                rst_n,       //复位，低电平有效
    input        [10:0]  pixel_xpos,  //当前像素点横坐标
    input        [10:0]  pixel_ypos,  //当前像素点纵坐标
    input        [10:0]  h_disp,      //LCD屏水平分辨率
    input        [10:0]  v_disp,      //LCD屏垂直分辨率
    input        [7:0]   ram_rd_data, //从RAM读取的AD数据
    output  reg  [23:0]  pixel_data   //像素数据
);

//parameter define
parameter WHITE     = 24'hFFFFFF;  //白色
parameter BLACK     = 24'h080808;  //深黑色背景
parameter GREEN     = 24'h00FF00;  //绿色
parameter RED       = 24'hFF4444;  //红色
parameter BLUE      = 24'h4444FF;  //蓝色
parameter CYAN      = 24'h00FFFF;  //青色
parameter YELLOW    = 24'hFFFF00;  //黄色
parameter ORANGE    = 24'hFF8800;  //橙色
parameter MAGENTA   = 24'hFF00FF;  //洋红色

//波形显示参数
parameter WAVE_COLOR   = 24'h00FF88;  //波形颜色(亮绿色)
parameter BG_COLOR     = 24'h101018;  //背景颜色(深蓝灰色)
parameter BG_TOP       = 24'h2A2A3C;  //顶部渐变色(蓝紫)
parameter BG_BOTTOM    = 24'h0A0A12;  //底部渐变色(深黑蓝)
parameter BG_MID       = 24'h111119;  //中央背景
parameter GRID_COLOR   = 24'h161620;  //网格颜色（更低对比度）
parameter AXIS_COLOR   = 24'h606070;  //坐标轴颜色（稍亮一些）
parameter TEXT_COLOR   = 24'hAAAAAA;  //文字颜色
parameter TITLE_COLOR  = 24'h00CCFF;  //标题颜色

//波形中心线和上下限
reg [10:0] center_line;      //波形中心线(Y坐标)
reg [10:0] wave_top;         //波形上限(Y坐标)
reg [10:0] wave_bottom;      //波形下限(Y坐标)

//*****************************************************
//**                    main code
//*****************************************************

//计算波形显示区域
//波形显示在屏幕中间,高度占屏幕的80%
always @(*) begin
    center_line = v_disp / 2;
    wave_top    = v_disp / 2 - v_disp * 2 / 5;  //上边界
    wave_bottom = v_disp / 2 + v_disp * 2 / 5;  //下边界
end

//计算当前波形数据对应的Y坐标
//AD数据范围: 0-255, 映射到 wave_bottom - wave_top
wire [10:0] wave_height = wave_bottom - wave_top;
wire [17:0] wave_y_temp = ram_rd_data * wave_height;
wire [10:0] wave_y = wave_bottom - wave_y_temp[17:9];  //右移9位相当于除以512,近似除以255

//标志：当前像素是否在波形显示区域内
wire is_in_wave_area = (pixel_xpos < wave_width) && (pixel_ypos >= wave_top) && (pixel_ypos <= wave_bottom);

//波形显示区域宽度 - 整个屏幕宽度
wire [10:0] wave_width = h_disp;

//顶部信息栏高度
wire [10:0] header_height = 40;
wire [10:0] header_top = 0;
wire [10:0] header_bottom = header_height - 1;

//底部信息栏高度
wire [10:0] footer_height = 30;
wire [10:0] footer_top = v_disp - footer_height;
wire [10:0] footer_bottom = v_disp - 1;

//计算背景渐变色 - 基于Y坐标从上到下的线性插值
reg [23:0] bg_gradient;
reg [7:0] bg_r, bg_g, bg_b;

always @(*) begin
    // 简化渐变计算：根据Y位置比例混合颜色
    // Y越小（顶部），越接近BG_TOP；Y越大（底部），越接近BG_BOTTOM
    if (pixel_ypos < (v_disp / 3)) begin
        // 顶部：BG_TOP
        bg_gradient = BG_TOP;
    end else if (pixel_ypos > (v_disp * 2 / 3)) begin
        // 底部：BG_BOTTOM  
        bg_gradient = BG_BOTTOM;
    end else begin
        // 中部：BG_MID
        bg_gradient = BG_MID;
    end
    
    // 提取RGB分量用于后续处理
    {bg_r, bg_g, bg_b} = bg_gradient;
end

//绘制波形和背景
always @(posedge lcd_pclk or negedge rst_n) begin
    if(!rst_n)
        pixel_data <= BG_COLOR;
    else begin
        //默认背景 - 使用梯度色
        pixel_data <= bg_gradient;
        
        //添加细微的纹理网格（增加视觉层次）- 每8个像素一条细线，透明度低
        if ((pixel_xpos % 8 == 0 || pixel_ypos % 8 == 0) && 
            (pixel_ypos >= (v_disp / 4)) && (pixel_ypos <= (v_disp * 3 / 4))) begin
            // 添加一层柔和的亮灰色纹理点阵
            pixel_data <= {(bg_r + 8'd8), (bg_g + 8'd8), (bg_b + 8'd8)};
        end

        //绘制顶部标题栏
        if(pixel_ypos >= header_top && pixel_ypos <= header_bottom) begin
            //顶部边框线
            if(pixel_ypos == header_bottom)
                pixel_data <= TITLE_COLOR;
            else
                pixel_data <= {24'h1A1A25};
        end
        //绘制底部信息栏
        else if(pixel_ypos >= footer_top && pixel_ypos <= footer_bottom) begin
            //底部边框线
            if(pixel_ypos == footer_top)
                pixel_data <= TITLE_COLOR;
            else
                pixel_data <= {24'h1A1A25};
        end
        //在波形显示区域内
        else if(pixel_ypos >= wave_top && pixel_ypos <= wave_bottom && pixel_xpos < wave_width) begin
            //绘制波形曲线 - 使用RAM中的AD数据,加粗3个像素
            if(pixel_ypos == wave_y || pixel_ypos == wave_y + 1 || pixel_ypos == wave_y - 1)
                pixel_data <= WAVE_COLOR;
            //绘制垂直网格线(每48个像素一条)
            else if(pixel_xpos % 48 == 0)
                pixel_data <= GRID_COLOR;
            //绘制垂直网格线(每24个像素一条,细线)
            else if(pixel_xpos % 24 == 0)
                pixel_data <= {GRID_COLOR >> 2};
            //绘制水平网格线(每32个像素一条)
            else if((pixel_ypos - wave_top) % 32 == 0)
                pixel_data <= GRID_COLOR;
            //绘制水平网格线(每16个像素一条,细线)
            else if((pixel_ypos - wave_top) % 16 == 0)
                pixel_data <= {GRID_COLOR >> 2};
            //绘制中心线(加粗)
            else if(pixel_ypos == center_line || pixel_ypos == center_line + 1 || pixel_ypos == center_line - 1)
                pixel_data <= AXIS_COLOR;
            //绘制上下边界线
            else if(pixel_ypos == wave_top || pixel_ypos == wave_bottom)
                pixel_data <= TITLE_COLOR;
        end
        //绘制波形区域外的装饰边框
        else if(pixel_ypos == wave_top - 1 || pixel_ypos == wave_bottom + 1)
            pixel_data <= TITLE_COLOR;
        //确保所有其他区域都有背景色（包括波形区域外的垂直空白区域）
        else
            pixel_data <= bg_gradient;
    end
end

endmodule
