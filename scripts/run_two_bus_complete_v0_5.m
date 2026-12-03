function run_two_bus_complete_v0_5(outDir)
%RUN_TWO_BUS_COMPLETE_V0_5  Remaining checks on Apoorv's two-bus v0.5 model.
%
% Group L : one long run, to see whether the 48 V buck outputs reach 48 V.
% Group S : many load pairs, with the injection taken from the formula
%               injBus1 = (RT/4)*(iL2 - iL1),  injBus2 = -injBus1
%           to see whether the formula gives equal sources in Simulink.
% Group T : loads change while the model is running (50/50 to 10/90 kW at
%           1.0 s), with injection never, at once, or 20 ms later.
%
% The .slx file is never saved. In memory only: the callbacks are pointed at
% this copy, and for group T the four User Inputs constants are replaced by
% Step blocks.
%
% Injection "bus 1" = Converter 21, injection "bus 2" = Converter 12.
% Expected values were calculated in Python from his equations.
% Run only some cases with the environment variable CASES, e.g. CASES=L1,T1
% Look for the line  TWO_BUS_COMPLETE_DONE  at the end of the log.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'two_bus_v0_5_part2');
end
if ~isfolder(outDir), mkdir(outDir); end

modelName = 'hyala_two_bus_grid_v0_5';
modelFile = fullfile(projectDir, 'models', [modelName '.slx']);
initFile  = fullfile(projectDir, 'parameters', 'init_two_bus_grid_v0_5.m');
assert(isfile(modelFile), 'Missing model: %s', modelFile);
assert(isfile(initFile),  'Missing parameter file: %s', initFile);

load_system('simulink');          % replace_block needs the block library loaded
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
RT = evalin('base', 'GRID.RT');

% ---- Steady cases (loads in kW) ----------------------------------------------
%                  id     kW1  kW2  stop  expIS1    expIS2
steady = [ ...
    steadyCase('L1',  10,  90, 3.00,  62.560,  62.563), ...
    steadyCase('S1',  90,  10, 0.75,  62.563,  62.560), ...
    steadyCase('S2',  30,  70, 0.75,  62.561,  62.562), ...
    steadyCase('S3',  70,  30, 0.75,  62.562,  62.561), ...
    steadyCase('S4',   0, 100, 0.75,  62.560,  62.563), ...
    steadyCase('S5', 100,   0, 0.75,  62.563,  62.560), ...
    steadyCase('S6',  20,  20, 0.75,  25.010,  25.010), ...
    steadyCase('S7', 100,  60, 0.75, 100.159, 100.157), ...
    steadyCase('S8',  90,  90, 0.75, 112.700, 112.700)];

% ---- Load-step cases: 50/50 kW to 10/90 kW at tStep ---------------------------
%               id    label                         delay of injection (NaN = never)
steps = [ ...
    stepCase('T0', 'no injection',                    NaN,   59.621, 65.502), ...
    stepCase('T1', 'injection changes at once',       0,     62.560, 62.563), ...
    stepCase('T2', 'injection changes 20 ms later',   0.020, 62.560, 62.563)];

wanted = strtrim(getenv('CASES'));
if ~isempty(wanted)
    list   = strtrim(strsplit(upper(wanted), ','));
    steady = steady(ismember({steady.id}, list));
    steps  = steps(ismember({steps.id}, list));
end

names = {'iT','iS1','iS2','v1','v2','vInj12','vInj21','vB12','vB21'};
root  = [modelName '/User Inputs/'];
blk   = struct('iL1', 'Bus 1 Load Current [A]', 'iL2', 'Bus 2 Load Current [A]', ...
    'inj2', 'Converter 12 Injection Ref [V]', 'inj1', 'Converter 21 Injection Ref [V]');
window = 0.05;

