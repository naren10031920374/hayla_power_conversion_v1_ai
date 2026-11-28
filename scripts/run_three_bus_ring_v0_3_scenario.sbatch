#!/bin/bash
# ============================================================================
# run_three_bus_ring_v0_3_scenario.sbatch
#
# Runs one load scenario on the ALREADY BUILT v0.3 model: inspect, then the
# open-loop check. It does NOT rebuild the model (the model reads its loads and
# design from parameters/init_hyala_three_bus_ring.m, so only that file changes).
#
# Run from the project folder (the folder that contains models/ and scripts/):
#
#   cd ~/hayla_v03
#   RING_SCENARIO=routing_55_17_26 sbatch scripts/run_three_bus_ring_v0_3_scenario.sbatch
#
# Scenarios: example_10_50_90, routing_55_17_26, routing_130_40_60
# Writes only logs/ and results/. Needs models/hyala_three_bus_ring_v0_3.slx.
# ============================================================================
#SBATCH --job-name=three_bus_scn
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=00:20:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=8G
#SBATCH --output=logs/three_bus_scn_%j.log
#SBATCH --error=logs/three_bus_scn_%j_error.log

set -euo pipefail
mkdir -p logs
: "${RING_SCENARIO:?Set RING_SCENARIO, e.g. RING_SCENARIO=routing_55_17_26 sbatch scripts/run_three_bus_ring_v0_3_scenario.sbatch}"
export RING_SCENARIO
module load matlab/R2025b
cd "$SLURM_SUBMIT_DIR/scripts"
echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_JOBID}  Scenario: ${RING_SCENARIO}"
test -f ../models/hyala_three_bus_ring_v0_3.slx || { echo "Model file missing: build it first with run_three_bus_ring_v0_3.sbatch"; exit 1; }
test -f "../reference/three_bus_ring_reference_${RING_SCENARIO}.json" || [ "${RING_SCENARIO}" = "example_10_50_90" ] || { echo "Reference file for ${RING_SCENARIO} is missing in reference/"; exit 1; }

echo "STEP 1: inspect structure, equations, solver and style (scenario ${RING_SCENARIO})"
matlab -batch "inspect_three_bus_ring_model_v0_3"

echo "STEP 2: open-loop check (hold the designed equilibrium for ${RING_SCENARIO})"
matlab -batch "check_three_bus_ring_v0_3"

echo "Done: $(date)"
