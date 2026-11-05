function report = inspect_averaged_plant_model_v0_2()
%INSPECT_AVERAGED_PLANT_MODEL_V0_2 Compile and inspect hierarchical v0.2.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelName = 'hyala_averaged_plant_v0_2';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
plant = [modelName '/Averaged Plant'];

expectedStages = { ...
    [plant '/Buck Dynamics']; ...
    [plant '/SAC and Floating DC Link']; ...
    [plant '/AFB and Injection Dynamics']; ...
    [plant '/Output Composition']};
for k = 1:numel(expectedStages)
    assert(getSimulinkBlockHandle(expectedStages{k}) ~= -1, ...
        'Missing required functional subsystem: %s', expectedStages{k});
end

integrators = find_system(plant, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'BlockType', 'Integrator');
assert(numel(integrators) == 5, ...
    'Expected five continuous integrators; found %d.', numel(integrators));

expectedIntegrators = sort({ ...
    [plant '/Buck Dynamics/int_iB']; ...
    [plant '/Buck Dynamics/int_vB']; ...
    [plant '/SAC and Floating DC Link/int_vDC']; ...
    [plant '/AFB and Injection Dynamics/AFB Inductor Dynamics/int_iA']; ...
    [plant '/AFB and Injection Dynamics/Injection Capacitor Dynamics/int_vInj']});
assert(isequal(sort(integrators), expectedIntegrators), ...
    'Integrator ownership does not match the five-state architecture profile.');

assertGain([plant '/Buck Dynamics/RB_iB'], 'P.RB');
assertGain([plant '/Buck Dynamics/inv_LB'], '1/P.LB');
assertGain([plant '/Buck Dynamics/inv_CB'], '1/P.CB');
assertGain([plant '/SAC and Floating DC Link/KS_vB'], 'P.KS');
assertGain([plant '/SAC and Floating DC Link/inv_RSAC'], '1/P.RSAC');
assertGain([plant '/SAC and Floating DC Link/KS_iSAC_out'], 'P.KS');
assertGain([plant '/SAC and Floating DC Link/inv_CDC'], '1/P.CDC');
assertGain([plant '/AFB and Injection Dynamics/Modulation and Bridge/two_dA'], '2');
assertGain([plant '/AFB and Injection Dynamics/AFB Inductor Dynamics/RA_iA'], 'P.RA');
assertGain([plant '/AFB and Injection Dynamics/AFB Inductor Dynamics/inv_LA'], '1/P.LA');
assertGain([plant '/AFB and Injection Dynamics/Injection Capacitor Dynamics/inv_CInj'], '1/P.CInj');

assertSum([plant '/Buck Dynamics/inductor_kvl'], '+--');
assertSum([plant '/Buck Dynamics/capacitor_kcl'], '+--');
assertSum([plant '/SAC and Floating DC Link/sac_voltage_drop'], '+-');
assertSum([plant '/SAC and Floating DC Link/dc_link_kcl'], '+-');
assertSum([plant '/AFB and Injection Dynamics/Modulation and Bridge/modulation'], '+-');
assertSum([plant '/AFB and Injection Dynamics/AFB Inductor Dynamics/inductor_kvl'], '+--');
assertSum([plant '/AFB and Injection Dynamics/Injection Capacitor Dynamics/capacitor_kcl'], '+-');
assertSum([plant '/Output Composition/series_sum'], '++');

set_param(modelName, 'SimulationCommand', 'update');

structuralLayers = {modelName, plant, ...
    [modelName '/Results and Logging'], ...
    [plant '/AFB and Injection Dynamics']};
style = check_simulink_style(modelName, structuralLayers);

report = struct();
report.model = modelFile;
report.continuousStateCount = numel(integrators);
report.integrators = integrators;
report.solverType = get_param(modelName, 'SolverType');
report.solver = get_param(modelName, 'Solver');
report.style = style;

assert(strcmp(report.solverType, 'Variable-step'));
assert(strcmp(report.solver, 'ode45'));

fprintf('MODEL_V0_2_INSPECTION_OK\n');
fprintf('CONTINUOUS_STATES=%d\n', report.continuousStateCount);
fprintf('FUNCTIONAL_STAGES=%d\n', numel(expectedStages));
fprintf('SOLVER=%s\n', report.solver);

clear cleanup;
closeIfLoaded(modelName);
end

function assertGain(block, expected)
actual = get_param(block, 'Gain');
assert(strcmp(actual, expected), 'Unexpected gain expression on %s.', block);
end

function assertSum(block, expected)
actual = get_param(block, 'Inputs');
assert(strcmp(actual, expected), 'Unexpected signs on %s.', block);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
