#!/bin/bash
# ============================================================================
# run_two_bus_nn_v0_5.sbatch
# Puts the two-bus NN inside Apoorv's v0.5 model and runs it:
# eight steady load pairs and two load jumps.
#
#   cd ~/hayla_ai
#   git pull
#   mkdir -p logs
#   sbatch scripts/run_two_bus_nn_v0_5.sbatch               # everything
#   CASES=N1 sbatch scripts/run_two_bus_nn_v0_5.sbatch      # only some
#   NN_TS=0.02 sbatch scripts/run_two_bus_nn_v0_5.sbatch    # slower NN
#
# It copies the branch origin/version/v0.5-two-bus-grid into a clean folder
# under results/, adds this project's NN and run script there, and runs it.
# Writes results/two_bus_nn_v0_5/ (nn_steady.csv, nn_jumps.csv, png, csv).
# ============================================================================
#SBATCH --job-name=two_bus_nn
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=01:00:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=24G
#SBATCH --output=logs/two_bus_nn_%j.log
#SBATCH --error=logs/two_bus_nn_%j_error.log

set -euo pipefail
mkdir -p logs
module load matlab/R2025b

PROJ="$SLURM_SUBMIT_DIR"
cd "$PROJ"
REF="${APOORV_REF:-origin/version/v0.5-two-bus-grid}"
git rev-parse --verify --quiet "${REF}^{commit}" >/dev/null \
    || { echo "Branch $REF not found. Run: git fetch origin"; exit 1; }

OUT="$PROJ/results/two_bus_nn_v0_5"
WORK="$OUT/apoorv_clean_${SLURM_JOBID}"
mkdir -p "$WORK"
git archive "$REF" | tar -x -C "$WORK"
mkdir -p "$WORK/nn"
cp "$PROJ/scripts/run_two_bus_nn_v0_5.m" "$WORK/scripts/"
cp "$PROJ/nn/two_bus/two_bus_nn_v1.mat" "$WORK/nn/"

echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_JOBID}"
echo "Model source: $REF  commit $(git rev-parse --short "$REF")  Cases: ${CASES:-all}  NN_TS: ${NN_TS:-0.001}"

cd "$WORK/scripts"
matlab -batch "run_two_bus_nn_v0_5('$OUT')"

echo "Done: $(date)"
