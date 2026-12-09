function run_three_bus_pilot_v0_6(outDir)
%RUN_THREE_BUS_PILOT_V0_6  Pilot runs of Apoorv's v0.6 three-bus ring, model unchanged.
%
% Purpose: find out how long one run takes and how long the readings take to
% settle, BEFORE deciding how big the dataset can be. Nothing is trained here.
%
% The model file is never changed on disk. In memory only:
%   - the load callbacks (which point to another PC) are switched off
%   - the six constants in "User Inputs" are set for each case
%   - RING (the parameter structure the model reads) is set per case
%
% Cases (all loads are currents; kW x 1000 / 800):
%   P1  Apoorv's own demo case, started from his demo values
%       (checks this script against his documented numbers at 0.2 s)
%   P2  10 / 50 / 90 kW, injection 0, started from Apoorv's init function
%   P3  10 / 50 / 90 kW, injection +0.1667 V (bus A), 0 (bus B), -0.1667 V (bus C),
%       started from Apoorv's init function
%   P4  same as P3 but started from his demo values (shows how much longer
%       settling takes when the start is far from the answer)
%
% Environment variables:  CASES=P1,P3   STOP_TIME=0.75
% Look for the line  THREE_BUS_PILOT_DONE  at the end of the log.
%
% Injection applied at a bus = VT (after injection) - vBus (before injection).
% Apoorv's own vInj_* logging names look mislabeled (vInj_CA is the signal of
% converter AB), so they are not used here.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'three_bus_pilot_v0_6');
end
if ~isfolder(outDir), mkdir(outDir); end

modelName = 'hyala_three_bus_ring_v0_6';
modelFile = fullfile(projectDir, 'models', [modelName '.slx']);
initFile  = fullfile(projectDir, 'parameters', 'init_three_bus_ring_v0_6.m');
assert(isfile(modelFile), 'Missing model: %s', modelFile);
assert(isfile(initFile),  'Missing parameter file: %s', initFile);
addpath(fullfile(projectDir, 'parameters'));

stopTime = str2double(getenv('STOP_TIME'));
if isnan(stopTime), stopTime = 0.75; end

load_system('simulink');
try
    load_system(modelFile);
catch loadError
    if ~bdIsLoaded(modelName), rethrow(loadError); end
    fprintf('NOTE: load callback failed (it points to another PC): %s\n', ...
        loadError.message);
end
cleanup = onCleanup(@() close_system(modelName, 0));
set_param(modelName, 'PostLoadFcn', '', 'InitFcn', '', 'StopFcn', '');
evalin('base', sprintf('run(''%s'');', initFile));
RING0 = evalin('base', 'RING');
P     = evalin('base', 'P');
BUCK  = evalin('base', 'BUCK_CTRL');
AFB   = evalin('base', 'AFB_CTRL');
fprintf('Model %s loaded. Stop time %.3g s.\n', modelName, stopTime);

root      = [modelName '/User Inputs/'];
loadNames = {'Bus A Load Current [A]', 'Bus B Load Current [A]', 'Bus C Load Current [A]'};
refNames  = {'Converter AB Injection Ref [V]', 'Converter BC Injection Ref [V]', ...
             'Converter CA Injection Ref [V]'};

needed   = {'vBus_A','vBus_B','vBus_C','VT_A','VT_B','VT_C', ...
            'iTie_AB','iTie_BC','iTie_AC','iSource_A','iSource_B','iSource_C'};
optional = {'iF_A','iF_B','iF_C','iConv_AB','iConv_BC','iConv_CA', ...
            'vB_AB','vB_BC','vB_CA'};

kW = [10 50 90];
cases = {
    makeCase('P1', 'Apoorv demo case, demo start',          [40.36 20.18 30.27], [0.10 0 -0.05], 'demo')
    makeCase('P2', '10/50/90 kW, no injection, case start',  kW*1000/800, [0 0 0],       'case')
    makeCase('P3', '10/50/90 kW, +/-0.1667 V, case start',   kW*1000/800, [0 -1/6 1/6],  'case')
    makeCase('P4', '10/50/90 kW, +/-0.1667 V, demo start',   kW*1000/800, [0 -1/6 1/6],  'demo')
};

wanted = strtrim(getenv('CASES'));
list = {};
if ~isempty(wanted), list = strtrim(strsplit(upper(wanted), ',')); end

