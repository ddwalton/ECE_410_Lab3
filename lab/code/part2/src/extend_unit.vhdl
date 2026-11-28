LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE WORK.riscv_pkg.all;

ENTITY extend_unit IS
    PORT (
        instr : IN STD_LOGIC_VECTOR(24 DOWNTO 0);
        imm_sel : IN STD_LOGIC_VECTOR(2 DOWNTO 0);
        imm_ext : OUT STD_LOGIC_VECTOR(31 DOWNTO 0)
    );
END extend_unit;

ARCHITECTURE behavioral OF extend_unit IS
    -- helper function to zero-extend any STD_LOGIC_VECTOR to 32 bits
    FUNCTION zext(arg : STD_LOGIC_VECTOR; target_len : POSITIVE := 32) RETURN STD_LOGIC_VECTOR IS
        VARIABLE result : STD_LOGIC_VECTOR(target_len - 1 DOWNTO 0) := (OTHERS => '0');
    BEGIN
        -- MSBs become arg, LSBs remain '0'
        result(target_len - 1 DOWNTO target_len - arg'length) := arg;
        RETURN result;
    END FUNCTION;

    -- helper function to sign-extend any STD_LOGIC_VECTOR to 32 bits
    FUNCTION sgnext(arg : STD_LOGIC_VECTOR; target_len : POSITIVE := 32) RETURN STD_LOGIC_VECTOR IS
        VARIABLE result : STD_LOGIC_VECTOR(target_len - 1 DOWNTO 0) := (OTHERS => '0');
    BEGIN
        -- LSBs become arg
        result(arg'length - 1 DOWNTO 0) := arg;
        -- replicate MSB of arg (sign bit) to all upper bits of result
        result(target_len - 1 DOWNTO arg'length) := (OTHERS => arg(arg'left));
        RETURN result;
    END FUNCTION;

BEGIN
    WITH imm_sel SELECT
        imm_ext <=
        sgnext(instr(24 DOWNTO 13))                                               WHEN I_TYPE,
        zext(instr(24 DOWNTO 5))                                                  WHEN U_TYPE,
        sgnext(instr(24 DOWNTO 18) & instr(4 DOWNTO 0))                             WHEN S_TYPE,
        sgnext(instr(24) & instr(0) & instr(23 DOWNTO 18) & instr(4 DOWNTO 1) & '0')    WHEN B_TYPE,
        sgnext(instr(24) & instr(12 DOWNTO 5) & instr(13) & instr(23 DOWNTO 14) & '0')  WHEN J_TYPE,
        (OTHERS => '1')                                                         WHEN OTHERS;
END behavioral;