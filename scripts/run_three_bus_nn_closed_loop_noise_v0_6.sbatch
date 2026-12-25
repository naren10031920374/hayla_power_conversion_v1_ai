#!/bin/bash
# ============================================================================
# run_three_bus_nn_closed_loop_noise_v0_6.sbatch
# Step 3: the NN reads NOISY sensors in the closed loop on Apoorv's unchanged
# v0.6 Simulink model. For each in-range load setting: run with no injection,
# then 3 rounds of "NN reads the (noisy) sensors, gives the injection, apply it
# in a new run". The spread logged is the TRUE source-current spread.
# In-range loads only (5-100 kW per bus). 2 tasks.
#
#   cd ~/hayla_ai
#   git pull
#   git fetch origin
#   mkdir -p logs
#   sinfo -p standard -s                                          # free nodes?
#   # 1) quick test, one task, 2 load settings, 2 rounds (about 3 minutes):
#   N_IN=2 STEPS=2 sbatch --array=1-1 scripts/run_three_bus_nn_closed_loop_noise_v0_6.sbatch
#   # 2) the real run, 2 tasks x 50 settings (about 15 minutes per task):
#   sbatch scripts/run_three_bus_nn_closed_loop_noise_v0_6.sbatch
#   # 3) comparison arms on the SAME loads and the SAME sensor errors:
#   ARM=a_clean sbatch scripts/run_three_bus_nn_closed_loop_noise_v0_6.sbatch   # version A, no noise training
#   ARM=b_clean sbatch scripts/run_three_bus_nn_closed_loop_noise_v0_6.sbatch   # version B, no noise training
#
# ARM picks the network: b_noisy (default), b_clean, a_clean, a_noisy.
# Settings: N_IN (50) per task, STEPS (3), SEED (3), STOP_TIME (0.6),
#           NOISE_FIXED (0.005), NOISE_FIXED_V (= NOISE_FIXED), JIT_A (0.27), JIT_V (0.1); all noise
#           values 0 = perfect sensors.
# Writes results/three_bus_nn_closed_loop_noise_v0_6/job_<id>/nn_closed_loop_noise_<ARM>_task*.csv
# ============================================================================
#SBATCH --job-name=three_bus_nn_noise
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=01:00:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=32G
#SBATCH --array=1-2
#SBATCH --output=logs/three_bus_nn_noise_%A_%a.log
#SBATCH --error=logs/three_bus_nn_noise_%A_%a_error.log

set -euo pipefail
mkdir -p logs
module load matlab/R2025b

PROJ="$SLURM_SUBMIT_DIR"
cd "$PROJ"
REF="${APOORV_REF:-origin/version/v0.6-three-bus-ring}"
git rev-parse --verify --quiet "${REF}^{commit}" >/dev/null \
    || { echo "Branch $REF not found. Run: git fetch origin"; exit 1; }

ARM="${ARM:-b_noisy}"
case "$ARM" in
    b_noisy) NNF=nn_weights_version_b_noisy.json ;;
    b_clean) NNF=nn_weights_version_b_clean.json ;;
    a_clean) NNF=nn_weights_version_a.json ;;
    a_noisy) NNF=nn_weights_version_a_noisy.json ;;
    *) echo "Unknown ARM '$ARM' (use b_noisy, b_clean, a_clean or a_noisy)"; exit 1 ;;
esac
export NN_JSON="$PROJ/nn/three_bus_v0_6/weights/$NNF"
[ -f "$NN_JSON" ] || { echo "Missing $NN_JSON. Run: git pull"; exit 1; }
export RUN_TAG="$ARM"
export N_IN="${N_IN:-50}"

OUT="$PROJ/results/three_bus_nn_closed_loop_noise_v0_6/job_${SLURM_ARRAY_JOB_ID}"
WORK="$OUT/apoorv_clean_task${SLURM_ARRAY_TASK_ID}"
mkdir -p "$WORK"
git archive "$REF" | tar -x -C "$WORK"
cp "$PROJ/scripts/run_three_bus_nn_closed_loop_noise_v0_6.m" "$WORK/scripts/"

echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_ARRAY_JOB_ID}  Task: ${SLURM_ARRAY_TASK_ID} of ${SLURM_ARRAY_TASK_COUNT}"
echo "Model source: $REF  commit $(git rev-parse --short "$REF")  Arm: $ARM  NN: $NN_JSON"

cd "$WORK/scripts"
matlab -batch "run_three_bus_nn_closed_loop_noise_v0_6('$OUT')"

echo "Done: $(date)"
