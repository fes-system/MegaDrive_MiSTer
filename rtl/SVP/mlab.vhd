-- FES: Mega Drive for the FES DE25 MiSTer shell (fes-system/MegaDrive_MiSTer, branch fes).
-- Copyright (C) 2026 the FES contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- FES: upstream's mlab wraps altdpram, which Quartus Pro does not offer on
-- Agilex 5. This is the same memory written to be inferred: the write port
-- registers its address, data and enable on clock, and the read port is
-- combinational from rdaddress (upstream's unregistered rdaddress and q).
-- A read of the word being written sees the old word until the clock edge
-- (upstream: CONSTRAINED_DONT_CARE).

LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;

ENTITY mlab IS
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8
	);
	PORT
	(
		clock   		: in  STD_LOGIC;
		rdaddress 	: in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		wraddress 	: in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data			: in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		wren    		: in  STD_LOGIC := '0';
		q       		: out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs      		: in  std_logic := '1'
	);
END ENTITY;

ARCHITECTURE SYN OF mlab IS
	type mem_t is array (0 to 2**addr_width-1) of std_logic_vector(data_width-1 downto 0);
	signal mem : mem_t;
	attribute ramstyle : string;
	attribute ramstyle of mem : signal is "MLAB, no_rw_check";
BEGIN
	process (clock)
	begin
		if rising_edge(clock) then
			if wren = '1' then
				mem(to_integer(unsigned(wraddress))) <= data;
			end if;
		end if;
	end process;

	q <= mem(to_integer(unsigned(rdaddress))) when cs = '1' else (others => '1');
END SYN;
