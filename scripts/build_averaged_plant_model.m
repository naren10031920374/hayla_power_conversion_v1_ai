function modelFile = build_averaged_plant_model()
%BUILD_AVERAGED_PLANT_MODEL Generate the explicit nonlinear Simulink plant.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelDir = fullfile(projectRoot, 'models');
if ~isfolder(modelDir)
    mkdir(modelDir);
end

modelName = 'hyala_averaged_plant_v0_1';
modelFile = fullfile(modelDir, [modelName '.slx']);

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
    'StopTime', num2str(scenario.stopTime, 17), ...
    'SignalLogging', 'on', ...
    'SignalLoggingName', 'logsout', ...
    'SaveTime', 'on', ...
    'TimeSaveName', 'tout', ...
    'ReturnWorkspaceOutputs', 'on');

initCommand = [ ...
    "modelDir = fileparts(get_param(bdroot, 'FileName')); " ...
    "run(fullfile(fileparts(modelDir), 'parameters', " ...
    "'init_hyala_averaged_plant.m')); clear modelDir;"];
showResultsCommand = [ ...
    "modelDir = fileparts(get_param(bdroot, 'FileName')); " ...
    "run(fullfile(fileparts(modelDir), 'scripts', " ...
    "'show_latest_simulation_results.m')); clear modelDir;"];
set_param(modelName, ...
    'PostLoadFcn', char(initCommand), ...
    'InitFcn', char(initCommand), ...
    'StopFcn', char(showResultsCommand));

addTopLevelHarness(modelName);
addPlantSubsystem([modelName '/Averaged Plant']);
connectTopLevelHarness(modelName);

usageNote = Simulink.Annotation(modelName, [ ...
    'Run this model normally from Simulink.' newline ...
    'Parameters are loaded automatically by model callbacks.' newline ...
    'Full trajectories are logged to out.logsout and opened in ' ...
    'Simulation Data Inspector after each interactive run.']);
usageNote.Position = [35 405 510 485];

set_param(modelName, 'SimulationCommand', 'update');
save_system(modelName, modelFile);
close_system(modelName, 0);

fprintf('MODEL_GENERATED=%s\n', modelFile);
end

function addTopLevelHarness(modelName)
inputNames = {'dB', 'dA', 'iLoad', 'VBus', 'i48Load'};
inputValues = {'scenario.dB', 'scenario.dA', 'scenario.iLoad', ...
    'scenario.VBus', 'scenario.i48Load'};

for k = 1:numel(inputNames)
    y = 45 + (k-1)*65;
    add_block('simulink/Sources/Constant', ...
        [modelName '/' inputNames{k}], ...
        'Value', inputValues{k}, ...
        'SampleTime', '0', ...
        'Position', [35 y 125 y+30]);
end

add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Averaged Plant'], ...
    'Position', [245 45 515 350]);

outputNames = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut'};
for k = 1:numel(outputNames)
    y = 35 + (k-1)*50;
    add_block('simulink/Sinks/Out1', ...
        [modelName '/' outputNames{k}], ...
        'Port', num2str(k), ...
        'Position', [710 y 740 y+20]);
end

diagnosticNames = {'m', 'iSAC_out', 'iSAC_in', 'iAFB_in', 'vAFB'};
for k = 1:numel(diagnosticNames)
    y = 345 + (k-1)*35;
    add_block('simulink/Sinks/Terminator', ...
        [modelName '/term_' diagnosticNames{k}], ...
        'Position', [710 y 730 y+20]);
end
end

function connectTopLevelHarness(modelName)
inputNames = {'dB', 'dA', 'iLoad', 'VBus', 'i48Load'};
for k = 1:numel(inputNames)
    add_line(modelName, [inputNames{k} '/1'], ...
        ['Averaged Plant/' num2str(k)], 'autorouting', 'on');
end

outputNames = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut'};
diagnosticNames = {'m', 'iSAC_out', 'iSAC_in', 'iAFB_in', 'vAFB'};
allNames = [outputNames diagnosticNames];

for k = 1:numel(outputNames)
    lineHandle = add_line(modelName, ...
        ['Averaged Plant/' num2str(k)], [outputNames{k} '/1'], ...
        'autorouting', 'on');
    set_param(lineHandle, 'Name', outputNames{k});
end

for k = 1:numel(diagnosticNames)
    portNumber = numel(outputNames) + k;
    lineHandle = add_line(modelName, ...
        ['Averaged Plant/' num2str(portNumber)], ...
        ['term_' diagnosticNames{k} '/1'], 'autorouting', 'on');
    set_param(lineHandle, 'Name', diagnosticNames{k});
end

