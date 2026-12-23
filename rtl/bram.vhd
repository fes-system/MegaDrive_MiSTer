-- FES: SNES_MiSTer's bram.vhd as the FES fork of it carries it for Agilex 5
-- (fes-system/SNES_MiSTer), which this file differs from only in the byte
-- enables Mega Drive's memories need. dpram_difclk is left out: Agilex 5 has no
-- two-clock true dual port, and its one user here runs both ports on clk_md.

--------------------------------------------------------------
-- Single port Block RAM with specific size
--------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;

LIBRARY altera_mf;
USE altera_mf.altera_mf_components.all;

ENTITY spram_sz IS
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		numwords      : integer := 2**8;
		mem_init_file : string := " ";
		mem_name      : string := "MEM" -- for InSystem Memory content editor.
	);
	PORT
	(
		clock   : in  STD_LOGIC;
		address : in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data    : in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		enable  : in  STD_LOGIC := '1';
		wren    : in  STD_LOGIC := '0';
		byteena : in  STD_LOGIC_VECTOR ((data_width/8)-1 DOWNTO 0) := (others => '1');
		q       : out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs      : in  std_logic := '1'
	);
END ENTITY;

ARCHITECTURE SYN OF spram_sz IS
	signal q0 : std_logic_vector((data_width - 1) downto 0);
BEGIN
	q<= q0 when cs = '1' else (others => '1');

	altsyncram_component : altsyncram
	GENERIC MAP (
		clock_enable_input_a => "BYPASS",
		clock_enable_output_a => "BYPASS",
		intended_device_family => "Cyclone V",
		lpm_hint => "ENABLE_RUNTIME_MOD=YES,INSTANCE_NAME="&mem_name,
		lpm_type => "altsyncram",
		numwords_a => numwords,
		operation_mode => "SINGLE_PORT",
		outdata_aclr_a => "NONE",
		outdata_reg_a => "UNREGISTERED",
		power_up_uninitialized => "FALSE",
		read_during_write_mode_port_a => "OLD_DATA",  -- FES: Agilex 5 single port has no NEW_DATA mode; a read in the write clock sees the old word
		init_file => mem_init_file, 
		widthad_a => addr_width,
		width_a => data_width,
		width_byteena_a => data_width/8
	)
	PORT MAP (
		address_a => address,
		byteena_a => byteena,
		clock0 => clock,
		data_a => data,
		wren_a => wren and cs,
		q_a => q0
	);

END SYN;

-- FES: spram comes after spram_sz: Quartus Pro analyses a direct entity
-- instantiation only after the entity it names.

--------------------------------------------------------------
-- Single port Block RAM
--------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;

LIBRARY altera_mf;
USE altera_mf.altera_mf_components.all;

ENTITY spram IS
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		mem_init_file : string := " ";
		mem_name      : string := "MEM" -- for InSystem Memory content editor.
	);
	PORT
	(
		clock   : in  STD_LOGIC;
		address : in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data    : in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		enable  : in  STD_LOGIC := '1';
		wren    : in  STD_LOGIC := '0';
		byteena : in  STD_LOGIC_VECTOR ((data_width/8)-1 DOWNTO 0) := (others => '1');
		q       : out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs      : in  std_logic := '1'
	);
END spram;


ARCHITECTURE SYN OF spram IS
BEGIN
	spram_sz : entity work.spram_sz  -- FES: direct entity instantiation names 'entity' (Quartus Pro)
	generic map(addr_width, data_width, 2**addr_width, mem_init_file, mem_name)
	port map(clock,address,data,enable,wren,byteena,q,cs);
END SYN;


--------------------------------------------------------------
-- Dual port Block RAM different parameters on ports
--------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;

LIBRARY altera_mf;
USE altera_mf.altera_mf_components.all;

entity dpram_dif is
	generic (
		addr_width_a  : integer := 8;
		data_width_a  : integer := 8;
		addr_width_b  : integer := 8;
		data_width_b  : integer := 8;
		mem_init_file : string := " "
	);
	PORT
	(
		clock			: in  STD_LOGIC;
		
		address_a	: in  STD_LOGIC_VECTOR (addr_width_a-1 DOWNTO 0);
		data_a		: in  STD_LOGIC_VECTOR (data_width_a-1 DOWNTO 0) := (others => '0');
		byteena_a   : in  STD_LOGIC_VECTOR ((data_width_a/8)-1 DOWNTO 0) := (others => '1');  -- same widths only
		enable_a		: in  STD_LOGIC := '1';
		wren_a		: in  STD_LOGIC := '0';
		q_a			: out STD_LOGIC_VECTOR (data_width_a-1 DOWNTO 0);
		cs_a        : in  std_logic := '1';

		address_b	: in  STD_LOGIC_VECTOR (addr_width_b-1 DOWNTO 0) := (others => '0');
		data_b		: in  STD_LOGIC_VECTOR (data_width_b-1 DOWNTO 0) := (others => '0');
		byteena_b   : in  STD_LOGIC_VECTOR ((data_width_b/8)-1 DOWNTO 0) := (others => '1');  -- same widths only
		enable_b		: in  STD_LOGIC := '1';
		wren_b		: in  STD_LOGIC := '0';
		q_b			: out STD_LOGIC_VECTOR (data_width_b-1 DOWNTO 0);
		cs_b        : in  std_logic := '1'
	);
