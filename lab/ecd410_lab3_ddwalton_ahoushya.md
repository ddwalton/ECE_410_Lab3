# ECE 410 Lab 3: RISC-V CPU design & extension in VHDL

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

### Calculations/Assumptions
> Clearly state any calculations performed and assumptions made during the design process.

For the multi-cycle CPU, the jump and link register (`JALR`) instruction does not set the LSB of the immediate to 0. This is not to the RV32I standard, but for simplicity, this functionality is dropped. We assume that any immediate value used in a `JALR` instruction is even already.

### Flowchart of the Design
> Include a flowchart that illustrates the overall design process or logic flow of your system.

#### Multi-Cycle RISC-V CPU FSM

![alt text](images/multi_cycle_fsm.png)

### Truth Table & Functional Block Diagram
> Provide a truth table for small designs or for internal blocks if the design is complex. This should outline the expected outputs for all possible inputs. Additionally, include a functional block diagram that illustrates the overall structure and major components of your design, showing how different blocks interact with each other.

### Synthesized Schematic
> Include the schematic generated after synthesis, showing the actual hardware implementation of your design. If the schematic is too large, you may break it up into smaller, more manageable pieces for clarity.

#### Single-Cycle RISC-V CPU Schematic

![alt text](images/single_cycle_full.png)

![alt text](images/single_cycle_controller.png)

![alt text](images/single_cycle_datapath.png)

![alt text](images/single_cycle_components.png)

#### Multi-Cycle RISC-V CPU Schematic

![alt text](images/multi_cycle_full.png)

![alt text](images/multi_cycle_controller.png)

![alt text](images/multi_cycle_datapath.png)

![alt text](images/multi_cycle_alu.png)

## Simulation
> Document the simulation and results, including:

### Test Cases Table & Explanation
> Provide a brief explanation of the test cases used to verify the design, including the rationale behind each test and an explanation of edge cases used to verify the design.


### Simulation Results
> Include figures and waveforms from the simulation, accompanied by a brief explanation of the observed results and their significance.

#### Single-Cycle Simulation Results

![alt text](images/single_cycle_tb_1.png)

![alt text](images/single_cycle_tb_2.png)

#### Multi-Cycle Simulation Results

![alt text](images/multi_cycle_tb_1.png)

![alt text](images/multi_cycle_tb_2.png)

![alt text](images/multi_cycle_tb_3.png)

![alt text](images/multi_cycle_tb_4.png)

![alt text](images/multi_cycle_tb_5.png)


## Results 
> Present the results of your implementation, comparing them with expected outcomes. Discuss any discrepancies and analyze the performance of the design.

## Conclusion
> Summarize the outcomes of the lab, including any challenges encountered and how they were addressed. Discuss the effectiveness of the design and any potential improvements.

## References
> Cite any references used during the lab, including textbooks, websites, articles or AI Assistants.

## Team Contribution
> Clearly indicate the specific contributions made by each team member in the lab, including design, simulation, implementation, and report writing.
