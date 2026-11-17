function modelFile = build_three_bus_ring_model_v0_3(options)
%BUILD_THREE_BUS_RING_MODEL_V0_3 Generate the three-bus ring model v0.3.
%
% modelFile = build_three_bus_ring_model_v0_3()
% modelFile = build_three_bus_ring_model_v0_3(Overwrite=true)
%
% What this does (see docs/modeling/THREE_BUS_RING_SPEC.md):
%   * copies the validated v0.2 "Averaged Plant" subsystem three times without
%     changing any equation, sign, state or parameter name;
%   * binds each copy to its own initial conditions x0b(k) and renames its
%     logged signals with the suffix _b1, _b2, _b3;
%   * adds a "Ring Network" (three 10 mOhm ring lines and the bus loads) OUTSIDE
%     the plant, as AGENTS.md requires for the load law;
%   * adds scenario sources and a results interface.
%
% The v0.1 and v0.2 models and generators are never modified. This script reads
% models/hyala_averaged_plant_v0_2.slx and closes it without saving.
% Model generation only: simulate with check_three_bus_ring_v0_3.m.

arguments
    options.Overwrite (1,1) logical = false
end

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_three_bus_ring.m'));

modelDir = fullfile(projectRoot, 'models');
if ~isfolder(modelDir)
    mkdir(modelDir);
end

sourceName = 'hyala_averaged_plant_v0_2';
sourceFile = fullfile(modelDir, [sourceName '.slx']);
if ~isfile(sourceFile)
    error('Required source model does not exist: %s', sourceFile);
end

modelName = 'hyala_three_bus_ring_v0_3';
modelFile = fullfile(modelDir, [modelName '.slx']);
if isfile(modelFile) && ~options.Overwrite
    error(['Model already exists: %s\n' ...
        'A validated revision must not be overwritten. Re-run with ' ...
        'Overwrite=true only while v0.3 is still under development.'], modelFile);
end

if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
if isfile(modelFile)
    delete(modelFile);
end

new_system(modelName);
open_system(modelName);

set_param(modelName, ...
    'SolverType', 'Variable-step', ...
    'Solver', solver.name, ...
    'RelTol', solver.relTol, ...
    'AbsTol', solver.absTol, ...
    'MaxStep', solver.maxStep, ...
    'StopTime', num2str(ring.stopTime, 17), ...
    'SignalLogging', 'on', ...
    'SignalLoggingName', 'logsout', ...
    'SaveTime', 'on', ...
    'TimeSaveName', 'tout', ...
    'ReturnWorkspaceOutputs', 'on');

% Plain character concatenation (single row) so the callback text is stored exactly.
initCommand = [ ...
    'modelDir = fileparts(get_param(bdroot, ''FileName'')); ' ...
    'run(fullfile(fileparts(modelDir), ''parameters'', ' ...
    '''init_hyala_three_bus_ring.m'')); clear modelDir;'];
showResultsCommand = [ ...
    'modelDir = fileparts(get_param(bdroot, ''FileName'')); ' ...
    'run(fullfile(fileparts(modelDir), ''scripts'', ' ...
    '''show_latest_simulation_results.m'')); clear modelDir;'];
set_param(modelName, ...
    'PostLoadFcn', initCommand, ...
    'InitFcn', initCommand, ...
    'StopFcn', showResultsCommand);

addRootStructure(modelName);
addScenarioCommands([modelName '/Scenario Commands']);
addScenarioDisturbances([modelName '/Scenario Disturbances']);
copyPlants(modelName, sourceName, sourceFile);
addRingNetwork([modelName '/Ring Network']);
addResultsInterface([modelName '/Results and Logging']);
connectRoot(modelName);

note = Simulink.Annotation(modelName, [ ...
    'v0.3 three-bus ring: three unchanged v0.2 injector plants, a ring network ' ...
    'and constant-current bus loads' newline ...
    'Open loop. Starts at the designed equilibrium. Parameters load automatically.' newline ...
    'Full trajectories are logged and opened in Simulation Data Inspector.']);
note.Position = [40 900 1100 980];

