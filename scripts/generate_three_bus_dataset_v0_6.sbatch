#!/bin/bash
# ============================================================================
# generate_three_bus_dataset_v0_6.sbatch
# Dataset for the closed-loop three-bus NN, made only from runs of Apoorv's
# v0.6 Simulink model (unchanged). A small array of 4 tasks.
#
#   cd ~/hayla_ai
#   git pull
#   git fetch origin
#   mkdir -p logs
#   sinfo -p standard -s                                          # free nodes?
#   # 1) quick test, one task, 3 load settings (about 4 minutes):
#   N_TOTAL=3 sbatch --array=1-1 scripts/generate_three_bus_dataset_v0_6.sbatch
#   # 2) the real run, 500 load settings split over 4 tasks (about 2-3 hours):
#   sbatch scripts/generate_three_bus_dataset_v0_6.sbatch
#   # 3) test set beyond the training range (loads 100-150 kW), quick test then real:
#   SET_MODE=outside SEED=2 N_TOTAL=3 sbatch --array=1-1 scripts/generate_three_bus_dataset_v0_6.sbatch
#   SET_MODE=outside SEED=2 N_TOTAL=100 sbatch scripts/generate_three_bus_dataset_v0_6.sbatch
#
# Settings: N_TOTAL (500), EXTRA_STARTS (2), SEED (1), STOP_TIME (0.6),
#           SET_MODE (train | outside), ID_PREFIX (t for train, o for outside)
# Writes results/three_bus_dataset_v0_6/job_<id>/ (rows_task*.csv, skipped_task*.csv)
# ============================================================================
#SBATCH --job-name=three_bus_data
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=04:00:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=32G
#SBATCH --array=1-4
#SBATCH --output=logs/three_bus_data_%A_%a.log
#SBATCH --error=logs/three_bus_data_%A_%a_error.log

set -euo pipefail
mkdir -p logs
module load matlab/R2025b

PROJ="$SLURM_SUBMIT_DIR"
cd "$PROJ"
REF="${APOORV_REF:-origin/version/v0.6-three-bus-ring}"
git rev-parse --verify --quiet "${REF}^{commit}" >/dev/null \
    || { echo "Branch $REF not found. Run: git fetch origin"; exit 1; }

OUT="$PROJ/results/three_bus_dataset_v0_6/job_${SLURM_ARRAY_JOB_ID}"
WORK="$OUT/apoorv_clean_task${SLURM_ARRAY_TASK_ID}"
mkdir -p "$WORK"
git archive "$REF" | tar -x -C "$WORK"
cp "$PROJ/scripts/generate_three_bus_dataset_v0_6.m" "$WORK/scripts/"

echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_ARRAY_JOB_ID}  Task: ${SLURM_ARRAY_TASK_ID} of ${SLURM_ARRAY_TASK_COUNT}"
echo "Model source: $REF  commit $(git rev-parse --short "$REF")  N_TOTAL: ${N_TOTAL:-500}  SET_MODE: ${SET_MODE:-train}  SEED: ${SEED:-1}"

cd "$WORK/scripts"
matlab -batch "generate_three_bus_dataset_v0_6('$OUT')"

echo "Done: $(date)"
