-- Two CFU starts on consecutive clocks. The trace testbench forbids
-- that pattern. Here the second start is held, and the counts are
-- checked against the host formulas. The second row's last group reads
-- EBR word 1; accepting it on the clock that changes the address would
-- use word 0 and drop the eight vertical pairs.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_stall is
end entity;

architecture sim of tb_stall is
  signal clk, rstn, start, valid : std_ulogic := '0';
  signal inst, rs1, rs2, rs3, result : std_ulogic_vector(31 downto 0) := (others => '0');

  procedure tick(signal c : in std_ulogic) is
  begin
    wait until rising_edge(c);
    wait for 1 ns;
  end procedure;
begin
  clk <= not clk after 5 ns;

  uut: entity work.neorv32_cpu_alu_cfu
    port map (
      clk_i => clk, rstn_i => rstn, start_i => start, inst_i => inst,
      rs1_i => rs1, rs2_i => rs2, rs3_i => rs3,
      result_o => result, valid_o => valid
    );

  run: process
    variable got : std_ulogic_vector(31 downto 0);
    variable gn, geh, gev, gf, chi, per : integer;
  begin
    rstn <= '0';
    start <= '0';
    wait for 40 ns;
    rstn <= '1';
    tick(clk);

    -- cfg width=72, threshold=128
    inst <= "0000000" & "00000" & "00000" & "000" & "00000" & "0001011";
    rs1 <= x"00000048";
    rs2 <= x"00000080";
    start <= '1';
    tick(clk);
    if valid /= '1' then
      report "cfg valid" severity failure;
    end if;
    start <= '0';
    tick(clk);
    tick(clk);
    tick(clk);

    inst <= "0000000" & "00000" & "00000" & "001" & "00000" & "0001011";
    rs2 <= x"00000000";
    rs1 <= x"00000000";
    for i in 1 to 8 loop
      start <= '1';
      tick(clk);
      if valid /= '1' then
        report "row1 zero px8 valid" severity failure;
      end if;
      start <= '0';
      tick(clk);
      tick(clk);
      tick(clk);
    end loop;

    rs1 <= x"FFFFFFFF";
    rs2 <= x"FFFFFFFF";
    start <= '1';
    tick(clk);
    if valid /= '1' then
      report "row1 tail valid" severity failure;
    end if;
    start <= '0';
    tick(clk);
    tick(clk);
    tick(clk);

    inst(14 downto 12) <= "011";
    rs1 <= (others => '0');
    rs2 <= (others => '0');
    start <= '1';
    tick(clk);
    if valid /= '1' then
      report "eol valid" severity failure;
    end if;
    start <= '0';
    tick(clk);
    tick(clk);
    tick(clk);

    inst(14 downto 12) <= "001";
    rs1 <= x"FFFFFFFF";
    rs2 <= x"FFFFFFFF";
    for i in 1 to 7 loop
      start <= '1';
      tick(clk);
      if valid /= '1' then
        report "row2 px8 valid" severity failure;
      end if;
      start <= '0';
      tick(clk);
      tick(clk);
      tick(clk);
    end loop;

    -- Eighth group closes the EBR word. The ninth starts on the next clock.
    start <= '1';
    tick(clk);
    if valid /= '1' then
      report "word-closing px8 valid" severity failure;
    end if;
    tick(clk);
    if valid /= '0' then
      report "consecutive px8 was accepted on the EBR cycle" severity failure;
    end if;
    start <= '0';
    for i in 1 to 8 loop
      exit when valid = '1';
      tick(clk);
    end loop;
    if valid /= '1' then
      report "held px8 never completed" severity failure;
    end if;
    tick(clk);
    tick(clk);
    tick(clk);

    inst(14 downto 12) <= "011";
    start <= '1';
    tick(clk);
    if valid /= '1' then
      report "eol2 valid" severity failure;
    end if;
    start <= '0';
    tick(clk);
    tick(clk);
    tick(clk);

    inst(14 downto 12) <= "100";
    gn := 0;
    geh := 0;
    gev := 0;
    gf := 0;
    for sel in 0 to 3 loop
      rs1 <= std_ulogic_vector(to_unsigned(sel, 32));
      start <= '1';
      tick(clk);
      if valid /= '1' then
        report "get valid" severity failure;
      end if;
      got := result;
      start <= '0';
      tick(clk);
      tick(clk);
      tick(clk);
      if sel = 0 and got /= x"00000050" then
        report "n got " & to_hstring(got) severity failure;
      elsif sel = 1 and got /= x"0000004E" then
        report "eh got " & to_hstring(got) severity failure;
      elsif sel = 2 and got /= x"00000008" then
        report "ev got " & to_hstring(got) severity failure;
      elsif sel = 3 and got /= x"00000007" then
        report "f got " & to_hstring(got) severity failure;
      end if;
      if sel = 0 then
        gn := to_integer(unsigned(got));
      elsif sel = 1 then
        geh := to_integer(unsigned(got));
      elsif sel = 2 then
        gev := to_integer(unsigned(got));
      else
        gf := to_integer(unsigned(got));
      end if;
    end loop;
    -- Chi and the perimeter are not CFU results.
    chi := gn - geh - gev + gf;
    per := 4 * gn - 2 * (geh + gev);
    if chi /= 1 or per /= 148 then
      report "software chi/per" severity failure;
    end if;

    report "CFU stall ok" severity note;
    finish(0);
  end process;
end architecture;
