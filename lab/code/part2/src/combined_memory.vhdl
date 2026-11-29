------------------------------------------------------------------------
-- University  : University of Alberta
-- Course      : ECE 410
-- Project     : Lab 3
-- File        : data_memory.vhdl
-- Authors     : Antonio Alejandro Andara Lara
-- Date        : 23-Oct-2025
------------------------------------------------------------------------
-- Description  : 1 KB data memory with 32-bit read/write interface.
--                Supports synchronous writes and asynchronous reads.
------------------------------------------------------------------------

LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.NUMERIC_STD.ALL;

ENTITY combined_mem IS
    PORT (
        clock      : IN STD_LOGIC;
        write_en   : IN STD_LOGIC;
        address    : IN STD_LOGIC_VECTOR(31 DOWNTO 0);
        write_data : IN STD_LOGIC_VECTOR(31 DOWNTO 0);
        data       : OUT STD_LOGIC_VECTOR(31 DOWNTO 0)
    );
END ENTITY;

ARCHITECTURE rtl OF combined_mem IS

    -- Byte-addressable RAM
    TYPE memory_data IS ARRAY (0 TO 1023) OF STD_LOGIC_VECTOR(7 DOWNTO 0);

    SIGNAL RAM : memory_data := (
        --------------------------------------------------
        -- PROGRAM
        --------------------------------------------------
        0 => x"83", 1 => x"23", 2 => x"00", 3 => x"10",     -- lw x7, 256(x0)
        4 => x"03", 5 => x"24", 6 => x"40", 7 => x"10",     -- lw x8, 260(x0)
        8 => x"33", 9 => x"03", 10 => x"73", 11 => x"00",   -- add x6, x6, x7
        12 => x"23", 13 => x"24", 14 => x"60", 15 => x"10", -- sw x6, 264(x0)
        16 => x"63", 17 => x"04", 18 => x"83", 19 => x"00", -- beq x6, x8, 8
        20 => x"E3", 21 => x"0A", 22 => x"00", 23 => x"FE", -- beq x0, x0, -12
        24 => x"03", 25 => x"25", 26 => x"80", 27 => x"10", -- lw x10, 264(x0)
        
        -- new program, calls a subroutine that multiplies two registers (x8, x9)
        28 => x"13", 29 => x"04", 30 => x"60", 31 => x"00", -- addi x8, x0, 6
        32 => x"93", 33 => x"04", 34 => x"90", 35 => x"01", -- addi x9, x0, 25
        36 => x"E7", 37 => x"00", 38 => x"00", 39 => x"03", -- jalr x1, 48(x0) (x1 = return addr)
        40 => x"23", 41 => x"26", 42 => x"A0", 43 => x"10", -- sw   x10, 268(x0)
        44 => x"73", 45 => x"00", 46 => x"00", 47 => x"00", -- halt
        -- MULTIPLY SUBROUTINE (addr 48)
        48 => x"93", 49 => x"05", 50 => x"10", 51 => x"00", -- addi x11, x0, 1
        52 => x"13", 53 => x"06", 54 => x"20", 55 => x"00", -- addi x12, x0, 2
        56 => x"B3", 57 => x"96", 58 => x"B4", 59 => x"00", -- sll  x13, x9, x11
        60 => x"33", 61 => x"97", 62 => x"C4", 63 => x"00", -- sll  x14, x9, x12
        64 => x"33", 65 => x"85", 66 => x"E6", 67 => x"00", -- add  x10, x13, x14 (x10 = 50 + 100 = 150 (0x96))
        68 => x"67", 69 => x"80", 70 => x"00", 71 => x"00", -- jalr x0, 0(x1)
        --------------------------------------------------
        -- DATA
        --------------------------------------------------
        256 => x"01", 257 => x"00", 258 => x"00", 259 => x"00", -- x"00000001"
        260 => x"05", 261 => x"00", 262 => x"00", 263 => x"00", -- x"00000005"
        OTHERS => (OTHERS => '0')
    );
    SIGNAL addr_int : INTEGER := 0;

BEGIN
    addr_int <= to_integer(unsigned(address(9 DOWNTO 0))); -- Address conversion fits 1 KB

    PROCESS (clock)
    BEGIN
        IF rising_edge(clock) AND write_en = '1' THEN
            RAM(addr_int)     <= write_data(7 DOWNTO 0);
            RAM(addr_int + 1) <= write_data(15 DOWNTO 8);
            RAM(addr_int + 2) <= write_data(23 DOWNTO 16);
            RAM(addr_int + 3) <= write_data(31 DOWNTO 24);
        END IF;
    END PROCESS;

    -- read 4 consecutive bytes form one 32-bit word
    data <= RAM(addr_int + 3) &
            RAM(addr_int + 2) &
            RAM(addr_int + 1) &
            RAM(addr_int);

END ARCHITECTURE rtl;
