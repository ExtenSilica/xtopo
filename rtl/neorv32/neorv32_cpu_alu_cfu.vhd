-- Xtopo CFU. Custom-0, funct7 = 0.
--   funct3 000 tp.cfg   rs1 = width in pixels (clamped at 1024), rs2 = threshold.
--                       Clears the counters and the column. The mask of the
--                       last group of a row is computed here, once:
--                       width mod 8, or every bit when that remainder is 0.
--   funct3 001 tp.px8   rs1, rs2 = eight grayscale pixels, first pixel in rs1(7:0).
--                       Foreground when pixel >= threshold. The group mask is
--                       the final mask when this group is the last of the row,
--                       and 0xFF otherwise. No per-pixel column add or compare.
--   funct3 010          reserved for a future tp.bits. This version does not
--                       implement it, and the encoding never completes.
--   funct3 011 tp.eol   Closes the row and makes it the previous line.
--   funct3 100 tp.get   rs1 selects n, e_h, e_v or f (0..3). Chi and the
--                       perimeter are computed in software.
-- Any other encoding never completes.
--
-- tp.px8 asserts valid on the cycle after the start it accepts. That cycle
-- registers the four popcounts. Adding them into n, e_h, e_v and f happens
-- on a later clock. tp.get does not assert valid until that add has retired.
-- A start that arrives while an add is still pending, or on the cycle after
-- an EBR address change, is held: valid stays low and the operands are kept.
--
-- The previous line is a synchronous RAM. The address presented in a cycle
-- is the word captured on the previous clock, so a start on the clock right
-- after an address change is held rather than reading a stale word.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity xtopo_bin8 is
  port (
    lo_i, hi_i : in  std_ulogic_vector(31 downto 0);
    thr_i      : in  std_ulogic_vector(7 downto 0);
    mask_i     : in  std_ulogic_vector(7 downto 0);
    raw_o      : out std_ulogic_vector(7 downto 0)
  );
end entity;

architecture rtl of xtopo_bin8 is
begin
  bits: process(all)
    variable pix : unsigned(7 downto 0);
  begin
    for k in 0 to 3 loop
      pix := unsigned(lo_i(8 * k + 7 downto 8 * k));
      if (pix >= unsigned(thr_i)) and (mask_i(k) = '1') then
        raw_o(k) <= '1';
      else
        raw_o(k) <= '0';
      end if;
    end loop;
    for k in 0 to 3 loop
      pix := unsigned(hi_i(8 * k + 7 downto 8 * k));
      if (pix >= unsigned(thr_i)) and (mask_i(k + 4) = '1') then
        raw_o(k + 4) <= '1';
      else
        raw_o(k + 4) <= '0';
      end if;
    end loop;
  end process;
end architecture;

-- Horizontal pairs, vertical pairs and the four-pixel corners of one group.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity xtopo_neigh8 is
  port (
    raw_i, prev_i    : in  std_ulogic_vector(7 downto 0);
    left_b_i, left_p_i : in  std_ulogic;
    h_o, v_o, f_o    : out std_ulogic_vector(7 downto 0)
  );
end entity;

architecture rtl of xtopo_neigh8 is
  signal vert : std_ulogic_vector(7 downto 0);
begin
  vert(0) <= raw_i(0) and prev_i(0);
  h_o(0) <= raw_i(0) and left_b_i;
  f_o(0) <= vert(0) and left_b_i and left_p_i;
  gen: for i in 1 to 7 generate
    vert(i) <= raw_i(i) and prev_i(i);
    h_o(i) <= raw_i(i) and raw_i(i - 1);
    f_o(i) <= vert(i) and vert(i - 1);
  end generate;
  v_o <= vert;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity xtopo_pop8x4 is
  port (
    a_i, b_i, c_i, d_i : in  std_ulogic_vector(7 downto 0);
    a_o, b_o, c_o, d_o : out std_ulogic_vector(3 downto 0)
  );
end entity;

