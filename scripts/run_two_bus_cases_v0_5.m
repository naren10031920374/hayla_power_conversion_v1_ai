function run_two_bus_cases_v0_5(outDir)
%RUN_TWO_BUS_CASES_V0_5  Run Apoorv's two-bus v0.5 model on four cases.
%
% The model is used as he committed it. Only these things are set in memory
% (the .slx file is never saved):
%   - the four User Inputs constants (two loads, two injection targets)
%   - the load/start/stop callbacks, because the committed model points to a
%     folder on his own PC
%
% Cases (injection "bus 1" = Converter 21, injection "bus 2" = Converter 12):
%   A  balanced, his default            40.36 / 40.36 A     0     / 0     V
%   B  opposite injection               40.36 / 40.36 A    +0.25 / -0.25 V
%   C  10 and 90 kW, no injection       12.5  / 112.5 A     0     / 0     V
%   D  10 and 90 kW, equal sharing      12.5  / 112.5 A    +0.25 / -0.25 V
%
% Expected steady values were calculated in Python from his equations.
% Run only some cases with the environment variable CASES, e.g. CASES=A,D
%
% This script must sit in the scripts/ folder of a copy of the v0.5 branch.
% Outputs go to outDir: summary.csv, case_<id>.png, binned_<id>.csv, tail_<id>.csv
% Look for the line  TWO_BUS_CASES_DONE  at the end of the log.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'two_bus_v0_5');
end
if ~isfolder(outDir), mkdir(outDir); end

modelName = 'hyala_two_bus_grid_v0_5';
modelFile = fullfile(projectDir, 'models', [modelName '.slx']);
initFile  = fullfile(projectDir, 'parameters', 'init_two_bus_grid_v0_5.m');
assert(isfile(modelFile), 'Missing model: %s', modelFile);
assert(isfile(initFile),  'Missing parameter file: %s', initFile);

% ---- Load the model and point its callbacks at this copy ---------------------
try
    load_system(modelFile);
catch loadError
    if ~bdIsLoaded(modelName), rethrow(loadError); end
    fprintf('NOTE: load callback failed (it points to another PC): %s\n', ...
        loadError.message);
end
cleanup = onCleanup(@() close_system(modelName, 0));
initCmd = sprintf('run(''%s'');', initFile);
set_param(modelName, 'PostLoadFcn', '', 'InitFcn', initCmd, 'StopFcn', '');
evalin('base', initCmd);

% ---- Cases -------------------------------------------------------------------
%             id  label                         iL1    iL2    injBus1 injBus2  iT      iS1     iS2
cases = [ ...
    makeCase('A', 'balanced (his default)',     40.36, 40.36,  0,     0,       0.000,  40.386, 40.386), ...
    makeCase('B', 'opposite injection',         40.36, 40.36,  0.25, -0.25,    2.957,  43.327, 37.446), ...
    makeCase('C', '10 and 90 kW, no injection', 12.5,  112.5,  0,     0,       47.053, 59.621, 65.502), ...
    makeCase('D', '10 and 90 kW, equal share',  12.5,  112.5,  0.25, -0.25,    50.020, 62.561, 62.561)];

wanted = strtrim(getenv('CASES'));
if ~isempty(wanted)
    cases = cases(ismember({cases.id}, strtrim(strsplit(upper(wanted), ','))));
end
assert(~isempty(cases), 'No cases selected. Use CASES=A,B,C,D or leave it empty.');

names = {'iT','iS1','iS2','v1','v2','vInj12','vInj21','vB12','vB21'};
window = 0.05;                       % s, the last part of the run that is judged
rows = table();