end entity;


ARCHITECTURE SYN OF dpram_dif IS

	signal q0 : std_logic_vector((data_width_a - 1) downto 0);
	signal q1 : std_logic_vector((data_width_b - 1) downto 0);

BEGIN
	q_a<= q0 when cs_a = '1' else (others => '1');
	q_b<= q1 when cs_b = '1' else (others => '1');

	same_width : if data_width_a = data_width_b generate
		altsyncram_component : altsyncram
		GENERIC MAP (
			address_reg_b => "CLOCK0",  -- FES: one clock (Agilex 5 has no two-clock true dual port)
			byteena_reg_b => "CLOCK0",  -- FES
			clock_enable_input_a => "BYPASS",  -- FES: no instance drives enable_a or enable_b
			clock_enable_input_b => "BYPASS",  -- FES
			clock_enable_output_a => "BYPASS",
			clock_enable_output_b => "BYPASS",
			indata_reg_b => "CLOCK0",  -- FES
			intended_device_family => "Cyclone V",
			lpm_type => "altsyncram",
			numwords_a => 2**addr_width_a,
			numwords_b => 2**addr_width_b,
			operation_mode => "BIDIR_DUAL_PORT",
			outdata_aclr_a => "NONE",
			outdata_aclr_b => "NONE",
			outdata_reg_a => "UNREGISTERED",
			outdata_reg_b => "UNREGISTERED",
			power_up_uninitialized => "FALSE",
			read_during_write_mode_port_a => "NEW_DATA_WITH_NBE_READ",  -- FES: Agilex 5 has no NO_NBE_READ; the bytes a write leaves out read their old value
			read_during_write_mode_port_b => "NEW_DATA_WITH_NBE_READ",  -- FES
			init_file => mem_init_file, 
			widthad_a => addr_width_a,
			widthad_b => addr_width_b,
			width_a => data_width_a,
			width_b => data_width_b,
			width_byteena_a => data_width_a/8,
			width_byteena_b => data_width_b/8,
			wrcontrol_wraddress_reg_b => "CLOCK0"  -- FES
		)
		PORT MAP (
			address_a => address_a,
			address_b => address_b,
			byteena_a => byteena_a,
			byteena_b => byteena_b,
			clock0 => clock,
			clock1 => '1',  -- FES: both ports run on clock0
			data_a => data_a,
			data_b => data_b,
			wren_a => wren_a and cs_a,
			wren_b => wren_b and cs_b,
			q_a => q0,
			q_b => q1
		);

	end generate;

	-- FES: Agilex 5's true dual port has one width on both ports. Upstream's
	-- mixed widths here (the cartridge RAM, 8/16) are port b twice port a's width with one address bit fewer, so two port-a-wide
	-- halves stand in: port b reads and writes both, port a the half its
	-- address bit 0 picks (low address in the low half, as altsyncram's
	-- mixed widths), and its q follows the half registered with its address.
	double_width : if data_width_b = 2*data_width_a generate
		signal q_a_lo, q_a_hi : std_logic_vector((data_width_a - 1) downto 0);
		signal a0_reg : std_logic := '0';
	begin
		assert addr_width_a = addr_width_b + 1 report "dpram_dif: port a must have one address bit more" severity failure;
		assert mem_init_file = " " report "dpram_dif: no init file with mixed widths" severity failure;
		process (clock)
		begin
			if rising_edge(clock) then
				a0_reg <= address_a(0);
			end if;
		end process;
		q0 <= q_a_hi when a0_reg = '1' else q_a_lo;

			ram_lo : altsyncram
			GENERIC MAP (
				address_reg_b => "CLOCK0",  -- FES: one clock (Agilex 5 has no two-clock true dual port)
				byteena_reg_b => "CLOCK0",  -- FES
				clock_enable_input_a => "BYPASS",  -- FES: no instance drives enable_a or enable_b
				clock_enable_input_b => "BYPASS",  -- FES
				clock_enable_output_a => "BYPASS",
				clock_enable_output_b => "BYPASS",
				indata_reg_b => "CLOCK0",  -- FES
				intended_device_family => "Cyclone V",
				lpm_type => "altsyncram",
				numwords_a => 2**addr_width_b,
				numwords_b => 2**addr_width_b,
				operation_mode => "BIDIR_DUAL_PORT",
				outdata_aclr_a => "NONE",
				outdata_aclr_b => "NONE",
				outdata_reg_a => "UNREGISTERED",
				outdata_reg_b => "UNREGISTERED",
				power_up_uninitialized => "FALSE",
				read_during_write_mode_port_a => "NEW_DATA_WITH_NBE_READ",  -- FES: Agilex 5 has no NO_NBE_READ; the bytes a write leaves out read their old value
				read_during_write_mode_port_b => "NEW_DATA_WITH_NBE_READ",  -- FES
				init_file => mem_init_file, 
				widthad_a => addr_width_b,
				widthad_b => addr_width_b,
				width_a => data_width_a,
				width_b => data_width_a,
				width_byteena_a => 1,
				width_byteena_b => 1,
				wrcontrol_wraddress_reg_b => "CLOCK0"  -- FES
			)
			PORT MAP (
				address_a => address_a(addr_width_a-1 downto 1),
				address_b => address_b,
				clock0 => clock,
				clock1 => '1',  -- FES: both ports run on clock0
				data_a => data_a,
				data_b => data_b(data_width_a-1 downto 0),
				wren_a => wren_a and cs_a and not address_a(0),
				wren_b => wren_b and cs_b,
				q_a => q_a_lo,
				q_b => q1(data_width_a-1 downto 0)
			);


			ram_hi : altsyncram
			GENERIC MAP (
				address_reg_b => "CLOCK0",  -- FES: one clock (Agilex 5 has no two-clock true dual port)
				byteena_reg_b => "CLOCK0",  -- FES
				clock_enable_input_a => "BYPASS",  -- FES: no instance drives enable_a or enable_b
				clock_enable_input_b => "BYPASS",  -- FES
				clock_enable_output_a => "BYPASS",
				clock_enable_output_b => "BYPASS",
				indata_reg_b => "CLOCK0",  -- FES
				intended_device_family => "Cyclone V",
				lpm_type => "altsyncram",
				numwords_a => 2**addr_width_b,
				numwords_b => 2**addr_width_b,
				operation_mode => "BIDIR_DUAL_PORT",
				outdata_aclr_a => "NONE",
				outdata_aclr_b => "NONE",
				outdata_reg_a => "UNREGISTERED",
				outdata_reg_b => "UNREGISTERED",
				power_up_uninitialized => "FALSE",
				read_during_write_mode_port_a => "NEW_DATA_WITH_NBE_READ",  -- FES: Agilex 5 has no NO_NBE_READ; the bytes a write leaves out read their old value
				read_during_write_mode_port_b => "NEW_DATA_WITH_NBE_READ",  -- FES
				init_file => mem_init_file, 
				widthad_a => addr_width_b,
				widthad_b => addr_width_b,
				width_a => data_width_a,
				width_b => data_width_a,
				width_byteena_a => 1,
				width_byteena_b => 1,
				wrcontrol_wraddress_reg_b => "CLOCK0"  -- FES
			)
			PORT MAP (
				address_a => address_a(addr_width_a-1 downto 1),
				address_b => address_b,
				clock0 => clock,
				clock1 => '1',  -- FES: both ports run on clock0
				data_a => data_a,
				data_b => data_b(data_width_a*2-1 downto data_width_a*1),
				wren_a => wren_a and cs_a and address_a(0),
				wren_b => wren_b and cs_b,
				q_a => q_a_hi,
				q_b => q1(data_width_a*2-1 downto data_width_a*1)
			);

	end generate;

