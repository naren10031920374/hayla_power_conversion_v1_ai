#!/bin/bash
# ============================================================================
# run_three_bus_ring_v0_3.sbatch
#
# Builds, inspects and checks the three-bus ring model v0.3 with MATLAB R2025b
# on Great Lakes. One small job, four separate MATLAB steps (AGENTS.md: keep
# generation, inspection and simulation separate so a failure is easy to find).
# The job stops at the first step that fails.
#
# Run it from the project folder (the folder that contains models/ and scripts/):
#
#   cd ~/hayla_power_conversion_v1_ai
#   mkdir -p logs
#   sbatch scripts/run_three_bus_ring_v0_3.sbatch
#
# Writes only inside this project: models/ (the new .slx), results/, logs/.
# Does not touch the v0.1 or v0.2 models. Overwrite=true is used because v0.3 is
# still under development and not yet a validated revision.
# ============================================================================
#SBATCH --job-name=three_bus_v0_3
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=00:30:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=8G
#SBATCH --output=logs/three_bus_v0_3_%j.log
#SBATCH --error=logs/three_bus_v0_3_%j_error.log

set -euo pipefail
mkdir -p logs
module load matlab/R2025b
cd "$SLURM_SUBMIT_DIR/scripts"
echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_JOBID}"

echo "STEP 0: can this MATLAB release open the v0.2 model (the source of the three plants)?"
matlab -batch "load_system('../models/hyala_averaged_plant_v0_2.slx'); disp('V0_2_LOAD_OK'); close_system('hyala_averaged_plant_v0_2', 0);"

echo "STEP 1: generate the v0.3 model"
matlab -batch "build_three_bus_ring_model_v0_3(Overwrite=true)"

echo "STEP 2: inspect structure, equations, solver and style"
matlab -batch "inspect_three_bus_ring_model_v0_3"

echo "STEP 3: open-loop check (hold the designed equilibrium)"
matlab -batch "check_three_bus_ring_v0_3"

echo "Done: $(date)"
