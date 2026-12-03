# ECE 410 Lab 3: RISC-V CPU Design & Extension in VHDL

Names: Dion Walton, Anahita Houshyar

CCIDs: ddwalton, ahoushya

Lab Section: D31

## Abstract
> Provide a summary of the lab objectives, design approach, and key results. The abstract should be no more than 150 words.

In this lab, we extended and modified two versions of a RISC-V CPU. First, we updated the datapath and controller of a single-cycle CPU to support branch instructions (`BEQ`, `BLT`, `BGE`). This required adding new opcodes and a `pc_src` control bit to the controller, while updating the datapath with a standalone branch comparator that compared registers based on the opcode, a branch adder, and an immediate-extending unit. Second, we modified a multi-cycle CPU controlled by a finite state machine (FSM) with states including `FETCH`, `DECODE`, `EXECUTE`, and `REG_WB`. After fixing the FSM to enable the correct control bits, we added three instructions: `JALR` (jump and link register), `ADDI` (add immediate), and `SLL` (shift logical left), modifying the ALU to support the latter. Upon completing each stage, we wrote a testbench program to memory to verify every new instruction.

## Design

#### Single-Cycle RISC-V CPU Design & Extension

The single-cycle RISC-V CPU separates the design into two sections: a controller and a datapath. The controller is responsible for enabling certain sections of the datapath, such as sending control bits to specify which arithmetic operation the ALU should compute and how the immediate value should be extended based on the opcode. The datapath is responsible for the actual execution and manipulation of data. For a fully functioning datapath, an immediate extension unit, `extend_unit`, needed to be developed, along with a strategy for handling branch instructions. To add branch functionality, a `branch_comparator`, `branch_adder`, and `branch_mux` were added to the datapath.

The immediate extension unit required the instruction type as a control parameter, as well as the 25 most significant bits (MSBs) of the current instruction. The immediate is combinationally selected from the corresponding bit field of the instruction based on the instruction type and is either sign-extended or zero-extended. Below is the main code of the extension unit.

```vhdl
WITH ctrl SELECT
        dout <=
        sgnext(din(24 DOWNTO 13))                                               WHEN I_TYPE,
        zext(din(24 DOWNTO 5))                                                  WHEN U_TYPE,
        sgnext(din(24 DOWNTO 18) & din(4 DOWNTO 0))                             WHEN S_TYPE,
        sgnext(din(24) & din(0) & din(23 DOWNTO 18) & din(4 DOWNTO 1) & '0')    WHEN B_TYPE,
        sgnext(din(24) & din(12 DOWNTO 5) & din(13) & din(23 DOWNTO 14) & '0')  WHEN J_TYPE,
        (OTHERS => '1')                                                         WHEN OTHERS;

```

For branch instructions, the `branch_comparator` takes in the `funct3` field of the B-type instruction, computes the comparison (e.g., equality for `BEQ`), and outputs either `'0'` or `'1'` depending on the logical value of the comparison. This signal is labelled `br_taken`. The `branch_adder` unconditionally adds the sign-extended immediate to the PC to produce an intermediate signal, `pc_branch`, that is fed into a `branch_mux`. The branch MUX selects between `pc_incr` (PC + 4) and `pc_branch` based on the value of `pc_src AND br_taken`. Note that this solution is technically suboptimal; if this lab were completed again, the `pc_adder` would add either 4 or the branch offset based on the select signal to slightly reduce the amount of hardware.

Below are the instantiations of the new components required for the datapath.

```vhdl
dp_branch_adder : ENTITY work.adder_32(Behavioral)
    PORT MAP (
        op_a => pc,
        op_b => imm_ext,
        sum => pc_branch
    );

dp_branch_mux : ENTITY work.mux_2to1(Behavioral)
    PORT MAP (
        in0 => pc_incr,
        in1 => pc_branch,
        out_y => pc_next,
        sel => br_sel -- br_sel <= pc_src and br_taken;
    );

dp_branch_comparator : ENTITY work.branch_comparator(Behavioral)
    PORT MAP (
        rs1 => rs1_data,
        rs2 => rs2_data,
        br_ctrl => instruction(14 DOWNTO 12), -- funct3
        br_taken => br_taken
    );

```

Below is the code for the branch comparator.