END SYN;


-- FES: dpram comes after dpram_dif (Quartus Pro analyses the entity first).

--------------------------------------------------------------
-- Dual port Block RAM same parameters on both ports
--------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;

LIBRARY altera_mf;
USE altera_mf.altera_mf_components.all;

entity dpram is
	generic (
		addr_width    : integer := 8;
		data_width    : integer := 8;
		mem_init_file : string := " "
	);
	PORT
	(
		clock			: in  STD_LOGIC;

		address_a	: in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0);
		data_a		: in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		byteena_a   : in  STD_LOGIC_VECTOR ((data_width/8)-1 DOWNTO 0) := (others => '1');
		enable_a		: in  STD_LOGIC := '1';
		wren_a		: in  STD_LOGIC := '0';
		q_a			: out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs_a        : in  std_logic := '1';

		address_b	: in  STD_LOGIC_VECTOR (addr_width-1 DOWNTO 0) := (others => '0');
		data_b		: in  STD_LOGIC_VECTOR (data_width-1 DOWNTO 0) := (others => '0');
		byteena_b   : in  STD_LOGIC_VECTOR ((data_width/8)-1 DOWNTO 0) := (others => '1');
		enable_b		: in  STD_LOGIC := '1';
		wren_b		: in  STD_LOGIC := '0';
		q_b			: out STD_LOGIC_VECTOR (data_width-1 DOWNTO 0);
		cs_b        : in  std_logic := '1'
	);
end entity;


ARCHITECTURE SYN OF dpram IS
BEGIN
	-- FES: direct entity instantiation names 'entity' (Quartus Pro)
	ram : entity work.dpram_dif generic map(addr_width,data_width,addr_width,data_width,mem_init_file)
	port map(clock,address_a,data_a,byteena_a,enable_a,wren_a,q_a,cs_a,address_b,data_b,byteena_b,enable_b,wren_b,q_b,cs_b);
END SYN;
