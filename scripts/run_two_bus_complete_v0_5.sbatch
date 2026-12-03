#!/bin/bash
# ============================================================================
# run_two_bus_complete_v0_5.sbatch
# Runs Apoorv's two-bus v0.5 model (controllers on) on four cases.
#
#   cd ~/hayla_v03
#   git pull
#   git fetch origin
#   mkdir -p logs
#   sbatch scripts/run_two_bus_complete_v0_5.sbatch            # all four cases
#   CASES=A sbatch scripts/run_two_bus_complete_v0_5.sbatch    # only some cases
#
# It copies the branch origin/version/v0.5-two-bus-grid into a clean folder
# under results/, adds this project's test script there, and runs it.
# Nothing in the project's models/ or parameters/ folders is touched.
# Writes results/two_bus_v0_5/ (summary.csv, png, csv) and logs/.
# ============================================================================
#SBATCH --job-name=two_bus_complete
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=01:00:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=32G
#SBATCH --output=logs/two_bus_complete_%j.log
#SBATCH --error=logs/two_bus_complete_%j_error.log

set -euo pipefail
mkdir -p logs
module load matlab/R2025b

PROJ="$SLURM_SUBMIT_DIR"
cd "$PROJ"
REF="${APOORV_REF:-origin/version/v0.5-two-bus-grid}"
git rev-parse --verify --quiet "${REF}^{commit}" >/dev/null \
    || { echo "Branch $REF not found. Run: git fetch origin"; exit 1; }

OUT="$PROJ/results/two_bus_v0_5_part2"
WORK="$OUT/apoorv_clean_${SLURM_JOBID}"
mkdir -p "$WORK"
git archive "$REF" | tar -x -C "$WORK"
cp "$PROJ/scripts/run_two_bus_complete_v0_5.m" "$WORK/scripts/"

echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_JOBID}"
echo "Model source: $REF  commit $(git rev-parse --short "$REF")  Cases: ${CASES:-all}"

cd "$WORK/scripts"
matlab -batch "run_two_bus_complete_v0_5('$OUT')"

echo "Done: $(date)"
