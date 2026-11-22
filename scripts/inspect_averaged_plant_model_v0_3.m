function report = inspect_averaged_plant_model_v0_3()
%INSPECT_AVERAGED_PLANT_MODEL_V0_3 Compile and inspect AFB-controlled v0.3.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelName = 'hyala_averaged_plant_v0_3';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
plant = [modelName '/Averaged Plant'];
controller = [modelName '/AFB Controller'];

assert(getSimulinkBlockHandle(controller) ~= -1, ...
    'Missing AFB Controller subsystem.');
assert(getSimulinkBlockHandle([controller '/Outer Voltage PI']) ~= -1);
assert(getSimulinkBlockHandle([controller '/Inner Current SMC']) ~= -1);

integrators = find_system(plant, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'BlockType', 'Integrator');
assert(numel(integrators) == 5, ...
    'Expected five continuous plant integrators; found %d.', numel(integrators));

zohBlocks = find_system(controller, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'BlockType', 'ZeroOrderHold');
assert(numel(zohBlocks) == 4, ...
    'Expected four controller ZOH blocks; found %d.', numel(zohBlocks));
for k = 1:numel(zohBlocks)
    assert(strcmp(get_param(zohBlocks{k}, 'SampleTime'), 'AFB_CTRL.Ts'), ...
        'Unexpected sample-time expression on %s.', zohBlocks{k});
end

assert(strcmp(get_param([plant '/AFB and Injection Dynamics/' ...
    'Modulation and Bridge/two_dA'], 'Gain'), '2'));
assert(strcmp(get_param([plant '/AFB and Injection Dynamics/' ...
    'AFB Inductor Dynamics/inv_LA'], 'Gain'), '1/P.LA'));
assert(strcmp(get_param([plant '/AFB and Injection Dynamics/' ...
    'Injection Capacitor Dynamics/inv_CInj'], 'Gain'), '1/P.CInj'));

scenarioBlocks = find_system([modelName '/Scenario Inputs'], ...
    'SearchDepth', 1, 'Type', 'Block');
assert(~any(endsWith(string(scenarioBlocks), '/dA')), ...
    'v0.3 Scenario Inputs must not contain a constant dA source.');

root = sfroot;
outerChart = root.find('-isa', 'Stateflow.EMChart', ...
    'Path', [controller '/Outer Voltage PI/sampled_outer_pi']);
innerChart = root.find('-isa', 'Stateflow.EMChart', ...
    'Path', [controller '/Inner Current SMC/sampled_inner_smc']);
assert(numel(outerChart) == 1 && contains(outerChart.Script, ...
    'iRefState = iLoad + iTrim'));
assert(numel(innerChart) == 1 && contains(innerChart.Script, ...
    'dutyRawOut = 0.5 + u/(2.0*VdcNom)'));

set_param(modelName, 'SimulationCommand', 'update');

structuralLayers = {modelName, plant, ...
    [modelName '/Results and Logging'], ...
    [plant '/AFB and Injection Dynamics'], controller};
style = check_simulink_style(modelName, structuralLayers);

report = struct();
report.model = modelFile;
report.continuousStateCount = numel(integrators);
report.controllerZohCount = numel(zohBlocks);
report.controllerSampleTime = AFB_CTRL.Ts;
report.style = style;

assert(strcmp(get_param(modelName, 'SolverType'), 'Variable-step'));
assert(strcmp(get_param(modelName, 'Solver'), 'ode45'));

fprintf('MODEL_V0_3_INSPECTION_OK\n');
fprintf('CONTINUOUS_STATES=%d\n', report.continuousStateCount);
fprintf('CONTROLLER_ZOH_BLOCKS=%d\n', report.controllerZohCount);
fprintf('CONTROLLER_SAMPLE_TIME_S=%.9g\n', report.controllerSampleTime);

clear cleanup;
closeIfLoaded(modelName);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