architecture rtl of xtopo_pop8x4 is
  function pop8(v : std_ulogic_vector(7 downto 0)) return unsigned is
    variable lo, hi : unsigned(2 downto 0);
  begin
    lo := (others => '0');
    hi := (others => '0');
    for i in 0 to 3 loop
      if v(i) = '1' then
        lo := lo + 1;
      end if;
      if v(i + 4) = '1' then
        hi := hi + 1;
      end if;
    end loop;
    return resize(lo, 4) + resize(hi, 4);
  end function;
begin
  a_o <= std_ulogic_vector(pop8(a_i));
  b_o <= std_ulogic_vector(pop8(b_i));
  c_o <= std_ulogic_vector(pop8(c_i));
  d_o <= std_ulogic_vector(pop8(d_i));
end architecture;

-- 32-bit counters. The increment is the registered popcount (at most 8).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity xtopo_accum is
  port (
    n_i, eh_i, ev_i, f_i     : in  std_ulogic_vector(31 downto 0);
    dn_i, deh_i, dev_i, df_i : in  std_ulogic_vector(3 downto 0);
    n_o, eh_o, ev_o, f_o     : out std_ulogic_vector(31 downto 0)
  );
end entity;

architecture rtl of xtopo_accum is
begin
  n_o <= std_ulogic_vector(unsigned(n_i) + resize(unsigned(dn_i), 32));
  eh_o <= std_ulogic_vector(unsigned(eh_i) + resize(unsigned(deh_i), 32));
  ev_o <= std_ulogic_vector(unsigned(ev_i) + resize(unsigned(dev_i), 32));
  f_o <= std_ulogic_vector(unsigned(f_i) + resize(unsigned(df_i), 32));
end architecture;

-- tp.get is a mux of the four counters.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity xtopo_get is
  port (
    n_i, eh_i, ev_i, f_i : in  std_ulogic_vector(31 downto 0);
    sel_i                : in  std_ulogic_vector(1 downto 0);
    res_o                : out std_ulogic_vector(31 downto 0)
  );
end entity;

architecture rtl of xtopo_get is
begin
  with sel_i select res_o <=
    n_i when "00",
    eh_i when "01",
    ev_i when "10",
    f_i when others;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity neorv32_cpu_alu_cfu is
  port (
    clk_i    : in  std_ulogic;
    rstn_i   : in  std_ulogic;
    start_i  : in  std_ulogic;
    inst_i   : in  std_ulogic_vector(31 downto 0);
    rs1_i    : in  std_ulogic_vector(31 downto 0);
    rs2_i    : in  std_ulogic_vector(31 downto 0);
    rs3_i    : in  std_ulogic_vector(31 downto 0);
    result_o : out std_ulogic_vector(31 downto 0);
    valid_o  : out std_ulogic
  );
end entity;

