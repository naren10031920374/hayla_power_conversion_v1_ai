function report = inspect_three_bus_ring_model_v0_3()
%INSPECT_THREE_BUS_RING_MODEL_V0_3 Compile and inspect the v0.3 three-bus ring.
%
% Checks (Standard section 8): required subsystems, state count, equation and
% sign expressions on every copied plant and on the ring network, solver, model
% compilation, and the objective style checker. Nothing is simulated here.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_three_bus_ring.m'));

modelName = 'hyala_three_bus_ring_v0_3';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));

rootSubsystems = { ...
    [modelName '/Scenario Commands']; ...
    [modelName '/Scenario Disturbances']; ...
    [modelName '/Averaged Plant Bus 1']; ...
    [modelName '/Averaged Plant Bus 2']; ...
    [modelName '/Averaged Plant Bus 3']; ...
    [modelName '/Ring Network']; ...
    [modelName '/Results and Logging']};
for k = 1:numel(rootSubsystems)
    assert(getSimulinkBlockHandle(rootSubsystems{k}) ~= -1, ...
        'Missing required subsystem: %s', rootSubsystems{k});
end

integrators = find_system(modelName, 'LookUnderMasks', 'all', ...
    'FollowLinks', 'on', 'BlockType', 'Integrator');
assert(numel(integrators) == 15, ...
    'Expected 15 continuous integrators (5 per bus); found %d.', numel(integrators));

structuralLayers = {modelName, [modelName '/Ring Network'], ...
    [modelName '/Results and Logging']};
for k = 1:3
    plant = sprintf('%s/Averaged Plant Bus %d', modelName, k);
    inspectPlant(plant, k);
    structuralLayers{end+1} = plant; %#ok<AGROW>
    structuralLayers{end+1} = [plant '/AFB and Injection Dynamics']; %#ok<AGROW>
end

% Ring network: expressions, signs and connection counts.
ringPath = [modelName '/Ring Network'];
lineNames = {'iLine_12', 'iLine_23', 'iLine_31'};
for k = 1:3
    assertGain([ringPath '/Ring Line Currents/inv_R_' lineNames{k}], ...
        '1/ring.R_line');
end
assertSum([ringPath '/Ring Line Currents/vLine_12'], '+-');
assertSum([ringPath '/Ring Line Currents/vLine_23'], '+-');
assertSum([ringPath '/Ring Line Currents/vLine_31'], '+-');
for k = 1:3
    assertSum(sprintf('%s/Source Current Balance/iSrc_b%d_sum', ringPath, k), '++-');
    value = get_param(sprintf('%s/Bus Loads/iBusLoad_b%d_const', ringPath, k), 'Value');
    assert(strcmp(value, sprintf('ring.iBusLoad(%d)', k)), ...
        'Unexpected bus load expression on bus %d.', k);
end

set_param(modelName, 'SimulationCommand', 'update');
style = check_simulink_style(modelName, structuralLayers);

report = struct();
report.model = modelFile;
report.continuousStateCount = numel(integrators);
report.solverType = get_param(modelName, 'SolverType');
report.solver = get_param(modelName, 'Solver');
report.style = style;

assert(strcmp(report.solverType, 'Variable-step'));
assert(strcmp(report.solver, 'ode15s'), ...
    'v0.3 uses the stiff solver ode15s; found %s.', report.solver);

fprintf('MODEL_V0_3_INSPECTION_OK\n');
fprintf('CONTINUOUS_STATES=%d\n', report.continuousStateCount);
fprintf('PLANTS=3\n');
fprintf('SOLVER=%s\n', report.solver);

clear cleanup;
closeIfLoaded(modelName);
end

function inspectPlant(plant, k)
% Same equation and sign expressions that the v0.2 inspection enforces.
stages = {'Buck Dynamics', 'SAC and Floating DC Link', ...
    'AFB and Injection Dynamics', 'Output Composition'};
for s = 1:numel(stages)
    assert(getSimulinkBlockHandle([plant '/' stages{s}]) ~= -1, ...
        'Missing stage %s in %s', stages{s}, plant);
end

expectedIntegrators = { ...
    'Buck Dynamics/int_iB', 'iB'; ...
    'Buck Dynamics/int_vB', 'vB'; ...
    'SAC and Floating DC Link/int_vDC', 'vDC'; ...
    'AFB and Injection Dynamics/AFB Inductor Dynamics/int_iA', 'iA'; ...
    'AFB and Injection Dynamics/Injection Capacitor Dynamics/int_vInj', 'vInj'};
for row = 1:size(expectedIntegrators, 1)
    block = [plant '/' expectedIntegrators{row,1}];
    expected = sprintf('x0b(%d).%s', k, expectedIntegrators{row,2});
    actual = get_param(block, 'InitialCondition');
    assert(strcmp(actual, expected), ...
        'Initial condition of %s is %s, expected %s.', block, actual, expected);
end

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