for k = 1:numel(allNames)
    block = [modelName '/Averaged Plant'];
    portHandles = get_param(block, 'PortHandles');
    set_param(portHandles.Outport(k), 'DataLogging', 'on', ...
        'DataLoggingNameMode', 'Custom', ...
        'DataLoggingName', allNames{k});
end
end

function addPlantSubsystem(plant)
Simulink.SubSystem.deleteContents(plant);

% Inputs.
inNames = {'dB', 'dA', 'iLoad', 'VBus', 'i48Load'};
for k = 1:numel(inNames)
    y = 45 + (k-1)*70;
    add_block('simulink/Ports & Subsystems/In1', [plant '/' inNames{k}], ...
        'Port', num2str(k), 'Position', [25 y 55 y+20]);
end

% Continuous physical states.
addIntegrator(plant, 'int_iB', 'x0.iB', [445 35 475 65]);
addIntegrator(plant, 'int_vB', 'x0.vB', [445 115 475 145]);
addIntegrator(plant, 'int_vDC', 'x0.vDC', [760 175 790 205]);
addIntegrator(plant, 'int_iA', 'x0.iA', [1070 235 1100 265]);
addIntegrator(plant, 'int_vInj', 'x0.vInj', [1070 315 1100 345]);

% Buck inductor: (dB*VBus - RB*iB - vB)/LB.
add_block('simulink/Math Operations/Product', [plant '/dB_x_VBus'], ...
    'Position', [115 35 150 65]);
add_block('simulink/Math Operations/Gain', [plant '/RB'], ...
    'Gain', 'P.RB', 'Position', [175 75 230 105]);
add_block('simulink/Math Operations/Sum', [plant '/buck_inductor_kvl'], ...
    'Inputs', '+--', 'Position', [265 35 290 85]);
add_block('simulink/Math Operations/Gain', [plant '/inv_LB'], ...
    'Gain', '1/P.LB', 'Position', [330 40 400 80]);

% SAC algebraic two-port and buck capacitor.
add_block('simulink/Math Operations/Gain', [plant '/KS_vB'], ...
    'Gain', 'P.KS', 'Position', [520 100 580 130]);
add_block('simulink/Math Operations/Sum', [plant '/sac_voltage_drop'], ...
    'Inputs', '+-', 'Position', [610 105 635 145]);
add_block('simulink/Math Operations/Gain', [plant '/inv_RSAC'], ...
    'Gain', '1/P.RSAC', 'Position', [665 105 725 135]);
add_block('simulink/Math Operations/Gain', [plant '/KS_iSAC_out'], ...
    'Gain', 'P.KS', 'Position', [760 95 825 125]);
add_block('simulink/Math Operations/Sum', [plant '/buck_capacitor_kcl'], ...
    'Inputs', '+--', 'Position', [325 115 350 165]);
add_block('simulink/Math Operations/Gain', [plant '/inv_CB'], ...
    'Gain', '1/P.CB', 'Position', [370 120 420 150]);

% Bipolar AFB modulation and floating DC-link capacitor.
add_block('simulink/Math Operations/Gain', [plant '/two_dA'], ...
    'Gain', '2', 'Position', [115 150 160 180]);
add_block('simulink/Sources/Constant', [plant '/one'], ...
    'Value', '1', 'Position', [115 195 145 225]);
add_block('simulink/Math Operations/Sum', [plant '/m_equals_2dA_minus_1'], ...
    'Inputs', '+-', 'Position', [195 160 220 210]);
add_block('simulink/Math Operations/Product', [plant '/m_x_iA'], ...
    'Position', [845 180 880 210]);
add_block('simulink/Math Operations/Sum', [plant '/dc_link_kcl'], ...
    'Inputs', '+-', 'Position', [650 175 675 215]);
add_block('simulink/Math Operations/Gain', [plant '/inv_CDC'], ...
    'Gain', '1/P.CDC', 'Position', [700 180 745 210]);

% AFB injection inductor and capacitor.
add_block('simulink/Math Operations/Product', [plant '/m_x_vDC'], ...
    'Position', [845 235 880 265]);
add_block('simulink/Math Operations/Gain', [plant '/RA_iA'], ...
    'Gain', 'P.RA', 'Position', [845 280 900 310]);
add_block('simulink/Math Operations/Sum', [plant '/afb_inductor_kvl'], ...
    'Inputs', '+--', 'Position', [925 235 950 285]);
add_block('simulink/Math Operations/Gain', [plant '/inv_LA'], ...
    'Gain', '1/P.LA', 'Position', [980 240 1040 275]);
add_block('simulink/Math Operations/Sum', [plant '/injection_capacitor_kcl'], ...
    'Inputs', '+-', 'Position', [925 315 950 355]);
add_block('simulink/Math Operations/Gain', [plant '/inv_CInj'], ...
    'Gain', '1/P.CInj', 'Position', [980 320 1040 350]);

