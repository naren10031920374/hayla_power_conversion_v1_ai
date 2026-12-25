function run_three_bus_nn_closed_loop_noise_v0_6(outDir)
%RUN_THREE_BUS_NN_CLOSED_LOOP_NOISE_V0_6  Step 3: the NN reads NOISY sensors.
% Same repeated-run closed loop as run_three_bus_nn_closed_loop_v0_6.m on
% Apoorv's unchanged v0.6 Simulink model, with two differences:
%   1. Every reading the NN sees has a sensor error added. The Simulink
%      model itself stays perfect, so the spread we log (largest minus
%      smallest source current, last 50 ms) is the TRUE spread.
%   2. The NN can be version B (15 inputs: A's 12 + the 3 source currents).
%
% Sensor error on a reading = true * (1 + FIXED * u) + JIT * z
%   u  uniform in [-1, 1], drawn ONCE per sensor per load setting (a gain
%      error that stays the same on every reading of that sensor)
%   z  normal, drawn fresh on every reading (random jitter)
% This is the same error model the noise-trained network was trained with
% (train_version_b.py): FIXED 0.005, JIT_A 0.27 A on currents, JIT_V 0.1 V
% on voltages. The network reads iLoad, iTie, vBus and (VT - vBus) from the
% SAME run, and for version B also iSource.
%
% Only in-range loads (5-100 kW per bus). No heavy-load test.
% Loads are drawn from the same random stream for every arm and seed, and the
% sensor errors from a separate stream, so two arms with the same SEED see
% the same loads and the same sensor errors.
%
% Environment variables (defaults):
%   N_IN=10 (settings PER TASK)  STEPS=3  SEED=3  STOP_TIME=0.6
%   NOISE_FIXED=0.005  JIT_A=0.27  JIT_V=0.1   (all 0 = perfect sensors)
%   NOISE_FIXED_V=<same as NOISE_FIXED>  fixed gain error of the VOLTAGE sensors only.
%      Leave it out and every sensor gets NOISE_FIXED (the step 3 behaviour). Set it
%      (e.g. 0.005) to raise the error on the current sensors only, as in the
%      current-sensor sweep (current_sensor_sweep.py).
%   NN_JSON=<path to nn_weights_version_b_noisy.json>
%   RUN_TAG=b_noisy   (used in the CSV file name; the file name must differ for every run)
% Writes nn_closed_loop_noise_<RUN_TAG>_task<k>.csv. Look for THREE_BUS_NN_NOISE_DONE.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'three_bus_nn_closed_loop_noise_v0_6');
end
if ~isfolder(outDir), mkdir(outDir); end

nIn      = envNumber('N_IN', 10);
nSteps   = envNumber('STEPS', 3);
seedBase = envNumber('SEED', 3);
stopTime = envNumber('STOP_TIME', 0.6);
fixedErr = envNumber('NOISE_FIXED', 0.005);
jitA     = envNumber('JIT_A', 0.27);
jitV     = envNumber('JIT_V', 0.1);
fixedErrV = envNumber('NOISE_FIXED_V', fixedErr);          % voltage sensors; default = same as currents
taskIdx  = envNumber('SLURM_ARRAY_TASK_ID', 1);
nTasks   = envNumber('SLURM_ARRAY_TASK_COUNT', 1);
tag      = getenv('RUN_TAG');
if isempty(tag), tag = 'b_noisy'; end
nnFile   = getenv('NN_JSON');
if isempty(nnFile)
    nnFile = fullfile(projectDir, 'nn', 'three_bus_v0_6', 'weights', 'nn_weights_version_b_noisy.json');
end
assert(isfile(nnFile), 'Missing NN weights file: %s', nnFile);
rng(seedBase*1000 + taskIdx, 'twister');                          % loads
noiseStream = RandStream('twister', 'Seed', seedBase*1000 + taskIdx + 500000);   % sensor errors
fprintf('Task %d of %d: %d in-range settings, %d NN steps, stop time %.2f s, seed %d\n', ...
    taskIdx, nTasks, nIn, nSteps, stopTime, seedBase*1000 + taskIdx);
