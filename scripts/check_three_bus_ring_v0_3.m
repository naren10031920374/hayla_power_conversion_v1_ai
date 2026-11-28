function results = check_three_bus_ring_v0_3()
%CHECK_THREE_BUS_RING_V0_3 Minimal open-loop check of the v0.3 three-bus ring.
%
% The model starts at the designed equilibrium (init_hyala_three_bus_ring.m),
% so a correct model must HOLD that point: states stay put, bus voltages,
% currents and node powers equal the design, and every bus delivers the same
% node power. A wrong sign, wrong port or wrong line direction shows up as drift.
%
% Run this only after inspect_three_bus_ring_model_v0_3 has passed.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_three_bus_ring.m'));

modelName = 'hyala_three_bus_ring_v0_3';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
simOut = sim(modelName, 'ReturnWorkspaceOutputs', 'on');
logs = simOut.logsout;

stateNames = {'iB', 'vB', 'vDC', 'iA', 'vInj'};
initial = zeros(3, 5);
final = zeros(3, 5);
for k = 1:3
    for s = 1:numel(stateNames)
        [first, last] = firstAndLast(logs, sprintf('%s_b%d', stateNames{s}, k));
        initial(k, s) = first;
        final(k, s) = last;
    end
end

vOut = zeros(1, 3);
iSrc = zeros(1, 3);
iBusLoad = zeros(1, 3);
iLine = zeros(1, 3);
lineNames = {'iLine_12', 'iLine_23', 'iLine_31'};
for k = 1:3
    [~, vOut(k)] = firstAndLast(logs, sprintf('vOut_b%d', k));
    [~, iSrc(k)] = firstAndLast(logs, sprintf('iSrc_b%d', k));
    [~, iBusLoad(k)] = firstAndLast(logs, sprintf('iBusLoad_b%d', k));
    [~, iLine(k)] = firstAndLast(logs, lineNames{k});
end
nodePower = vOut.*iSrc;

% ---- Checks ---------------------------------------------------------------
stateDrift = abs(final - initial)./max(1, abs(initial));
assert(max(stateDrift(:)) < 1e-4, ...
    'A state drifted by %.3g (relative) from the designed equilibrium.', ...
    max(stateDrift(:)));

assert(max(abs(vOut - ring.vOut)) < 5e-3, ...
    'Bus voltage differs from the design by %.3g V.', max(abs(vOut - ring.vOut)));
assert(max(abs(iSrc - ring.iSrc)) < 1e-2, ...
    'Source current differs from the design by %.3g A.', max(abs(iSrc - ring.iSrc)));
assert(max(abs(iLine - ring.iLine)) < 1e-2, ...
    'Line current differs from the design by %.3g A.', max(abs(iLine - ring.iLine)));

nodePowerSpread = (max(nodePower) - min(nodePower))/mean(nodePower);
assert(nodePowerSpread < 1e-3, ...
    'Node powers differ by %.3g of their mean.', nodePowerSpread);
assert(abs(mean(nodePower) - ring.nodePowerTarget)/ring.nodePowerTarget < 1e-3, ...
    'Mean node power differs from the design target.');

kclResidual = abs(sum(iSrc) - sum(iBusLoad));
assert(kclResidual < 1e-6, 'Ring KCL residual %.3g A.', kclResidual);

% The five steady-state equations of PLANT_ODE_SPEC.md, evaluated per bus.
residual = zeros(3, 5);
for k = 1:3
    iB = final(k,1); vB = final(k,2); vDC = final(k,3);
    iA = final(k,4); vInj = final(k,5);
    m = 2*ring.dA(k) - 1;
    iSACout = (P.KS*vB - vDC)/P.RSAC;
    iSACin = P.KS*iSACout;
    residual(k,:) = [ ...
        ring.dB(k)*ring.VBus(k) - P.RB*iB - vB, ...          % V, buck inductor
        iB - iSACin - ring.i48Load(k), ...                    % A, buck capacitor
        iSACout - m*iA, ...                                   % A, DC link
        m*vDC - P.RA*iA - vInj, ...                           % V, AFB inductor
        iA - iSrc(k)];                                        % A, injection capacitor
