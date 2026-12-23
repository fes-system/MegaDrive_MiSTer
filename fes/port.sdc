# Mega Drive (fes-system/MegaDrive_MiSTer, branch fes), built as
# mister.megadrive. Upstream's MegaDrive.sdc, reviewed for the DE25 MiSTer
# shell, which builds the core's PLL as a cascade whose HVIO IOPLL pll_cfg
# retunes between NTSC and PAL.
#
# clk_sys (outclk_0) and the picture clock (outclk_2) run at half the rate of
# clk_md and clk_ram (outclk_1), from the same VCO in both settings, so every
# path between them is timed as it is.

# The PSG filter's integrators load only on ce_flt, a 7 MHz enable on clk_sys
# (at least seven of its clocks apart), as upstream's multicycle says.
set md_psg_iir [get_registers -nowarn "${base}|emu|audio_cond|psg_iir|*"]
set md_psg_int [get_registers -nowarn "${base}|emu|audio_cond|psg_iir|*intreg*"]
if {[get_collection_size $md_psg_int] == 0} {error "mister.megadrive PSG filter changed"}
set_multicycle_path -from $md_psg_iir -to $md_psg_int -setup 2
set_multicycle_path -from $md_psg_iir -to $md_psg_int -hold 1

# The retune handshake between clk_sys and CLK_50M (REGION in MegaDrive.sv):
# the first register of each two-register synchroniser. region_pal is set a
# clock before the request that has it read.
foreach md_sync {pald tune_req_d lock_d tune_ack_d} {
    set md_reg [get_registers -nowarn "${base}|emu|${md_sync}"]
    if {[get_collection_size $md_reg] != 1} {error "mister.megadrive retune synchroniser $md_sync changed"}
    set_false_path -to $md_reg
}