```vhdl
WITH br_ctrl SELECT
        br_taken <= 
        bool_to_std_logic(rs1 = rs2)                      WHEN "000", -- BEQ
        bool_to_std_logic(rs1 /= rs2)                     WHEN "001", -- BNE
        bool_to_std_logic(signed(rs1) < signed(rs2))      WHEN "100", -- BLT
        bool_to_std_logic(signed(rs1) >= signed(rs2))     WHEN "101", -- BGE
        bool_to_std_logic(unsigned(rs1) < unsigned(rs2))  WHEN "110", -- BLTU
        bool_to_std_logic(unsigned(rs1) >= unsigned(rs2)) WHEN "111", -- BGEU
        'U' WHEN OTHERS;

```

Additionally, the data and instruction memories (seperate in this version) were routed to properly fetch and store words in little-endian format (where most significant byte is at the highest memory address).

#### Multi-Cycle RISC-V CPU Design & Extension

The multi-cycle version of the RISC-V CPU takes the datapath and breaks it into approximately equal-delay sections. This is usually done to increase the maximum possible operating frequency of a given datapath, and it also makes it possible to pipeline mutually exclusive sections and operate hardware in parallel for greater efficiency. Typically, the datapath operates across five states: `FETCH`, `DECODE`, `EXECUTE`, `MEMORY`, and `WRITEBACK`. 

In this lab, the controller needed to be modified to implement and extend the FSM for the states given below:

```vhdl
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
        JALR, -- jump and link register
        JALR_WB, -- writeback to rd
        HALT -- stop CPU
    );

```

As shown above, three new states needed to be implemented (`JALR`, `JALR_WB`, and `HALT`). This was necessary because the jump-and-link register instruction requires control bits to be enabled that no other state uses. `HALT` is straightforward, as it simply halts the CPU while enabling the output tri-state buffer. Since the jump-and-link register instruction requires two additions (`PC <= rs1_reg + imm_ext` and `rd <= pc_old + 4`), it is split into `JALR` and `JALR_WB`.

```vhdl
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

```

It should be noted that the multi-cycle controller also required some additional opcodes and instruction types to be added. The `HALT` instruction uses the opcode for `ebreak`/`ecall`, which transfer control to the debugger and OS respectively.

`SLL` was implemented simply by adding a new opcode, and modifying the ALU to support sll instructions, and reusing the control bits for `ADD`, aside from the `alu_ctrl[2:0]` vector. Note that only the bottom 5 bits of the second register are used to compute the operation (as any more would cause a result of `0x0000` for any value in `rs1`). The updated ALU can be seen below.

```vhdl
WITH alu_ctrl SELECT
        alu_out <=
        src_a AND src_b                                     WHEN "001",
        src_a OR src_b                                      WHEN "010",
        src_a XOR src_b                                     WHEN "011",
        STD_LOGIC_VECTOR(UNSIGNED(src_a) + UNSIGNED(src_b)) WHEN "100",
        STD_LOGIC_VECTOR(UNSIGNED(src_a) - UNSIGNED(src_b)) WHEN "101",
        STD_LOGIC_VECTOR(SHIFT_LEFT(UNSIGNED(src_a), TO_INTEGER(UNSIGNED(src_b(4 DOWNTO 0))))) WHEN "110",
        (OTHERS => '0') WHEN OTHERS;
```

`ADDI` was implemented simply by reusing the control bits of the `ADD` instruction, but using the output of the immediate extension unit instead of the second register in the ALU. Note that the enumerated `instr` type for `SLL` has to be called `SLL_I` (`SLL` instruction) due to `SLL` being a VHDL keyword.

The full `EXECUTE` state can be seen below. Other states are omitted for brevity.

```vhdl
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
```

### Calculations/Assumptions
> Clearly state any calculations performed and assumptions made during the design process.

For the multi-cycle CPU, the jump and link register (`JALR`) instruction does not set the LSB of the immediate to 0. This is not to the RV32I standard, but for simplicity, this functionality is dropped. We assume that any immediate value used in a `JALR` instruction is even already.

`SLL` only shifts based on the bottom 5 LSBs. This is done to avoid shifting out the entirety of `rs1` to 0. The bottom 5 is done as a register is 32-bits = $2^5$-bits. 

### Flowchart of the Design
> Include a flowchart that illustrates the overall design process or logic flow of your system.

#### Multi-Cycle RISC-V CPU FSM

![Figure 1: Multi-cycle RISC-V CPU FSM](images/multi_cycle_fsm.png)

