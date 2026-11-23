function report = inspect_averaged_plant_model_v0_4()
%INSPECT_AVERAGED_PLANT_MODEL_V0_4 Compile and inspect combined control v0.4.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelName = 'hyala_averaged_plant_v0_4';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
plant = [modelName '/Averaged Plant'];
buck = [modelName '/Buck Controller'];
afb = [modelName '/AFB Controller'];

assert(getSimulinkBlockHandle(buck) ~= -1, 'Missing Buck Controller.');
assert(getSimulinkBlockHandle([buck '/Voltage PI']) ~= -1);
assert(getSimulinkBlockHandle([buck '/Capacitor Current Damping']) ~= -1);
assert(getSimulinkBlockHandle([buck '/Duty Composition and Limiting']) ~= -1);
assert(getSimulinkBlockHandle(afb) ~= -1, 'Missing retained AFB Controller.');

plantIntegrators = find_system(plant, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'BlockType', 'Integrator');
assert(numel(plantIntegrators) == 5, ...
    'Expected five physical plant integrators; found %d.', ...
    numel(plantIntegrators));

buckZoh = find_system(buck, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'BlockType', 'ZeroOrderHold');
assert(numel(buckZoh) == 2, ...
    'Expected two buck PI ZOH blocks; found %d.', numel(buckZoh));
for k = 1:numel(buckZoh)
    assert(strcmp(get_param(buckZoh{k}, 'SampleTime'), 'BUCK_CTRL.Ts'));
end

filterPath = [buck '/Capacitor Current Damping/low_pass_1kHz'];
assert(strcmp(get_param(filterPath, 'Numerator'), ...
    'BUCK_CTRL.damping.filterGain*BUCK_CTRL.damping.omegaC'));
assert(strcmp(get_param(filterPath, 'Denominator'), ...
    '[1 BUCK_CTRL.damping.omegaC]'));
assert(strcmp(get_param([buck '/Capacitor Current Damping/damping_factor'], ...
    'Gain'), 'BUCK_CTRL.damping.factor'));
assert(strcmp(get_param([buck '/Duty Composition and Limiting/duty_limits'], ...
    'LowerLimit'), 'BUCK_CTRL.dMin'));
assert(strcmp(get_param([buck '/Duty Composition and Limiting/duty_limits'], ...
    'UpperLimit'), 'BUCK_CTRL.dMax'));

scenarioBlocks = find_system([modelName '/Scenario Inputs'], ...
    'SearchDepth', 1, 'Type', 'Block');
assert(~any(endsWith(string(scenarioBlocks), '/dB')), ...
    'v0.4 Scenario Inputs must not contain a constant dB source.');
assert(~any(endsWith(string(scenarioBlocks), '/dA')), ...
    'v0.4 Scenario Inputs must not contain a constant dA source.');

root = sfroot;
buckPi = root.find('-isa', 'Stateflow.EMChart', ...
    'Path', [buck '/Voltage PI/sampled_buck_pi']);
assert(numel(buckPi) == 1 && contains(buckPi.Script, ...
    'uRaw = Kp*vError + integral'));
outerAfb = root.find('-isa', 'Stateflow.EMChart', ...
    'Path', [afb '/Outer Voltage PI/sampled_outer_pi']);
innerAfb = root.find('-isa', 'Stateflow.EMChart', ...
    'Path', [afb '/Inner Current SMC/sampled_inner_smc']);
assert(numel(outerAfb) == 1 && contains(outerAfb.Script, ...
    'iRefState = iLoad + iTrim'));
assert(numel(innerAfb) == 1 && contains(innerAfb.Script, ...
    'dutyRawOut = 0.5 + u/(2.0*VdcNom)'));

set_param(modelName, 'SimulationCommand', 'update');

structuralLayers = {modelName, plant, [modelName '/Results and Logging'], ...
    [plant '/AFB and Injection Dynamics'], afb, buck};
style = check_simulink_style(modelName, structuralLayers);

report = struct();
report.model = modelFile;
report.plantContinuousStateCount = numel(plantIntegrators);
report.buckPiZohCount = numel(buckZoh);
report.buckPiSampleTime = BUCK_CTRL.Ts;
report.dampingCutoffHz = BUCK_CTRL.damping.cutoffHz;
report.style = style;

assert(strcmp(get_param(modelName, 'SolverType'), 'Variable-step'));
assert(strcmp(get_param(modelName, 'Solver'), 'ode45'));

fprintf('MODEL_V0_4_INSPECTION_OK\n');
fprintf('PLANT_CONTINUOUS_STATES=%d\n', ...
    report.plantContinuousStateCount);
fprintf('BUCK_PI_ZOH_BLOCKS=%d\n', report.buckPiZohCount);
fprintf('BUCK_PI_SAMPLE_TIME_S=%.9g\n', report.buckPiSampleTime);
fprintf('DAMPING_FILTER_CUTOFF_HZ=%.9g\n', report.dampingCutoffHz);

clear cleanup;
closeIfLoaded(modelName);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
