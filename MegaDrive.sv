//============================================================================
//  HAL for NukedMD-FPGA
//  Copyright (c) 2023 Alexey Melnikov
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

// FES: declared before their first use. Quartus Pro makes an implicit net of a
// name used before its declaration (Warnings 16746, 16788).
wire [63:0] reconfig_to_pll;
wire [63:0] reconfig_from_pll;
wire [1:0] gun_mode;
wire cart_download;
reg     osd_btn = 0;
wire        cart_cs, cart_oe, cart_lwr, cart_uwr, cart_time, cart_dma;
reg         dma_68k_req;
reg         dma_z80_req;
wire        dma_z80_ack;
wire        res_z80;
wire        VCLK, ZCLK;
wire        VCLK_next, ZCLK_next;
reg tmss_enable = 0;
reg tmss_loaded = 0;
wire        ym2612_quirk;
reg new_vmode = 0;
reg  [1:0] region = 1;      // 0 JP, 1 US, 2 EU
reg        region_pal = 0;  // region 2, and the PLL's setting
reg        region_wait = 0;
reg cart_hdr_ready = 0;
reg hdr_j=0,hdr_u=0,hdr_e=0;
wire [15:0] jcart_data;
wire        jcart_th;
wire [2:0] lg_target;
wire       lg_sensor;
wire       lg_a;
wire       lg_b;
wire       lg_c;
wire       lg_start;
wire snac_port1;
wire snac_port2;
reg bk_ena = 0;
reg sav_pending = 0;
wire bk_change;
reg  bk_loading = 0;
reg  bk_state   = 0;

assign ADC_BUS  = 'Z;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;

// FES: no MD+ (CD audio streamed through DDRAM), so DDRAM is unused.
assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = '0;

assign LED_DISK  = 0;
assign LED_POWER = 0;

assign LED_USER  = cart_download | sav_pending;
assign BUTTONS   = osd_btn;

assign VGA_SCALER= 0;
assign VGA_DISABLE = 0;

assign AUDIO_S   = 1;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

`include "build_id.v"
localparam CONF_STR = {
	"MegaDrive;;", // FES: no UART: nothing in the core drives it
	"FS1,BINGENMD ;",
	// FES: no Master System mode (its FM chip is not under a free licence)
	"-;",
	"O[7:6],Region,JP,US,EU;",
	"O[9:8],Auto Region,Header,File Ext,Disabled;",
	"D2O[28:27],Priority,US>EU>JP,EU>US>JP,US>JP>EU,JP>US>EU;",
	"d7O[12],TMSS,Disabled,Enabled;",
	
	"-;",
	// FES: no cheats (upstream's cheat engine states no licence)
	"O[13],Autosave,Off,On;",
	"H6D0R[16],Load Backup RAM;",
	"H6D0R[17],Save Backup RAM;",
	"-;",

	"P1,Audio & Video;",
	"P1O[49:48],Aspect Ratio,Original,Full Screen;", // FES: no ARC, scandoubler, crop or scale: FES places the picture
	"P1-;",
	"P1O[30],320x224 Aspect,Original,Corrected;",
	"P1O[29],Border,No,Yes;",
	"P1O[46],Composite Blend,Off,On;",
	"P1O[10],CRAM Dots,Off,On;",
	"P1-;",
	"P1O[15:14],Audio Filter,Model 1,Model 2,Minimal,No Filter;",
	"P1O[11],FM Chip,YM2612,YM3438;",
	"P1O[58:57],Stereo Mix,None,25%,50%,100%;",

	"P2,Input;",
	"P2-;",
	"P2O[4],Swap Joysticks,No,Yes;",
	"P2O[5],6 Buttons Mode,No,Yes;",
	"P2O[39:37],Multitap,Disabled,4-Way,TeamPlayer: Port1,TeamPlayer: Port2,J-Cart;",
	"P2-;",
	"P2O[19:18],Mouse,None,Port1,Port2;",
	"P2O[20],Mouse Flip Y,No,Yes;",
	"P2-;",
	"P2O[41:40],Gun Control,Disabled,Joy1,Joy2,Mouse;",
	"D4P2O[42],Gun Fire,Joy,Mouse;",
	"D4P2O[44:43],Cross,Small,Medium,Big,None;",
	"P2-;",
	"P2O[63:62],SNAC,Off,Port 1,Port 2,Port 3;",

	"-;",
	"O[61],Pause When OSD is Open,No,Yes;",
	"R[0],Reset;",
	"J1,A,B,C,Start,Mode,X,Y,Z;",
	// FES: a pad's A, B, X, Y are its bottom, right, left and top buttons, so each
	// Mega Drive button is where a real pad has it: A, B, C from left to right, and
	// X, Y, Z above them. Upstream: A,B,R,Start,Select,X,Y,L.
	"jn,X,A,B,Start,Select,L,Y,R;",
	"jp,Y,B,A,Start,Select,L,X,R;", // positional map to SNES layout (3 button friendly)
	"V,v",`BUILD_DATE
};