architecture neorv32_cpu_alu_cfu_rtl of neorv32_cpu_alu_cfu is

  constant opc_c : std_ulogic_vector(6 downto 0) := "0001011";

  type ram_t is array(0 to 31) of std_ulogic_vector(63 downto 0);

  function low_mask(nbits : unsigned(2 downto 0)) return std_ulogic_vector is
    variable m : std_ulogic_vector(7 downto 0);
  begin
    m := (others => '0');
    for i in 0 to 6 loop
      if i < to_integer(nbits) then
        m(i) := '1';
      end if;
    end loop;
    return m;
  end function;

  function place8(base : std_ulogic_vector(63 downto 0);
                  raw : std_ulogic_vector(7 downto 0);
                  slot : unsigned(2 downto 0)) return std_ulogic_vector is
    variable f : std_ulogic_vector(63 downto 0);
  begin
    if slot = 0 then
      f := (others => '0');
    else
      f := base;
    end if;
    case slot is
      when "000" => f(7 downto 0) := raw;
      when "001" => f(15 downto 8) := raw;
      when "010" => f(23 downto 16) := raw;
      when "011" => f(31 downto 24) := raw;
      when "100" => f(39 downto 32) := raw;
      when "101" => f(47 downto 40) := raw;
      when "110" => f(55 downto 48) := raw;
      when others => f(63 downto 56) := raw;
    end case;
    return f;
  end function;

  function last_bit(v : std_ulogic_vector(7 downto 0);
                    last_g : std_ulogic;
                    tail : unsigned(2 downto 0)) return std_ulogic is
    variable idx : integer range 0 to 7;
  begin
    idx := 7;
    if (last_g = '1') and (tail /= 0) then
      idx := to_integer(tail) - 1;
    end if;
    return v(idx);
  end function;

  signal f3 : std_ulogic_vector(2 downto 0);
  signal legal, fire : std_ulogic;
  signal f3_op : std_ulogic_vector(2 downto 0);
  signal a_op, b_op : std_ulogic_vector(31 downto 0);

  signal n, eh, ev, f : unsigned(31 downto 0) := (others => '0');
  signal width : unsigned(11 downto 0) := (others => '0');
  signal thr : unsigned(7 downto 0) := (others => '0');
  signal tail : unsigned(2 downto 0) := (others => '0');
  signal final_mask : std_ulogic_vector(7 downto 0) := (others => '1');
  signal groups_total, groups_left : unsigned(7 downto 0) := (others => '0');
  signal is_last : std_ulogic := '0';
  signal slot : unsigned(2 downto 0) := (others => '0');
  signal wi : unsigned(3 downto 0) := (others => '0');
  signal last_b, last_p : std_ulogic := '0';
  signal dirty : std_ulogic := '0';
  signal force_zero : std_ulogic := '1';
  signal row_edge : std_ulogic := '1';
  signal rd_page, wr_page : std_ulogic := '0';
  signal raddr : unsigned(4 downto 0) := (others => '0');
  signal cur_word : std_ulogic_vector(63 downto 0) := (others => '0');
  signal res : std_ulogic_vector(31 downto 0) := (others => '0');
  signal done : std_ulogic := '0';
  signal add_pending : std_ulogic := '0';
  signal held : std_ulogic := '0';
  signal ebr_block : std_ulogic := '0';
  signal h_rs1, h_rs2 : std_ulogic_vector(31 downto 0) := (others => '0');
  signal h_f3 : std_ulogic_vector(2 downto 0) := "000";
  signal d_n, d_eh, d_ev, d_f : unsigned(3 downto 0) := (others => '0');

  signal mask8, raw8, prev8, ph8, vt8, pf8 : std_ulogic_vector(7 downto 0);
  signal left_b, left_p : std_ulogic;
  signal p8_n, p8_eh, p8_ev, p8_f : std_ulogic_vector(3 downto 0);
  signal acc_n, acc_eh, acc_ev, acc_f : std_ulogic_vector(31 downto 0);
  signal get_res : std_ulogic_vector(31 downto 0);
  signal filled, prev_raw : std_ulogic_vector(63 downto 0);
  signal mem_we : std_ulogic;
  signal mem_wdata : std_ulogic_vector(63 downto 0);

