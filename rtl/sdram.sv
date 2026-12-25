//
// sdram.v
//
// sdram controller implementation
// Copyright (c) 2018 Sorgelig
// 
// This source file is free software: you can redistribute it and/or modify 
// it under the terms of the GNU General Public License as published 
// by the Free Software Foundation, either version 3 of the License, or 
// (at your option) any later version. 
// 
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of 
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the 
// GNU General Public License for more details.
// 
// You should have received a copy of the GNU General Public License 
// along with this program.  If not, see <http://www.gnu.org/licenses/>. 
//

// FES: changed for the FES DE25 MiSTer shell (fes/README.md, "SDRAM"). The
// access is still seven clocks and the ports are upstream's; what changed:
//  - CAS latency 3: at 107 MHz the DE25's SDRAM chips allow 2 only to 100 MHz.
//  - The read word comes through the shell's fes_sdram_capture, so a read
//    completes while the next access is already under way.
//  - An explicit PRECHARGE five clocks after ACTIVE in place of auto-precharge,
//    which at this clock would start before the chips' tRAS (42 ns) is over.
//  - Initialisation waits for the PLL and issues the chips' refresh cycles.
//  - Initialisation also loads the chips' extended mode register (mobile SDRAM).
//    Without that their outputs drive with a strength the data sheet leaves open.
//  - A refresh takes nine clocks, because the chips are busy with it for tRFC
//    (80 ns), and only a cartridge access brings the next one forward.
//  - SDRAM_DQ is driven from a registered word and enable, and every register
//    with an initial value is at module scope (both for Quartus Pro).

module sdram
(

	// interface to the MT48LC16M16 chip
	inout      [15:0] SDRAM_DQ,   // 16 bit bidirectional data bus
	output reg [12:0] SDRAM_A,    // 13 bit multiplexed address bus
	output reg        SDRAM_DQML, // byte mask
	output reg        SDRAM_DQMH, // byte mask
	output reg  [1:0] SDRAM_BA,   // two banks
	output            SDRAM_nCS,  // a single chip select
	output reg        SDRAM_nWE,  // write enable
	output reg        SDRAM_nRAS, // row address select
	output reg        SDRAM_nCAS, // columns address select
	output            SDRAM_CLK,
	output            SDRAM_CKE,

	// cpu/chipset interface
	input             init,			// init signal after FPGA config to initialize RAM
	input             clk,			// sdram is accessed at up to 128MHz
	input             clk_capture,	// FES: clk's rate at the phase the read word is captured on

	input      [24:1] addr0,
	input             wrl0,
	input             wrh0,
	input      [15:0] din0,
	output     [15:0] dout0,
	input             req0,
	output reg        ack0,
	
	input      [24:1] addr1,
	input             wrl1,
	input             wrh1,
	input      [15:0] din1,
	output     [15:0] dout1,
	input             req1,
	output reg        ack1,
	
	input      [24:1] addr2,
	input             wrl2,
	input             wrh2,
	input      [15:0] din2,
	output     [15:0] dout2,
	input             req2,
	output reg        ack2
);

// FES: apart from the port list, where Quartus Pro warns about it (21774)
initial {ack0, ack1, ack2} = 0;

assign SDRAM_nCS = 0;
assign SDRAM_CKE = 1;

localparam RASCAS_DELAY   = 3'd2; // tRCD=18ns -> 2 cycles@107MHz
localparam BURST_LENGTH   = 3'd0; // 0=1, 1=2, 2=4, 3=8, 7=full page
localparam ACCESS_TYPE    = 1'd0; // 0=sequential, 1=interleaved
localparam CAS_LATENCY    = 3'd3; // 2/3 allowed
localparam OP_MODE        = 2'd0; // only 0 (standard operation) allowed
localparam NO_WRITE_BURST = 1'd1; // 0=write burst enabled, 1=only single access write

