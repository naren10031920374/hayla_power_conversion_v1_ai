#!/bin/bash
# ============================================================================
# run_three_bus_nn_scenarios_v0_6.sbatch
# Three example scenarios on Apoorv's unchanged v0.6 Simulink model, with the
# full time trace kept, for the professor's slides.
#   1 in_range     30 / 55 / 85 kW     all inside the training range
#   2 just_beyond  30 / 60 / 110 kW    one bus just beyond the range
#   3 far_beyond   6.7 / 57.4 / 144.2 kW   one bus far beyond (the weak case)
# Each scenario: zero injection, then 3 NN steps, carried on as one run.
#
#   cd ~/hayla_ai
#   git pull
#   git fetch origin
#   mkdir -p logs
#   sinfo -p standard -s                                          # free nodes?
#   # 1) quick test: one scenario, 1 step (about 5 minutes)
#   SCENARIOS="30,55,85" STEPS=1 sbatch scripts/run_three_bus_nn_scenarios_v0_6.sbatch
#   # 2) the real run, all three scenarios, about 15 to 30 minutes:
#   sbatch scripts/run_three_bus_nn_scenarios_v0_6.sbatch
#
# Settings: STEPS (3), SEG_TIME (0.6), TRACE_DT (2e-4), CONTINUE (1),
#           SCENARIOS ("30,55,85;30,60,110;6.7,57.4,144.2")
# Writes results/three_bus_nn_scenarios_v0_6/job_<id>/scenario_traces.csv
#    and                                              scenario_summary.csv
# ============================================================================
#SBATCH --job-name=three_bus_nn_scen
#SBATCH --account=vhbui0
#SBATCH --partition=standard
#SBATCH --time=01:00:00
#SBATCH --nodes=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=32G
#SBATCH --output=logs/three_bus_nn_scen_%j.log
#SBATCH --error=logs/three_bus_nn_scen_%j_error.log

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

OUT="$PROJ/results/three_bus_nn_scenarios_v0_6/job_${SLURM_JOB_ID}"
WORK="$OUT/apoorv_clean"
mkdir -p "$WORK"
git archive "$REF" | tar -x -C "$WORK"
cp "$PROJ/scripts/run_three_bus_nn_scenarios_v0_6.m" "$WORK/scripts/"

echo "Started: $(date)  Host: $(hostname)  Job: ${SLURM_JOB_ID}"
echo "Model source: $REF  commit $(git rev-parse --short "$REF")  NN: $NN_JSON"

cd "$WORK/scripts"
matlab -batch "run_three_bus_nn_scenarios_v0_6('$OUT')"

echo "Done: $(date)"