begin

  f3 <= inst_i(14 downto 12);
  legal <= '1' when (inst_i(6 downto 0) = opc_c)
                 and (inst_i(31 downto 25) = "0000000")
                 and ((f3 = "000") or (f3 = "001") or (f3 = "011")
                      or ((f3 = "100") and (rs1_i(31 downto 2) = (31 downto 2 => '0'))))
           else '0';

  -- Ready only when the popcount has been added and the EBR word matches raddr.
  fire <= '1' when ((held = '0') and (start_i = '1') and (legal = '1')
                    and (add_pending = '0') and (ebr_block = '0'))
                or ((held = '1') and (add_pending = '0') and (ebr_block = '0'))
          else '0';

  f3_op <= h_f3 when held = '1' else f3;
  a_op <= h_rs1 when held = '1' else rs1_i;
  b_op <= h_rs2 when held = '1' else rs2_i;

  -- One LUT of select. The mask itself was registered by tp.cfg.
  mask8 <= final_mask when is_last = '1' else x"FF";

  u_bin: entity work.xtopo_bin8
    port map (
      lo_i => a_op, hi_i => b_op,
      thr_i => std_ulogic_vector(thr), mask_i => mask8, raw_o => raw8
    );

  prev_mux: process(all)
  begin
    if force_zero = '1' then
      prev8 <= (others => '0');
    else
      case slot is
        when "000" => prev8 <= prev_raw(7 downto 0);
        when "001" => prev8 <= prev_raw(15 downto 8);
        when "010" => prev8 <= prev_raw(23 downto 16);
        when "011" => prev8 <= prev_raw(31 downto 24);
        when "100" => prev8 <= prev_raw(39 downto 32);
        when "101" => prev8 <= prev_raw(47 downto 40);
        when "110" => prev8 <= prev_raw(55 downto 48);
        when others => prev8 <= prev_raw(63 downto 56);
      end case;
    end if;
  end process;

  left_b <= '0' when row_edge = '1' else last_b;
  left_p <= '0' when row_edge = '1' else last_p;

  u_neigh: entity work.xtopo_neigh8
    port map (
      raw_i => raw8, prev_i => prev8,
      left_b_i => left_b, left_p_i => left_p,
      h_o => ph8, v_o => vt8, f_o => pf8
    );

  u_pop8: entity work.xtopo_pop8x4
    port map (
      a_i => raw8, b_i => ph8, c_i => vt8, d_i => pf8,
      a_o => p8_n, b_o => p8_eh, c_o => p8_ev, d_o => p8_f
    );

  u_acc: entity work.xtopo_accum
    port map (
      n_i => std_ulogic_vector(n), eh_i => std_ulogic_vector(eh),
      ev_i => std_ulogic_vector(ev), f_i => std_ulogic_vector(f),
      dn_i => std_ulogic_vector(d_n), deh_i => std_ulogic_vector(d_eh),
      dev_i => std_ulogic_vector(d_ev), df_i => std_ulogic_vector(d_f),
      n_o => acc_n, eh_o => acc_eh, ev_o => acc_ev, f_o => acc_f
    );

  u_get: entity work.xtopo_get
    port map (
      n_i => std_ulogic_vector(n), eh_i => std_ulogic_vector(eh),
      ev_i => std_ulogic_vector(ev), f_i => std_ulogic_vector(f),
      sel_i => a_op(1 downto 0), res_o => get_res
    );

  filled <= place8(cur_word, raw8, slot);
  mem_wdata <= filled when f3_op = "001" else cur_word;
  mem_we <= '1' when ((fire = '1') and (f3_op = "001") and (slot = "111"))
                   or ((fire = '1') and (f3_op = "011") and (dirty = '1'))
            else '0';

  state_reg: process(rstn_i, clk_i)
    variable w : unsigned(11 downto 0);
    variable g : unsigned(7 downto 0);
    variable raddr_v : unsigned(4 downto 0);
  begin
    if rstn_i = '0' then
      done <= '0';
      res <= (others => '0');
      n <= (others => '0');
      eh <= (others => '0');
      ev <= (others => '0');
      f <= (others => '0');
      width <= (others => '0');
      thr <= (others => '0');
      tail <= (others => '0');
      final_mask <= (others => '1');
      groups_total <= (others => '0');
      groups_left <= (others => '0');
      is_last <= '0';
      slot <= (others => '0');
      wi <= (others => '0');
      last_b <= '0';
      last_p <= '0';
      dirty <= '0';
      force_zero <= '1';
      row_edge <= '1';
      rd_page <= '0';
      wr_page <= '0';
      raddr <= (others => '0');
      cur_word <= (others => '0');
      add_pending <= '0';
      held <= '0';
      ebr_block <= '0';
      h_rs1 <= (others => '0');
      h_rs2 <= (others => '0');
      h_f3 <= "000";
      d_n <= (others => '0');
      d_eh <= (others => '0');
      d_ev <= (others => '0');
      d_f <= (others => '0');
    elsif rising_edge(clk_i) then
      if fire = '1' then
        raddr_v := raddr;
        done <= '1';
        held <= '0';
        if f3_op = "000" then
          if (a_op(31 downto 11) /= (31 downto 11 => '0'))
             or (unsigned(a_op(10 downto 0)) > 1024) then
            w := to_unsigned(1024, 12);
          else
            w := resize(unsigned(a_op(10 downto 0)), 12);
          end if;
          width <= w;
          thr <= unsigned(b_op(7 downto 0));
          tail <= w(2 downto 0);
          if w(2 downto 0) = 0 then
            final_mask <= x"FF";
            g := w(10 downto 3);
          else
            final_mask <= low_mask(w(2 downto 0));
            g := w(10 downto 3) + 1;
          end if;
          groups_total <= g;
          groups_left <= g;
          if g = 1 then
            is_last <= '1';
          else
            is_last <= '0';
          end if;
          slot <= (others => '0');
          wi <= (others => '0');
          last_b <= '0';
          last_p <= '0';
          dirty <= '0';
          force_zero <= '1';
          row_edge <= '1';
          cur_word <= (others => '0');
          res <= (others => '0');
          n <= (others => '0');
          eh <= (others => '0');
          ev <= (others => '0');
          f <= (others => '0');
          d_n <= (others => '0');
          d_eh <= (others => '0');
          d_ev <= (others => '0');
          d_f <= (others => '0');
          add_pending <= '0';
          raddr_v := rd_page & to_unsigned(0, 4);
        elsif f3_op = "011" then
          slot <= (others => '0');
          wi <= (others => '0');
          last_b <= '0';
          last_p <= '0';
          dirty <= '0';
          force_zero <= '0';
          row_edge <= '1';
          cur_word <= (others => '0');
          res <= (others => '0');
          groups_left <= groups_total;
          if groups_total = 1 then
            is_last <= '1';
          else
            is_last <= '0';
          end if;
          rd_page <= wr_page;
          wr_page <= not wr_page;
          raddr_v := wr_page & to_unsigned(0, 4);
        elsif f3_op = "100" then
          res <= get_res;
        elsif f3_op = "001" then
          -- tp.px8. The mask is is_last ? final_mask : 0xFF, already applied.
          res <= std_ulogic_vector'(31 downto 8 => '0') & raw8;
          last_b <= last_bit(raw8, is_last, tail);
          last_p <= last_bit(prev8, is_last, tail);
          row_edge <= '0';
          d_n <= unsigned(p8_n);
          d_eh <= unsigned(p8_eh);
          d_ev <= unsigned(p8_ev);
          d_f <= unsigned(p8_f);
          add_pending <= '1';
          if groups_left = 2 then
            is_last <= '1';
          else
            is_last <= '0';
          end if;
          if groups_left /= 0 then
            groups_left <= groups_left - 1;
          end if;
          if slot = "111" then
            dirty <= '0';
            cur_word <= (others => '0');
            slot <= (others => '0');
            if wi /= 15 then
              wi <= wi + 1;
              raddr_v := rd_page & (wi + 1);
            end if;
          else
            dirty <= '1';
            cur_word <= filled;
            slot <= slot + 1;
          end if;
        end if;
        raddr <= raddr_v;
        if raddr_v /= raddr then
          ebr_block <= '1';
        else
          ebr_block <= '0';
        end if;
      else
        done <= '0';
        if (start_i = '1') and (legal = '1') and (held = '0') then
          held <= '1';
          h_rs1 <= rs1_i;
          h_rs2 <= rs2_i;
          h_f3 <= f3;
        end if;
        if add_pending = '1' then
          n <= unsigned(acc_n);
          eh <= unsigned(acc_eh);
          ev <= unsigned(acc_ev);
          f <= unsigned(acc_f);
          add_pending <= '0';
        end if;
        if ebr_block = '1' then
          ebr_block <= '0';
        end if;
      end if;
    end if;
  end process;

  result_o <= res;
  valid_o <= done;

  ebr_line: block
    signal ram : ram_t := (others => (others => '0'));
    signal rdata : std_ulogic_vector(63 downto 0) := (others => '0');
    signal waddr : unsigned(4 downto 0);
    attribute ram_style : string;
    attribute ram_style of ram : signal is "block";
  begin
    prev_raw <= rdata;
    waddr <= wr_page & wi;
    ram_p: process(clk_i)
    begin
      if rising_edge(clk_i) then
        if mem_we = '1' then
          ram(to_integer(waddr)) <= mem_wdata;
        end if;
        rdata <= ram(to_integer(raddr));
      end if;
    end process;
  end block;

end architecture;
