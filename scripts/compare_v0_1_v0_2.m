function comparison = compare_v0_1_v0_2()
%COMPARE_V0_1_V0_2 Verify that the hierarchy refactor preserves behavior.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

models = {'hyala_averaged_plant_v0_1', 'hyala_averaged_plant_v0_2'};
for k = 1:numel(models)
    file = fullfile(projectRoot, 'models', [models{k} '.slx']);
    if ~isfile(file)
        error('Required model does not exist: %s', file);
    end
    load_system(file);
end
cleanup = onCleanup(@() closeModels(models));

simV01 = sim(models{1}, 'ReturnWorkspaceOutputs', 'on');
simV02 = sim(models{2}, 'ReturnWorkspaceOutputs', 'on');

signals = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut', ...
    'm', 'iSAC_out', 'iSAC_in', 'iAFB_in', 'vAFB'};
normalizedError = struct();
finalV02 = struct();

for k = 1:numel(signals)
    first = simV01.logsout.getElement(signals{k}).Values;
    second = simV02.logsout.getElement(signals{k}).Values;
    [time1, data1] = expandedSeries(first, simV01.tout);
    [time2, data2] = expandedSeries(second, simV02.tout);
    data2OnFirst = interp1(time2, data2, time1, 'linear', 'extrap');
    scale = max(1, max(abs(data1)));
    normalizedError.(signals{k}) = max(abs(data1-data2OnFirst))/scale;
    finalV02.(signals{k}) = data2(end);
end

allErrors = cellfun(@(name) normalizedError.(name), signals);
maxNormalizedError = max(allErrors);
assert(maxNormalizedError <= 1e-6, ...
    'v0.2 differs from v0.1: max normalized trajectory error %.6g.', ...
    maxNormalizedError);

residual = struct();
residual.buckInductor_V = scenario.dB*scenario.VBus ...
    - P.RB*finalV02.iB - finalV02.vB;
residual.buckCapacitor_A = finalV02.iB - finalV02.iSAC_in ...
    - scenario.i48Load;
residual.dcLink_A = finalV02.iSAC_out - finalV02.iAFB_in;
residual.afbInductor_V = finalV02.vAFB - P.RA*finalV02.iA ...
    - finalV02.vInj;
residual.injectionCapacitor_A = finalV02.iA - scenario.iLoad;

maxVoltageResidual = max(abs([residual.buckInductor_V ...
    residual.afbInductor_V]));
maxCurrentResidual = max(abs([residual.buckCapacitor_A ...
    residual.dcLink_A residual.injectionCapacitor_A]));
assert(maxVoltageResidual < 1e-2);
assert(maxCurrentResidual < 1e-2);

comparison = struct();
comparison.normalizedError = normalizedError;
comparison.maxNormalizedError = maxNormalizedError;
comparison.finalV02 = finalV02;
comparison.residual = residual;

resultsDir = fullfile(projectRoot, 'results');
if ~isfolder(resultsDir)
    mkdir(resultsDir);
end
save(fullfile(resultsDir, 'regression_v0_1_v0_2.mat'), 'comparison');

fprintf('V0_1_V0_2_REGRESSION_OK\n');
fprintf('MAX_NORMALIZED_TRAJECTORY_ERROR=%.9g\n', maxNormalizedError);
fprintf('MAX_ABS_VOLTAGE_RESIDUAL=%.9g\n', maxVoltageResidual);
fprintf('MAX_ABS_CURRENT_RESIDUAL=%.9g\n', maxCurrentResidual);

clear cleanup;
closeModels(models);
end

function [time, data] = expandedSeries(series, referenceTime)
time = double(series.Time(:));
data = double(series.Data(:));
if numel(time) == 1
    time = double(referenceTime(:));
    data = repmat(data, numel(time), 1);
end
end

function closeModels(models)
for k = 1:numel(models)
    if bdIsLoaded(models{k})
        close_system(models{k}, 0);
    end
end
end
