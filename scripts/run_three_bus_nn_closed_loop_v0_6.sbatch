#!/bin/bash
# ============================================================================
# run_three_bus_nn_closed_loop_v0_6.sbatch
# Test of the plain NN (version A) on Apoorv's unchanged v0.6 Simulink model.
# For each load setting: run with no injection, then 3 rounds of
# "NN reads the sensors, gives the injection, apply it in a new run".
# Reports the source-current spread at every round. 2 tasks.
#
#   cd ~/hayla_ai
#   git pull
#   git fetch origin
#   mkdir -p logs
#   sinfo -p standard -s                                          # free nodes?
#   # 1) quick test, one task, 1 + 1 load settings, 2 rounds (about 3 minutes):
#   N_IN=1 N_OUT=1 STEPS=2 sbatch --array=1-1 scripts/run_three_bus_nn_closed_loop_v0_6.sbatch
#   # 2) the real run, 2 tasks x (10 in-range + 10 beyond-range settings), about 15 minutes:
#   sbatch scripts/run_three_bus_nn_closed_loop_v0_6.sbatch
#
# Settings: N_IN (10), N_OUT (10) per task, STEPS (3), SEED (3), STOP_TIME (0.6)
# Writes results/three_bus_nn_closed_loop_v0_6/job_<id>/nn_closed_loop_task*.csv
# ============================================================================
#SBATCH --job-name=three_bus_nn_cl
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=01:00:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=32G
#SBATCH --array=1-2
#SBATCH --output=logs/three_bus_nn_cl_%A_%a.log
#SBATCH --error=logs/three_bus_nn_cl_%A_%a_error.log

set -euo pipefail
mkdir -p logs
module load matlab/R2025b

PROJ="$SLURM_SUBMIT_DIR"
cd "$PROJ"
REF="${APOORV_REF:-origin/version/v0.6-three-bus-ring}"
git rev-parse --verify --quiet "${REF}^{commit}" >/dev/null \
    || { echo "Branch $REF not found. Run: git fetch origin"; exit 1; }

export NN_JSON="$PROJ/nn/three_bus_v0_6/weights/nn_weights_version_a.json"
[ -f "$NN_JSON" ] || { echo "Missing $NN_JSON. Run: git pull"; exit 1; }

OUT="$PROJ/results/three_bus_nn_closed_loop_v0_6/job_${SLURM_ARRAY_JOB_ID}"
WORK="$OUT/apoorv_clean_task${SLURM_ARRAY_TASK_ID}"
mkdir -p "$WORK"
git archive "$REF" | tar -x -C "$WORK"
cp "$PROJ/scripts/run_three_bus_nn_closed_loop_v0_6.m" "$WORK/scripts/"

echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_ARRAY_JOB_ID}  Task: ${SLURM_ARRAY_TASK_ID} of ${SLURM_ARRAY_TASK_COUNT}"
echo "Model source: $REF  commit $(git rev-parse --short "$REF")  NN: $NN_JSON"

cd "$WORK/scripts"
matlab -batch "run_three_bus_nn_closed_loop_v0_6('$OUT')"

echo "Done: $(date)"
