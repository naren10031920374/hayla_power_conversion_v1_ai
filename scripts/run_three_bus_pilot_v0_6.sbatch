#!/bin/bash
# ============================================================================
# run_three_bus_pilot_v0_6.sbatch
# Pilot runs of Apoorv's v0.6 three-bus ring model, unchanged. Four cases, one
# after the other in a single job (polite to the shared cluster).
#
#   cd ~/hayla_ai
#   git pull
#   git fetch origin
#   mkdir -p logs
#   sbatch scripts/run_three_bus_pilot_v0_6.sbatch               # all four cases
#   CASES=P1 sbatch scripts/run_three_bus_pilot_v0_6.sbatch      # only some
#
# It copies the branch origin/version/v0.6-three-bus-ring into a clean folder
# under results/, adds the run script there, and runs it.
# Writes results/three_bus_pilot_v0_6/ (pilot_summary.csv, binned_*.csv, case_*.png).
# ============================================================================
#SBATCH --job-name=three_bus_pilot
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=03:00:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=32G
#SBATCH --output=logs/three_bus_pilot_%j.log
#SBATCH --error=logs/three_bus_pilot_%j_error.log

set -euo pipefail
mkdir -p logs
module load matlab/R2025b

PROJ="$SLURM_SUBMIT_DIR"
cd "$PROJ"
REF="${APOORV_REF:-origin/version/v0.6-three-bus-ring}"
git rev-parse --verify --quiet "${REF}^{commit}" >/dev/null \
    || { echo "Branch $REF not found. Run: git fetch origin"; exit 1; }

OUT="$PROJ/results/three_bus_pilot_v0_6"
WORK="$OUT/apoorv_clean_${SLURM_JOBID}"
mkdir -p "$WORK"
git archive "$REF" | tar -x -C "$WORK"
cp "$PROJ/scripts/run_three_bus_pilot_v0_6.m" "$WORK/scripts/"

echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_JOBID}"
echo "Model source: $REF  commit $(git rev-parse --short "$REF")  Cases: ${CASES:-all}  Stop time: ${STOP_TIME:-0.75}"

cd "$WORK/scripts"
matlab -batch "run_three_bus_pilot_v0_6('$OUT')"

echo "Done: $(date)"
