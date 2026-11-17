function report = inspect_averaged_plant_model()
%INSPECT_AVERAGED_PLANT_MODEL Compile and inspect the generated plant.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelName = 'hyala_averaged_plant_v0_1';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
plant = [modelName '/Averaged Plant'];

integrators = find_system(plant, 'SearchDepth', 1, ...
    'BlockType', 'Integrator');
expectedIntegrators = sort({[plant '/int_iB']; [plant '/int_vB']; ...
    [plant '/int_vDC']; [plant '/int_iA']; [plant '/int_vInj']});
assert(numel(integrators) == 5, ...
    'Expected five continuous integrators; found %d.', numel(integrators));
assert(isequal(sort(integrators), expectedIntegrators), ...
    'The five integrator names do not match the plant state definition.');

expectedGains = struct( ...
    'RB', 'P.RB', ...
    'inv_LB', '1/P.LB', ...
    'KS_vB', 'P.KS', ...
    'inv_RSAC', '1/P.RSAC', ...
    'KS_iSAC_out', 'P.KS', ...
    'inv_CB', '1/P.CB', ...
    'two_dA', '2', ...
    'inv_CDC', '1/P.CDC', ...
    'RA_iA', 'P.RA', ...
    'inv_LA', '1/P.LA', ...
    'inv_CInj', '1/P.CInj');
gainNames = fieldnames(expectedGains);
for k = 1:numel(gainNames)
    actual = get_param([plant '/' gainNames{k}], 'Gain');
    assert(strcmp(actual, expectedGains.(gainNames{k})), ...
        'Unexpected gain expression on block %s.', gainNames{k});
end

expectedSums = struct( ...
    'buck_inductor_kvl', '+--', ...
    'sac_voltage_drop', '+-', ...
    'buck_capacitor_kcl', '+--', ...
    'm_equals_2dA_minus_1', '+-', ...
    'dc_link_kcl', '+-', ...
    'afb_inductor_kvl', '+--', ...
    'injection_capacitor_kcl', '+-', ...
    'series_output_voltage', '++');
sumNames = fieldnames(expectedSums);
for k = 1:numel(sumNames)
    actual = get_param([plant '/' sumNames{k}], 'Inputs');
    assert(strcmp(actual, expectedSums.(sumNames{k})), ...
        'Unexpected signs on Sum block %s.', sumNames{k});
end

set_param(modelName, 'SimulationCommand', 'update');

assert(strcmp(get_param(modelName, 'SignalLogging'), 'on'), ...
    'Signal logging is not enabled at model level.');
assert(~isempty(get_param(modelName, 'PostLoadFcn')), ...
    'The parameter-loading PostLoadFcn callback is missing.');
assert(~isempty(get_param(modelName, 'InitFcn')), ...
    'The parameter-loading InitFcn callback is missing.');
assert(~isempty(get_param(modelName, 'StopFcn')), ...
    'The result-display StopFcn callback is missing.');

plantPorts = get_param(plant, 'PortHandles');
for k = 1:numel(plantPorts.Outport)
    assert(strcmp(get_param(plantPorts.Outport(k), 'DataLogging'), 'on'), ...
        'Logging is disabled on plant output port %d.', k);
end

report = struct();
report.model = modelFile;
report.continuousStateCount = numel(integrators);
report.integrators = integrators;
report.solverType = get_param(modelName, 'SolverType');
report.solver = get_param(modelName, 'Solver');
report.relTol = get_param(modelName, 'RelTol');
report.absTol = get_param(modelName, 'AbsTol');
report.maxStep = get_param(modelName, 'MaxStep');
report.stopTime = get_param(modelName, 'StopTime');

assert(strcmp(report.solverType, 'Variable-step'));
assert(strcmp(report.solver, 'ode45'));

fprintf('MODEL_INSPECTION_OK\n');
fprintf('CONTINUOUS_STATES=%d\n', report.continuousStateCount);
fprintf('SOLVER=%s\n', report.solver);
fprintf('REL_TOL=%s\n', report.relTol);
fprintf('ABS_TOL=%s\n', report.absTol);
fprintf('MAX_STEP=%s\n', report.maxStep);
fprintf('LOGGED_OUTPUTS=%d\n', numel(plantPorts.Outport));
fprintf('MODEL_CALLBACKS_OK\n');

clear cleanup;
closeIfLoaded(modelName);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
