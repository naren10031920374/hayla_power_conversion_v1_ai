function run_two_bus_nn_v0_5(outDir)
%RUN_TWO_BUS_NN_V0_5  Put the two-bus NN inside Apoorv's v0.5 model and run it.
%
% In memory only (the .slx file is never saved):
%   - the two constant injection references in "User Inputs" are removed
%   - the NN is built in their place from standard Simulink blocks:
%       load currents -> sample every NN_TS -> NN -> q
%       Converter 21 (bus 1) gets  q,   Converter 12 (bus 2) gets  -q
%   - the load callbacks are pointed at this copy
%   - for the load-jump runs the two load constants become Step blocks
%
% NN file: ../nn/two_bus_nn_v1.mat (made by train_two_bus_nn.py).
% NN_TS (seconds) is an environment variable; default 0.001.
% Run only some cases with CASES, e.g. CASES=N1,R1
% Look for the line  TWO_BUS_NN_DONE  at the end of the log.

scriptDir  = fileparts(mfilename('fullpath'));
projectDir = fileparts(scriptDir);
if nargin < 1 || isempty(outDir)
    outDir = fullfile(projectDir, 'results', 'two_bus_nn_v0_5');
end
if ~isfolder(outDir), mkdir(outDir); end

modelName = 'hyala_two_bus_grid_v0_5';
modelFile = fullfile(projectDir, 'models', [modelName '.slx']);
initFile  = fullfile(projectDir, 'parameters', 'init_two_bus_grid_v0_5.m');
nnFile    = fullfile(projectDir, 'nn', 'two_bus_nn_v1.mat');
assert(isfile(modelFile), 'Missing model: %s', modelFile);
assert(isfile(initFile),  'Missing parameter file: %s', initFile);
assert(isfile(nnFile),    'Missing NN file: %s', nnFile);

nnTs = str2double(getenv('NN_TS'));
if isnan(nnTs), nnTs = 1e-3; end

% ---- The NN file, checked in plain MATLAB before Simulink is touched ---------
M = load(nnFile);
checkDiff = max(abs(nnForward(M, M.check_iL) - M.check_q(:)));
fprintf('NN file check (MATLAB vs Python): largest difference %.2e V\n', checkDiff);
assert(checkDiff < 1e-9, 'MATLAB forward pass does not match Python.');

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

userSys = [modelName '/User Inputs'];
buildNnBlocks(userSys, M, nnTs);
fprintf('NN blocks built inside User Inputs. NN sample time %.4g s.\n', nnTs);

names = {'iT','iS1','iS2','v1','v2','vInj12','vInj21','vB12','vB21','nnRef'};
load1 = 'Bus 1 Load Current [A]';
load2 = 'Bus 2 Load Current [A]';
root  = [userSys '/'];
window = 0.05;

wanted = strtrim(getenv('CASES'));
list   = {};
if ~isempty(wanted), list = strtrim(strsplit(upper(wanted), ',')); end

