------------------------------------------------------------------------
-- University  : University of Alberta
-- Course      : ECE 410
-- Project     : Lab 3
-- File        : multi_cycle_controller.vhdl
-- Authors     : Antonio Alejandro Andara Lara
-- Date        : 23-Oct-2025
------------------------------------------------------------------------
-- Description  : RISC-V Multi-Cycle Controller
-- Two-process FSM implementation with current_state and next_state.
-- Controls sequencing of datapath operations across FETCH, DECODE, MEMORY, etc.
-- Generates control signals for ALU, memory, register file, and immediate logic.
------------------------------------------------------------------------

LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.NUMERIC_STD.ALL;

ENTITY multi_cycle_controller IS
    PORT (
        clock       : IN  STD_LOGIC;
        reset       : IN  STD_LOGIC;
        op_code     : IN  STD_LOGIC_VECTOR(6 DOWNTO 0);
        funct3      : IN  STD_LOGIC_VECTOR(2 DOWNTO 0);
        funct7_bit5 : IN  STD_LOGIC;
        zero_flag   : IN  STD_LOGIC;
        output_en   : OUT STD_LOGIC;
        adr_src     : OUT STD_LOGIC;
        pc_write    : OUT STD_LOGIC;
        ir_write    : OUT STD_LOGIC;
        mem_write   : OUT STD_LOGIC;
        reg_write   : OUT STD_LOGIC;
        result_src  : OUT STD_LOGIC_VECTOR(1 DOWNTO 0);
        imm_sel     : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
        alu_src_a   : OUT STD_LOGIC_VECTOR(1 DOWNTO 0);
        alu_src_b   : OUT STD_LOGIC_VECTOR(1 DOWNTO 0);
        alu_ctrl    : OUT STD_LOGIC_VECTOR(2 DOWNTO 0)
    );
END multi_cycle_controller;

ARCHITECTURE behavioral OF multi_cycle_controller IS

    --------------------------------------------------------------------------
    -- State and Instruction Type Definitions
    --------------------------------------------------------------------------
    TYPE instr IS (LW, SW, ADD, SLL_I, BEQ, JALR, ADDI, HALT, NOP);
    TYPE instruction_type IS (U, J, I, S, B, R);
    TYPE state_type IS (
        RESET_INIT,
        FETCH,
        DECODE,
        MEM_ADR,
        EXECUTE,
        MEM_READ,
        MEM_WB,
        ALU_WB,
        MEM_W,
        BRANCH,
        JALR, -- jump and link
        JALR_WB, -- writeback to rd
        HALT -- stop CPU
    );

    SIGNAL current_state, next_state : state_type := RESET_INIT;
    SIGNAL instr_type : instruction_type;    
    SIGNAL instruction : instr;

    --------------------------------------------------------------------------
    -- Opcode definitions
    --------------------------------------------------------------------------
    CONSTANT OPCODE_LW  : STD_LOGIC_VECTOR(6 DOWNTO 0) := "0000011";
    CONSTANT OPCODE_SW  : STD_LOGIC_VECTOR(6 DOWNTO 0) := "0100011";
    CONSTANT OPCODE_ADD : STD_LOGIC_VECTOR(6 DOWNTO 0) := "0110011";
    CONSTANT OPCODE_BEQ : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1100011";
    CONSTANT OPCODE_JALR : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1100111"; -- jump and link register (for subroutines)
    CONSTANT OPCODE_ADDI : STD_LOGIC_VECTOR(6 DOWNTO 0) := "0010011";
    CONSTANT OPCODE_SLL : STD_LOGIC_VECTOR(6 DOWNTO 0) := "0110011";
    CONSTANT OPCODE_HALT : STD_LOGIC_VECTOR(6 DOWNTO 0) := "1110011"; -- overwrites ecall/ebreak


    TYPE imm_codes IS ARRAY (instruction_type) OF STD_LOGIC_VECTOR(2 DOWNTO 0);
    CONSTANT imm_code : imm_codes := (
        -- fixed from baseline code
        U => "011",
        J => "110",
        I => "010",
        S => "100",
        B => "101",
        R => "001"
    );

    --------------------------------------------------------------------------
    -- Control signals
    --------------------------------------------------------------------------
    SIGNAL adr_src_s    : STD_LOGIC;
    SIGNAL pc_write_s   : STD_LOGIC;
    SIGNAL ir_write_s   : STD_LOGIC;
    SIGNAL mem_write_s  : STD_LOGIC;
    SIGNAL reg_write_s  : STD_LOGIC;
    SIGNAL result_src_s : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL imm_sel_s    : STD_LOGIC_VECTOR(2 DOWNTO 0);
    SIGNAL alu_src_a_s  : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL alu_src_b_s  : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL alu_ctrl_s   : STD_LOGIC_VECTOR(2 DOWNTO 0);

    SIGNAL aux : STD_LOGIC_VECTOR(10 DOWNTO 0); -- added for visibility