% =============================== Groups L and S ===============================
rows = table();
for k = 1:numel(steady)
    c = steady(k);
    iL1 = c.kW1*1000/800;
    iL2 = c.kW2*1000/800;
    inj1 = RT/4*(iL2 - iL1);
    inj2 = -inj1;
    fprintf('\n=== CASE %s: %g and %g kW, injection %+.4f / %+.4f V, %.2f s ===\n', ...
        c.id, c.kW1, c.kW2, inj1, inj2, c.stop);
    in = Simulink.SimulationInput(modelName);
    in = in.setModelParameter('StopTime', num2str(c.stop, 17));
    in = in.setBlockParameter([root blk.iL1],  'Value', num2str(iL1, 17));
    in = in.setBlockParameter([root blk.iL2],  'Value', num2str(iL2, 17));
    in = in.setBlockParameter([root blk.inj1], 'Value', num2str(inj1, 17));
    in = in.setBlockParameter([root blk.inj2], 'Value', num2str(inj2, 17));
    [sig, runSeconds] = runModel(in, names);
    st = allStats(sig, names, window);

    peak    = max(max(abs(sig.iS1.y)), max(abs(sig.iS2.y)));
    gap     = st.iS1.mean - st.iS2.mean;
    ripple  = max(st.vInj12.p2p, st.vInj21.p2p);
    matches = abs(st.iS1.mean - c.expIS1) < 0.5 && abs(st.iS2.mean - c.expIS2) < 0.5;
    equal   = abs(gap) < 0.2;
    onTgt   = abs(st.vInj21.mean - inj1) < 0.05 && abs(st.vInj12.mean - inj2) < 0.05;
    wobble  = ripple > 0.1;
    settled = max(abs([st.iS1.drift st.iS2.drift])) < 0.1;
    vB      = [st.vB12.mean st.vB21.mean];
    at48    = max(abs(vB - 48)) < 0.01;

    fprintf('Simulated in %.0f s. iS1 %.3f A (expected %.3f), iS2 %.3f A (expected %.3f)\n', ...
        runSeconds, st.iS1.mean, c.expIS1, st.iS2.mean, c.expIS2);
    fprintf('Source gap %.4f A, line current %.3f A, peak source current %.1f A\n', ...
        gap, st.iT.mean, peak);
    fprintf('Injection %.4f / %.4f V, ripple %.4f V, vB %.4f / %.4f V\n', ...
        st.vInj21.mean, st.vInj12.mean, ripple, vB(2), vB(1));
    fprintf('MATCHES=%d  EQUAL=%d  ON_TARGET=%d  WOBBLE=%d  SETTLED=%d  VB_AT_48=%d\n', ...
        matches, equal, onTgt, wobble, settled, at48);

    row = table(string(c.id), c.kW1, c.kW2, inj1, st.iS1.mean, st.iS2.mean, gap, ...
        st.iT.mean, peak, st.vInj21.mean, st.vInj12.mean, ripple, vB(2), vB(1), ...
        matches, equal, onTgt, wobble, settled, at48, ...
        'VariableNames', {'case_id','load1_kW','load2_kW','inj_bus1_ref_V','iS1_A','iS2_A', ...
        'gap_A','iT_A','peak_source_A','vInj_bus1_V','vInj_bus2_V','ripple_V','vB21_V', ...
        'vB12_V','matches','equal','on_target','wobble','settled','vB_at_48'});
    rows = [rows; row]; %#ok<AGROW>
    writetable(rows, fullfile(outDir, 'steady.csv'));
    saveBinned(sig, names, outDir, c.id);
    makePlot(sig, outDir, c.id, sprintf('%g and %g kW', c.kW1, c.kW2), [0 sig.iT.t(end)]);
    clear sig
end

% ================================= Group T ====================================
stepRows = table();
if ~isempty(steps)
    userSys = [modelName '/User Inputs'];
    allBlocks = struct2cell(blk);
    for n = 1:numel(allBlocks)
        replace_block(userSys, 'Name', allBlocks{n}, 'simulink/Sources/Step', 'noprompt');
        assert(strcmp(get_param([root allBlocks{n}], 'BlockType'), 'Step'), ...
            'Could not turn block into a Step: %s', allBlocks{n});
    end
