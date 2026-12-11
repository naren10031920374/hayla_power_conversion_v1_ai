function run_three_bus_nn_closed_loop_v0_6(outDir)
%RUN_THREE_BUS_NN_CLOSED_LOOP_V0_6  Test the plain NN (version A) on Apoorv's
% v0.6 Simulink model (model unchanged).
%
% For every load setting:
%   step 0   run with zero injection (the "no NN" control)
%   step k   the NN reads the sensors of the previous run (3 load currents,
%            3 line currents, 3 bus voltages before injection, and the
%            injection = voltage after minus before) and gives the injection;
%            a new 0.6 s run applies it. This is repeated STEPS times.
% The source-current spread (largest minus smallest, last 50 ms) is logged at
% every step. Small spread = the three sources share the load equally.
%
% Two groups of load settings, both new (different seed from the training and
% the test sets): "in" = 5-100 kW per bus (the training range) and "out" =
% one or two buses at 100-150 kW (beyond the training range).
%
% Environment variables (defaults): N_IN=10  N_OUT=10 (settings PER TASK)
%   STEPS=3  SEED=3  STOP_TIME=0.6  NN_JSON=<path to nn_weights_version_a.json>
% Writes nn_closed_loop_task<k>.csv. Look for THREE_BUS_NN_CL_DONE.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'three_bus_nn_closed_loop_v0_6');
end
if ~isfolder(outDir), mkdir(outDir); end

nIn      = envNumber('N_IN', 10);
nOut     = envNumber('N_OUT', 10);
nSteps   = envNumber('STEPS', 3);
seedBase = envNumber('SEED', 3);
stopTime = envNumber('STOP_TIME', 0.6);
taskIdx  = envNumber('SLURM_ARRAY_TASK_ID', 1);
nTasks   = envNumber('SLURM_ARRAY_TASK_COUNT', 1);
nnFile   = getenv('NN_JSON');
if isempty(nnFile)
    nnFile = fullfile(projectDir, 'nn', 'three_bus_v0_6', 'weights', 'nn_weights_version_a.json');
end
assert(isfile(nnFile), 'Missing NN weights file: %s', nnFile);
rng(seedBase*1000 + taskIdx, 'twister');
fprintf('Task %d of %d: %d in-range + %d beyond-range settings, %d NN steps, stop time %.2f s, seed %d\n', ...
    taskIdx, nTasks, nIn, nOut, nSteps, stopTime, seedBase*1000 + taskIdx);

net = jsondecode(fileread(nnFile));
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

outFile = fullfile(outDir, sprintf('nn_closed_loop_task%d.csv', taskIdx));
nTotal  = nIn + nOut;
spreads = nan(nTotal, nSteps + 1);
flagged = false(nTotal, 1);
groupIn = false(nTotal, 1);
nRuns = 0;
timerAll = tic;
for s = 1:nTotal
    groupIn(s) = s <= nIn;
    if groupIn(s)
        group = "in";   kW = sampleLoads(5, 100);
    else
        group = "out";  kW = sampleLoadsOutside(150, 270);
    end
    id = sprintf('c%d_%04d', taskIdx, s);
    iLoad = kW(:)*1000/800;
    timerSetting = tic;
    try
        q = zeros(3, 1);
        r = runOne(ctx, iLoad, q);
        rows = stepRow(id, group, kW, iLoad, 0, q, r);
        spreads(s, 1) = r.spread;
        flagged(s) = ~r.settled || r.saturated;
        for k = 1:nSteps
            x = [iLoad; r.tie; r.vBus; r.inj];       % the 12 NN inputs (version A)
            q = nnPredict(net, x);
            q = max(min(q, 5), -5);                  % the model accepts +/-5 V
            r = runOne(ctx, iLoad, q);
            rows = [rows; stepRow(id, group, kW, iLoad, k, q, r)]; %#ok<AGROW>
            spreads(s, k + 1) = r.spread;
            flagged(s) = flagged(s) || ~r.settled || r.saturated;
        end
        nRuns = nRuns + nSteps + 1;
        appendCsv(rows, outFile);
        fprintf('%s %-3s %5.1f %5.1f %5.1f kW  spread A, step 0..%d:%s%s   %3.0f s\n', id, group, kW, nSteps, ...
            sprintf(' %.4f', spreads(s, :)), ternary(flagged(s), '  [FLAGGED]', ''), toc(timerSetting));
    catch err
        fprintf('%s %-3s %5.1f %5.1f %5.1f kW  FAILED  %s\n', id, group, kW, strrep(err.message, newline, ' '));
        flagged(s) = true;
    end
end

fprintf('\n=== Summary (settings not flagged; flagged = a run did not settle or a source hit its limit) ===\n');
for g = 1:2
    sel = (groupIn == (g == 1)) & ~flagged & ~isnan(spreads(:, end));
    name = ternary(g == 1, 'in-range (5-100 kW)', 'beyond-range (100-150 kW)');
    fprintf('%s: %d settings kept, %d flagged or failed\n', name, sum(sel), sum((groupIn == (g == 1)) & flagged));
    if ~any(sel), continue; end
    for k = 0:nSteps
        v = spreads(sel, k + 1);
        fprintf('  step %d%s: spread mean %.4f  median %.4f  max %.4f A   (%d of %d at or below 0.05 A)\n', k, ...
            ternary(k == 0, ' (no NN)', ''), mean(v), median(v), max(v), sum(v <= 0.05), numel(v));
    end
end
fprintf('\nSimulation runs %d, total %.1f min\n', nRuns, toc(timerAll)/60);
fprintf('THREE_BUS_NN_CL_DONE\n');
end

function checkNet(net)
% Same input row as in Python: the MATLAB NN must give the same injection.
x = [22.4444643392482; 128.403411770926; 69.270588961766; 32.6580991598047; -19.2734266202513; 13.3846725395534; 794.51310178314; 793.873950537776; 793.9830096745; -0.2378066022560006; 0.07477248776308443; 0.15844967049008574];
qExpected = [0.16965764922069332; -0.18371429631740696; 0.014056647096713643];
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

function T = stepRow(id, group, kW, iLoad, step, q, r)
s = struct();
s.setting_id = string(id);
s.group = string(group);
s.step = step;
s = addVec(s, 'kW_',     {'A','B','C'},    kW);
s = addVec(s, 'iLoad_',  {'A','B','C'},    iLoad);
s = addVec(s, 'cmd_',    {'A','B','C'},    q);
s = addVec(s, 'inj_',    {'A','B','C'},    r.inj);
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

function kW = sampleLoadsOutside(kHigh, sumMax)
% One bus 100-kHigh kW (25% of settings: two buses); total at most sumMax kW.
while true
    if rand() < 0.25
        kW = [100 + (kHigh - 100)*rand(1, 2), 5 + 95*rand()];
    else
        kW = [100 + (kHigh - 100)*rand(), 5 + 95*rand(1, 2)];
    end
    if sum(kW) <= sumMax, break; end
end
kW = kW(randperm(3));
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
