# FES port

This fork builds Mega Drive for the FES DE25 against the FES MiSTer shell
(fes-system/fes ADR 0011). Upstream: https://github.com/MiSTer-devel/MegaDrive_MiSTer.
The `main` branch mirrors upstream; port work is on `fes`. Port files live
under `fes/`; every edit to an upstream file is marked `FES:` with its reason.

## SDRAM

`rtl/sdram.sv` runs at the core's own clock, 107.4 MHz (NTSC) or 106.4 MHz
(PAL). The DE25's SDRAM chips allow CAS latency 2 only to 100 MHz, so it reads
at 3, and it takes the word through the shell's `fes_sdram_capture` on a fourth
PLL output (`rtl/pll.v`, `fes/sdram.toml`), because registers on the
controller's own clock cannot take it at this rate.

- An access is still seven clocks and starts as often as upstream's. A read's
  word arrives two clocks (19 ns) later, while the next access is under way.
- Each bank is closed by a PRECHARGE of its own, five clocks after ACTIVE.
  Upstream's auto-precharge would start before the chips' tRAS is over.
- Initialisation waits 1.2 ms after the PLL locks and issues ten refresh cycles.
  Refresh comes every 7.7 us (upstream 7.9 us, more than the chips' 7.8 at the
  PAL clock).

## Region and the PLL

Upstream picks the region from the cartridge header, writes it back to the
menu's status word and retunes the PLL while the cartridge loads. The FES
runtime takes no status back from the core, and the retune stops the clocks the
loader and the SDRAM run on. `MegaDrive.sv` keeps the region itself: it chooses
once the header is in, holds the loader, lets the SDRAM finish, retunes, and
goes on once the PLL has locked and the SDRAM is ready. This also covers a fixed
region. A changed Region, Auto Region or Priority setting takes effect with the
next cartridge. The F1 to F3 keys, which changed a running game's region, are
gone. `fes/pll_reconfig_profiles.json` gives the shell the two clock sets.

## Left out

- **Master System mode**, with its FM chip (`rtl/VM2413`, whose terms forbid
  commercial use), its boot image (`rtl/mboot.mif`, no licence stated) and its
  multitap. Mega Drive cartridges only.
- **MD+** (`hps_ext.sv`, `rtl/md_plus.sv`, `rtl/mdp_audio.sv`), the **Saturn
  keyboard** and **cheats** (`rtl/cheatcodes.sv`): no licence stated. The bus
  words keep the register they had after the cheat engine.
- **Scandoubler, effects, crop and scale.** FES places the picture itself, so
  the core gives the shell its native picture and aspect ratio, with no
  `video_mixer`, `video_freak` or `sd_interlace`. `rtl/video_cond.sv` does the
  work of `sys/video_cleaner.sv`, which the shell does not supply.

## Replaced

- `rtl/eeprom_24c.sv` in place of `rtl/EEPROM_24CXX.sv`, and `rtl/vram_ip.sv` in
  place of `rtl/ram_md.v`, which state no licence.
- `rtl/bram.vhd` is the Agilex 5 version from fes-system/SNES_MiSTer with byte
  enables added: one clock for both ports of a true dual port, and two halves
  for a port twice the other's width. The TMSS ROM's loader port moves to
  `clk_md`.
- `rtl/SVP/mlab.vhd` is plain VHDL: Agilex 5 has no `altdpram`.

## Quartus Pro

The DE25's toolchain is stricter than Quartus Standard. Nets and variables are
declared before their first use; only variables are assigned procedurally;
registers with an initial value are at module scope (one declared in an always
block is loaded again on every clock); VHDL files come after the ones they use.
The 68000's microcode is named from the project folder, as `.mem`, a type the
shell stages, and `md_board.v` sets its own build options, because the shell
does not read `MegaDrive.qsf`'s macros. `MegaDrive.sdc` keeps only the derives;
the core's constraints are in `fes/port.sdc`.

## Checked in simulation

With Verilator: the controller against a model of the SDRAM chips that checks
every command's timing; the EEPROM against upstream's, bit for bit; and the
whole core (SVP left out) starting a small test ROM, which sums ROM words
through the 68000, copies them to VRAM by DMA, sums them again and reads the
region, in NTSC and PAL.
