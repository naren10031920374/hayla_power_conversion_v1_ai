function run_three_bus_nn_scenarios_v0_6(outDir)
%RUN_THREE_BUS_NN_SCENARIOS_V0_6  Three example scenarios with the full time
% trace, for the professor's meeting slides.
%
% The professor asked for three specific scenarios, each run through the NN
% steps, shown as a graph instead of only a table of errors:
%   1 in_range     all three loads inside the training range (5-100 kW)
%   2 just_beyond  one bus just beyond the range, still close to 100 kW
%   3 far_beyond   one bus far beyond the range, about 140 kW
%
% For every scenario:
%   step 0   zero injection (the "no NN" picture)
%   step k   the NN reads the sensors of the previous segment and gives the
%            injection; the simulation carries on with it applied.
% This script keeps the WHOLE time trace of each segment, not only the mean of
% the last 50 ms, so the plot shows the three source currents coming together
% and then staying flat at steps 2 and 3.
%
% It first tries to continue the simulation from the operating point of the
% previous segment, so the three steps form one continuous run. If the model
% does not support that, it falls back to restarting each segment (the same
% behaviour as run_three_bus_nn_closed_loop_v0_6) and says so in the log and
% in the summary file.
%
% Environment variables (defaults):
%   STEPS=3  SEG_TIME=0.6  TRACE_DT=2e-4  CONTINUE=1
%   SCENARIOS="6.7,57.4,144.2;..."   semicolon-separated kW triples, A,B,C
%   NN_JSON=<path to nn_weights_version_a.json>
% Writes scenario_traces.csv, scenario_summary.csv. Look for THREE_BUS_NN_SCEN_DONE.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'three_bus_nn_scenarios_v0_6');
end
if ~isfolder(outDir), mkdir(outDir); end

nSteps   = envNumber('STEPS', 3);
segTime  = envNumber('SEG_TIME', 0.6);
traceDt  = envNumber('TRACE_DT', 2e-4);
doCont   = envNumber('CONTINUE', 1) ~= 0;
nnFile   = getenv('NN_JSON');
if isempty(nnFile)
    nnFile = fullfile(projectDir, 'nn', 'three_bus_v0_6', 'weights', 'nn_weights_version_a.json');
end
assert(isfile(nnFile), 'Missing NN weights file: %s', nnFile);

names = {'in_range', 'just_beyond', 'far_beyond'};
loads = [30.0  55.0   85.0; ...
         30.0  60.0  110.0; ...
          6.7  57.4  144.2];
labels = {'all loads in range (5-100 kW)', ...
          'one bus just beyond the range', ...
          'one bus far beyond the range'};
custom = getenv('SCENARIOS');
if ~isempty(custom)
    parts = strsplit(strtrim(custom), ';');
    loads = zeros(numel(parts), 3);
    names = cell(1, numel(parts));
    labels = cell(1, numel(parts));
    for i = 1:numel(parts)
        loads(i, :) = str2double(strsplit(strtrim(parts{i}), ','));
        names{i}  = sprintf('scenario%d', i);
        labels{i} = sprintf('%.1f / %.1f / %.1f kW', loads(i, :));
    end
    assert(~any(isnan(loads(:))), 'SCENARIOS must be kW triples such as "30,55,85;30,60,110"');
end
nScen = size(loads, 1);

fprintf('%d scenarios, %d NN steps, %.2f s per segment, trace every %.1f ms\n', ...
    nScen, nSteps, segTime, traceDt*1000);
for i = 1:nScen
    fprintf('  %-12s %6.1f %6.1f %6.1f kW   %s\n', names{i}, loads(i, :), labels{i});
end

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
ctx.segTime   = segTime;
ctx.window    = 0.05;
ctx.limitA    = 124.9;
ctx.traceDt   = traceDt;

traceFile = fullfile(outDir, 'scenario_traces.csv');
sumFile   = fullfile(outDir, 'scenario_summary.csv');
timerAll  = tic;

for s = 1:nScen
    kW    = loads(s, :);
    iLoad = kW(:)*1000/800;
    name  = names{s};
    fprintf('\n=== %s: %.1f / %.1f / %.1f kW (%s) ===\n', name, kW, labels{s});

    q  = zeros(3, 1);
    op = [];
    continuous = doCont;
    for k = 0:nSteps
        tStart = k*segTime;
        [r, op, usedOp] = runSegment(ctx, iLoad, q, tStart, op, continuous);
        if continuous && k > 0 && ~usedOp
            continuous = false;
            fprintf('NOTE: could not continue from the previous operating point; ');
            fprintf('every segment restarts from the model''s initial state.\n');
        end
        appendCsv(traceTable(name, k, r), traceFile);
        appendCsv(summaryRow(name, labels{s}, kW, iLoad, k, q, r, usedOp), sumFile);
        fprintf('  step %d%s  cmd %7.4f %7.4f %7.4f V   iS %8.3f %8.3f %8.3f A   gap %.5f A%s   %3.0f s\n', ...
            k, ternary(k == 0, ' (no NN)', '        '), q, r.iS, r.spread, ...
            ternary(r.saturated, '  [AT LIMIT]', ternary(~r.settled, '  [NOT SETTLED]', '')), r.runSeconds);
        if k < nSteps
            x = [iLoad; r.tie; r.vBus; r.inj];   % the 12 NN inputs (version A)
            q = nnPredict(net, x);
            q = max(min(q, 5), -5);              % the model accepts +/-5 V
        end
    end
end

fprintf('\nTotal %.1f min\n', toc(timerAll)/60);
fprintf('Traces:  %s\n', traceFile);
fprintf('Summary: %s\n', sumFile);
fprintf('THREE_BUS_NN_SCEN_DONE\n');
end