% Series-aided output voltage.
add_block('simulink/Sources/Constant', [plant '/VSeriesBus'], ...
    'Value', 'P.VSeriesBus', 'Position', [1140 365 1200 395]);
add_block('simulink/Math Operations/Sum', [plant '/series_output_voltage'], ...
    'Inputs', '++', 'Position', [1230 325 1255 375]);

% Main equation connections.
wire(plant, 'dB/1', 'dB_x_VBus/1');
wire(plant, 'VBus/1', 'dB_x_VBus/2');
wire(plant, 'dB_x_VBus/1', 'buck_inductor_kvl/1');
wire(plant, 'int_iB/1', 'RB/1');
wire(plant, 'RB/1', 'buck_inductor_kvl/2');
wire(plant, 'int_vB/1', 'buck_inductor_kvl/3');
wire(plant, 'buck_inductor_kvl/1', 'inv_LB/1');
wire(plant, 'inv_LB/1', 'int_iB/1');

wire(plant, 'int_vB/1', 'KS_vB/1');
wire(plant, 'KS_vB/1', 'sac_voltage_drop/1');
wire(plant, 'int_vDC/1', 'sac_voltage_drop/2');
wire(plant, 'sac_voltage_drop/1', 'inv_RSAC/1');
wire(plant, 'inv_RSAC/1', 'KS_iSAC_out/1');
wire(plant, 'int_iB/1', 'buck_capacitor_kcl/1');
wire(plant, 'KS_iSAC_out/1', 'buck_capacitor_kcl/2');
wire(plant, 'i48Load/1', 'buck_capacitor_kcl/3');
wire(plant, 'buck_capacitor_kcl/1', 'inv_CB/1');
wire(plant, 'inv_CB/1', 'int_vB/1');

wire(plant, 'dA/1', 'two_dA/1');
wire(plant, 'two_dA/1', 'm_equals_2dA_minus_1/1');
wire(plant, 'one/1', 'm_equals_2dA_minus_1/2');
wire(plant, 'm_equals_2dA_minus_1/1', 'm_x_iA/1');
wire(plant, 'int_iA/1', 'm_x_iA/2');
wire(plant, 'inv_RSAC/1', 'dc_link_kcl/1');
wire(plant, 'm_x_iA/1', 'dc_link_kcl/2');
wire(plant, 'dc_link_kcl/1', 'inv_CDC/1');
wire(plant, 'inv_CDC/1', 'int_vDC/1');

wire(plant, 'm_equals_2dA_minus_1/1', 'm_x_vDC/1');
wire(plant, 'int_vDC/1', 'm_x_vDC/2');
wire(plant, 'int_iA/1', 'RA_iA/1');
wire(plant, 'm_x_vDC/1', 'afb_inductor_kvl/1');
wire(plant, 'RA_iA/1', 'afb_inductor_kvl/2');
wire(plant, 'int_vInj/1', 'afb_inductor_kvl/3');
wire(plant, 'afb_inductor_kvl/1', 'inv_LA/1');
wire(plant, 'inv_LA/1', 'int_iA/1');
wire(plant, 'int_iA/1', 'injection_capacitor_kcl/1');
wire(plant, 'iLoad/1', 'injection_capacitor_kcl/2');
wire(plant, 'injection_capacitor_kcl/1', 'inv_CInj/1');
wire(plant, 'inv_CInj/1', 'int_vInj/1');
wire(plant, 'int_vInj/1', 'series_output_voltage/1');
wire(plant, 'VSeriesBus/1', 'series_output_voltage/2');

% Explicit subsystem outputs.
outNames = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut', ...
    'm', 'iSAC_out', 'iSAC_in', 'iAFB_in', 'vAFB'};
outSources = {'int_iB/1', 'int_vB/1', 'int_vDC/1', ...
    'int_iA/1', 'int_vInj/1', ...
    'series_output_voltage/1', 'm_equals_2dA_minus_1/1', ...
    'inv_RSAC/1', 'KS_iSAC_out/1', 'm_x_iA/1', 'm_x_vDC/1'};

for k = 1:numel(outNames)
    y = 25 + (k-1)*38;
    add_block('simulink/Ports & Subsystems/Out1', ...
        [plant '/' outNames{k}], 'Port', num2str(k), ...
        'Position', [1340 y 1370 y+20]);
    wire(plant, outSources{k}, [outNames{k} '/1']);
end
end

function addIntegrator(systemName, blockName, initialCondition, position)
add_block('simulink/Continuous/Integrator', ...
    [systemName '/' blockName], ...
    'InitialCondition', initialCondition, ...
    'Position', position);
end

function wire(systemName, source, destination)
add_line(systemName, source, destination, 'autorouting', 'on');
end
