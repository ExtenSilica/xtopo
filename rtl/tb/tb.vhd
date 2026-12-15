-- Plays the host trace against the CFU. Every op must present valid
-- on the cycle after start. Three idle clocks before the next start
-- match the shortest gap on this CPU (the wait cycle that sees done,
-- dispatch, execute). The assertion below fails if two starts land on
-- consecutive clocks: that is the case the EBR premise does not allow,
-- and the CFU holds the second operation instead of using a stale word.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

entity tb is
  generic (vec : string := "vectors.txt");
end entity;

architecture sim of tb is
  signal clk, rstn, start, valid : std_ulogic := '0';
  signal inst, rs1, rs2, rs3, result : std_ulogic_vector(31 downto 0) := (others => '0');
  signal start_d : std_ulogic := '0';
begin
  clk <= not clk after 5 ns;

  uut: entity work.neorv32_cpu_alu_cfu
    port map (
      clk_i => clk, rstn_i => rstn, start_i => start, inst_i => inst,
      rs1_i => rs1, rs2_i => rs2, rs3_i => rs3,
      result_o => result, valid_o => valid
    );

  run: process
    file f : text;
    variable l : line;
    variable lno : integer := 0;
    variable op : string(1 to 1);
    variable a, b : std_ulogic_vector(31 downto 0);
    variable funct : std_ulogic_vector(2 downto 0);
    variable good : boolean;
    variable seen_g : integer := 0;
  begin
    rstn <= '0';
    start <= '0';
    wait for 40 ns;
    rstn <= '1';
    wait until rising_edge(clk);
    file_open(f, vec, read_mode);
    while not endfile(f) loop
      readline(f, l);
      lno := lno + 1;
      if l'length = 0 or l.all(1) = '#' then
        next;
      end if;
      read(l, op);
      if op = "E" then
        funct := "011";
        a := (others => '0');
        b := (others => '0');
      elsif op = "B" then
        report "tp.bits is not in this version, line " & integer'image(lno) severity failure;
      elsif op = "C" or op = "P" or op = "G" then
        hread(l, a);
        hread(l, b);
        if op = "C" then
          funct := "000";
        elsif op = "P" then
          funct := "001";
        elsif op = "B" then
          funct := "010";
        else
          funct := "100";
        end if;
      else
        report "bad op at line " & integer'image(lno) severity failure;
      end if;
      inst <= "0000000" & "00000" & "00000" & funct & "00000" & "0001011";
      rs1 <= a;
      rs2 <= b;
      start <= '1';
      wait until rising_edge(clk);
      wait for 1 ns;
      if valid /= '1' then
        report "valid not set one cycle after start, line " & integer'image(lno) severity failure;
      end if;
      if op = "G" and result /= b then
        report "get mismatch line " & integer'image(lno)
          & " got " & to_hstring(result) & " exp " & to_hstring(b) severity failure;
      end if;
      if op = "G" then
        seen_g := seen_g + 1;
      end if;
      start <= '0';
      wait until rising_edge(clk);
      wait until rising_edge(clk);
      wait until rising_edge(clk);
      wait for 1 ns;
    end loop;
    file_close(f);
    if seen_g = 0 then
      report "no results checked" severity failure;
    end if;
    report "CFU trace ok, gets " & integer'image(seen_g) severity note;
    finish(0);
  end process;

  -- Fails if two CFU operations are started on consecutive clocks.
  gap: process(rstn, clk)
  begin
    if rstn = '0' then
      start_d <= '0';
    elsif rising_edge(clk) then
      if (start = '1') and (start_d = '1') then
        report "two CFU operations arrived on consecutive cycles" severity failure;
      end if;
      start_d <= start;
    end if;
  end process;
end architecture;