*Figure 1. Multi-cycle RISC-V CPU FSM.*

### Truth Table & Functional Block Diagram
> Provide a truth table for small designs or for internal blocks if the design is complex. This should outline the expected outputs for all possible inputs. Additionally, include a functional block diagram that illustrates the overall structure and major components of your design, showing how different blocks interact with each other.

### Synthesized Schematic
> Include the schematic generated after synthesis, showing the actual hardware implementation of your design. If the schematic is too large, you may break it up into smaller, more manageable pieces for clarity.

#### Single-Cycle RISC-V CPU Schematic

![Figure 2: Single-cycle CPU synthesized schematic](images/single_cycle_full.png)

*Figure 2. Single-cycle CPU synthesized schematic.*

![Figure 3: Single-cycle CPU controller schematic](images/single_cycle_controller.png)

*Figure 3. Single-cycle CPU controller schematic.*

![Figure 4: Single-cycle CPU datapath schematic](images/single_cycle_datapath.png)

*Figure 4. Single-cycle CPU datapath schematic.*

![Figure 5: Single-cycle CPU component schematics](images/single_cycle_components.png)

*Figure 5. Single-cycle CPU component schematics.*

#### Multi-Cycle RISC-V CPU Schematic

![Figure 6: Multi-cycle CPU synthesized schematic](images/multi_cycle_full.png)

*Figure 6. Multi-cycle CPU synthesized schematic.*

![Figure 7: Multi-cycle CPU controller schematic](images/multi_cycle_controller.png)

*Figure 7. Multi-cycle CPU controller schematic.*

![Figure 8: Multi-cycle CPU datapath schematic](images/multi_cycle_datapath.png)

*Figure 8. Multi-cycle CPU datapath schematic.*

![Figure 9: Multi-cycle CPU ALU schematic](images/multi_cycle_alu.png)

*Figure 9. Multi-cycle CPU ALU schematic.*

## Simulation
> Document the simulation and results, including:

### Test Cases Table & Explanation
> Provide a brief explanation of the test cases used to verify the design, including the rationale behind each test and an explanation of edge cases used to verify the design.


#### Single-Cycle Testbench Program

The following RV32I assembly program was the testbench for the single-cycle CPU. It tests `lw`, `sw`, `add`, `addi`, `blt`, and `beq`.

Essentially, tests load/store word instructions, and tests the add instruction. Following that, the program loads register `x1` with `0` and `x2` with `50`. Then, it increments `x1` by 10, branching back to `LOOP` when `x1 < x2 = 50`. Once `x1 = 50`, it won't branch anymore, and branches back to `BEGIN` (because `x0 = x0` always is true).

This shows that the branch comparator and branch adder work correctly for when the condition is true and false, while also showing the newly added `ADDI` instruction also works.

```asm
BEGIN:
    lw x11, 4(x10)
    sw x11, 8(x10)
    lw x12, 12(x0)
    add x13, x12, x11
    addi x1, x0, 0
    addi x2, x0, 50
    addi x3, x0, 0
LOOP:
    addi x1, x1, 10
    blt x1, x2, LOOP
    beq x0, x0, BEGIN
```

In VHDL, the manually programmed little-endian instructions stored in instruction memory is as follows:

```vhdl
TYPE memory_data IS ARRAY (0 TO 1023) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
    CONSTANT ROM : memory_data := (
        -- Program (little-endian)

        -- BEGIN: (Address 0)
        0 => x"83", 1 => x"25", 2 => x"45", 3 => x"00",     -- lw x11, 4(x10)
        4 => x"23", 5 => x"24", 6 => x"B5", 7 => x"00",     -- sw x11, 8(x10)
        8 => x"03", 9 => x"26", 10 => x"C0", 11 => x"00",   -- lw x12, 12(x0)
        12 => x"B3", 13 => x"06", 14 => x"B6", 15 => x"00", -- add x13, x12, x11
        16 => x"93", 17 => x"00", 18 => x"00", 19 => x"00", -- addi x1, x0, 0      ; val = 0
        20 => x"13", 21 => x"01", 22 => x"20", 23 => x"03", -- addi x2, x0, 50     ; len = 50
        24 => x"93", 25 => x"01", 26 => x"00", 27 => x"00", -- addi x3, x0, 0      ; i = 0
        -- LOOP: (Address 28)
        28 => x"93", 29 => x"80", 30 => x"A0", 31 => x"00", -- addi x1, x1, 10     ; val = val + 10
        32 => x"E3", 33 => x"CE", 34 => x"20", 35 => x"FE", -- blt  x1, x2, LOOP   ; branch to 28 (offset =-4)
        36 => x"E3", 37 => x"0E", 38 => x"00", 39 => x"FC", -- beq  x0, x0, BEGIN  ; branch to 0  (offset = -36)
        OTHERS => (OTHERS => '0')
    );
```