% =============================== Steady cases =================================
rows = table();
for k = 1:size(M.case_kW, 1)
    id = sprintf('N%d', k);
    if ~isempty(list) && ~ismember(id, list), continue; end
    kW  = M.case_kW(k, :);
    iL  = kW*1000/800;
    qNn = nnForward(M, iL);
    fprintf('\n=== CASE %s: %g and %g kW ===\n', id, kW);
    in = Simulink.SimulationInput(modelName);
    in = in.setModelParameter('StopTime', '0.75');
    in = in.setBlockParameter([root load1], 'Value', num2str(iL(1), 17));
    in = in.setBlockParameter([root load2], 'Value', num2str(iL(2), 17));
    [sig, runSeconds] = runModel(in, names);
    st = allStats(sig, names, window);

    gap     = st.iS1.mean - st.iS2.mean;
    gapZero = M.case_iS_zero(k, 1) - M.case_iS_zero(k, 2);
    ripple  = max(st.vInj12.p2p, st.vInj21.p2p);
    peak    = max(max(abs(sig.iS1.y)), max(abs(sig.iS2.y)));
    blocks  = abs(sig.nnRef.y(end) - qNn) < 1e-6;
    matches = all(abs([st.iS1.mean st.iS2.mean] - M.case_iS_nn(k, :)) < 0.5);
    equal   = abs(gap) < 0.2;
    onTgt   = abs(st.vInj21.mean - qNn) < 0.05 && abs(st.vInj12.mean + qNn) < 0.05;
    wobble  = ripple > 0.1;
    settled = max(abs([st.iS1.drift st.iS2.drift])) < 0.1;

    fprintf('Simulated in %.0f s. NN output %+.5f V (MATLAB check %+.5f V)\n', ...
        runSeconds, sig.nnRef.y(end), qNn);
    fprintf('Injection reached %+.5f (bus 1) and %+.5f V (bus 2), ripple %.4f V\n', ...
        st.vInj21.mean, st.vInj12.mean, ripple);
    fprintf('With NN   : iS1 %.3f A, iS2 %.3f A, gap %+.4f A\n', ...
        st.iS1.mean, st.iS2.mean, gap);
    fprintf('Expected  : iS1 %.3f A, iS2 %.3f A (calculated)\n', M.case_iS_nn(k, :));
    fprintf('Without NN: iS1 %.3f A, iS2 %.3f A, gap %+.4f A (calculated)\n', ...
        M.case_iS_zero(k, :), gapZero);
    fprintf('Peak source current %.1f A\n', peak);
    fprintf('BLOCKS_MATCH=%d  MATCHES=%d  EQUAL=%d  ON_TARGET=%d  WOBBLE=%d  SETTLED=%d\n', ...
        blocks, matches, equal, onTgt, wobble, settled);

    row = table(string(id), kW(1), kW(2), qNn, st.vInj21.mean, st.vInj12.mean, ...
        st.iS1.mean, st.iS2.mean, gap, gapZero, ripple, peak, ...
        blocks, matches, equal, onTgt, wobble, settled, ...
        'VariableNames', {'case_id','load1_kW','load2_kW','nn_q_V','vInj_bus1_V', ...
        'vInj_bus2_V','iS1_A','iS2_A','gap_A','gap_without_nn_A','ripple_V','peak_source_A', ...
        'blocks_match','matches','equal','on_target','wobble','settled'});
    rows = [rows; row]; %#ok<AGROW>
    writetable(rows, fullfile(outDir, 'nn_steady.csv'));
    saveBinned(sig, names, outDir, id);
    makePlot(sig, outDir, id, sprintf('%g and %g kW', kW), [0 sig.iT.t(end)]);
    clear sig
end

% ================================ Load jumps ==================================
%                 id    kW before   kW after
jumps = { 'R1', [50 50], [10 90]; ...
          'R2', [90 10], [10 90]};
if ~isempty(list), jumps = jumps(ismember(jumps(:, 1), list), :); end

stepRows = table();
if ~isempty(jumps)
    loads = {load1, load2};
    for n = 1:2
        replace_block(userSys, 'Name', loads{n}, 'simulink/Sources/Step', 'noprompt');
        assert(strcmp(get_param([root loads{n}], 'BlockType'), 'Step'), ...
            'Could not turn block into a Step: %s', loads{n});
    end