///////////////////////////////////////////////////

wire clk_53m, clk_107m, clk_53m_v, clk_107m_cap, pll_locked;

pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_53m),
	.outclk_1(clk_107m),
	.outclk_2(clk_53m_v),
	.outclk_3(clk_107m_cap), // FES: the SDRAM read capture clock
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll),
	.locked(pll_locked)
);

wire        cfg_waitrequest;
reg         cfg_write = 0;
reg   [5:0] cfg_address;
reg  [31:0] cfg_data;

pll_cfg pll_cfg
(
	.mgmt_clk(CLK_50M),
	.mgmt_reset(0),
	.mgmt_waitrequest(cfg_waitrequest),
	.mgmt_read(0),
	.mgmt_readdata(),
	.mgmt_write(cfg_write),
	.mgmt_address(cfg_address),
	.mgmt_writedata(cfg_data),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll)
);

// FES: the PLL changes between its NTSC and PAL settings only while a cartridge
// is loading (see REGION below), when nothing else uses the clocks it stops.
// tune_req asks for region_pal's setting; tune_ack follows it once the PLL has
// locked again. pll_cfg holds waitrequest on the start write until then.
reg       tune_req = 0;
reg       tune_ack = 0;
reg       pald = 0, pald2 = 0;
reg       tune_req_d = 0, tune_req_d2 = 0;
reg       lock_d = 0, lock_d2 = 0;
reg [1:0] cfg_state = 0;

always @(posedge CLK_50M) begin
	pald        <= region_pal;
	pald2       <= pald;
	tune_req_d  <= tune_req;
	tune_req_d2 <= tune_req_d;
	lock_d      <= pll_locked;
	lock_d2     <= lock_d;

	case(cfg_state)
		0: if(tune_req_d2 != tune_ack) begin
				cfg_address <= 7;
				cfg_data <= pald2 ? 2201376125 : 2537930535;
				cfg_write <= 1;
				cfg_state <= 1;
			end
		1: begin
				cfg_address <= 2;
				cfg_data <= 0;
				cfg_state <= 2;
			end
		2: if(!cfg_waitrequest) begin
				cfg_write <= 0;
				cfg_state <= 3;
			end
		3: if(lock_d2) begin
				tune_ack <= tune_req_d2;
				cfg_state <= 0;
			end
	endcase
end

wire clk_sys     = clk_53m;
wire clk_ram     = clk_107m;
wire clk_md      = clk_107m;
assign CLK_VIDEO = clk_53m_v;

///////////////////////////////////////////////////

wire[127:0] status;
wire  [1:0] buttons;
wire [11:0] joystick_0,joystick_1,joystick_2,joystick_3,joystick_4;
wire  [7:0] joy0_x,joy0_y,joy1_x,joy1_y;
wire        ioctl_download;
wire        ioctl_wr;
wire [24:0] ioctl_addr;
wire [15:0] ioctl_data;
wire  [7:0] ioctl_index;
wire        ioctl_wait;

reg  [31:0] sd_lba;
reg         sd_rd = 0;
reg         sd_wr = 0;
wire        sd_ack;
wire  [7:0] sd_buff_addr;
wire [15:0] sd_buff_dout;
wire [15:0] sd_buff_din;
wire        sd_buff_wr;
wire        img_mounted;
wire        img_readonly;
wire [63:0] img_size;

wire [24:0] ps2_mouse;

hps_io #(.CONF_STR(CONF_STR), .WIDE(1)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),

	.joystick_0(joystick_0),
	.joystick_1(joystick_1),
	.joystick_2(joystick_2),
	.joystick_3(joystick_3),
	.joystick_4(joystick_4),
	.joystick_l_analog_0({joy0_y, joy0_x}),
	.joystick_l_analog_1({joy1_y, joy1_x}),

	.buttons(buttons),
	.new_vmode(new_vmode),

	.status(status),
	.status_menumask({tmss_loaded,status[13],1'b0,!gun_mode,1'b0,status[8],1'b0,~bk_ena}), // FES: no crop or cheats, and the region is no longer written back

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_data),
	.ioctl_wait(ioctl_wait | region_wait), // FES

	.sd_lba('{sd_lba}),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din('{sd_buff_din}),
	.sd_buff_wr(sd_buff_wr),
	.img_mounted(img_mounted),
	.img_readonly(img_readonly),
	.img_size(img_size),

	.ps2_mouse(ps2_mouse)
);

assign gun_mode = status[41:40];
wire       gun_btn_mode = status[42];

assign cart_download = ioctl_download & (ioctl_index[4:0] == 1);
wire tmss_download = ioctl_download & !ioctl_index;