#### Multi-Cycle Testbench Program

The following testbench program shows that `sw`, `lw`, `add`, `addi`, `jalr`, `sll` and `halt` all work.

The first part reads two numbers from data memory (`256` and `260`) and repeatedly adds the first number to `x6` until `x6` equals the second number. Every intermediate result is written out to memory address `264`. After that, `x8` is loaded with `6`, and `x9` with `25`, then it jumps to the `mult_by_6` subroutine that multiplies `x9` by `6`.

The multiplication by 6 is done by loading `x11` with `1`, `x12` with `2`. Then, we shift `x9` left by `1`, storing the result in `x13`, and also `x9` by `2` and store the result in `x14`. Note that `6 = 0b110`.

The math is as follows ($<<$ denotes the `sll` operator):

$$
6 = 2^2 + 2^1 = \mathrm{0b110} \\
50 = 25 \cdot 2 = 25 << 1 \\
100 = 25 \cdot 2^2 = 25 << 2 \\
(25 << 1) + (25 << 2) = 50 + 100 = 150 \\
\mathbf{25 \cdot 6 = 150}
$$

Following the bit shifting, we add the results `x13` and `x14` together and write the result back to the return value register, `x10`, jumping back to the return address stored in `x1`.



```asm
    lw   x7, 256(x0)
    lw   x8, 260(x0)
LOOP:
    add  x6, x6, x7
    sw   x6, 264(x0)
    beq  x6, x8, DONE
    beq  x0, x0, LOOP
DONE:
    lw   x10, 264(x0)

    addi x8, x0, 6
    addi x9, x0, 25
    jalr x1, 48(x0)
    sw   x10, 268(x0)
    halt

mult_by_6:
    addi x11, x0, 1
    addi x12, x0, 2
    sll  x13, x9, x11
    sll  x14, x9, x12
    add  x10, x13, x14
    jalr x0, 0(x1)
```

In VHDL, aligned in little-endian:

```vhdl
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
        
        -- new program, calls a subroutine that multiplies x9 by 6, returns value is x10
        28 => x"13", 29 => x"04", 30 => x"60", 31 => x"00", -- addi x8, x0, 6
        32 => x"93", 33 => x"04", 34 => x"90", 35 => x"01", -- addi x9, x0, 25
        36 => x"E7", 37 => x"00", 38 => x"00", 39 => x"03", -- jalr x1, 48(x0) (x1 = return addr)
        40 => x"23", 41 => x"26", 42 => x"A0", 43 => x"10", -- sw   x10, 268(x0)
        44 => x"73", 45 => x"00", 46 => x"00", 47 => x"00", -- halt
        -- MULTIPLY BY 6 SUBROUTINE (addr 48)
        48 => x"93", 49 => x"05", 50 => x"10", 51 => x"00", -- addi x11, x0, 1
        52 => x"13", 53 => x"06", 54 => x"20", 55 => x"00", -- addi x12, x0, 2
        56 => x"B3", 57 => x"96", 58 => x"B4", 59 => x"00", -- sll  x13, x9, x11
        60 => x"33", 61 => x"97", 62 => x"C4", 63 => x"00", -- sll  x14, x9, x12
        64 => x"33", 65 => x"85", 66 => x"E6", 67 => x"00", -- add  x10, x13, x14 (x10 = 2*25 + 4*25 = 150 (0x96))
        68 => x"67", 69 => x"80", 70 => x"00", 71 => x"00", -- jalr x0, 0(x1)
        --------------------------------------------------
        -- DATA
        --------------------------------------------------
        256 => x"01", 257 => x"00", 258 => x"00", 259 => x"00", -- x"00000001"
        260 => x"05", 261 => x"00", 262 => x"00", 263 => x"00", -- x"00000005"
        OTHERS => (OTHERS => '0')
    );
```

### Simulation Results
> Include figures and waveforms from the simulation, accompanied by a brief explanation of the observed results and their significance.

#### Single-Cycle Simulation Results