end
tStep = 1.0005;                % half a sample after an NN sample at the default NN_TS
stop  = 1.6;
for k = 1:size(jumps, 1)
    id     = jumps{k, 1};
    before = jumps{k, 2}*1000/800;
    after  = jumps{k, 3}*1000/800;
    qAfter = nnForward(M, after);
    fprintf('\n=== CASE %s: load jump %g/%g kW to %g/%g kW ===\n', ...
        id, jumps{k, 2}, jumps{k, 3});
    in = Simulink.SimulationInput(modelName);
    in = in.setModelParameter('StopTime', num2str(stop, 17));
    for n = 1:2
        block = [root loads{n}];
        in = in.setBlockParameter(block, 'Time', num2str(tStep, 17));
        in = in.setBlockParameter(block, 'Before', num2str(before(n), 17));
        in = in.setBlockParameter(block, 'After', num2str(after(n), 17));
        in = in.setBlockParameter(block, 'SampleTime', '0');
    end
    [sig, runSeconds] = runModel(in, names);
    st = allStats(sig, names, window);

    t  = (tStep:2e-5:sig.iT.t(end))';
    i1 = onGrid(sig.iS1, t);
    i2 = onGrid(sig.iS2, t);
    pre = [meanBetween(sig.iS1, tStep - 0.05, tStep) meanBetween(sig.iS2, tStep - 0.05, tStep)];
    away = abs(i1 - st.iS1.mean) > 0.5 | abs(i2 - st.iS2.mean) > 0.5;
    last = find(away, 1, 'last');
    if isempty(last), settleMs = 0; else, settleMs = 1000*(t(last) - tStep); end
    gap    = st.iS1.mean - st.iS2.mean;
    maxGap = max(abs(i1 - i2));
    peak   = max(max(abs(sig.iS1.y(sig.iS1.t >= tStep))), max(abs(sig.iS2.y(sig.iS2.t >= tStep))));
    ripple = max(st.vInj12.p2p, st.vInj21.p2p);
    blocks  = abs(sig.nnRef.y(end) - qAfter) < 1e-6;
    equal   = abs(gap) < 0.2;
    wobble  = ripple > 0.1;
    settled = max(abs([st.iS1.drift st.iS2.drift])) < 0.1;

    fprintf('Simulated in %.0f s. Before jump: iS %.3f / %.3f A\n', runSeconds, pre);
    fprintf('Final: iS %.3f / %.3f A, gap %+.4f A, NN output %+.5f V\n', ...
        st.iS1.mean, st.iS2.mean, gap, sig.nnRef.y(end));
    fprintf('Largest gap after the jump %.1f A, peak source current %.1f A\n', maxGap, peak);
    fprintf('Source currents within 0.5 A of final after %.1f ms; ripple %.4f V\n', ...
        settleMs, ripple);
    fprintf('BLOCKS_MATCH=%d  EQUAL=%d  WOBBLE=%d  SETTLED=%d\n', blocks, equal, wobble, settled);

    row = table(string(id), st.iS1.mean, st.iS2.mean, gap, maxGap, peak, settleMs, ripple, ...
        blocks, equal, wobble, settled, ...
        'VariableNames', {'case_id','iS1_A','iS2_A','gap_A','max_gap_A','peak_source_A', ...
        'settle_ms','ripple_V','blocks_match','equal','wobble','settled'});
    stepRows = [stepRows; row]; %#ok<AGROW>
    writetable(stepRows, fullfile(outDir, 'nn_jumps.csv'));
    saveBinned(sig, names, outDir, id);
    saveZoom(sig, names, outDir, id, tStep - 0.02, tStep + 0.20);
    makePlot(sig, outDir, id, 'load jump', [tStep - 0.02, tStep + 0.15]);
    clear sig
end

fprintf('\n');
if ~isempty(rows)
    disp(rows(:, {'case_id','load1_kW','load2_kW','nn_q_V','iS1_A','iS2_A', ...
        'gap_A','gap_without_nn_A','equal','wobble'}));
end
if ~isempty(stepRows)
    disp(stepRows(:, {'case_id','iS1_A','iS2_A','gap_A','max_gap_A','settle_ms','equal','wobble'}));
end
fprintf('Results folder: %s\n', outDir);
fprintf('TWO_BUS_NN_DONE\n');
end