// FES: from here on, registers with an initial value are at module scope:
// Quartus Pro loads one declared in an always block on every clock (Warning 16754).
integer timeout = 0;
reg     has_bootrom = 0;
reg     last_rst = 0;
always @(posedge clk_sys) begin
	if (RESET) last_rst <= 0;
	if (status[0]) last_rst <= 1;

	if (cart_download & ioctl_wr & status[0]) has_bootrom <= 1;

	if(last_rst & ~status[0]) begin
		osd_btn <= 0;
		if(timeout < 24000000) begin
			timeout <= timeout + 1;
			osd_btn <= ~has_bootrom;
		end
	end
end

///////////////////////////////////////////////////

wire reset   = status[0] | buttons[1];
wire loading = cart_download | bk_loading | RESET;

reg        btn_reset;
reg        md_reset;
reg        s_reset;
reg [15:1] ram_rst_a;
reg  [4:0] cnt = 0;
reg        old_reset = 0;
always @(posedge clk_md) begin
	ram_rst_a <= ram_rst_a + 1'd1;
	if(&ram_rst_a & ~&cnt) cnt <= cnt + 1'd1;

	old_reset <= reset;
	if(loading | (~old_reset & reset)) cnt <= 0;

	s_reset <= (cnt < 3);
	
	if(loading)       md_reset <= 1;
	else if(cnt == 3) md_reset <= 0;

	if(~old_reset & reset) btn_reset <= 1;
	else if(&cnt)          btn_reset <= 0;
end

reg sys_reset;
always @(posedge clk_sys) begin
	reg [1:0] sreset;
	
	sreset <= {sreset[0], s_reset};
	if(!sreset) sys_reset <= 0;
	if(&sreset) sys_reset <= 1;
end

reg vclk_en, zclk_en, clk_en;
reg vclk_r = 0, zclk_r = 0;
always @(posedge clk_md) begin
	clk_en <= ~cart_download;

	// enables kept one clock ahead: the next clock value is then a 2-input AND of registers
	if(VCLK & ~VCLK_next) vclk_en <= ~cart_download;
	if(ZCLK & ~ZCLK_next) zclk_en <= ~cart_download;

	vclk_r <= VCLK_next & vclk_en;
	zclk_r <= ZCLK_next & zclk_en;
end

always @(posedge clk_md) begin
	reg pause_req;

	pause_req <= OSD_STATUS & status[61];

	if(pause_req & ~md_reset & ~btn_reset & ~cart_download) begin
		dma_z80_req <= 1;
		if((dma_z80_ack | res_z80) & ~cart_dma) dma_68k_req <= 1;
	end
	else begin
		dma_68k_req <= 0;
		dma_z80_req <= 0;
	end
end

///////////////////////////////////////////////////

wire        PAL = region_pal;
wire        JAP = !region;

wire [23:1] cart_addr;
wire [15:0] cart_data_wr;

wire [15:0] cart_data;
wire        cart_data_en;
wire        cart_dtack;

wire        vdp_hclk1;
wire        vdp_de_h;
wire        vdp_de_v;
wire        vdp_intfield;
wire        vdp_m2, vdp_m5, vdp_rs1;
wire  [7:0] r,g,b;
wire        hs, vs;

wire  [6:0] PA_d, PA_o, PB_d, PB_o, PC_d, PC_o;
wire  [6:0] PA_i, PB_i, PC_i;

wire  [8:0] MOL, MOR;
wire  [9:0] MOL_2612, MOR_2612;
wire [15:0] PSG;
wire        fm_clk1;
wire        fm_sel23;

wire [14:0] ram_68k_address;
wire  [1:0] ram_68k_byteena;
wire [15:0] ram_68k_data;
wire        ram_68k_wren;
wire [15:0] ram_68k_o;
wire [12:0] ram_z80_address;
wire  [7:0] ram_z80_data;
wire        ram_z80_wren;
wire  [7:0] ram_z80_o;
wire [15:0] tmss_data;
wire  [9:0] tmss_address;

wire [23:1] m68k_addr;
wire [15:0] m68k_bus_do;
wire [15:0] z80_addr;
wire  [7:0] z80_bus_do;

reg [15:0] m68k_data;
reg  [7:0] z80_data;