summary = table();
window = 0.05;
for k = 1:numel(cases)
    c = cases{k};
    if ~isempty(list) && ~ismember(c.id, list), continue; end
    fprintf('\n=== CASE %s: %s ===\n', c.id, c.label);
    fprintf('Loads %.3f / %.3f / %.3f A (%.1f / %.1f / %.1f kW). Refs AB %+.4f BC %+.4f CA %+.4f V\n', ...
        c.iLoad, c.iLoad*800/1000, c.refs);

    RINGc = RING0;
    startNote = 'demo values';
    if strcmp(c.x0mode, 'case')
        RINGc.iLoad   = struct('A', c.iLoad(1), 'B', c.iLoad(2), 'C', c.iLoad(3));
        RINGc.vInjRef = struct('AB', c.refs(1), 'BC', c.refs(2), 'CA', c.refs(3));
        try
            RINGc.x0 = solve_three_bus_ring_equilibrium(RINGc, P, BUCK, AFB);
            startNote = 'Apoorv init function for this case';
        catch err
            fprintf('NOTE: init function failed for this case (%s). Using demo start.\n', err.message);
            RINGc = RING0;
        end
    end
    fprintf('Start: %s\n', startNote);
    assignin('base', 'RING', RINGc);

    in = Simulink.SimulationInput(modelName);
    in = in.setModelParameter('StopTime', num2str(stopTime, 17));
    for j = 1:3
        in = in.setBlockParameter([root loadNames{j}], 'Value', num2str(c.iLoad(j), 17));
        in = in.setBlockParameter([root refNames{j}],  'Value', num2str(c.refs(j), 17));
    end
    [sig, missing, runSeconds] = runModel(in, [needed optional], numel(needed));
    fprintf('Simulated in %.0f s (%.1f min).\n', runSeconds, runSeconds/60);
    if ~isempty(missing)
        fprintf('NOTE: signals not found (skipped): %s\n', strjoin(missing, ', '));
    end

    tEnd = sig.iSource_A.t(end);
    tg   = (0:2e-6:tEnd)';
    G = struct();
    fields = fieldnames(sig);
    for n = 1:numel(fields)
        G.(fields{n}) = onGrid(sig.(fields{n}), tg);
    end
    G.injA = G.VT_A - G.vBus_A;
    G.injB = G.VT_B - G.vBus_B;
    G.injC = G.VT_C - G.vBus_C;
    names = fieldnames(G);
    last = tg > tEnd - window;

    iS   = [mean(G.iSource_A(last)) mean(G.iSource_B(last)) mean(G.iSource_C(last))];
    tie  = [mean(G.iTie_AB(last)) mean(G.iTie_BC(last)) mean(G.iTie_AC(last))];
    inj  = [mean(G.injA(last)) mean(G.injB(last)) mean(G.injC(last))];
    ripple = max([max(G.injA(last)) - min(G.injA(last)), max(G.injB(last)) - min(G.injB(last)), ...
                  max(G.injC(last)) - min(G.injC(last))]);
    spread = max(iS) - min(iS);
    spreadPct = spread/mean(iS)*100;
    peak = max([max(abs(G.iSource_A)) max(abs(G.iSource_B)) max(abs(G.iSource_C))]);
    drift = max(abs([mean(G.iSource_A(last)) - mean(G.iSource_A(tg > tEnd - 2*window & tg <= tEnd - window)), ...
                     mean(G.iSource_B(last)) - mean(G.iSource_B(tg > tEnd - 2*window & tg <= tEnd - window)), ...
                     mean(G.iSource_C(last)) - mean(G.iSource_C(tg > tEnd - 2*window & tg <= tEnd - window))]));
    settleI = max([settleTime(tg, G.iSource_A, 0.05, window), settleTime(tg, G.iSource_B, 0.05, window), ...
                   settleTime(tg, G.iSource_C, 0.05, window), settleTime(tg, G.iTie_AB, 0.05, window), ...
                   settleTime(tg, G.iTie_BC, 0.05, window), settleTime(tg, G.iTie_AC, 0.05, window)]);
    settleV = max([settleTime(tg, G.injA, 0.005, window), settleTime(tg, G.injB, 0.005, window), ...
                   settleTime(tg, G.injC, 0.005, window)]);

    fprintf('Source currents A/B/C: %.4f / %.4f / %.4f A  (spread %.4f A = %.3f %%)\n', iS, spread, spreadPct);
    fprintf('Line currents AB/BC/AC: %.4f / %.4f / %.4f A\n', tie);
    fprintf('Injection applied at A/B/C: %+.5f / %+.5f / %+.5f V  (ripple %.4f V)\n', inj, ripple);
    fprintf('Peak source current %.1f A. Drift in last 50 ms %.4f A.\n', peak, drift);
    fprintf('Settling (last time outside the band): currents within 0.05 A at %.3f s, injection within 5 mV at %.3f s\n', ...
        settleI, settleV);

    if strcmp(c.id, 'P1')
        at02 = tg > 0.195 & tg <= 0.2;
        tie02 = [mean(G.iTie_AB(at02)) mean(G.iTie_BC(at02)) mean(G.iTie_AC(at02))];
        util02 = 800*[mean(G.iSource_A(at02)) mean(G.iSource_B(at02)) mean(G.iSource_C(at02))]/1e5;
        fprintf('CHECK at 0.2 s  line currents: %.4f / %.4f / %.4f A   (Apoorv documented -7.0592 / 3.6282 / -3.4309)\n', tie02);
        fprintf('CHECK at 0.2 s  source use: %.4f / %.4f / %.4f   (Apoorv documented 0.2391 / 0.2470 / 0.2407)\n', util02);
    end

    row = table(string(c.id), string(startNote), runSeconds, ...
        c.iLoad(1), c.iLoad(2), c.iLoad(3), c.refs(1), c.refs(2), c.refs(3), ...
        iS(1), iS(2), iS(3), spread, spreadPct, tie(1), tie(2), tie(3), ...
        inj(1), inj(2), inj(3), ripple, peak, drift, settleI, settleV, ...
        'VariableNames', {'case_id','start','run_seconds', ...
        'iLoad_A','iLoad_B','iLoad_C','refAB','refBC','refCA', ...
        'iSource_A','iSource_B','iSource_C','spread_A','spread_pct', ...
        'iTie_AB','iTie_BC','iTie_AC','injA_V','injB_V','injC_V','ripple_V', ...
        'peak_source_A','drift_last50ms_A','settle_current_s','settle_inj_s'});
    summary = [summary; row]; %#ok<AGROW>
    writetable(summary, fullfile(outDir, 'pilot_summary.csv'));

    binned = saveBinned(G, names, tg, outDir, c.id);
    makePlot(binned, outDir, c.id, c.label);
    clear sig G tg
