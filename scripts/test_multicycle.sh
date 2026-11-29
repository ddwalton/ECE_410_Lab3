#!/bin/bash

SRC_DIR="./lab/code/part2/src"
TEST_DIR="./lab/code/part2/test"
COMPILER="ghdl -a"

# Define source files that must be compiled in a specific order
do_second_last=(
    "multi_cycle_controller.vhdl"
    "multi_cycle_datapath.vhdl"
)
do_last=("multi_cycle_riscv.vhdl")

# Helper to check if a filename is in an array
in_array() {
    local target="$1"
    shift
    for item in "$@"; do
        [[ "$item" == "$target" ]] && return 0
    done
    return 1
}

# Collect source and testbench files
mapfile -t src_files < <(find "$SRC_DIR" -maxdepth 1 -type f -print)
mapfile -t test_files < <(find "$TEST_DIR" -maxdepth 1 -type f -print)

# 1. Compile all other source files first
for file in "${src_files[@]}"; do
    base=$(basename "$file")
    if in_array "$base" "${do_second_last[@]}" "${do_last[@]}"; then
        continue
    fi
    echo "Compiling $file..."
    $COMPILER "$file" || exit 1
done

# 2. Compile controller and datapath second-to-last
for base in "${do_second_last[@]}"; do
    echo "Compiling $SRC_DIR/$base..."
    $COMPILER "$SRC_DIR/$base" || exit 1
done

# 3. Compile top-level RISC-V entity last
for base in "${do_last[@]}"; do
    echo "Compiling $SRC_DIR/$base..."
    $COMPILER "$SRC_DIR/$base" || exit 1
done

# 4. Compile all testbench files from TEST_DIR
for file in "${test_files[@]}"; do
    echo "Compiling $file..."
    $COMPILER "$file" || exit 1
done

echo "Elaborating multi_cycle_riscv_tb..."
ghdl -e multi_cycle_riscv_tb

echo "Compilation complete."

echo "Creating wave.vcd in current directory..."
ghdl -r multi_cycle_riscv_tb --ieee-asserts=disable-at-0 --vcd=wave.vcd

echo "Now you can simulate the wave.vcd"