end
tStep = 1.0;
stop  = 2.0;
loadBefore = [62.5 62.5];            % 50 and 50 kW
loadAfter  = [12.5 112.5];           % 10 and 90 kW
for k = 1:numel(steps)
    c = steps(k);
    fprintf('\n=== CASE %s: load step, %s ===\n', c.id, c.label);
    if isnan(c.delay)
        injAfter = 0;
        tInj = tStep;
    else
        injAfter = RT/4*(loadAfter(2) - loadAfter(1));
        tInj = tStep + c.delay;
    end
    in = Simulink.SimulationInput(modelName);
    in = in.setModelParameter('StopTime', num2str(stop, 17));
    in = setStep(in, [root blk.iL1],  tStep, loadBefore(1), loadAfter(1));
    in = setStep(in, [root blk.iL2],  tStep, loadBefore(2), loadAfter(2));
    in = setStep(in, [root blk.inj1], tInj,  0,  injAfter);
    in = setStep(in, [root blk.inj2], tInj,  0, -injAfter);
    [sig, runSeconds] = runModel(in, names);
    st = allStats(sig, names, window);

    dt = 2e-5;
    t  = (tStep:dt:sig.iT.t(end))';
    i1 = onGrid(sig.iS1, t);
    i2 = onGrid(sig.iS2, t);
    q1 = onGrid(sig.vInj21, t);
    q2 = onGrid(sig.vInj12, t);
    after1 = sig.iS1.y(sig.iS1.t >= tStep);
    after2 = sig.iS2.y(sig.iS2.t >= tStep);
    vBall  = [sig.vB12.y(sig.vB12.t >= tStep); sig.vB21.y(sig.vB21.t >= tStep)];
    vBus   = [sig.v1.y(sig.v1.t >= tStep); sig.v2.y(sig.v2.t >= tStep)];
    iBefore = [meanBetween(sig.iS1, tStep-0.05, tStep) meanBetween(sig.iS2, tStep-0.05, tStep)];

    outI = abs(i1 - st.iS1.mean) > 0.5 | abs(i2 - st.iS2.mean) > 0.5;
    tSettleI = lastTime(t, outI) - tStep;
    outQ = (abs(q1 - injAfter) > 0.05 | abs(q2 + injAfter) > 0.05) & t >= tInj;
    tSettleQ = max(lastTime(t, outQ) - tInj, 0);
    maxGap = max(abs(i1 - i2));
    ripple = max(st.vInj12.p2p, st.vInj21.p2p);
    matches = abs(st.iS1.mean - c.expIS1) < 0.5 && abs(st.iS2.mean - c.expIS2) < 0.5;
    wobble  = ripple > 0.1;
    settled = max(abs([st.iS1.drift st.iS2.drift])) < 0.1;

    fprintf('Simulated in %.0f s. Before step: iS %.3f / %.3f A\n', runSeconds, iBefore);
    fprintf('Final: iS %.3f / %.3f A (expected %.3f / %.3f)\n', ...
        st.iS1.mean, st.iS2.mean, c.expIS1, c.expIS2);
    fprintf('After the step: iS1 %.1f to %.1f A, iS2 %.1f to %.1f A, largest gap %.1f A\n', ...
        min(after1), max(after1), min(after2), max(after2), maxGap);
    fprintf('Source currents within 0.5 A of final after %.1f ms\n', 1000*tSettleI);
    fprintf('Injection within 0.05 V of target after %.1f ms; ripple %.4f V\n', ...
        1000*tSettleQ, ripple);
    fprintf('Bus voltage %.2f to %.2f V, vB %.3f to %.3f V\n', ...
        min(vBus), max(vBus), min(vBall), max(vBall));
    fprintf('MATCHES=%d  WOBBLE=%d  SETTLED=%d\n', matches, wobble, settled);

    row = table(string(c.id), string(c.label), st.iS1.mean, st.iS2.mean, ...
        min(after1), max(after1), min(after2), max(after2), maxGap, 1000*tSettleI, ...
        1000*tSettleQ, ripple, min(vBus), max(vBus), min(vBall), max(vBall), ...
        matches, wobble, settled, ...
        'VariableNames', {'case_id','label','iS1_final_A','iS2_final_A','iS1_min_A', ...
        'iS1_max_A','iS2_min_A','iS2_max_A','max_gap_A','current_settle_ms', ...
        'injection_settle_ms','ripple_V','vBus_min_V','vBus_max_V','vB_min_V','vB_max_V', ...
        'matches','wobble','settled'});
    stepRows = [stepRows; row]; %#ok<AGROW>
    writetable(stepRows, fullfile(outDir, 'steps.csv'));
    saveBinned(sig, names, outDir, c.id);
    saveZoom(sig, names, outDir, c.id, tStep - 0.02, tStep + 0.20);
    makePlot(sig, outDir, c.id, ['load step, ' c.label], [tStep-0.02 tStep+0.15]);
    clear sig
end

fprintf('\n');
if ~isempty(rows)
    disp(rows(:, {'case_id','load1_kW','load2_kW','iS1_A','iS2_A','gap_A', ...
        'equal','wobble','vB_at_48'}));
end
if ~isempty(stepRows)
    disp(stepRows(:, {'case_id','iS1_final_A','iS2_final_A','max_gap_A', ...
        'current_settle_ms','wobble','settled'}));
end
fprintf('Results folder: %s\n', outDir);
fprintf('TWO_BUS_COMPLETE_DONE\n');
end

% =============================================================================
function c = steadyCase(id, kW1, kW2, stop, expIS1, expIS2)
c = struct('id', id, 'kW1', kW1, 'kW2', kW2, 'stop', stop, ...
    'expIS1', expIS1, 'expIS2', expIS2);
end

function c = stepCase(id, label, delay, expIS1, expIS2)
c = struct('id', id, 'label', label, 'delay', delay, ...
    'expIS1', expIS1, 'expIS2', expIS2);
end

function in = setStep(in, block, time, before, after)
in = in.setBlockParameter(block, 'Time', num2str(time, 17));
in = in.setBlockParameter(block, 'Before', num2str(before, 17));
in = in.setBlockParameter(block, 'After', num2str(after, 17));
in = in.setBlockParameter(block, 'SampleTime', '0');
end