% Save first so the InitFcn callback can locate the project folder from the
% model file name, then compile once to confirm the diagram updates cleanly.
% Simulink may enlarge a subsystem block when ports are added, which leaves its
% corners off the 20 px grid. Snap every off-grid subsystem back to the grid
% (size is rounded up so all ports still fit) and report what changed.
snapSubsystemsToGrid(modelName);
save_system(modelName, modelFile);
set_param(modelName, 'SimulationCommand', 'update');
snapSubsystemsToGrid(modelName);
save_system(modelName, modelFile);
close_system(modelName, 0);

fprintf('MODEL_GENERATED=%s\n', modelFile);
end

% ----------------------------------------------------------------------------
% Root layer
% ----------------------------------------------------------------------------
function addRootStructure(modelName)
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Scenario Commands'], 'Position', [40 80 240 360]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Scenario Disturbances'], 'Position', [40 480 240 760]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Ring Network'], 'Position', [880 340 1100 620]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Results and Logging'], 'Position', [1220 200 1440 720]);

for k = 1:3
    y = 140 + (k-1)*280;
    add_block('simulink/Signal Routing/Bus Selector', ...
        [modelName sprintf('/Select vOut b%d', k)], ...
        'OutputSignals', 'vOut', 'Position', [700 y 760 y+60]);
end

outputs = {'vOut_b1', 'vOut_b2', 'vOut_b3', 'vInj_b1', 'vInj_b2', ...
    'vInj_b3', 'iSrc_b1', 'iSrc_b2', 'iSrc_b3'};
for k = 1:numel(outputs)
    y = 100 + (k-1)*80;
    add_block('simulink/Sinks/Out1', [modelName '/' outputs{k}], ...
        'Port', num2str(k), 'Position', [1540 y 1580 y+40]);
end
end

function connectRoot(modelName)
for k = 1:3
    plant = sprintf('Averaged Plant Bus %d', k);
    tag = sprintf('_b%d', k);
    % Commands: dB -> input 1, dA -> input 2.
    addNamedLine(modelName, sprintf('Scenario Commands/%d', 2*k-1), ...
        [plant '/1'], ['dB' tag]);
    addNamedLine(modelName, sprintf('Scenario Commands/%d', 2*k), ...
        [plant '/2'], ['dA' tag]);
    % Disturbances: VBus -> input 4, i48Load -> input 5.
    addNamedLine(modelName, sprintf('Scenario Disturbances/%d', 2*k-1), ...
        [plant '/4'], ['VBus' tag]);
    addNamedLine(modelName, sprintf('Scenario Disturbances/%d', 2*k), ...
        [plant '/5'], ['i48Load' tag]);
    % Feedback: source current from the ring network is the plant load current.
    addNamedLine(modelName, sprintf('Ring Network/%d', k), ...
        [plant '/3'], ['iSrc' tag]);
    addNamedLine(modelName, sprintf('Ring Network/%d', k), ...
        sprintf('Results and Logging/%d', 3+k), ['iSrc' tag]);
    % Forward: plant bus -> vOut selector -> ring network, and plant bus -> results.
    addNamedLine(modelName, [plant '/1'], ...
        sprintf('Select vOut b%d/1', k), ['plantOut' tag]);
    addNamedLine(modelName, [plant '/1'], ...
        sprintf('Results and Logging/%d', k), ['plantOut' tag]);
    addNamedLine(modelName, sprintf('Select vOut b%d/1', k), ...
        sprintf('Ring Network/%d', k), '');   % Bus Selector output: label is fixed by the selected signal
end

outputs = {'vOut_b1', 'vOut_b2', 'vOut_b3', 'vInj_b1', 'vInj_b2', ...
    'vInj_b3', 'iSrc_b1', 'iSrc_b2', 'iSrc_b3'};
for k = 1:numel(outputs)
    addNamedLine(modelName, sprintf('Results and Logging/%d', k), ...
        [outputs{k} '/1'], outputs{k});
end
end