end
assert(max(abs(residual(:))) < 1e-2, ...
    'Steady-state residual %.3g exceeds 0.01.', max(abs(residual(:))));

% ---- Cross-check with the Python reference (same equations, scipy) ---------
if strcmp(ring.scenario, 'example_10_50_90')
    referenceName = 'three_bus_ring_reference.json';
else
    referenceName = ['three_bus_ring_reference_' ring.scenario '.json'];
end
referenceFile = fullfile(projectRoot, 'reference', referenceName);
referenceChecked = false;
if isfile(referenceFile)
    ref = jsondecode(fileread(referenceFile));
    assert(max(abs(ring.dv(:) - ref.design.dv(:))) < 1e-9, ...
        'MATLAB design offsets differ from the Python reference.');
    assert(max(abs(ring.iLine(:) - ref.design.iLine(:))) < 1e-6, ...
        'MATLAB line currents differ from the Python reference.');
    assert(max(abs(ring.iSrc(:) - ref.design.iSrc(:))) < 1e-6, ...
        'MATLAB source currents differ from the Python reference.');
    referenceChecked = true;
end

results = struct();
results.initial = initial;
results.final = final;
results.vOut = vOut;
results.iSrc = iSrc;
results.iLine = iLine;
results.nodePower = nodePower;
results.maxRelativeStateDrift = max(stateDrift(:));
results.maxResidual = max(abs(residual(:)));
results.referenceChecked = referenceChecked;

% Power actually drawn by each load, power each source delivers, and what the
% ring moves. Positive ring flow = the bus receives power from the ring.
loadPower = iBusLoad.*vOut;
ringFlow = loadPower - nodePower;
peakSource = max(nodePower);
peakAlone = max(loadPower);
results.loadPower = loadPower;
results.ringFlowIntoBus = ringFlow;
results.savingPercent = 100*(1 - peakSource/peakAlone);

resultsDir = fullfile(projectRoot, 'results');
if ~isfolder(resultsDir)
    mkdir(resultsDir);
end
if strcmp(ring.scenario, 'example_10_50_90')
    resultsName = 'three_bus_ring_check_v0_3.mat';
else
    resultsName = ['three_bus_ring_check_v0_3_' ring.scenario '.mat'];
end
save(fullfile(resultsDir, resultsName), 'results');

fprintf('SIMULATION_COMPLETE\n');
fprintf('SCENARIO=%s\n', ring.scenario);
fprintf('LOAD_POWER_kW=%.4f %.4f %.4f\n', loadPower/1e3);
fprintf('RING_FLOW_INTO_BUS_kW=%.4f %.4f %.4f\n', ringFlow/1e3);
fprintf('PEAK_SOURCE_kW=%.4f  PEAK_ALONE_kW=%.4f  SAVING_PERCENT=%.2f\n', ...
    peakSource/1e3, peakAlone/1e3, results.savingPercent);
fprintf('VOUT_V=%.6f %.6f %.6f\n', vOut);
fprintf('INJECTION_OFFSET_V=%.6f %.6f %.6f\n', final(:,5) - mean(final(:,5)));
fprintf('LINE_CURRENT_A(1>2,2>3,3>1)=%.4f %.4f %.4f\n', iLine);
fprintf('SOURCE_CURRENT_A=%.4f %.4f %.4f\n', iSrc);
fprintf('NODE_POWER_kW=%.4f %.4f %.4f\n', nodePower/1e3);
fprintf('MAX_RELATIVE_STATE_DRIFT=%.3g\n', results.maxRelativeStateDrift);
fprintf('MAX_ABS_STEADY_STATE_RESIDUAL=%.3g\n', results.maxResidual);
fprintf('PYTHON_REFERENCE_CHECKED=%d\n', referenceChecked);
fprintf('THREE_BUS_CHECK_OK\n');

clear cleanup;
closeIfLoaded(modelName);
end

function [first, last] = firstAndLast(logs, name)
element = logs.getElement(name);
assert(~isempty(element), 'Missing logged signal: %s', name);
values = double(element.Values.Data(:));
assert(all(isfinite(values)), 'Signal %s contains NaN or Inf.', name);
first = values(1);
last = values(end);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