% ---------------------------------------------------------------------------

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

function [r, opOut, usedOp] = runSegment(ctx, iLoad, q, tStart, opIn, continuous)
% One segment of segTime seconds with the loads and the injection held fixed.
% With continuous = true it carries on from the operating point opIn, so the
% segments join into one run; otherwise the segment starts from the model's
% own initial state and its time axis is shifted by tStart.
refs = [q(2) q(3) q(1)];     % converter AB acts at bus B, BC at bus C, CA at bus A
usedOp = false;
opOut  = [];
out    = [];
if continuous
    try
        in = baseInput(ctx, iLoad, refs);
        in = in.setModelParameter('SaveCompleteFinalSimState', 'on');
        in = in.setModelParameter('SaveFinalState', 'on');
        in = in.setModelParameter('FinalStateName', 'xFinal');
        if isempty(opIn)
            in = in.setModelParameter('StopTime', num2str(ctx.segTime, 17));
        else
            in = in.setInitialState(opIn);
            in = in.setModelParameter('StopTime', num2str(tStart + ctx.segTime, 17));
        end
        timer = tic;
        out = sim(in);
        runSeconds = toc(timer);
        opOut  = out.xFinal;
        usedOp = true;
    catch err
        fprintf('NOTE: continuing from the operating point failed (%s).\n', ...
            strrep(err.message, newline, ' '));
        out = [];
    end
end
if isempty(out)
    in = baseInput(ctx, iLoad, refs);
    in = in.setModelParameter('StopTime', num2str(ctx.segTime, 17));
    timer = tic;
    out = sim(in);
    runSeconds = toc(timer);
end

% ---- read the signals, keep the whole trace on a uniform grid -------------
nSig = numel(ctx.names);
tRaw = cell(nSig, 1); yRaw = cell(nSig, 1);
for n = 1:nSig
    sig = out.get(ctx.names{n});
    t = double(sig.time(:));
    y = double(sig.signals.values(:));
    [tu, iu] = unique(t);
    tRaw{n} = tu; yRaw{n} = y(iu);
end
if usedOp && ~isempty(opIn)
    shift = 0;                       % the time axis is already absolute
else
    shift = tStart;                  % a restarted segment begins again at 0
end
tg = (tStart:ctx.traceDt:tStart + ctx.segTime)';
Y  = zeros(numel(tg), nSig);
for n = 1:nSig
    Y(:, n) = interp1(tRaw{n} + shift, yRaw{n}, tg, 'linear', 'extrap');
end
r.t        = tg;
r.trace    = Y;
r.sigNames = ctx.names;

% ---- the same summary numbers as the closed-loop script -------------------
w = ctx.window;
vals = zeros(nSig, 3);                % last-window mean, previous-window mean, peak
for n = 1:nSig
    tAbs = tRaw{n} + shift;
    tEnd = tAbs(end);
    vals(n, 1) = winMean(tAbs, yRaw{n}, tEnd - w,   tEnd);
    vals(n, 2) = winMean(tAbs, yRaw{n}, tEnd - 2*w, tEnd - w);
    vals(n, 3) = max(abs(yRaw{n}));
end
r.runSeconds = runSeconds;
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

function in = baseInput(ctx, iLoad, refs)
in = Simulink.SimulationInput(ctx.model);
for j = 1:3
    in = in.setBlockParameter([ctx.root ctx.loadNames{j}], 'Value', num2str(iLoad(j), 17));
    in = in.setBlockParameter([ctx.root ctx.refNames{j}],  'Value', num2str(refs(j), 17));
end
end

function m = winMean(t, y, t0, t1)
pick = t >= t0 - 1e-4 & t <= t1 + 1e-4;
[tu, iu] = unique(t(pick));
yy = y(pick);
yy = yy(iu);
tg = (t0:2e-6:t1)';
m = mean(interp1(tu, yy, tg, 'linear', 'extrap'));
end

function T = traceTable(name, step, r)
idx = @(s) find(strcmp(r.sigNames, s), 1);
iS  = r.trace(:, [idx('iSource_A') idx('iSource_B') idx('iSource_C')]);
vB  = r.trace(:, [idx('vBus_A')    idx('vBus_B')    idx('vBus_C')]);
VT  = r.trace(:, [idx('VT_A')      idx('VT_B')      idx('VT_C')]);
tie = r.trace(:, [idx('iTie_AB')   idx('iTie_BC')   idx('iTie_AC')]);
T = table();
T.scenario  = repmat(string(name), numel(r.t), 1);
T.step      = repmat(step, numel(r.t), 1);
T.t_s       = r.t;
T.iSource_A = iS(:, 1);  T.iSource_B = iS(:, 2);  T.iSource_C = iS(:, 3);
T.spread_A  = max(iS, [], 2) - min(iS, [], 2);
T.inj_A     = VT(:, 1) - vB(:, 1);
T.inj_B     = VT(:, 2) - vB(:, 2);
T.inj_C     = VT(:, 3) - vB(:, 3);
T.vBus_A    = vB(:, 1);  T.vBus_B = vB(:, 2);  T.vBus_C = vB(:, 3);
T.iTie_AB   = tie(:, 1); T.iTie_BC = tie(:, 2); T.iTie_AC = tie(:, 3);
end

function T = summaryRow(name, label, kW, iLoad, step, q, r, usedOp)
s = struct();
s.scenario = string(name);
s.label = string(label);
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
s.continuous = usedOp;
T = struct2table(s);
end

function s = addVec(s, prefix, suffixes, v)
for k = 1:numel(suffixes)
    s.([prefix suffixes{k}]) = v(k);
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