The following simulation results show the correct operation of the program described in the previous section. What should be noted is the program counter (`pc[31:0]`), which jumps back to 0 when the program ends, looping the program over again, and when `x1 < x2`. Also notice that the final value of `x1` is `0x32 = 50`.

![Figure 10: Single-cycle CPU simulation waveform 1](images/single_cycle_tb_1.png)

*Figure 10. Single-cycle CPU simulation waveform 1.*

![Figure 11: Single-cycle CPU simulation waveform 2](images/single_cycle_tb_2.png)

*Figure 11. Single-cycle CPU simulation waveform 2.*

#### Multi-Cycle Simulation Results

The following shows the results for the multi-cycle CPU testbench. What is important is the final value of `x10`, which correctly gets the value `0x96 = 150`. It also should be noted that the lengths of each instruction (in clock cycles) is in line with how many states each instruction has to go through. Additionally, the program counter correctly goes to the correct addresses for the jump instructions.

![Figure 12: Multi-cycle CPU simulation waveform 1](images/multi_cycle_tb_1.png)

*Figure 12. Multi-cycle CPU simulation waveform 1.*

![Figure 13: Multi-cycle CPU simulation waveform 2](images/multi_cycle_tb_2.png)

*Figure 13. Multi-cycle CPU simulation waveform 2.*

![Figure 14: Multi-cycle CPU simulation waveform 3](images/multi_cycle_tb_3.png)

*Figure 14. Multi-cycle CPU simulation waveform 3.*

![Figure 15: Multi-cycle CPU simulation waveform 4](images/multi_cycle_tb_4.png)

*Figure 15. Multi-cycle CPU simulation waveform 4.*

![Figure 16: Multi-cycle CPU simulation waveform 5](images/multi_cycle_tb_5.png)

*Figure 16. Multi-cycle CPU simulation waveform 5.*

## Results 
> Present the results of your implementation, comparing them with expected outcomes. Discuss any discrepancies and analyze the performance of the design.

### Results

#### Single-Cycle CPU

The single-cycle simulation matched the expected loop behavior. The final value of `x1` was `0x32` (50), matching the expected value. The `blt` instruction returned to the loop while `x1 < x2`; once `x1` reached 50, it stopped branching. The following `beq x0, x0, BEGIN` returned the PC to address 0 (Figures 10 and 11).

#### Multi-Cycle CPU

The multi-cycle loop matched its expected result: `x6` reached 5, equal to `x8`, and the waveform shows `x10` loaded with 5 (Figures 12–14).

The multiplication subroutine also produced the expected result. The simulation showed `x10 = 0x96` (150), matching \(25 \times 6\). The `jalr` return took the PC from `0x48` back to `0x28`, the address of the instruction after the call (Figures 15 and 16).

One discrepancy appeared in Figure 16: after the instruction at PC `0x2C` (`halt`), the PC advanced to `0x30` and the CPU began executing the subroutine again. Therefore, the waveform does not show the CPU stopping at `halt`. The halt instruction encoding and the controller’s HALT decode should be checked.
## Conclusion
> Summarize the outcomes of the lab, including any challenges encountered and how they were addressed. Discuss the effectiveness of the design and any potential improvements.

The simulations demonstrated the expected operation of the tested single-cycle and multi-cycle CPU instructions. In the single-cycle design, `x1` reached 50 (`0x32`), and the branch behavior matched the program’s loop conditions. In the multi-cycle design, `x6` reached 5 and the multiplication subroutine produced `x10 = 150` (`0x96`); the `jalr` return also sent the PC back to the instruction after the call.

### Challenges Encountered

One challenge was that the original multi-cycle controller code did not work correctly. We had to debug the FSM and fix its state transitions and control signals so the instructions would run properly.

It was also difficult to check the final assembly program. Assembly can be hard to read, and a mistake in an instruction or branch address can make the CPU go to the wrong place. We used the waveforms to follow the PC, instructions, and register values while checking the program.

The datapath was also hard to follow because it was large and mostly flat. Most of the components were shown at the same level instead of being divided into smaller parts. This made it difficult to track the signals and understand how data moved through the CPU. A clearer schematic or a more modular design would make it easier to debug.


## References
> Cite any references used during the lab, including textbooks, websites, articles or AI Assistants.

## Team Contribution
> Clearly indicate the specific contributions made by each team member in the lab, including design, simulation, implementation, and report writing.