md_board md_board
(
	.MCLK2(clk_md),

	.ext_reset(md_reset),
	.reset_button(btn_reset), // edge triggered, requires some activity time to get detected.

	// ram
	.ram_68k_address(ram_68k_address),
	.ram_68k_byteena(ram_68k_byteena),
	.ram_68k_data(ram_68k_data),
	.ram_68k_wren(ram_68k_wren),
	.ram_68k_o(ram_68k_o),
	.ram_z80_address(ram_z80_address),
	.ram_z80_data(ram_z80_data),
	.ram_z80_wren(ram_z80_wren),
	.ram_z80_o(ram_z80_o),

	// cheat engine
	.m68k_addr(m68k_addr),
	.m68k_bus_do(m68k_bus_do),
	.m68k_di(m68k_data),
	.z80_addr(z80_addr),
	.z80_bus_do(z80_bus_do),
	.z80_di(z80_data),

	.tmss_enable(tmss_enable & tmss_loaded),
	.tmss_data(tmss_data),
	.tmss_address(tmss_address),

	.ext_VCLK_o(VCLK),
	.ext_ZCLK_o(ZCLK),
	.ext_VCLK_next(VCLK_next),
	.ext_ZCLK_next(ZCLK_next),
	.ext_VCLK_i(vclk_r),
	.ext_VCLK_i_next(VCLK_next & vclk_en),
	.ext_ZCLK_i(zclk_r),

	// cart
	.M3(1'b1), // FES: no Master System mode
	.cart_address(cart_addr),
	.cart_data(cart_data),
	.cart_data_en(cart_data_en),
	.cart_data_wr(cart_data_wr),
	.cart_cs(cart_cs),
	//.cart_oe(cart_oe),
	.vdp_dma_oe_early(cart_oe),
	.cart_lwr(cart_lwr),
	.cart_uwr(cart_uwr),
	.cart_time(cart_time),
	.cart_m3_pause(joystick_0[7] | joystick_1[7] | joystick_2[7] | joystick_3[7] | joystick_4[7]),
	//.cart_dma(cart_dma),
	.vdp_dma(cart_dma),
	.ext_dtack(cart_dtack),
	.pal(PAL),
	.jap(JAP),

	// video
	.V_R(r),
	.V_G(g),
	.V_B(b),
	.V_HS(hs),
	.vdp_vsync2(vs),
	
	// audio
	.MOL(MOL),
	.MOR(MOR),
	.MOL_2612(MOL_2612),
	.MOR_2612(MOR_2612),
	.PSG(PSG),
	.fm_clk1(fm_clk1),
	.fm_sel23(fm_sel23),

	// pads
	.PA_i(PA_i),
	.PA_o(PA_o),
	.PA_d(PA_d), // 1 - input, 0 - output
	.PB_i(PB_i),
	.PB_o(PB_o),
	.PB_d(PB_d),
	.PC_i(PC_i),
	.PC_o(PC_o),
	.PC_d(PC_d),

	// helpers
	.vdp_hclk1(vdp_hclk1),
	.vdp_intfield(vdp_intfield),
	.vdp_de_h(vdp_de_h),
	.vdp_de_v(vdp_de_v),
	.vdp_m2(vdp_m2),
	.vdp_m5(vdp_m5),
	.vdp_rs1(vdp_rs1),
	.vdp_cramdot_dis(~status[10]),
	.ym2612_status_enable(ym2612_quirk),
	
	.dma_68k_req(dma_68k_req),
	.dma_z80_req(dma_z80_req),
	.dma_z80_ack(dma_z80_ack),
	.res_z80(res_z80)
);

dpram #(15,16) ram_68k
(
	.clock(clk_md),

	.address_a(ram_68k_address),
	.data_a(ram_68k_data),
	.wren_a(ram_68k_wren),
	.byteena_a(ram_68k_byteena),
	.q_a(ram_68k_o),

	.address_b(ram_rst_a),
	.wren_b(md_reset)
);

dpram #(13,8) ram_z80k
(
	.clock(clk_md),

	.address_a(ram_z80_address),
	.data_a(ram_z80_data),
	.wren_a(ram_z80_wren),
	.q_a(ram_z80_o),

	.address_b(ram_rst_a),
	.wren_b(md_reset),
	.data_b(8'hC7) // reset instruction to fix Titan 2 bug
);

dpram #(10,16) rom_tmss // FES: both ports on clk_md, twice clk_sys from the same PLL: each word is written twice
(
	.clock(clk_md),

	.address_a(tmss_address),
	.q_a(tmss_data),

	.address_b(ioctl_addr[10:1]),
	.wren_b(ioctl_wr && tmss_download && !ioctl_addr[24:11]),
	.data_b({ioctl_data[7:0],ioctl_data[15:8]})
);

always @(posedge clk_sys) begin
	if(ioctl_wr & tmss_download) tmss_loaded <= 1;
	if(sys_reset) tmss_enable <= status[12];
end

wire        gun_type;
wire  [7:0] gun_sensor_delay;

cartridge cartridge
(
	.clk(clk_sys),
	.clk_ram(clk_ram),
	.clk_ram_capture(clk_107m_cap),
	.reset(sys_reset),
	.reset_sdram(~pll_locked),

	.SDRAM_CLK(SDRAM_CLK),
	.SDRAM_CKE(SDRAM_CKE),
	.SDRAM_A(SDRAM_A),
	.SDRAM_BA(SDRAM_BA),
	.SDRAM_DQ(SDRAM_DQ),
	.SDRAM_DQML(SDRAM_DQML),
	.SDRAM_DQMH(SDRAM_DQMH),
	.SDRAM_nCS(SDRAM_nCS),
	.SDRAM_nCAS(SDRAM_nCAS),
	.SDRAM_nRAS(SDRAM_nRAS),
	.SDRAM_nWE(SDRAM_nWE),
	
	.cart_dl(cart_download),
	.cart_dl_addr(ioctl_addr),
	.cart_dl_data(ioctl_data),
	.cart_dl_wr(ioctl_wr),
	.cart_dl_wait(ioctl_wait),

	.cart_addr(cart_addr),
	.cart_data(cart_data),
	.cart_data_en(cart_data_en),
	.cart_data_wr(cart_data_wr),
	.cart_cs(cart_cs),
	.cart_oe(cart_oe),
	.cart_lwr(cart_lwr),
	.cart_uwr(cart_uwr),
	.cart_time(cart_time),
	.cart_dtack(cart_dtack),
	.cart_dma(cart_dma),

	.save_addr({sd_lba[6:0],sd_buff_addr}),
	.save_di(sd_buff_dout),
	.save_do(sd_buff_din),
	.save_wr(sd_buff_wr & sd_ack),
	.save_change(bk_change),

	.jcart_en(status[39]),
	.jcart_data(jcart_data),
	.jcart_th(jcart_th),
	
	.gun_type(gun_type),
	.gun_sensor_delay(gun_sensor_delay),

	.ym2612_quirk(ym2612_quirk)
);


///////////////////////////////////////////////////

always @(posedge clk_sys) begin
	reg old_pal;
	int to;

	if(~sys_reset) begin
		old_pal <= PAL;
		if(old_pal != PAL) to <= 5000000;
	end
	else to <= 5000000;

	if(to) begin
		to <= to - 1;
		if(to == 1) new_vmode <= ~new_vmode;
	end
end

wire       ce_pix;
wire       f1;
wire       interlace;
wire       vblank_c, hblank_c, hs_c, vs_c;
wire [7:0] r_c, g_c, b_c;
wire[11:0] arx,ary;

// CLK_VIDEO is clk_md/2 at a phase the PLL leaves open: hold the VDP video for two clk_md,
// loading on the clocks vdp_hclk1 changes on, so video_cond sees each value once at either phase.
reg  [7:0] vh_r, vh_g, vh_b;
reg        vh_hs, vh_vs, vh_hclk1, vh_de_h, vh_de_v, vh_intfield, vh_m2, vh_m5, vh_rs1;
reg        vh_ph, vh_h1d;
always @(posedge clk_md) begin
	vh_h1d <= vdp_hclk1;
	vh_ph <= ~vh_ph & (vh_h1d == vdp_hclk1);
	if(vh_ph) {vh_r, vh_g, vh_b, vh_hs, vh_vs, vh_hclk1, vh_de_h, vh_de_v, vh_intfield, vh_m2, vh_m5, vh_rs1}
		<= {r, g, b, hs, vs, vdp_hclk1, vdp_de_h, vdp_de_v, vdp_intfield, vdp_m2, vdp_m5, vdp_rs1};
end

video_cond video_cond
(
	.clk(CLK_VIDEO),

	.vdp_hclk1(vh_hclk1),
	.vdp_de_h(vh_de_h),
	.vdp_de_v(vh_de_v),
	.vdp_intfield(vh_intfield),
	.vdp_m2(vh_m2),
	.vdp_m5(vh_m5),
	.vdp_rs1(vh_rs1),

	.r_in(vh_r),
	.g_in(vh_g),
	.b_in(vh_b),
	.hs_in(vh_hs),
	.vs_in(vh_vs),

	.pal(PAL),
	.border_en(status[29]),
	.h40corr(status[30]),
	.blender(status[46]),

	.arx(arx),
	.ary(ary),

	.ce_pix(ce_pix),
	.interlace(interlace),
	.f1(f1),

	.r_out(r_c),
	.g_out(g_c),
	.b_out(b_c),
	.hs_out(hs_c),
	.vs_out(vs_c),
	.hbl_out(hblank_c),
	.vbl_out(vblank_c)
);

// FES: FES scales and places the picture itself, so the core gives it the
// native picture, registered on its pixel enable, and the aspect ratio, in
// place of video_mixer, video_freak and sd_interlace. Full screen is a zero
// ratio, as upstream's. The light gun's cross is drawn over it as upstream gave
// video_mixer.
assign VGA_SL = 0;
assign VGA_F1 = f1;
assign VIDEO_ARX = status[49:48] ? 13'd0 : arx;
assign VIDEO_ARY = status[49:48] ? 13'd0 : ary;

wire       lg_draw = lg_target && gun_mode && (~&status[44:43]);
reg        vid_ce;
reg  [7:0] vid_r, vid_g, vid_b;
reg        vid_hs, vid_vs, vid_de;
always @(posedge CLK_VIDEO) begin
	vid_ce <= ce_pix;
	if(ce_pix) begin
		vid_r <= lg_draw ? {8{lg_target[0]}} : r_c;
		vid_g <= lg_draw ? {8{lg_target[1]}} : g_c;
		vid_b <= lg_draw ? {8{lg_target[2]}} : b_c;
		{vid_hs, vid_vs} <= {hs_c, vs_c};
		vid_de <= ~(hblank_c | vblank_c);
	end
end
assign CE_PIXEL = vid_ce;
assign {VGA_R, VGA_G, VGA_B} = {vid_r, vid_g, vid_b};
assign {VGA_HS, VGA_VS, VGA_DE} = {vid_hs, vid_vs, vid_de};


///////////////////////////////////////////////////

audio_cond audio_cond
(
	.clk(clk_sys),
	.reset(sys_reset),
	.mute(~clk_en | dma_z80_req),

	.lpf_mode(status[15:14]),
	.fm_mode(status[11]),

	.fm_clk1(fm_clk1),
	.fm_sel23(fm_sel23),
	.MOL(MOL),
	.MOR(MOR),
	.MOL_2612(MOL_2612),
	.MOR_2612(MOR_2612),
	.PSG(PSG),

	.AUDIO_L(AUDIO_L), // FES: no CD audio to mix in
	.AUDIO_R(AUDIO_R)
);

assign AUDIO_MIX = status[58:57];


///////////////////////////////////////////////////

// FES: REGION. Upstream picks the region from the header, writes it back to the
// menu's status word (hps_io's status_set) and retunes the PLL while the
// cartridge is still loading. The FES runtime takes no status back from the
// core, and the retune stops the clocks that hps_io and the SDRAM run on. So
// the region is kept here, chosen when the header is in (every setting, a
// fixed region too), and the loader is held while the PLL retunes with the
// SDRAM idle. A changed setting takes effect with the next cartridge. The F1 to
// F3 keys, which changed the region of a running game, are gone.
reg        old_ready = 0;
reg  [1:0] region_state = 0;
reg        tune_ack_d = 0, tune_ack_d2 = 0;

reg  [1:0] region_req;
always_comb begin
	if(status[9]) region_req = status[7:6];
	else if(status[8]) region_req = ioctl_index[7:6];
	else begin
		case(status[28:27])
			0: if(hdr_u) region_req = 1;
				else if(hdr_e) region_req = 2;
				else if(hdr_j) region_req = 0;
				else region_req = 1;

			1: if(hdr_e) region_req = 2;
				else if(hdr_u) region_req = 1;
				else if(hdr_j) region_req = 0;
				else region_req = 2;

			2: if(hdr_u) region_req = 1;
				else if(hdr_j) region_req = 0;
				else if(hdr_e) region_req = 2;
				else region_req = 1;

			3: if(hdr_j) region_req = 0;
				else if(hdr_u) region_req = 1;
				else if(hdr_e) region_req = 2;
				else region_req = 0;
		endcase
	end
end

always @(posedge clk_sys) begin
	tune_ack_d  <= tune_ack;
	tune_ack_d2 <= tune_ack_d;
	old_ready   <= cart_hdr_ready;

	// held from the clock that takes the word after the header
	if(ioctl_wr & cart_download & (ioctl_addr == 'h200)) region_wait <= 1;

	case(region_state)
		0: if(~old_ready & cart_hdr_ready) begin
				region <= region_req;
				region_state <= 1;
			end
		1: if(~ioctl_wait) begin // that word is in the SDRAM
				if(region_pal != region[1]) begin
					region_pal <= region[1];
					region_state <= 2;
				end
				else region_state <= 3;
			end
		2: begin // region_pal is steady before CLK_50M sees the request
				tune_req <= ~tune_req;
				region_state <= 3;
			end
		3: if(tune_ack_d2 == tune_req) begin
				region_wait <= 0;
				region_state <= 0;
			end
	endcase
end

wire [3:0] hrgn = ioctl_data[3:0] - 4'd7;

always @(posedge clk_sys) begin
	reg old_download;
	old_download <= cart_download;

	if(~old_download && cart_download) {hdr_j,hdr_u,hdr_e} <= 0;
	if(old_download && ~cart_download) cart_hdr_ready <= 0;

	if(ioctl_wr & cart_download) begin
		if(ioctl_addr == 'h1F0) begin
			if(ioctl_data[7:0] == "J") hdr_j <= 1;
			else if(ioctl_data[7:0] == "U") hdr_u <= 1;
			else if(ioctl_data[7:0] == "E") hdr_e <= 1;
			else if(ioctl_data[7:0] >= "0" && ioctl_data[7:0] <= "9") {hdr_e, hdr_u, hdr_j} <= {ioctl_data[3], ioctl_data[2], ioctl_data[0]};
			else if(ioctl_data[7:0] >= "A" && ioctl_data[7:0] <= "F") {hdr_e, hdr_u, hdr_j} <= {      hrgn[3],       hrgn[2],       hrgn[0]};
		end
		if(ioctl_addr == 'h1F2) begin
			if(ioctl_data[7:0] == "J") hdr_j <= 1;
			else if(ioctl_data[7:0] == "U") hdr_u <= 1;
			else if(ioctl_data[7:0] == "E") hdr_e <= 1;
		end
		if(ioctl_addr == 'h1F0) begin
			if(ioctl_data[15:8] == "J") hdr_j <= 1;
			else if(ioctl_data[15:8] == "U") hdr_u <= 1;
			else if(ioctl_data[15:8] == "E") hdr_e <= 1;
		end
		if(ioctl_addr == 'h200) cart_hdr_ready <= 1;
	end
end

///////////////////////////////////////////////////

wire [11:0] joy0 = status[4] ? joystick_1[11:0] : joystick_0[11:0];
wire [11:0] joy1 = status[4] ? joystick_0[11:0] : joystick_1[11:0];

wire [6:0] md_io_port1, md_io_port2;


md_io md_io
(
	.clk(clk_sys),
	.reset(sys_reset),

	.MODE(status[5]),
	.MULTITAP(status[38:37]),

	.P1_UP(joy0[3]),
	.P1_DOWN(joy0[2]),
	.P1_LEFT(joy0[1]),
	.P1_RIGHT(joy0[0]),
	.P1_A(joy0[4]),
	.P1_B(joy0[5]),
	.P1_C(joy0[6]),
	.P1_START(joy0[7]),
	.P1_MODE(joy0[8]),
	.P1_X(joy0[9]),
	.P1_Y(joy0[10]),
	.P1_Z(joy0[11]),

	.P2_UP(joy1[3]),
	.P2_DOWN(joy1[2]),
	.P2_LEFT(joy1[1]),
	.P2_RIGHT(joy1[0]),
	.P2_A(joy1[4]),
	.P2_B(joy1[5]),
	.P2_C(joy1[6]),
	.P2_START(joy1[7]),
	.P2_MODE(joy1[8]),
	.P2_X(joy1[9]),
	.P2_Y(joy1[10]),
	.P2_Z(joy1[11]),

	.P3_UP(joystick_2[3]),
	.P3_DOWN(joystick_2[2]),
	.P3_LEFT(joystick_2[1]),
	.P3_RIGHT(joystick_2[0]),
	.P3_A(joystick_2[4]),
	.P3_B(joystick_2[5]),
	.P3_C(joystick_2[6]),
	.P3_START(joystick_2[7]),
	.P3_MODE(joystick_2[8]),
	.P3_X(joystick_2[9]),
	.P3_Y(joystick_2[10]),
	.P3_Z(joystick_2[11]),

	.P4_UP(joystick_3[3]),
	.P4_DOWN(joystick_3[2]),
	.P4_LEFT(joystick_3[1]),
	.P4_RIGHT(joystick_3[0]),
	.P4_A(joystick_3[4]),
	.P4_B(joystick_3[5]),
	.P4_C(joystick_3[6]),
	.P4_START(joystick_3[7]),
	.P4_MODE(joystick_3[8]),
	.P4_X(joystick_3[9]),
	.P4_Y(joystick_3[10]),
	.P4_Z(joystick_3[11]),

	.P5_UP(joystick_4[3]),
	.P5_DOWN(joystick_4[2]),
	.P5_LEFT(joystick_4[1]),
	.P5_RIGHT(joystick_4[0]),
	.P5_A(joystick_4[4]),
	.P5_B(joystick_4[5]),
	.P5_C(joystick_4[6]),
	.P5_START(joystick_4[7]),
	.P5_MODE(joystick_4[8]),
	.P5_X(joystick_4[9]),
	.P5_Y(joystick_4[10]),
	.P5_Z(joystick_4[11]),

	.GUN_OPT(|gun_mode),
	.GUN_TYPE(gun_type),
	.GUN_SENSOR(lg_sensor),
	.GUN_A(lg_a),
	.GUN_B(lg_b),
	.GUN_C(lg_c),
	.GUN_START(lg_start),

	.MOUSE(ps2_mouse),
	.MOUSE_OPT(status[20:18]),

	.jcart_data(jcart_data),
	.jcart_th(jcart_th),

	.port1_out(md_io_port1),
	.port1_in(PA_o  | {7{snac_port1}}),
	.port1_dir(PA_d | {7{snac_port1}}),

	.port2_out(md_io_port2),
	.port2_in(PB_o  | {7{snac_port2}}),
	.port2_dir(PB_d | {7{snac_port2}})
);


lightgun lightgun
(
	.CLK(clk_sys),
	.RESET(sys_reset),

	.MOUSE(ps2_mouse),
	.MOUSE_XY(&gun_mode),

	.JOY_X(gun_mode[0] ? joy0_x : joy1_x),
	.JOY_Y(gun_mode[0] ? joy0_y : joy1_y),
	.JOY(gun_mode[0] ? joystick_0 : joystick_1),

	.RELOAD(gun_type),

	.HDE(~hblank_c),
	.VDE(~vblank_c),
	.CE_PIX(ce_pix),
	.H40(vdp_rs1),

	.BTN_MODE(gun_btn_mode),
	.SIZE(status[44:43]),
	.SENSOR_DELAY(gun_sensor_delay),

	.TARGET(lg_target),
	.SENSOR(lg_sensor),
	.BTN_A(lg_a),
	.BTN_B(lg_b),
	.BTN_C(lg_c),
	.BTN_START(lg_start)
);

logic [6:0] SNAC_IN; // FES: logic: only variables are assigned procedurally (Quartus Pro)
logic [6:0] user_out;
assign USER_OUT = user_out;
wire [6:0] SNAC_OUT;
always_comb begin
	SNAC_IN[0]  = USER_IN[1]; //up
	SNAC_IN[1]  = USER_IN[0]; //down
	SNAC_IN[2]  = USER_IN[5]; //left
	SNAC_IN[3]  = USER_IN[3]; //right
	SNAC_IN[4]  = USER_IN[2]; //b TL
	SNAC_IN[5]  = USER_IN[6]; //c TR GPIO7
	SNAC_IN[6]  = USER_IN[4]; //  TH
	user_out[1] = SNAC_OUT[0];
	user_out[0] = SNAC_OUT[1];
	user_out[5] = SNAC_OUT[2];
	user_out[3] = SNAC_OUT[3];
	user_out[2] = SNAC_OUT[4];
	user_out[6] = SNAC_OUT[5];
	user_out[4] = SNAC_OUT[6];
end

assign snac_port1 = (status[63:62] == 1);
assign PA_i = snac_port1 ? SNAC_IN : md_io_port1;

assign snac_port2 = (status[63:62] == 2);
assign PB_i = snac_port2 ? SNAC_IN : md_io_port2;

wire snac_port3 = (status[63:62] == 3);
assign PC_i = snac_port3 ? SNAC_IN : (PC_d | PC_o);

assign SNAC_OUT = snac_port1 ? (PA_d | PA_o) : snac_port2 ? (PB_d | PB_o) : snac_port3 ? (PC_d | PC_o) : 7'h7F;

/////////////////////////  BRAM SAVE/LOAD  /////////////////////////////

wire downloading = cart_download;


reg old_downloading = 0;
reg old_change = 0;
always @(posedge clk_sys) begin
	old_downloading <= downloading;
	if(~old_downloading & downloading) bk_ena <= 0;

	//Save file always mounted in the end of downloading state.
	if(downloading && img_mounted && !img_readonly) bk_ena <= 1;

	old_change <= bk_change;
	if (~old_change & bk_change & ~OSD_STATUS) sav_pending <= 1;
	else if (bk_state) sav_pending <= 0;
end

wire bk_load    = status[16];
wire bk_save    = status[17] | (sav_pending & OSD_STATUS & status[13]);

reg old_load = 0, old_save = 0, old_ack = 0;
always @(posedge clk_sys) begin
	old_load <= bk_load;
	old_save <= bk_save;
	old_ack  <= sd_ack;

	if(~old_ack & sd_ack) {sd_rd, sd_wr} <= 0;

	if(!bk_state) begin
		if(bk_ena & ((~old_load & bk_load) | (~old_save & bk_save))) begin
			bk_state <= 1;
			bk_loading <= bk_load;
			sd_lba <= 0;
			sd_rd <=  bk_load;
			sd_wr <= ~bk_load;
		end
		if(old_downloading & ~downloading & |img_size & bk_ena) begin
			bk_state <= 1;
			bk_loading <= 1;
			sd_lba <= 0;
			sd_rd <= 1;
			sd_wr <= 0;
		end
	end else begin
		if(old_ack & ~sd_ack) begin
			if(&sd_lba[6:0]) begin
				bk_loading <= 0;
				bk_state <= 0;
			end else begin
				sd_lba <= sd_lba + 1'd1;
				sd_rd  <=  bk_loading;
				sd_wr  <= ~bk_loading;
			end
		end
	end
end


// FES: no cheats. The bus words keep the register upstream gave them after the
// cheat engine, which md_board's timing counts on.
always @(posedge clk_md) begin
	m68k_data <= m68k_bus_do;
	z80_data <= z80_bus_do;
end

endmodule