% ----------------------------------------------------------------------------
% Scenario sources
% ----------------------------------------------------------------------------
function addScenarioCommands(systemName)
Simulink.SubSystem.deleteContents(systemName);
names = {'dB_b1', 'dA_b1', 'dB_b2', 'dA_b2', 'dB_b3', 'dA_b3'};
values = {'ring.dB(1)', 'ring.dA(1)', 'ring.dB(2)', 'ring.dA(2)', ...
    'ring.dB(3)', 'ring.dA(3)'};
addConstantRows(systemName, names, values);
note = Simulink.Annotation(systemName, [ ...
    'Averaged duty commands per bus, from the designed equilibrium ' ...
    '(init_hyala_three_bus_ring.m)']);
note.Position = [40 560 520 600];
end

function addScenarioDisturbances(systemName)
Simulink.SubSystem.deleteContents(systemName);
names = {'VBus_b1', 'i48Load_b1', 'VBus_b2', 'i48Load_b2', ...
    'VBus_b3', 'i48Load_b3'};
values = {'ring.VBus(1)', 'ring.i48Load(1)', 'ring.VBus(2)', ...
    'ring.i48Load(2)', 'ring.VBus(3)', 'ring.i48Load(3)'};
addConstantRows(systemName, names, values);
note = Simulink.Annotation(systemName, [ ...
    'Buck input voltage and optional local 48 V load per bus. The 48 V load ' ...
    'is OFF (0 A) by default and stays visible here.']);
note.Position = [40 560 520 600];
end

function addConstantRows(systemName, names, values)
for k = 1:numel(names)
    y = 40 + (k-1)*80;
    add_block('simulink/Sources/Constant', [systemName '/' names{k}], ...
        'Value', values{k}, 'SampleTime', '0', ...
        'Position', [40 y 160 y+40]);
    add_block('simulink/Ports & Subsystems/Out1', ...
        [systemName '/out_' names{k}], ...
        'Port', num2str(k), 'Position', [320 y 360 y+40]);
    addNamedLine(systemName, [names{k} '/1'], ['out_' names{k} '/1'], names{k});
end
end

% ----------------------------------------------------------------------------
% Three unchanged v0.2 plants
% ----------------------------------------------------------------------------
function copyPlants(modelName, sourceName, sourceFile)
load_system(sourceFile);
cleanup = onCleanup(@() closeIfLoaded(sourceName));
sourcePlant = [sourceName '/Averaged Plant'];

rows = [80 360 640];
for k = 1:3
    plant = sprintf('%s/Averaged Plant Bus %d', modelName, k);
    add_block(sourcePlant, plant, 'Position', [360 rows(k) 600 rows(k)+200]);
    bindPlantToBus(plant, k);
end

clear cleanup;
closeIfLoaded(sourceName);
end

function bindPlantToBus(plant, k)
% Only the integrator initial-condition expressions and the logged signal names
% change. No gain, sign, state, port or equation is touched.
integrators = { ...
    'Buck Dynamics/int_iB', 'iB'; ...
    'Buck Dynamics/int_vB', 'vB'; ...
    'SAC and Floating DC Link/int_vDC', 'vDC'; ...
    'AFB and Injection Dynamics/AFB Inductor Dynamics/int_iA', 'iA'; ...
    'AFB and Injection Dynamics/Injection Capacitor Dynamics/int_vInj', 'vInj'};
for row = 1:size(integrators, 1)
    set_param([plant '/' integrators{row,1}], 'InitialCondition', ...
        sprintf('x0b(%d).%s', k, integrators{row,2}));
end

stages = { ...
    'Buck Dynamics', {'iB', 'vB'}; ...
    'SAC and Floating DC Link', {'vDC', 'iSAC_out', 'iSAC_in'}; ...
    'AFB and Injection Dynamics', {'iA', 'vInj', 'm', 'iAFB_in', 'vAFB'}; ...
    'Output Composition', {'vOut'}};
for row = 1:size(stages, 1)
    handles = get_param([plant '/' stages{row,1}], 'PortHandles');
    names = stages{row,2};
    for n = 1:numel(names)
        set_param(handles.Outport(n), 'DataLogging', 'on', ...
            'DataLoggingNameMode', 'Custom', ...
            'DataLoggingName', sprintf('%s_b%d', names{n}, k));
    end
end
end