end
fprintf('\nTHREE_BUS_PILOT_DONE\n');
end

function c = makeCase(id, label, iLoad, refs, x0mode)
c = struct('id', id, 'label', label, 'iLoad', iLoad, 'refs', refs, 'x0mode', x0mode);
end

function [sig, missing, runSeconds] = runModel(in, names, nRequired)
timer = tic;
out = sim(in);
runSeconds = toc(timer);
sig = struct();
missing = {};
for n = 1:numel(names)
    ok = false;
    try
        s = out.get(names{n});
        if ~isempty(s)
            sig.(names{n}) = struct('t', double(s.time(:)), 'y', double(s.signals.values(:)));
            ok = true;
        end
    catch
    end
    if ~ok
        assert(n > nRequired, 'Required signal not found: %s', names{n});
        missing{end+1} = names{n}; %#ok<AGROW>
    end
end
end

function y = onGrid(s, t)
[tu, iu] = unique(s.t);
y = interp1(tu, s.y(iu), t, 'linear', 'extrap');
end

function ts = settleTime(tg, y, tol, window)
% Last time the signal was further than tol from its final value (mean of the
% last "window" seconds), on a 1 ms grid. 0 = always inside; NaN = never settled.
tEnd = tg(end);
t1 = (0:1e-3:tEnd)';
y1 = interp1(tg, y, t1, 'linear', 'extrap');
final = mean(y(tg > tEnd - window));
idx = find(abs(y1 - final) > tol, 1, 'last');
if isempty(idx)
    ts = 0;
elseif idx >= numel(t1)
    ts = NaN;
else
    ts = t1(idx) + 1e-3;
end
end

function binned = saveBinned(G, names, tg, outDir, id)
% 1 ms mean / min / max over the whole run.
perBin = 500;
nb = floor(numel(tg)/perBin);
binned = table(((1:nb)' - 0.5)*perBin*2e-6, 'VariableNames', {'t_s'});
for n = 1:numel(names)
    M = reshape(G.(names{n})(1:nb*perBin), perBin, nb);
    binned.([names{n} '_mean']) = mean(M, 1)';
    binned.([names{n} '_min'])  = min(M, [], 1)';
    binned.([names{n} '_max'])  = max(M, [], 1)';
end
writetable(binned, fullfile(outDir, sprintf('binned_%s.csv', id)));
end

function makePlot(b, outDir, id, label)
fig = figure('Visible', 'off', 'Position', [100 100 1000 900]);
tl = tiledlayout(fig, 3, 1, 'TileSpacing', 'compact');
title(tl, sprintf('Three-bus v0.6, case %s: %s', id, label));
ax = nexttile(tl);
plot(ax, b.t_s, b.iSource_A_mean, b.t_s, b.iSource_B_mean, b.t_s, b.iSource_C_mean);
grid(ax, 'on'); ylabel(ax, 'A'); title(ax, 'Source currents (goal: equal)');
legend(ax, 'A', 'B', 'C', 'Location', 'best');
ax = nexttile(tl);
plot(ax, b.t_s, b.iTie_AB_mean, b.t_s, b.iTie_BC_mean, b.t_s, b.iTie_AC_mean);
grid(ax, 'on'); ylabel(ax, 'A'); title(ax, 'Line currents');
legend(ax, 'AB', 'BC', 'AC', 'Location', 'best');
ax = nexttile(tl);
plot(ax, b.t_s, b.injA_mean, b.t_s, b.injB_mean, b.t_s, b.injC_mean);
grid(ax, 'on'); ylabel(ax, 'V'); xlabel(ax, 'time (s)');
title(ax, 'Injection applied at each bus (after minus before)');
legend(ax, 'A', 'B', 'C', 'Location', 'best');
exportgraphics(fig, fullfile(outDir, sprintf('case_%s.png', id)), 'Resolution', 150);
close(fig);
end
