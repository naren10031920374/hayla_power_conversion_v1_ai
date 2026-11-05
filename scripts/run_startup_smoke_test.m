function results = run_startup_smoke_test()
%RUN_STARTUP_SMOKE_TEST Run the zero-state nonlinear startup experiment.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelName = 'hyala_averaged_plant_v0_1';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
simOut = sim(modelName, 'ReturnWorkspaceOutputs', 'on');
logs = simOut.logsout;

signalNames = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut', ...
    'm', 'iSAC_out', 'iSAC_in', 'iAFB_in', 'vAFB'};
final = struct();
trajectory = struct();
referenceElement = logs.getElement('iB');
referenceTime = double(referenceElement.Values.Time(:));
assert(numel(referenceTime) > 2, ...
    'The continuous state log does not contain a complete time history.');
for k = 1:numel(signalNames)
    element = logs.getElement(signalNames{k});
    assert(~isempty(element), 'Missing logged signal: %s', signalNames{k});
    time = double(element.Values.Time(:));
    values = double(element.Values.Data(:));
    assert(all(isfinite(values(:))), ...
        'Signal %s contains NaN or Inf.', signalNames{k});

    % Simulink can store mathematically constant signals as one sample. Expand
    % those values over the continuous-state time vector in the saved result so
    % every exported trajectory is directly plottable over the full run.
    if numel(time) == 1
        time = referenceTime;
        values = repmat(values, numel(referenceTime), 1);
    end
    assert(numel(time) == numel(values), ...
        'Time/data size mismatch for logged signal %s.', signalNames{k});
    trajectory.(signalNames{k}) = struct( ...
        'Time', time, 'Data', values);
    final.(signalNames{k}) = double(values(end));
end

% Evaluate the five unscaled steady-state equation residuals. The first and
% fourth are voltage residuals; the other three are current residuals.
residual = struct();
residual.buckInductor_V = scenario.dB*scenario.VBus ...
    - P.RB*final.iB - final.vB;
residual.buckCapacitor_A = final.iB - final.iSAC_in ...
    - scenario.i48Load;
residual.dcLink_A = final.iSAC_out - final.iAFB_in;
residual.afbInductor_V = final.vAFB - P.RA*final.iA ...
    - final.vInj;
residual.injectionCapacitor_A = final.iA - scenario.iLoad;

comparison = struct();
referenceNames = fieldnames(psimRef);
for k = 1:numel(referenceNames)
    name = referenceNames{k};
    comparison.(name).simulated = final.(name);
    comparison.(name).reference = psimRef.(name);
    comparison.(name).relativeError_pct = 100 * ...
        (final.(name) - psimRef.(name))/psimRef.(name);
end

maxVoltageResidual = max(abs([ ...
    residual.buckInductor_V residual.afbInductor_V]));
maxCurrentResidual = max(abs([ ...
    residual.buckCapacitor_A residual.dcLink_A ...
    residual.injectionCapacitor_A]));
relativeErrors = zeros(1, numel(referenceNames));
for k = 1:numel(referenceNames)
    relativeErrors(k) = comparison.(referenceNames{k}).relativeError_pct;
end

assert(maxVoltageResidual < 1e-2, ...
    'Voltage residual %.6g V exceeds the 0.01 V steady-state limit.', ...
    maxVoltageResidual);
assert(maxCurrentResidual < 1e-2, ...
    'Current residual %.6g A exceeds the 0.01 A steady-state limit.', ...
    maxCurrentResidual);
assert(max(abs(relativeErrors)) < 5, ...
    'At least one final state differs from the PSIM reference by 5%% or more.');

results = struct();
results.scenario = scenario;
results.parameters = P;
results.final = final;
results.trajectory = trajectory;
results.residual = residual;
results.psimComparison = comparison;
results.stopTime = simOut.tout(end);

resultsDir = fullfile(projectRoot, 'results');
if ~isfolder(resultsDir)
    mkdir(resultsDir);
end
save(fullfile(resultsDir, 'startup_smoke_v0_1.mat'), 'results');

fprintf('SIMULATION_COMPLETE\n');
fprintf('FINAL_iB_A=%.9g\n', final.iB);
fprintf('FINAL_vB_V=%.9g\n', final.vB);
fprintf('FINAL_vDC_V=%.9g\n', final.vDC);
fprintf('FINAL_iA_A=%.9g\n', final.iA);
fprintf('FINAL_vInj_V=%.9g\n', final.vInj);
fprintf('FINAL_vOut_V=%.9g\n', final.vOut);
fprintf('MAX_ABS_VOLTAGE_RESIDUAL=%.9g\n', maxVoltageResidual);
fprintf('MAX_ABS_CURRENT_RESIDUAL=%.9g\n', maxCurrentResidual);
for k = 1:numel(referenceNames)
    name = referenceNames{k};
    fprintf('PSIM_ERROR_%s_pct=%.9g\n', name, ...
        comparison.(name).relativeError_pct);
end
fprintf('STARTUP_SMOKE_TEST_OK\n');
fprintf('LOGGED_TIME_SAMPLES=%d\n', numel(trajectory.iB.Time));
fprintf('RESULT_FILE=%s\n', ...
    fullfile(resultsDir, 'startup_smoke_v0_1.mat'));

clear cleanup;
closeIfLoaded(modelName);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