% ----------------------------------------------------------------------------
% Ring network (structural layer plus three functional leaves)
% ----------------------------------------------------------------------------
function addRingNetwork(systemName)
Simulink.SubSystem.deleteContents(systemName);

inputs = {'vOut_b1', 'vOut_b2', 'vOut_b3'};
for k = 1:numel(inputs)
    y = 80 + (k-1)*80;
    add_block('simulink/Ports & Subsystems/In1', [systemName '/' inputs{k}], ...
        'Port', num2str(k), 'Position', [40 y 80 y+40]);
end

add_block('simulink/Ports & Subsystems/Subsystem', ...
    [systemName '/Ring Line Currents'], 'Position', [240 80 480 300]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [systemName '/Bus Loads'], 'Position', [240 400 480 600]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [systemName '/Source Current Balance'], 'Position', [640 180 880 520]);

addRingLineCurrents([systemName '/Ring Line Currents']);
addBusLoads([systemName '/Bus Loads']);
addSourceCurrentBalance([systemName '/Source Current Balance']);

outputs = {'iSrc_b1', 'iSrc_b2', 'iSrc_b3'};
for k = 1:numel(outputs)
    y = 240 + (k-1)*80;
    add_block('simulink/Ports & Subsystems/Out1', [systemName '/' outputs{k}], ...
        'Port', num2str(k), 'Position', [1000 y 1040 y+40]);
end

lineSignals = {'iLine_12', 'iLine_23', 'iLine_31'};
for k = 1:3
    addNamedLine(systemName, [inputs{k} '/1'], ...
        sprintf('Ring Line Currents/%d', k), inputs{k});
    addNamedLine(systemName, sprintf('Bus Loads/%d', k), ...
        sprintf('Source Current Balance/%d', k), sprintf('iBusLoad_b%d', k));
    addNamedLine(systemName, sprintf('Ring Line Currents/%d', k), ...
        sprintf('Source Current Balance/%d', 3+k), lineSignals{k});
    addNamedLine(systemName, sprintf('Source Current Balance/%d', k), ...
        [outputs{k} '/1'], outputs{k});
end

enableLeafLogging(systemName, 'Ring Line Currents', ...
    {'iLine_12', 'iLine_23', 'iLine_31'});
enableLeafLogging(systemName, 'Bus Loads', ...
    {'iBusLoad_b1', 'iBusLoad_b2', 'iBusLoad_b3'});
enableLeafLogging(systemName, 'Source Current Balance', ...
    {'iSrc_b1', 'iSrc_b2', 'iSrc_b3'});

note = Simulink.Annotation(systemName, [ ...
    'Ring network outside the plant: line currents from bus-voltage ' ...
    'differences, bus load law, and the source current each series injector ' ...
    'carries. It feeds the plant iLoad input.']);
note.Position = [40 700 1040 760];
end

function addRingLineCurrents(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'vOut_b1', 'vOut_b2', 'vOut_b3'});
rowY = [40 160 280];
lineNames = {'iLine_12', 'iLine_23', 'iLine_31'};
sumNames = {'vLine_12', 'vLine_23', 'vLine_31'};
% Each line: current from bus a to bus b = (vOut_a - vOut_b)/R_line.
fromBus = [1 2 3];
toBus = [2 3 1];
for k = 1:3
    add_block('simulink/Math Operations/Sum', [systemName '/' sumNames{k}], ...
        'Inputs', '+-', 'Position', [240 rowY(k) 280 rowY(k)+40]);
    add_block('simulink/Math Operations/Gain', ...
        [systemName '/inv_R_' lineNames{k}], ...
        'Gain', '1/ring.R_line', 'Position', [360 rowY(k) 440 rowY(k)+40]);
end
addLeafOutputs(systemName, lineNames, [520 rowY(1); 520 rowY(2); 520 rowY(3)]);
for k = 1:3
    addNamedLine(systemName, sprintf('vOut_b%d/1', fromBus(k)), ...
        [sumNames{k} '/1'], sprintf('vOut_b%d', fromBus(k)));
    addNamedLine(systemName, sprintf('vOut_b%d/1', toBus(k)), ...
        [sumNames{k} '/2'], sprintf('vOut_b%d', toBus(k)));
    addNamedLine(systemName, [sumNames{k} '/1'], ...
        ['inv_R_' lineNames{k} '/1'], sumNames{k});
    addNamedLine(systemName, ['inv_R_' lineNames{k} '/1'], ...
        [lineNames{k} '/1'], lineNames{k});
