// FES: Mega Drive for the FES DE25 MiSTer shell (fes-system/MegaDrive_MiSTer, branch fes).
// Copyright (C) 2026 the FES contributors
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The memory rtl/nuked-md/vram.v names: 256 rows of 32 bytes, each with its own
// write enable, on rtl/bram.vhd's single port. In place of upstream's ram_md.v,
// which states no licence.
module vram_ip
(
	input          clock,
	input    [7:0] address,
	input   [31:0] byteena,
	input  [255:0] data,
	input          wren,
	output [255:0] q
);

spram #(.addr_width(8), .data_width(256)) rows
(
	.clock(clock),
	.address(address),
	.data(data),
	.byteena(byteena),
	.wren(wren),
	.q(q)
);

endmodule