% =============================================================================
function q = nnForward(M, iL)
% The NN in plain MATLAB. iL is N-by-2 (A), q is N-by-1 (V, injection at bus 1).
z = (iL - M.x_mean(:)') ./ M.x_std(:)';
for i = 1:double(M.n_layers)
    W = M.(sprintf('W%d', i));
    b = M.(sprintf('b%d', i));
    z = z*W + b(:)';
    if i < double(M.n_layers), z = tanh(z); end
end
q = M.out_mean + M.out_std*z;
if M.residual
    q = q + iL*M.line_w(:) + M.line_b;
end
end

function buildNnBlocks(userSys, M, nnTs)
% Replace the two injection constants by the NN, using standard blocks only.
injBlocks = {'Converter 21 Injection Ref [V]', 'Converter 12 Injection Ref [V]'};
lineNames = {'vInjRef21', 'vInjRef12'};
target = zeros(1, 2);                     % input ports the constants were feeding
for k = 1:2
    lines = get_param([userSys '/' injBlocks{k}], 'LineHandles');
    target(k) = get_param(lines.Outport, 'DstPortHandle');
    delete_line(lines.Outport);
    delete_block([userSys '/' injBlocks{k}]);
end
x = 40;
addBlock(userSys, 'simulink/Signal Routing/Mux', 'NN Inputs', x, 'Inputs', '2');
add_line(userSys, 'Bus 1 Load Current [A]/1', 'NN Inputs/1', 'autorouting', 'on');
add_line(userSys, 'Bus 2 Load Current [A]/1', 'NN Inputs/2', 'autorouting', 'on');
addBlock(userSys, 'simulink/Discrete/Zero-Order Hold', 'NN Sample', x + 90, ...
    'SampleTime', num2str(nnTs, 17));
addBlock(userSys, 'simulink/Math Operations/Bias', 'NN Center', x + 180, ...
    'Bias', num(-M.x_mean(:)'));
addBlock(userSys, 'simulink/Math Operations/Gain', 'NN Scale', x + 270, ...
    'Gain', num(1 ./ M.x_std(:)'), 'Multiplication', 'Element-wise(K.*u)');
connect(userSys, 'NN Inputs', 'NN Sample');
connect(userSys, 'NN Sample', 'NN Center');
connect(userSys, 'NN Center', 'NN Scale');
previous = 'NN Scale';
x = x + 360;
n = double(M.n_layers);
for i = 1:n
    W = M.(sprintf('W%d', i));
    b = M.(sprintf('b%d', i));
    wName = sprintf('NN Weights %d', i);
    bName = sprintf('NN Bias %d', i);
    addBlock(userSys, 'simulink/Math Operations/Gain', wName, x, ...
        'Gain', num(W.'), 'Multiplication', 'Matrix(K*u) (u vector)');
    addBlock(userSys, 'simulink/Math Operations/Bias', bName, x + 90, 'Bias', num(b(:)'));
    connect(userSys, previous, wName);
    connect(userSys, wName, bName);
    previous = bName;
    x = x + 180;
    if i < n
        tName = sprintf('NN Tanh %d', i);
        addBlock(userSys, 'simulink/Math Operations/Trigonometric Function', tName, x, ...
            'Operator', 'tanh');
        connect(userSys, previous, tName);
        previous = tName;
        x = x + 90;
    end
end
addBlock(userSys, 'simulink/Math Operations/Gain', 'NN Output Scale', x, ...
    'Gain', num(M.out_std));
connect(userSys, previous, 'NN Output Scale');
constant = M.out_mean;
if M.residual
    addBlock(userSys, 'simulink/Math Operations/Gain', 'Straight Line', x, ...
        'Gain', num(M.line_w(:)'), 'Multiplication', 'Matrix(K*u) (u vector)');
    connect(userSys, 'NN Sample', 'Straight Line');
    addBlock(userSys, 'simulink/Math Operations/Sum', 'Line Plus NN', x + 90, 'Inputs', '++');
    add_line(userSys, 'NN Output Scale/1', 'Line Plus NN/1', 'autorouting', 'on');
    add_line(userSys, 'Straight Line/1', 'Line Plus NN/2', 'autorouting', 'on');
    previous = 'Line Plus NN';
    constant = constant + M.line_b;
    x = x + 180;
else
    previous = 'NN Output Scale';
    x = x + 90;
end
addBlock(userSys, 'simulink/Math Operations/Bias', 'NN Injection Bus 1', x, 'Bias', num(constant));
connect(userSys, previous, 'NN Injection Bus 1');
addBlock(userSys, 'simulink/Math Operations/Gain', 'NN Injection Bus 2', x + 90, 'Gain', '-1');
connect(userSys, 'NN Injection Bus 1', 'NN Injection Bus 2');
sources = {'NN Injection Bus 1', 'NN Injection Bus 2'};
for k = 1:2
    ports = get_param([userSys '/' sources{k}], 'PortHandles');
    h = add_line(userSys, ports.Outport(1), target(k), 'autorouting', 'on');
    set_param(h, 'Name', lineNames{k});
end
addBlock(userSys, 'simulink/Sinks/To Workspace', 'Log NN Output', x + 90, ...
    'VariableName', 'nnRef', 'SaveFormat', 'Structure With Time');
add_line(userSys, 'NN Injection Bus 1/1', 'Log NN Output/1', 'autorouting', 'on');
end

function addBlock(sys, source, name, x, varargin)
persistent row
if isempty(row), row = 0; end
row = mod(row + 1, 3);
y = 560 + 60*row;
add_block(source, [sys '/' name], 'Position', [x y x + 50 y + 40], varargin{:});
end

function connect(sys, from, to)
add_line(sys, [from '/1'], [to '/1'], 'autorouting', 'on');
end

function s = num(value)
s = mat2str(value, 17);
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

function saveBinned(sig, names, outDir, id)
% 1 ms mean/min/max over the whole run.
dt = 2e-6;
perBin = 500;
tg = (0:dt:sig.iT.t(end))';
nb = floor(numel(tg)/perBin);
binned = table(((1:nb)' - 0.5)*perBin*dt, 'VariableNames', {'t_s'});
for n = 1:numel(names)
    G = reshape(onGrid(sig.(names{n}), tg(1:nb*perBin)), perBin, nb);
    binned.([names{n} '_mean']) = mean(G, 1)';
    binned.([names{n} '_min'])  = min(G, [], 1)';
    binned.([names{n} '_max'])  = max(G, [], 1)';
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
fig = figure('Visible', 'off', 'Position', [100 100 1000 900]);
layout = tiledlayout(fig, 3, 1, 'TileSpacing', 'compact');
title(layout, sprintf('Two-bus v0.5 with NN, case %s: %s', id, label));
from = max(span(1), 0.2);

ax = nexttile(layout);
plot(ax, sig.vInj21.t, sig.vInj21.y, sig.vInj12.t, sig.vInj12.y);
fitY(ax, {sig.vInj21, sig.vInj12}, from, span);
ylabel(ax, 'V'); title(ax, 'Injection voltage set by the NN');
legend(ax, 'bus 1 side', 'bus 2 side', 'Location', 'best');

ax = nexttile(layout);
plot(ax, sig.iT.t, sig.iT.y);
fitY(ax, {sig.iT}, from, span);
ylabel(ax, 'A'); title(ax, 'Line current (positive: bus 1 helps bus 2)');

ax = nexttile(layout);
plot(ax, sig.iS1.t, sig.iS1.y, sig.iS2.t, sig.iS2.y);
fitY(ax, {sig.iS1, sig.iS2}, from, span);
ylabel(ax, 'A'); xlabel(ax, 'time (s)'); title(ax, 'Source currents (goal: equal)');
legend(ax, 'source 1', 'source 2', 'Location', 'best');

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