end
addEquationNote(systemName, [ ...
    'Ring Line Currents' newline ...
    'iLine_ab = (vOut_a - vOut_b)/R_line, positive from bus a to bus b' newline ...
    'lines 1->2, 2->3, 3->1']);
end

function addBusLoads(systemName)
Simulink.SubSystem.deleteContents(systemName);
names = {'iBusLoad_b1', 'iBusLoad_b2', 'iBusLoad_b3'};
for k = 1:3
    y = 40 + (k-1)*80;
    add_block('simulink/Sources/Constant', [systemName '/' names{k} '_const'], ...
        'Value', sprintf('ring.iBusLoad(%d)', k), 'SampleTime', '0', ...
        'Position', [160 y 280 y+40]);
end
addLeafOutputs(systemName, names, [400 40; 400 120; 400 200]);
for k = 1:3
    addNamedLine(systemName, [names{k} '_const/1'], [names{k} '/1'], names{k});
end
addEquationNote(systemName, [ ...
    'Bus Loads (constant-current law)' newline ...
    'iBusLoad_k = PLoad_k/Vnom. Replace only this subsystem to change the ' ...
    'load law. Constant power is unstable open loop; see the spec.']);
end

function addSourceCurrentBalance(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'iBusLoad_b1', 'iBusLoad_b2', 'iBusLoad_b3', ...
    'iLine_12', 'iLine_23', 'iLine_31'});
sumNames = {'iSrc_b1_sum', 'iSrc_b2_sum', 'iSrc_b3_sum'};
rowY = [40 200 360];
for k = 1:3
    add_block('simulink/Math Operations/Sum', [systemName '/' sumNames{k}], ...
        'Inputs', '++-', 'Position', [360 rowY(k) 400 rowY(k)+80]);
end
addLeafOutputs(systemName, {'iSrc_b1', 'iSrc_b2', 'iSrc_b3'}, ...
    [520 rowY(1)+20; 520 rowY(2)+20; 520 rowY(3)+20]);
% Bus k: load current + current leaving into its own line - current arriving.
%   bus 1: iBusLoad_b1 + iLine_12 - iLine_31
%   bus 2: iBusLoad_b2 + iLine_23 - iLine_12
%   bus 3: iBusLoad_b3 + iLine_31 - iLine_23
leavingLine = {'iLine_12', 'iLine_23', 'iLine_31'};
arrivingLine = {'iLine_31', 'iLine_12', 'iLine_23'};
for k = 1:3
    addNamedLine(systemName, sprintf('iBusLoad_b%d/1', k), ...
        [sumNames{k} '/1'], sprintf('iBusLoad_b%d', k));
    addNamedLine(systemName, [leavingLine{k} '/1'], ...
        [sumNames{k} '/2'], leavingLine{k});
    addNamedLine(systemName, [arrivingLine{k} '/1'], ...
        [sumNames{k} '/3'], arrivingLine{k});
    addNamedLine(systemName, [sumNames{k} '/1'], ...
        sprintf('iSrc_b%d/1', k), sprintf('iSrc_b%d', k));
end
addEquationNote(systemName, [ ...
    'Source Current Balance (KCL at each bus)' newline ...
    'iSrc_k = iBusLoad_k + iLine out of bus k - iLine into bus k' newline ...
    'iSrc_k is the current through the series injector, i.e. the plant iLoad']);
end

% ----------------------------------------------------------------------------
% Results interface
% ----------------------------------------------------------------------------
function addResultsInterface(systemName)
Simulink.SubSystem.deleteContents(systemName);
for k = 1:3
    y = 40 + (k-1)*100;
    add_block('simulink/Ports & Subsystems/In1', ...
        sprintf('%s/plantOut_b%d', systemName, k), ...
        'Port', num2str(k), 'Position', [40 y 80 y+40]);
    add_block('simulink/Signal Routing/Bus Selector', ...
        sprintf('%s/Select b%d', systemName, k), ...
        'OutputSignals', 'vOut,vInj', ...
        'Position', [240 y 300 y+60]);
