function generate_three_bus_dataset_v0_6(outDir)
%GENERATE_THREE_BUS_DATASET_V0_6  Dataset for the closed-loop three-bus NN,
% made only from runs of Apoorv's v0.6 Simulink model (model unchanged).
%
% For every random set of three loads (5-100 kW per bus):
%   R0  injection 0                      -> source currents with no help
%   R1  injection +0.1 V at A, -0.1 V at B   (nudge 1)
%   R2  injection +0.1 V at B, -0.1 V at C   (nudge 2)
%       The change in source currents per volt gives how the injection moves
%       them. Simple arithmetic on these three Simulink results gives the
%       injection that should make the three sources equal.
%   R3  run at that injection to confirm (F1, F2 = refinements if the
%       sources are still more than 0.01 A apart)
%   X1.. runs from random other injections (EXTRA_STARTS of them)
% Every run becomes one row: loads, the readings (line currents, bus voltages
% before and after injection, source currents) and the target injection of
% that load setting. Only the last 50 ms of each run is averaged.
%
% Injection q = [at A; at B; at C], sum zero. Converter CA acts at bus A, AB at
% bus B, BC at bus C. Applied injection = VT (after) - vBus (before).
%
% Environment variables (defaults): N_TOTAL=500  EXTRA_STARTS=2  SEED=1
%   STOP_TIME=0.6  SET_MODE=train  ID_PREFIX=(t for train, o for outside).
%   SET_MODE=outside makes a test set BEYOND the training range: one or two
%   buses at 100-150 kW (training stops at 100 kW), with the total kept low
%   enough that no source reaches its 125 A (100 kW) limit.
%   Slurm array variables are read automatically.
% Writes rows_task<k>.csv and skipped_task<k>.csv. Look for THREE_BUS_DATASET_DONE.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'three_bus_dataset_v0_6');
end
if ~isfolder(outDir), mkdir(outDir); end

modelName = 'hyala_three_bus_ring_v0_6';
modelFile = fullfile(projectDir, 'models', [modelName '.slx']);
initFile  = fullfile(projectDir, 'parameters', 'init_three_bus_ring_v0_6.m');
assert(isfile(modelFile), 'Missing model: %s', modelFile);
assert(isfile(initFile),  'Missing parameter file: %s', initFile);

nTotal   = envNumber('N_TOTAL', 500);
nExtra   = envNumber('EXTRA_STARTS', 2);
seedBase = envNumber('SEED', 1);
stopTime = envNumber('STOP_TIME', 0.6);
taskIdx  = envNumber('SLURM_ARRAY_TASK_ID', 1);
nTasks   = envNumber('SLURM_ARRAY_TASK_COUNT', 1);
setMode  = lower(strtrim(getenv('SET_MODE')));
if isempty(setMode), setMode = 'train'; end
assert(any(strcmp(setMode, {'train', 'outside'})), 'SET_MODE must be train or outside');
idPrefix = strtrim(getenv('ID_PREFIX'));
if isempty(idPrefix)
    if strcmp(setMode, 'outside'), idPrefix = 'o'; else, idPrefix = 't'; end
end
nLocal   = floor(nTotal/nTasks) + (taskIdx <= mod(nTotal, nTasks));
rng(seedBase*1000 + taskIdx, 'twister');
fprintf('Task %d of %d: %d load settings, %d extra starts each, stop time %.2f s, seed %d, mode %s, id prefix %s\n', ...
    taskIdx, nTasks, nLocal, nExtra, stopTime, seedBase*1000 + taskIdx, setMode, idPrefix);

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

delta = 0.1;      % nudge size, V
tol   = 0.01;     % accepted source-current spread after confirming, A
qRange = 0.5;     % random starting injections lie within +/- this, V
rowsFile = fullfile(outDir, sprintf('rows_task%d.csv', taskIdx));
skipFile = fullfile(outDir, sprintf('skipped_task%d.csv', taskIdx));

nKept = 0; nSkipped = 0; nRuns = 0;
timerAll = tic;
for s = 1:nLocal
    id = sprintf('%s%d_%04d', idPrefix, taskIdx, s);
    if strcmp(setMode, 'outside')
        kW = sampleLoadsOutside(150, 285);
    else
        kW = sampleLoads(5, 100);
    end
    timerSetting = tic;
    try
        res = processSetting(ctx, id, kW, nExtra, delta, tol, qRange);
    catch err
        res = struct('ok', false, 'reason', string(strrep(err.message, newline, ' ')), ...
            'T', table(), 'nRuns', 0, 'tgt', nan(3,1), 'spread', nan);
    end
    nRuns = nRuns + res.nRuns;
    if res.ok
        nKept = nKept + 1;
        appendCsv(res.T, rowsFile);
        fprintf('%s  %5.1f %5.1f %5.1f kW  KEPT     %d runs, %3.0f s, target q %+.4f %+.4f %+.4f V, confirm spread %.4f A\n', ...
            id, kW, res.nRuns, toc(timerSetting), res.tgt, res.spread);
    else
        nSkipped = nSkipped + 1;
        S = table(string(id), kW(1), kW(2), kW(3), res.reason, ...
            'VariableNames', {'setting_id','kW_A','kW_B','kW_C','reason'});
        appendCsv(S, skipFile);
        fprintf('%s  %5.1f %5.1f %5.1f kW  SKIPPED  %s\n', id, kW, res.reason);
    end