function [sig, runSeconds] = runModel(in, names)
timer = tic;
out = sim(in);
runSeconds = toc(timer);
sig = struct();
for n = 1:numel(names)
    s = out.get(names{n});
    sig.(names{n}) = struct('t', double(s.time(:)), 'y', double(s.signals.values(:)));
end
end

function st = allStats(sig, names, window)
% Mean and drift on an even time grid, peak-to-peak from the raw samples.
st = struct();
for n = 1:numel(names)
    s = sig.(names{n});
    tEnd = s.t(end);
    tg = tEnd - window + 2e-6*(1:round(window/2e-6))';
    yg = onGrid(s, min(tg, tEnd));
    before = onGrid(s, tg - window);
    raw = s.y(s.t > tEnd - window);
    st.(names{n}) = struct('mean', mean(yg), 'drift', mean(yg) - mean(before), ...
        'p2p', max(raw) - min(raw));
end
end

function y = onGrid(s, t)
[tu, iu] = unique(s.t);
y = interp1(tu, s.y(iu), t, 'linear', 'extrap');
end

function m = meanBetween(s, t0, t1)
m = mean(onGrid(s, (t0:2e-6:t1 - 2e-6)'));
end

function tl = lastTime(t, flag)
i = find(flag, 1, 'last');
if isempty(i), tl = t(1); else, tl = t(i); end
end

function saveBinned(sig, names, outDir, id)
% 1 ms mean/min/max over the whole run.
dt = 2e-6;
perBin = 500;
tg = (0:dt:sig.iT.t(end))';
nb = floor(numel(tg)/perBin);
binned = table(((1:nb)' - 0.5)*perBin*dt, 'VariableNames', {'t_s'});
for n = 1:numel(names)
    M = reshape(onGrid(sig.(names{n}), tg(1:nb*perBin)), perBin, nb);
    binned.([names{n} '_mean']) = mean(M, 1)';
    binned.([names{n} '_min'])  = min(M, [], 1)';
    binned.([names{n} '_max'])  = max(M, [], 1)';
end
writetable(binned, fullfile(outDir, sprintf('binned_%s.csv', id)));
end

function saveZoom(sig, names, outDir, id, t0, t1)
t = (t0:2e-5:t1)';
zoomTable = table(t, 'VariableNames', {'t_s'});
for n = 1:numel(names)
    zoomTable.(names{n}) = onGrid(sig.(names{n}), t);
end
writetable(zoomTable, fullfile(outDir, sprintf('zoom_%s.csv', id)));
end

function makePlot(sig, outDir, id, label, span)
fig = figure('Visible', 'off', 'Position', [100 100 1000 1100]);
layout = tiledlayout(fig, 4, 1, 'TileSpacing', 'compact');
title(layout, sprintf('Two-bus v0.5, case %s: %s', id, label));
from = max(span(1), 0.2);

ax = nexttile(layout);
plot(ax, sig.vInj21.t, sig.vInj21.y, sig.vInj12.t, sig.vInj12.y);
fitY(ax, {sig.vInj21, sig.vInj12}, from, span);
ylabel(ax, 'V'); title(ax, 'Injection voltage');
legend(ax, 'bus 1 side', 'bus 2 side', 'Location', 'best');

ax = nexttile(layout);
plot(ax, sig.iT.t, sig.iT.y);
fitY(ax, {sig.iT}, from, span);
ylabel(ax, 'A'); title(ax, 'Line current (positive: bus 1 helps bus 2)');

ax = nexttile(layout);
plot(ax, sig.iS1.t, sig.iS1.y, sig.iS2.t, sig.iS2.y);
fitY(ax, {sig.iS1, sig.iS2}, from, span);
ylabel(ax, 'A'); title(ax, 'Source currents');
legend(ax, 'source 1', 'source 2', 'Location', 'best');

ax = nexttile(layout);
plot(ax, sig.vB21.t, sig.vB21.y, sig.vB12.t, sig.vB12.y);
fitY(ax, {sig.vB21, sig.vB12}, from, span);
ylabel(ax, 'V'); xlabel(ax, 'time (s)'); title(ax, 'Buck outputs (target 48 V)');
legend(ax, 'converter 21', 'converter 12', 'Location', 'best');

exportgraphics(fig, fullfile(outDir, sprintf('case_%s.png', id)), 'Resolution', 150);
close(fig);
end

function fitY(ax, signals, from, span)
% Show the time span, and scale the vertical axis to the data after "from".
values = [];
for k = 1:numel(signals)
    pick = signals{k}.t >= from & signals{k}.t <= span(2);
    values = [values; signals{k}.y(pick)]; %#ok<AGROW>
end
lo = min(values); hi = max(values);
pad = max(0.1*(hi - lo), 0.05);
xlim(ax, span);
ylim(ax, [lo - pad, hi + pad]);
grid(ax, 'on');
end