for k = 1:numel(cases)
    c = cases(k);
    fprintf('\n=== CASE %s: %s ===\n', c.id, c.label);
    in = Simulink.SimulationInput(modelName);
    root = [modelName '/User Inputs/'];
    in = in.setBlockParameter([root 'Bus 1 Load Current [A]'], ...
        'Value', num2str(c.iLoad1, 17));
    in = in.setBlockParameter([root 'Bus 2 Load Current [A]'], ...
        'Value', num2str(c.iLoad2, 17));
    in = in.setBlockParameter([root 'Converter 12 Injection Ref [V]'], ...
        'Value', num2str(c.injBus2, 17));
    in = in.setBlockParameter([root 'Converter 21 Injection Ref [V]'], ...
        'Value', num2str(c.injBus1, 17));
    timer = tic;
    out = sim(in);
    runSeconds = toc(timer);

    sig = struct();
    for n = 1:numel(names)
        s = out.get(names{n});
        sig.(names{n}) = struct('t', double(s.time(:)), ...
            'y', double(s.signals.values(:)));
    end
    clear out

    st = struct();
    fprintf('Simulated to %.3f s in %.0f s of computer time.\n', ...
        sig.iT.t(end), runSeconds);
    fprintf('Last %.0f ms:\n', 1000*window);
    fprintf('  %-8s %12s %14s %16s\n', 'signal', 'mean', 'peak-to-peak', 'change in mean');
    for n = 1:numel(names)
        st.(names{n}) = tailStats(sig.(names{n}), window);
        fprintf('  %-8s %12.4f %14.4f %16.4f\n', names{n}, ...
            st.(names{n}).mean, st.(names{n}).p2p, st.(names{n}).drift);
    end

    matchOk  = abs(st.iT.mean  - c.expIT)  < 0.5 && ...
               abs(st.iS1.mean - c.expIS1) < 0.5 && ...
               abs(st.iS2.mean - c.expIS2) < 0.5;
    onTarget = abs(st.vInj21.mean - c.injBus1) < 0.05 && ...
               abs(st.vInj12.mean - c.injBus2) < 0.05;
    ripple1  = st.vInj21.p2p;
    ripple2  = st.vInj12.p2p;
    wobble   = max(ripple1, ripple2) > 0.1;
    settled  = max(abs([st.iT.drift st.iS1.drift st.iS2.drift])) < 0.1;
    rippleHz = NaN;
    if wobble
        if ripple1 >= ripple2, rippleHz = st.vInj21.freq; else, rippleHz = st.vInj12.freq; end
    end
    peakSource = max(max(abs(sig.iS1.y)), max(abs(sig.iS2.y)));

    fprintf('Expected: iT %.3f A, iS1 %.3f A, iS2 %.3f A\n', c.expIT, c.expIS1, c.expIS2);
    fprintf('Simulated: iT %.3f A, iS1 %.3f A, iS2 %.3f A\n', ...
        st.iT.mean, st.iS1.mean, st.iS2.mean);
    fprintf('MATCHES_EXPECTED=%d  INJECTION_ON_TARGET=%d  WOBBLE=%d  SETTLED=%d\n', ...
        matchOk, onTarget, wobble, settled);
    fprintf('Injection ripple bus1 %.4f V, bus2 %.4f V, frequency %.0f Hz; peak source current %.1f A\n', ...
        ripple1, ripple2, rippleHz, peakSource);

    row = table(string(c.id), c.iLoad1, c.iLoad2, c.injBus1, c.injBus2, ...
        c.expIT, st.iT.mean, c.expIS1, st.iS1.mean, c.expIS2, st.iS2.mean, ...
        st.vInj21.mean, st.vInj12.mean, ripple1, ripple2, rippleHz, ...
        st.iT.drift, peakSource, matchOk, onTarget, wobble, settled, runSeconds, ...
        'VariableNames', {'case_id','iLoad1_A','iLoad2_A','injRef_bus1_V','injRef_bus2_V', ...
        'iT_expected_A','iT_sim_A','iS1_expected_A','iS1_sim_A','iS2_expected_A','iS2_sim_A', ...
        'vInj_bus1_mean_V','vInj_bus2_mean_V','ripple_bus1_V','ripple_bus2_V','ripple_Hz', ...
        'iT_drift_A','peak_source_A','matches','on_target','wobble','settled','run_s'});
    rows = [rows; row]; %#ok<AGROW>
    writetable(rows, fullfile(outDir, 'summary.csv'));   % saved after every case
    saveTraces(sig, names, outDir, c.id);
    makePlot(sig, c, outDir);
end

fprintf('\n');
disp(rows(:, {'case_id','iT_expected_A','iT_sim_A','ripple_bus1_V','ripple_bus2_V', ...
    'matches','on_target','wobble','settled'}));
fprintf('Results folder: %s\n', outDir);
fprintf('TWO_BUS_CASES_DONE\n');
end

% =============================================================================
function c = makeCase(id, label, iL1, iL2, injBus1, injBus2, expIT, expIS1, expIS2)
c = struct('id', id, 'label', label, 'iLoad1', iL1, 'iLoad2', iL2, ...
    'injBus1', injBus1, 'injBus2', injBus2, ...
    'expIT', expIT, 'expIS1', expIS1, 'expIS2', expIS2);
end