end
for k = 1:3
    y = 400 + (k-1)*80;
    add_block('simulink/Ports & Subsystems/In1', ...
        sprintf('%s/iSrc_in_b%d', systemName, k), ...
        'Port', num2str(3+k), 'Position', [40 y 80 y+40]);
end

outputs = {'vOut_b1', 'vOut_b2', 'vOut_b3', 'vInj_b1', 'vInj_b2', ...
    'vInj_b3', 'iSrc_b1', 'iSrc_b2', 'iSrc_b3'};
for k = 1:numel(outputs)
    y = 40 + (k-1)*80;
    add_block('simulink/Ports & Subsystems/Out1', [systemName '/' outputs{k}], ...
        'Port', num2str(k), 'Position', [440 y 480 y+40]);
end

for k = 1:3
    addNamedLine(systemName, sprintf('plantOut_b%d/1', k), ...
        sprintf('Select b%d/1', k), sprintf('plantOut_b%d', k));
    addNamedLine(systemName, sprintf('Select b%d/1', k), ...
        sprintf('vOut_b%d/1', k), '');   % Bus Selector output: label is fixed by the selected signal
    addNamedLine(systemName, sprintf('Select b%d/2', k), ...
        sprintf('vInj_b%d/1', k), '');   % Bus Selector output: label is fixed by the selected signal
    addNamedLine(systemName, sprintf('iSrc_in_b%d/1', k), ...
        sprintf('iSrc_b%d/1', k), sprintf('iSrc_b%d', k));
end

note = Simulink.Annotation(systemName, [ ...
    'Public output interface: bus voltage, injection voltage and source ' ...
    'current for each bus. All stage signals are logged at their sources.']);
note.Position = [40 780 520 840];
end

% ----------------------------------------------------------------------------
% Reusable helpers (same conventions as the v0.2 generator)
% ----------------------------------------------------------------------------
function addLeafInputs(systemName, names)
for k = 1:numel(names)
    y = 40 + (k-1)*80;
    add_block('simulink/Ports & Subsystems/In1', [systemName '/' names{k}], ...
        'Port', num2str(k), 'Position', [40 y 80 y+40]);
end
end

function addLeafOutputs(systemName, names, xy)
for k = 1:numel(names)
    add_block('simulink/Ports & Subsystems/Out1', ...
        [systemName '/' names{k}], 'Port', num2str(k), ...
        'Position', [xy(k,1) xy(k,2) xy(k,1)+40 xy(k,2)+40]);
end
end

function enableLeafLogging(parent, blockName, names)
handles = get_param([parent '/' blockName], 'PortHandles');
for k = 1:numel(names)
    set_param(handles.Outport(k), 'DataLogging', 'on', ...
        'DataLoggingNameMode', 'Custom', 'DataLoggingName', names{k});
end
end

function addEquationNote(systemName, textValue)
note = Simulink.Annotation(systemName, textValue);
note.Position = [40 620 1080 700];
end

function snapSubsystemsToGrid(modelName)
grid = 20;
blocks = find_system(modelName, 'BlockType', 'SubSystem');
for k = 1:numel(blocks)
    pos = get_param(blocks{k}, 'Position');
    newPos = pos;
    newPos(1:2) = round(pos(1:2) / grid) * grid;
    newPos(3:4) = newPos(1:2) + max(grid, ceil((pos(3:4) - pos(1:2)) / grid) * grid);
    if any(newPos ~= pos)
        set_param(blocks{k}, 'Position', newPos);
        fprintf('SNAPPED %s [%s] -> [%s]\n', blocks{k}, num2str(pos), num2str(newPos));
    end
end
end

function lineHandle = addNamedLine(systemName, source, destination, name)
lineHandle = add_line(systemName, source, destination, 'autorouting', 'on');
if ~isempty(name)
    set_param(lineHandle, 'Name', name);
end
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