localparam MODE = { 3'b000, NO_WRITE_BURST, OP_MODE, CAS_LATENCY, ACCESS_TYPE, BURST_LENGTH}; 
localparam EXT_MODE = 13'd0; // FES: full drive strength, refresh of all banks

localparam STATE_IDLE  = 4'd0;             // state to check the requests
localparam STATE_START = STATE_IDLE+1'd1;  // state in which a new command is started
localparam STATE_CONT  = STATE_START+RASCAS_DELAY;
localparam STATE_PRE   = STATE_CONT+3'd3;  // tRAS=42ns -> 5 cycles from START; tRP=18ns -> 2 cycles to the next
localparam STATE_LAST  = STATE_PRE;        // last state in cycle
localparam STATE_RFC   = STATE_LAST+2'd2;  // FES: last state of a refresh; tRFC=80ns -> 9 cycles to the next command

localparam MODE_NORMAL = 2'b00;
localparam MODE_RESET  = 2'b01;
localparam MODE_LDM    = 2'b10;
localparam MODE_PRE    = 2'b11;

reg  [3:0] state = STATE_IDLE;
reg  [1:0] mode = MODE_RESET;
reg  [4:0] reset = 5'h1f;
reg [22:1] a;
reg [15:0] data;
reg        we;
reg  [1:0] ba = 0;
reg  [1:0] dqm;
reg        active = 0;
reg  [2:0] ram_req = 0;
wire [2:0] wr = {wrl2|wrh2,wrl1|wrh1,wrl0|wrh0};
wire       last = (state == (active ? STATE_LAST : STATE_RFC)); // FES: without an access it is a refresh or an initialisation command

reg [15:0] dout;


assign dout0 = dout;
assign dout1 = dout;
assign dout2 = dout;

reg [9:0] rfs_cnt = 0;
reg       rfs = 0, rfs2 = 0;

// init is the PLL's lock, dropped asynchronously. Hold the controller in reset
// for 1.2 ms after it: the chips want 100 us of steady clock before the first
// command, and their contents outlast the pause (a refresh is due in 64 ms).
reg  [1:0] init_sync = 2'b11;
reg [16:0] init_cnt = 0;
reg        init_hold = 1;
always @(posedge clk) begin
	init_sync <= {init_sync[0], init};
	if(init_sync[1]) begin
		init_cnt  <= 0;
		init_hold <= 1;
	end
	else begin
		init_cnt  <= init_cnt + 1'd1;
		if(&init_cnt) init_hold <= 0;
	end
end

// The request each port last started: ack follows it when the access completes.
reg [2:0] issued = 0;
wire [2:0] req  = {req2, req1, req0};
wire [2:0] ack  = {ack2, ack1, ack0};
wire [2:0] pend = (issued ^ req) & ~(issued ^ ack);

// The access on its way back. READ reaches the pins on the edge that leaves
// STATE_CONT; the shell hands its word over 4.5 clocks later (read_clock in
// fes/sdram.toml) and dout takes it on the fifth. Writes complete alike.
reg [2:0] done_1 = 0, done_2 = 0, done_3 = 0, done_4 = 0, done_5 = 0;
wire [15:0] dq_in;

fes_sdram_capture #(.FALLING(1)) dq_capture
(
	.capture_clock(clk_capture),
	.clock(clk),
	.SDRAM_DQ(SDRAM_DQ),
	.data(dq_in)
);

// access manager
always @(posedge clk) begin
	rfs_cnt <= rfs_cnt + 1'd1;
	if (rfs_cnt == 810) begin // FES: with two accesses ahead of it still 7.8 us at the PAL clock (upstream 850)
		rfs <= 1;
		rfs_cnt <= 0;
	end

	if (rfs_cnt == 405) rfs2 <= 1;
	
	if(state == STATE_IDLE && mode == MODE_NORMAL) begin
		active <= 0;
		ram_req <= 0;
		// FES: a waiting cartridge request goes before a refresh (upstream does it
		// after). The VDP's DMA takes its word 19 clocks after it asks, ready or
		// not, and behind an SVP access and a refresh the word is not there yet.
		// The refresh follows in the next slot: this port can ask again only after
		// its ack, and that comes later.
		if (rfs && !pend[1]) begin
			rfs <= 0;
			rfs2 <= 0;
			rfs_cnt <= 0;
			we <= 0;
			dqm <= 2'b00;
			state <= STATE_START;
		end
		else if (pend[0]) begin
			{ba,a} <= addr0;
			data <= din0;
			we <= wr[0];
			dqm <= wr[0] ? ~{wrh0,wrl0} : 2'b00;
			active <= 1;
			ram_req[0] <= 1;
			issued[0] <= req0;
			state <= STATE_START;
		end
		else if (pend[1]) begin
			{ba,a} <= addr1;
			data <= din1;
			we <= wr[1];
			dqm <= wr[1] ? ~{wrh1,wrl1} : 2'b00;
			active <= 1;
			ram_req[1] <= 1;
			issued[1] <= req1;
			// FES: only here (upstream: every port). Behind this port's access a
			// refresh is over before the VDP's DMA asks again, 24 clocks later.
			rfs <= rfs2;
			state <= STATE_START;
		end
		else if (pend[2]) begin
			{ba,a} <= addr2;
			data <= din2;
			we <= wr[2];
			dqm <= wr[2] ? ~{wrh2,wrl2} : 2'b00;
			active <= 1;
			ram_req[2] <= 1;
			issued[2] <= req2;
			state <= STATE_START;
		end
	end

	done_1 <= (state == STATE_CONT && mode == MODE_NORMAL) ? ram_req : 3'd0;
	done_2 <= done_1;
	done_3 <= done_2;
	done_4 <= done_3;
	done_5 <= done_4;
	if(done_5) dout <= dq_in;
	if(done_5[0]) ack0 <= issued[0];
	if(done_5[1]) ack1 <= issued[1];
	if(done_5[2]) ack2 <= issued[2];

	if(mode != MODE_NORMAL || state != STATE_IDLE || reset) begin
		state <= state + 1'd1;
		if(last) state <= STATE_IDLE;
	end

	// An access the PLL's restart cut short is still due.
	if(init_hold) begin
		{done_1, done_2, done_3, done_4, done_5} <= '0;
		issued <= ack;
		active <= 0;
		ram_req <= 0;
	end
end


// initialization 
always @(posedge clk) begin
	if(init_hold) begin
		reset <= 5'h1f;
		if(last) mode <= MODE_RESET;
	end
	else if(last) begin
		if(reset != 0) begin
			reset <= reset - 5'd1;
			if(reset == 14)     mode <= MODE_PRE;
			else if(reset == 3 || reset == 2) mode <= MODE_LDM; // FES: the mode register, then the extended one
			else                mode <= MODE_RESET;
		end
		else mode <= MODE_NORMAL;
	end
end

// reset counts 12 to 3 while mode is MODE_RESET between PRECHARGE and LOAD MODE:
// ten refresh cycles there (the chips ask for eight).
wire init_rfs = (reset <= 12 && reset >= 3);
wire init_ext = (reset == 1); // FES: the second LOAD MODE, with BA = 2

localparam CMD_NOP             = 3'b111;
localparam CMD_ACTIVE          = 3'b011;
localparam CMD_READ            = 3'b101;
localparam CMD_WRITE           = 3'b100;
localparam CMD_BURST_TERMINATE = 3'b110;
localparam CMD_PRECHARGE       = 3'b010;
localparam CMD_AUTO_REFRESH    = 3'b001;
localparam CMD_LOAD_MODE       = 3'b000;

reg [15:0] dq_out;
reg        dq_oe = 0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'hZZZZ;

// SDRAM state machines
always @(posedge clk) begin
	if(state == STATE_START) SDRAM_BA <= (mode == MODE_NORMAL) ? ba : (mode == MODE_LDM && init_ext) ? 2'b10 : 2'b00;

	dq_oe <= 0;
	{SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;
	SDRAM_A <= 0;

	if(mode == MODE_NORMAL) begin
		case(state)
			STATE_START: begin
				if(!init_hold) {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= active ? CMD_ACTIVE : CMD_AUTO_REFRESH;
				SDRAM_A <= a[13:1];
			end
			STATE_CONT: if(active) begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= we ? CMD_WRITE : CMD_READ;
				SDRAM_A <= {4'b0000, a[22:14]};
				{SDRAM_DQMH, SDRAM_DQML} <= dqm;
				dq_out <= data;
				dq_oe <= we;
			end
			STATE_PRE: if(active) begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
			end
			default:;
		endcase
	end
	else if(state == STATE_START) begin
		case(mode)
			MODE_LDM: begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_LOAD_MODE;
				SDRAM_A <= init_ext ? EXT_MODE : MODE;
			end
			MODE_PRE: begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
				SDRAM_A <= 13'b0010000000000;
			end
			default: if(init_rfs) {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
		endcase
	end
end

altddio_out
#(
	.extend_oe_disable("OFF"),
	.intended_device_family("Cyclone V"),
	.invert_output("OFF"),
	.lpm_hint("UNUSED"),
	.lpm_type("altddio_out"),
	.oe_reg("UNREGISTERED"),
	.power_up_high("OFF"),
	.width(1)
)
sdramclk_ddr
(
	.datain_h(1'b0),
	.datain_l(1'b1),
	.outclock(clk),
	.dataout(SDRAM_CLK),
	.aclr(1'b0),
	.aset(1'b0),
	.oe(1'b1),
	.outclocken(1'b1),
	.sclr(1'b0),
	.sset(1'b0)
);

endmodule