function st = tailStats(s, window)
% Mean, peak-to-peak, drift against the window before, and strongest frequency.
tEnd = s.t(end);
[tu, iu] = unique(s.t);
yu = s.y(iu);
dt = 2e-6;
tg = tEnd - window + dt*(1:round(window/dt))';
yg = interp1(tu, yu, min(tg, tEnd), 'linear');
before = interp1(tu, yu, tg - window, 'linear', 'extrap');
raw = s.y(s.t > tEnd - window);
st.mean  = mean(yg);
st.p2p   = max(raw) - min(raw);
st.drift = mean(yg) - mean(before);
N = numel(yg);
Y = abs(fft(yg - mean(yg)));
[~, i] = max(Y(2:floor(N/2)));
st.freq = i/(N*dt);
end

function saveTraces(sig, names, outDir, id)
% Small files: 1 ms mean/min/max over the whole run, and the last 30 ms.
tEnd = sig.iT.t(end);
dt = 2e-6;
perBin = 500;                                   % 500 x 2 us = 1 ms
tg = (0:dt:tEnd)';
nb = floor(numel(tg)/perBin);
binned = table(((1:nb)' - 0.5)*perBin*dt, 'VariableNames', {'t_s'});
tt = (tEnd - 0.03 : 5e-6 : tEnd)';
tail = table(tt, 'VariableNames', {'t_s'});
for n = 1:numel(names)
    [tu, iu] = unique(sig.(names{n}).t);
    yu = sig.(names{n}).y(iu);
    M = reshape(interp1(tu, yu, tg(1:nb*perBin), 'linear', 'extrap'), perBin, nb);
    binned.([names{n} '_mean']) = mean(M, 1)';
    binned.([names{n} '_min'])  = min(M, [], 1)';
    binned.([names{n} '_max'])  = max(M, [], 1)';
    tail.(names{n}) = interp1(tu, yu, min(tt, tEnd), 'linear');
end
writetable(binned, fullfile(outDir, sprintf('binned_%s.csv', id)));
writetable(tail,   fullfile(outDir, sprintf('tail_%s.csv', id)));
end

function makePlot(sig, c, outDir)
fig = figure('Visible', 'off', 'Position', [100 100 1000 1100]);
layout = tiledlayout(fig, 4, 1, 'TileSpacing', 'compact');
title(layout, sprintf('Two-bus v0.5, case %s: %s (loads %.2f and %.2f A)', ...
    c.id, c.label, c.iLoad1, c.iLoad2));
tEnd = sig.iT.t(end);

ax = nexttile(layout);
plot(ax, sig.vInj21.t, sig.vInj21.y, sig.vInj12.t, sig.vInj12.y);
fitY(ax, {sig.vInj21, sig.vInj12}, 0.2);
ylabel(ax, 'V'); title(ax, 'Injection voltage, whole run (start-up may be off scale)');
legend(ax, 'bus 1 side (converter 21)', 'bus 2 side (converter 12)', 'Location', 'best');

ax = nexttile(layout);
plot(ax, sig.vInj21.t, sig.vInj21.y, sig.vInj12.t, sig.vInj12.y);
xlim(ax, [tEnd-0.03 tEnd]); fitY(ax, {sig.vInj21, sig.vInj12}, tEnd-0.03);
ylabel(ax, 'V'); title(ax, 'Injection voltage, last 30 ms');

ax = nexttile(layout);
plot(ax, sig.iT.t, sig.iT.y); hold(ax, 'on'); yline(ax, c.expIT, 'k--', 'expected');
fitY(ax, {sig.iT}, 0.2, c.expIT);
ylabel(ax, 'A'); title(ax, 'Line current (positive: bus 1 helps bus 2)');

ax = nexttile(layout);
plot(ax, sig.iS1.t, sig.iS1.y, sig.iS2.t, sig.iS2.y);
fitY(ax, {sig.iS1, sig.iS2}, 0.2, [c.expIS1 c.expIS2]);
ylabel(ax, 'A'); xlabel(ax, 'time (s)'); title(ax, 'Source currents');
legend(ax, 'source 1', 'source 2', 'Location', 'best');

exportgraphics(fig, fullfile(outDir, sprintf('case_%s.png', c.id)), 'Resolution', 150);
close(fig);
end

function fitY(ax, signals, fromTime, extra)
% Scale the vertical axis to the data after fromTime (hides the start-up spike).
if nargin < 4, extra = []; end
values = extra(:);
for k = 1:numel(signals)
    values = [values; signals{k}.y(signals{k}.t >= fromTime)]; %#ok<AGROW>
end
lo = min(values); hi = max(values);
pad = max(0.1*(hi - lo), 0.05);
ylim(ax, [lo - pad, hi + pad]);
grid(ax, 'on');
end
