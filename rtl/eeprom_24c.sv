// FES: Mega Drive for the FES DE25 MiSTer shell (fes-system/MegaDrive_MiSTer, branch fes).
// Copyright (C) 2026 the FES contributors
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The two-wire serial EEPROMs Mega Drive cartridges save to, written from the
// chips' published protocol in place of upstream's EEPROM_24CXX.sv, which states no
// licence. The cells are in the cartridge's save RAM.
//
//   mode 0  X24C01: START, {word address[6:0], R/W}, data
//   mode 1  24C01 to 24C16: START, {1010, block[2:0], R/W}, word address, data
//   mode 2  24C65: START, {1010, chip[2:0], R/W}, two address bytes, data
//
// mask is the chip's last address. A read continues from the last address, one
// byte per acknowledge, and wraps at the end of the chip. Bytes are written as
// they are acknowledged, not at STOP, and an address past the end of a page
// goes on into the next one: the cartridge does not say which maker's chip,
// and so which page size, it carries. The control byte's 1010 is not checked.

module eeprom_24c
(
	input             clk,
	input             rst,

	input       [1:0] mode,
	input      [12:0] mask,

	input             scl,
	input             sda_i,
	output reg        sda_o, // 0 pulls the line low

	// save RAM: ram_q is ram_addr's byte a clock later
	output     [12:0] ram_addr,
	output reg  [7:0] ram_d,
	output reg        ram_wr,
	input       [7:0] ram_q
);

initial {sda_o, ram_wr} = 2'b10;

// The cartridge port's writes last several clocks: take a level of the two
// lines once it has held for four, both lines together, so that a write that
// moves both still moves them at once.
reg [1:0] pins_d = 2'b11, pins = 2'b11, pins_old = 2'b11;
reg [1:0] still = 0;
always @(posedge clk) begin
	pins_d <= {scl, sda_i};
	if(pins_d != {scl, sda_i}) still <= 0;
	else if(~&still) still <= still + 1'd1;
	if(&still) pins <= pins_d;
	pins_old <= pins;

	if(rst) begin
		pins     <= 2'b11;
		pins_old <= 2'b11;
	end
end

wire sda      = pins[0];
wire scl_rise = pins[1] & ~pins_old[1];
wire scl_fall = ~pins[1] & pins_old[1];
wire scl_high = pins[1] & pins_old[1];
wire start    = scl_high & pins_old[0] & ~sda;
wire stop     = scl_high & ~pins_old[0] & sda;

localparam IDLE    = 3'd0; // until the next START
localparam CONTROL = 3'd1;
localparam ADDR_HI = 3'd2;
localparam ADDR_LO = 3'd3;
localparam WRITE   = 3'd4;
localparam READ    = 3'd5;

reg  [2:0] state = IDLE;
reg        first = 0;     // the clock low that follows START carries no bit
reg        sending = 0;   // this byte is ours, and its acknowledge the host's
reg  [3:0] bit_cnt = 0;   // 0-7: a byte, top bit first; 8: its acknowledge
reg  [7:0] shift;
reg [12:0] addr = 0;

assign ram_addr = addr & mask;

always @(posedge clk) begin
	ram_wr <= 0;
	if(ram_wr) addr <= addr + 1'd1;

	if(start) begin
		state   <= CONTROL;
		first   <= 1;
		sending <= 0;
		bit_cnt <= 0;
		sda_o   <= 1;
	end
	else if(stop) begin
		state <= IDLE;
		sda_o <= 1;
	end
	else if(state != IDLE) begin
		if(scl_rise) begin
			if(~sending) begin
				if(~bit_cnt[3]) shift <= {shift[6:0], sda};
			end
			else if(bit_cnt[3] & sda) state <= IDLE; // the host has read enough
		end

		if(scl_fall) begin
			first <= 0;
			if(first) begin end
			else if(bit_cnt[3]) begin
				// end of the acknowledge
				bit_cnt <= 0;
				sda_o   <= 1;
				if(state == READ) begin
					{sda_o, shift} <= {ram_q, 1'b1};
					sending <= 1;
				end
			end
			else if(bit_cnt == 7) begin
				// end of a byte
				bit_cnt <= 8;
				sda_o   <= sending;
				case(state)
					CONTROL: begin
						if(mode == 0) begin
							addr  <= {6'd0, shift[7:1]};
							state <= shift[0] ? READ : WRITE;
						end
						else begin
							if(mode == 1) addr[10:8] <= shift[3:1];
							state <= shift[0] ? READ : (mode == 1) ? ADDR_LO : ADDR_HI;
						end
					end
					ADDR_HI: begin
						addr[12:8] <= shift[4:0];
						state <= ADDR_LO;
					end
					ADDR_LO: begin
						addr[7:0] <= shift;
						state <= WRITE;
					end
					WRITE: begin
						ram_d  <= shift;
						ram_wr <= 1;
					end
					READ: addr <= addr + 1'd1;
					default:;
				endcase
			end
			else begin
				bit_cnt <= bit_cnt + 1'd1;
				if(sending) {sda_o, shift} <= {shift, 1'b1};
			end
		end
	end

	if(rst) begin
		state  <= IDLE;
		addr   <= 0;
		sda_o  <= 1;
		ram_wr <= 0;
	end
end

endmodule