fprintf('Arm %s. Sensor error: currents fixed +/-%.3f %% of reading + jitter %.3f A; voltages fixed +/-%.3f %% + jitter %.3f V\n', ...
    tag, 100*fixedErr, jitA, 100*fixedErrV, jitV);

net = jsondecode(fileread(nnFile));
nInputs = numel(net.x_mean);
assert(nInputs == 12 || nInputs == 15, 'NN must have 12 or 15 inputs, found %d.', nInputs);
checkNet(net);

modelName = 'hyala_three_bus_ring_v0_6';
modelFile = fullfile(projectDir, 'models', [modelName '.slx']);
initFile  = fullfile(projectDir, 'parameters', 'init_three_bus_ring_v0_6.m');
assert(isfile(modelFile), 'Missing model: %s', modelFile);
assert(isfile(initFile),  'Missing parameter file: %s', initFile);

load_system('simulink');
try
    load_system(modelFile);
catch loadError
    if ~bdIsLoaded(modelName), rethrow(loadError); end
    fprintf('NOTE: load callback failed (it points to another PC).\n');
end
cleanup = onCleanup(@() close_system(modelName, 0));
set_param(modelName, 'PostLoadFcn', '', 'InitFcn', '', 'StopFcn', '');
evalin('base', sprintf('run(''%s'');', initFile));

ctx = struct();
ctx.model     = modelName;
ctx.root      = [modelName '/User Inputs/'];
ctx.loadNames = {'Bus A Load Current [A]', 'Bus B Load Current [A]', 'Bus C Load Current [A]'};
ctx.refNames  = {'Converter AB Injection Ref [V]', 'Converter BC Injection Ref [V]', ...
                 'Converter CA Injection Ref [V]'};
ctx.names     = {'vBus_A','vBus_B','vBus_C','VT_A','VT_B','VT_C', ...
                 'iTie_AB','iTie_BC','iTie_AC','iSource_A','iSource_B','iSource_C'};
ctx.stopTime  = stopTime;
ctx.window    = 0.05;
ctx.limitA    = 124.9;

outFile = fullfile(outDir, sprintf('nn_closed_loop_noise_%s_task%d.csv', tag, taskIdx));
spreads = nan(nIn, nSteps + 1);
flagged = false(nIn, 1);
nRuns = 0;
timerAll = tic;
for s = 1:nIn
    kW = sampleLoads(5, 100);
    id = sprintf('c%d_%04d', taskIdx, s);
    iLoad = kW(:)*1000/800;
    gainU = 2*rand(noiseStream, 5, 3) - 1;      % fixed gain errors: load, tie, vBus, VT, source
    timerSetting = tic;
    try
        q = zeros(3, 1);
        seen = nan(3, 1);
        r = runOne(ctx, iLoad, q);
        rows = stepRow(id, 'in', kW, iLoad, 0, q, r, seen);
        spreads(s, 1) = r.spread;
        flagged(s) = ~r.settled || r.saturated;
        for k = 1:nSteps
            x = noisyInputs(r, iLoad, gainU, noiseStream, fixedErr, fixedErrV, jitA, jitV, nInputs);
            seen = x(10:12);                         % the (VT - vBus) the NN was shown
            q = nnPredict(net, x);
            q = max(min(q, 5), -5);                  % the model accepts +/-5 V
            r = runOne(ctx, iLoad, q);
            rows = [rows; stepRow(id, 'in', kW, iLoad, k, q, r, seen)]; %#ok<AGROW>
            spreads(s, k + 1) = r.spread;
            flagged(s) = flagged(s) || ~r.settled || r.saturated;
        end
        nRuns = nRuns + nSteps + 1;
        appendCsv(rows, outFile);
        fprintf('%s %5.1f %5.1f %5.1f kW  TRUE spread A, step 0..%d:%s%s   %3.0f s\n', id, kW, nSteps, ...
            sprintf(' %.4f', spreads(s, :)), ternary(flagged(s), '  [FLAGGED]', ''), toc(timerSetting));
    catch err
        fprintf('%s %5.1f %5.1f %5.1f kW  FAILED  %s\n', id, kW, strrep(err.message, newline, ' '));
        flagged(s) = true;
    end
