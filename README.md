**This is the [FES](https://github.com/fes-system/fes) version, for the DE25-Nano.** It builds the Mega Drive as `mister.megadrive`, from [MiSTer-devel/MegaDrive_MiSTer](https://github.com/MiSTer-devel/MegaDrive_MiSTer). The work is on the `fes` branch.

What FES changed:

- A new SDRAM controller for the DE25's memory chips, which also keeps the SVP (*Virtua Racing*) and DMA fed.
- The region is chosen while the cartridge loads. A changed region setting takes effect with the next cartridge.
- The cartridge EEPROM and video RAM parts are our own. Upstream's state no licence.
- The pad's buttons are where the real console's pad has them.
- FES scales and places the picture itself, so the menu has no scaler, crop or scandoubler options.
- No Master System mode, MD+, Saturn keyboard or cheats.

Every change, with its reason, is in [fes/README.md](fes/README.md). Games tested on FES are listed at [fes-system.org](https://fes-system.org/cores/).

The rest of this page is upstream's and describes the MiSTer build. Its installation steps and some of its features don't apply to FES.

---

# Nuked-MD port for MiSTer

![nukedmd_logo](rtl/nuked-md/nukedmd_logo.png)

[Original Nuked-MD repository](https://github.com/nukeykt/Nuked-MD-FPGA)

## Installing
copy rbf to root of SD card. Put some ROMs (.BIN/.GEN/.MD/.SMS) into MegaDrive folder


## Hot Keys
* F1 - reset to JP(NTSC) region
* F2 - reset to US(NTSC) region
* F3 - reset to EU(PAL)  region


## Auto Region option (Megadrive/Genesis carts only)
There are 2 versions of region detection:

1) File name extension:

* BIN -> JP
* GEN -> US
* MD  -> EU

2) Header. It may not always work as not all ROMs follow the rule, especially in European region.
The header may include several regions - the correct one will be selected depending on priority option.


## Sega Master System

Core supports SMS carts with the same compatibility level as original MegaDrive hardware. Not all SMS carts are compatible with MD hardware.


## Additional features

* Multitaps: 4-way, Team player, J-Cart
* SVP chip (Virtua Racing)
* Audio Filters for Model 1, Model 2, Minimal, No Filter.
* Option to choose between YM2612 and YM3438 (changes Ladder Effect behavior).
* FM chip for SMS carts.
* Composite Blending, smooth dithering patterns in games.
* Border/Borderless modes.
* Support many popular mappers.