BEGIN

    --------------------------------------------------------------------------
    -- Control signal assignments to output ports
    --------------------------------------------------------------------------
    adr_src    <= adr_src_s;
    pc_write   <= pc_write_s;
    ir_write   <= ir_write_s;
    mem_write  <= mem_write_s;
    reg_write  <= reg_write_s;
    result_src <= result_src_s;
    imm_sel    <= imm_sel_s;
    alu_src_a  <= alu_src_a_s;
    alu_src_b  <= alu_src_b_s;
    alu_ctrl   <= alu_ctrl_s;
--    output_en  <= '0';

    --------------------------------------------------------------------------
    -- Instruction decoding and immediate selection
    --------------------------------------------------------------------------
    instruction <=
        LW    WHEN op_code = OPCODE_LW ELSE
        SW    WHEN op_code = OPCODE_SW ELSE
        ADD   WHEN op_code = OPCODE_ADD AND funct3 = "000" ELSE
        SLL_I WHEN op_code = OPCODE_SLL AND funct3 = "001" ELSE
        BEQ   WHEN op_code = OPCODE_BEQ ELSE
        JALR  WHEN op_code = OPCODE_JALR ELSE
        ADDI  WHEN op_code = OPCODE_ADDI ELSE
        NOP;

    WITH op_code SELECT
        instr_type <=
            I WHEN OPCODE_LW | OPCODE_JALR | OPCODE_ADDI,
            S WHEN OPCODE_SW,
            B WHEN OPCODE_BEQ,
            R WHEN OTHERS;

    imm_sel_s <= imm_code(instr_type);

    aux <= funct7_bit5 & funct3 & op_code;

    --------------------------------------------------------------------------
    -- Sequential process: state register update
    --------------------------------------------------------------------------
    PROCESS (clock, reset)
    BEGIN
        IF reset = '1' THEN
            current_state <= RESET_INIT;
        ELSIF rising_edge(clock) THEN
            current_state <= next_state;
        END IF;
    END PROCESS;

    --------------------------------------------------------------------------
    -- Combinational process: next state and control signal logic
    --------------------------------------------------------------------------
    PROCESS (current_state, op_code, instruction, zero_flag)
    BEGIN
        output_en <= '0';
        -- Default control signal values
        -- Instruction register and program counter updates
        pc_write_s   <= '0';
        ir_write_s   <= '0';

        -- Memory and register file write controls
        mem_write_s  <= '0';
        reg_write_s  <= '0';

        -- Source selection (multiplexer controls)
        adr_src_s    <= '0';  -- 0 = PC, 1 = result mux output.
        alu_src_a_s  <= "01"; -- Select ALU operand A source (00 = PC_old, 01 = PC, 10 = rs1_reg)
        alu_src_b_s  <= "10"; -- Select ALU operand B source (00 = rs2_reg, 01 = imm_ext, 10 = 4)
        result_src_s <= "01"; -- Select result source (00 = ALU_reg, 01 = ALU_out, 10 = data_reg)

        -- ALU operation control
        alu_ctrl_s   <= "100"; -- 100 = addition

        next_state   <= current_state;  -- default

        CASE current_state IS
            WHEN RESET_INIT =>
                next_state   <= FETCH;
                -- ir_write_s   <= '1';
                -- pc_write_s   <= '1';

            WHEN FETCH =>
                adr_src_s    <= '0';
                ir_write_s   <= '1';

                -- PC <= PC + 4
                alu_src_a_s  <= "01"; -- pc
                alu_src_b_s  <= "10"; -- +4
                alu_ctrl_s   <= "100"; -- ADD
                result_src_s <= "01"; -- alu_result
                pc_write_s   <= '1';
                next_state   <= DECODE;

            WHEN DECODE =>
                -- rs1_reg <= rs1_data, rs2_reg <= rs2_data (latched automatically)
                -- alu_reg <= pc_old + imm_ext (precompute branch target)
                alu_src_a_s  <= "00"; -- pc_old
                alu_src_b_s  <= "01"; -- imm_ext
                alu_ctrl_s   <= "100"; -- ADD

                CASE op_code IS
                    WHEN OPCODE_LW | OPCODE_SW =>
                        next_state <= MEM_ADR;
                    WHEN OPCODE_ADD | OPCODE_ADDI =>
                        next_state <= EXECUTE;
                    WHEN OPCODE_BEQ =>
                        next_state <= BRANCH;
                    WHEN OPCODE_JALR =>
                        next_state <= JALR; -- jump and link
                    WHEN OPCODE_HALT =>
                        next_state <= HALT;
                    WHEN OTHERS =>
                        next_state <= FETCH; -- NOP / unknown opcode
                END CASE;
            
                        
            WHEN EXECUTE =>
                alu_src_a_s <= "10"; -- rs1_reg
                CASE instruction IS
                    WHEN ADD =>
                        alu_src_b_s <= "00";  -- rs2_reg
                        alu_ctrl_s  <= "100"; -- ADD
                    WHEN ADDI =>
                        alu_src_b_s <= "01";  -- imm_ext
                        alu_ctrl_s  <= "100"; -- ADD
                    WHEN SLL_I =>
                        alu_src_b_s <= "00";  -- rs2_reg
                        alu_ctrl_s  <= "110"; -- SLL
                    WHEN OTHERS =>
                        NULL;
                END CASE;
                next_state <= ALU_WB;
            
            WHEN MEM_ADR =>
                -- alu_reg <= rs1_reg + imm_ext
                alu_src_a_s  <= "10"; -- rs1_reg
                alu_src_b_s  <= "01"; -- imm_ext
                alu_ctrl_s   <= "100"; -- ADD

                CASE instruction IS
                    WHEN LW =>
                        next_state <= MEM_READ;
                    WHEN SW =>
                        next_state <= MEM_W;
                    WHEN OTHERS =>
                        next_state <= FETCH;
                END CASE;
            
            WHEN ALU_WB =>
                -- rd <= alu_reg
                result_src_s <= "00"; -- alu_reg
                reg_write_s  <= '1';
                next_state   <= FETCH;
            
            WHEN MEM_READ =>
                -- data_reg <= mem[alu_reg]
                result_src_s <= "00"; -- alu_reg
                adr_src_s    <= '1';  -- result_mux_o
                next_state   <= MEM_WB;
            
            WHEN MEM_WB =>
                -- rd <= data_reg
                result_src_s <= "10"; -- data_reg
                reg_write_s  <= '1';
                next_state   <= FETCH;
            
            WHEN MEM_W =>
            -- mem[alu_reg] <= rs2_reg
            result_src_s <= "00"; -- alu_reg
            adr_src_s    <= '1';  -- result_mux_o
            mem_write_s  <= '1';
            next_state   <= FETCH;

            WHEN BRANCH =>
                -- Compare rs1_reg - rs2_reg; if zero_flag = '1', pc <= alu_reg
                alu_src_a_s  <= "10"; -- rs1_reg
                alu_src_b_s  <= "00"; -- rs2_reg
                alu_ctrl_s   <= "101"; -- SUB
                result_src_s <= "00"; -- alu_reg (holds pc_old + imm_ext from DECODE)
                pc_write_s   <= zero_flag;
                next_state   <= FETCH;
            
            WHEN JALR =>
                -- PC <= rs1_reg + imm_ext
                alu_src_a_s  <= "10"; -- rs1_reg
                alu_src_b_s  <= "01"; -- imm_ext
                alu_ctrl_s   <= "100"; -- ADD
                result_src_s <= "01"; -- alu_result
                pc_write_s   <= '1';
                next_state   <= JALR_WB;

            WHEN JALR_WB =>
                -- rd <= pc_old + 4
                alu_src_a_s  <= "00"; -- pc_old
                alu_src_b_s  <= "10"; -- 4
                alu_ctrl_s   <= "100"; -- ADD
                result_src_s <= "01"; -- alu_result
                reg_write_s  <= '1';
                next_state   <= FETCH;
            
            WHEN HALT =>
                -- stay in HALT until reset is applied
                next_state <= HALT;
                output_en <= '1';
            WHEN OTHERS =>
                next_state <= FETCH; -- go back to fetch

        END CASE;
    END PROCESS;

END behavioral;