end

fprintf('\n=== Summary, arm %s (settings not flagged; flagged = a run did not settle or a source hit its limit) ===\n', tag);
sel = ~flagged & ~isnan(spreads(:, end));
fprintf('in-range (5-100 kW): %d settings kept, %d flagged or failed\n', sum(sel), sum(flagged));
if any(sel)
    for k = 0:nSteps
        v = spreads(sel, k + 1);
        fprintf('  step %d%s: spread mean %.4f  median %.4f  max %.4f A   (%d of %d at or below 0.05 A)\n', k, ...
            ternary(k == 0, ' (no NN)', ''), mean(v), median(v), max(v), sum(v <= 0.05), numel(v));
    end
end
fprintf('\nSimulation runs %d, total %.1f min\n', nRuns, toc(timerAll)/60);
fprintf('THREE_BUS_NN_NOISE_DONE\n');
end

function x = noisyInputs(r, iLoad, gainU, ns, fixedErr, fixedErrV, jitA, jitV, nInputs)
% The NN input row built from NOISY readings of the run r.
% Reading = true*(1 + fixed*u) + jitter*z.
rd = @(v, row, fx, jit) v(:).*(1 + fx*gainU(row, :)') + jit*randn(ns, 3, 1);
iL = rd(iLoad, 1, fixedErr, jitA);
iT = rd(r.tie, 2, fixedErr, jitA);
vB = rd(r.vBus, 3, fixedErrV, jitV);
vT = rd(r.VT, 4, fixedErrV, jitV);
iS = rd(r.iS, 5, fixedErr, jitA);          % always drawn, so a 12-input arm sees the same errors
x = [iL; iT; vB; vT - vB];
if nInputs == 15
    x = [x; iS];
end
end

function checkNet(net)
% Same input row as in Python: the MATLAB NN must give the same injection.
x12 = [22.4444643392482; 128.403411770926; 69.270588961766; 32.6580991598047; -19.2734266202513; 13.3846725395534; 794.51310178314; 793.873950537776; 793.9830096745; -0.2378066022560006; 0.07477248776308443; 0.15844967049008574];
if numel(net.x_mean) == 12
    x = x12;
    if contains(lower(net.description), 'noisy')
        qExpected = [0.16964874698510402; -0.18341777141142057; 0.013769024426316556];
    else
        qExpected = [0.16965764922069332; -0.18371429631740696; 0.014056647096713643];
    end
else
    x = [x12; 40.1; 41.2; 39.7];
    if contains(lower(net.description), 'noisy')
        qExpected = [0.16958592236300213; -0.18340858621387726; 0.013822663850875133];
    else
        qExpected = [0.17010325304240134; -0.15951705942057132; -0.010586193621830026];
    end
end
q = nnPredict(net, x);
err = max(abs(q(:) - qExpected(:)));
fprintf('NN self-check against Python: largest difference %.2e V\n', err);
assert(err < 1e-7, 'The NN weights were read wrongly: result differs from Python.');
end

function q = nnPredict(net, x)
% Plain NN: scale the inputs, hidden layers with ReLU, linear output.
% Output is [q_A q_B]; the third injection q_C = -(q_A + q_B).
a = (x(:)' - net.x_mean(:)') ./ net.x_std(:)';
nL = numel(net.layers);
for i = 1:nL
    if iscell(net.layers), L = net.layers{i}; else, L = net.layers(i); end
    a = a * L.W + L.b(:)';
    if i < nL, a = max(a, 0); end
end
qAB = a .* net.y_std(:)' + net.y_mean(:)';
q = [qAB(1); qAB(2); -(qAB(1) + qAB(2))];
end

function r = runOne(ctx, iLoad, q)
refs = [q(2) q(3) q(1)];     % converter AB acts at bus B, BC at bus C, CA at bus A
in = Simulink.SimulationInput(ctx.model);
in = in.setModelParameter('StopTime', num2str(ctx.stopTime, 17));
for j = 1:3
    in = in.setBlockParameter([ctx.root ctx.loadNames{j}], 'Value', num2str(iLoad(j), 17));
    in = in.setBlockParameter([ctx.root ctx.refNames{j}],  'Value', num2str(refs(j), 17));
end
timer = tic;
out = sim(in);
r.runSeconds = toc(timer);

w = ctx.window;
vals = zeros(numel(ctx.names), 3);      % last-window mean, previous-window mean, peak
for n = 1:numel(ctx.names)
    s = out.get(ctx.names{n});
    t = double(s.time(:));
    y = double(s.signals.values(:));
    tEnd = t(end);
    vals(n, 1) = winMean(t, y, tEnd - w,   tEnd);
    vals(n, 2) = winMean(t, y, tEnd - 2*w, tEnd - w);
    vals(n, 3) = max(abs(y));
end
r.vBus = vals(1:3, 1);
r.VT   = vals(4:6, 1);
r.inj  = r.VT - r.vBus;
injPrev = vals(4:6, 2) - vals(1:3, 2);
r.tie  = vals(7:9, 1);
r.iS   = vals(10:12, 1);
r.driftI = max(abs(vals(10:12, 1) - vals(10:12, 2)));
r.driftV = max(abs(r.inj - injPrev));
r.peak   = max(vals(10:12, 3));
r.spread = max(r.iS) - min(r.iS);
r.saturated = any(r.iS >= ctx.limitA);
r.settled   = r.driftI < 0.01 && r.driftV < 0.001;
end

function m = winMean(t, y, t0, t1)
pick = t >= t0 - 1e-4 & t <= t1 + 1e-4;
[tu, iu] = unique(t(pick));
yy = y(pick);
yy = yy(iu);
tg = (t0:2e-6:t1)';
m = mean(interp1(tu, yy, tg, 'linear', 'extrap'));
end

function T = stepRow(id, group, kW, iLoad, step, q, r, seen)
s = struct();
s.setting_id = string(id);
s.group = string(group);
s.step = step;
s = addVec(s, 'kW_',     {'A','B','C'},    kW);
s = addVec(s, 'iLoad_',  {'A','B','C'},    iLoad);
s = addVec(s, 'cmd_',    {'A','B','C'},    q);
s = addVec(s, 'inj_',    {'A','B','C'},    r.inj);
s = addVec(s, 'seenInj_',{'A','B','C'},    seen);
s = addVec(s, 'vBus_',   {'A','B','C'},    r.vBus);
s = addVec(s, 'iTie_',   {'AB','BC','AC'}, r.tie);
s = addVec(s, 'iSource_',{'A','B','C'},    r.iS);
s.spread_A = r.spread;
s.driftI_A = r.driftI;
s.driftV_V = r.driftV;
s.peak_A = r.peak;
s.run_seconds = r.runSeconds;
s.settled = r.settled;
s.saturated = r.saturated;
T = struct2table(s);
end

function s = addVec(s, prefix, suffixes, v)
for k = 1:numel(suffixes)
    s.([prefix suffixes{k}]) = v(k);
end
end

function kW = sampleLoads(kMin, kMax)
u = rand();
if u < 0.70
    kW = kMin + (kMax - kMin)*rand(1, 3);              % anywhere in range
elseif u < 0.85
    b = 10 + 85*rand();                                % close to each other
    kW = min(max(b + 20*(rand(1, 3) - 0.5), kMin), kMax);
else
    kW = [5 + 10*rand(), 75 + 25*rand(1, 2)];          % one light, two heavy
    kW = kW(randperm(3));
end
end

function appendCsv(T, file)
if isfile(file)
    writetable(T, file, 'WriteMode', 'append', 'WriteVariableNames', false);
else
    writetable(T, file);
end
end

function v = envNumber(name, default)
v = str2double(getenv(name));
if isnan(v), v = default; end
end

function out = ternary(cond, a, b)
if cond, out = a; else, out = b; end
end