end
fprintf('\nKept %d, skipped %d, simulation runs %d, total %.1f min\n', ...
    nKept, nSkipped, nRuns, toc(timerAll)/60);
fprintf('THREE_BUS_DATASET_DONE\n');
end

function res = processSetting(ctx, id, kW, nExtra, delta, tol, qRange)
iLoad = kW(:)*1000/800;
u1 = [1; -1; 0];
u2 = [0; 1; -1];
res = struct('ok', false, 'reason', "", 'T', table(), 'nRuns', 0, 'tgt', nan(3,1), 'spread', nan);
runs = cell(0, 3);

r0 = runOne(ctx, iLoad, zeros(3,1));
runs(end+1, :) = {'R0', zeros(3,1), r0};
if r0.saturated
    res.reason = "a source reaches its limit with no injection"; res.nRuns = size(runs, 1); return
end
q1 = delta*u1;  r1 = runOne(ctx, iLoad, q1);  runs(end+1, :) = {'R1', q1, r1};
q2 = delta*u2;  r2 = runOne(ctx, iLoad, q2);  runs(end+1, :) = {'R2', q2, r2};

J = [(r1.iS - r0.iS)/delta, (r2.iS - r0.iS)/delta];   % A per volt along each nudge
A = [J, -ones(3, 1)];                                  % unknowns: a, b, common current
x = A \ (-r0.iS);
qc = x(1)*u1 + x(2)*u2;
if max(abs(qc)) > 5
    res.reason = "needed injection is outside +/-5 V"; res.nRuns = size(runs, 1); return
end
rc = runOne(ctx, iLoad, qc);  runs(end+1, :) = {'R3', qc, rc};
for it = 1:2
    if rc.spread <= tol, break; end
    x = A \ (-rc.iS);
    qc = qc + x(1)*u1 + x(2)*u2;
    if max(abs(qc)) > 5
        res.reason = "needed injection is outside +/-5 V"; res.nRuns = size(runs, 1); return
    end
    rc = runOne(ctx, iLoad, qc);  runs(end+1, :) = {sprintf('F%d', it), qc, rc};
end
if rc.saturated
    res.reason = "a source reaches its limit at the target injection"; res.nRuns = size(runs, 1); return
end
for e = 1:nExtra
    qe = qRange*(2*rand(3, 1) - 1);
    qe = qe - mean(qe);
    re = runOne(ctx, iLoad, qe);  runs(end+1, :) = {sprintf('X%d', e), qe, re};
end

converged = rc.spread <= tol;
T = table();
for k = 1:size(runs, 1)
    T = [T; rowTable(id, runs{k, 1}, kW, iLoad, runs{k, 2}, runs{k, 3}, qc, converged)]; %#ok<AGROW>
end
res.ok = true;  res.T = T;  res.nRuns = size(runs, 1);  res.tgt = qc;  res.spread = rc.spread;
if ~converged, res.reason = "kept, not converged"; end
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

function T = rowTable(id, runId, kW, iLoad, q, r, tgt, converged)
s = struct();
s.setting_id = string(id);
s.run_id = string(runId);
s = addVec(s, 'kW_',     {'A','B','C'},    kW);
s = addVec(s, 'iLoad_',  {'A','B','C'},    iLoad);
s = addVec(s, 'cmd_',    {'A','B','C'},    q);
s = addVec(s, 'inj_',    {'A','B','C'},    r.inj);
s = addVec(s, 'vBus_',   {'A','B','C'},    r.vBus);
s = addVec(s, 'VT_',     {'A','B','C'},    r.VT);
s = addVec(s, 'iTie_',   {'AB','BC','AC'}, r.tie);
s = addVec(s, 'iSource_',{'A','B','C'},    r.iS);
s = addVec(s, 'tgt_',    {'A','B','C'},    tgt);
s.spread_A = r.spread;
s.driftI_A = r.driftI;
s.driftV_V = r.driftV;
s.peak_A = r.peak;
s.run_seconds = r.runSeconds;
s.settled = r.settled;
s.converged = converged;
s.usable = r.settled && ~r.saturated;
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
% Test loads beyond the training range (training stops at 100 kW per bus).
% One bus is 100-kHigh kW; in 25% of the settings a second bus is too.
% The three loads add up to at most sumMax kW, so the equal share per source
% stays under its 100 kW (125 A) limit.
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
