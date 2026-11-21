function modelFile = build_averaged_plant_model_v0_2()
%BUILD_AVERAGED_PLANT_MODEL_V0_2 Generate the hierarchical v0.2 plant.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelDir = fullfile(projectRoot, 'models');
if ~isfolder(modelDir)
    mkdir(modelDir);
end

modelName = 'hyala_averaged_plant_v0_2';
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

addRootStructure(modelName);
addScenarioInputs([modelName '/Scenario Inputs']);
addHierarchicalPlant([modelName '/Averaged Plant']);
addResultsInterface([modelName '/Results and Logging']);
connectRoot(modelName);

note = Simulink.Annotation(modelName, [ ...
    'v0.2 hierarchical nonlinear averaged plant' newline ...
    'Run directly from Simulink. Parameters load automatically.' newline ...
    'Full trajectories are logged and opened in Simulation Data Inspector.']);
note.Position = [40 560 1120 640];

set_param(modelName, 'SimulationCommand', 'update');
save_system(modelName, modelFile);
close_system(modelName, 0);

fprintf('MODEL_GENERATED=%s\n', modelFile);
end

function addRootStructure(modelName)
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Scenario Inputs'], ...
    'Position', [40 80 240 440]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Averaged Plant'], ...
    'Position', [400 80 680 440]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [modelName '/Results and Logging'], ...
    'Position', [840 80 1080 440]);

primary = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut'};
for k = 1:numel(primary)
    y = 100 + (k-1)*60;
    add_block('simulink/Sinks/Out1', [modelName '/' primary{k}], ...
        'Port', num2str(k), 'Position', [1240 y 1280 y+40]);
end
end

function addScenarioInputs(systemName)
Simulink.SubSystem.deleteContents(systemName);

names = {'dB', 'dA', 'iLoad', 'VBus', 'i48Load'};
values = {'scenario.dB', 'scenario.dA', 'scenario.iLoad', ...
    'scenario.VBus', 'scenario.i48Load'};

for k = 1:numel(names)
    y = 40 + (k-1)*80;
    add_block('simulink/Sources/Constant', [systemName '/' names{k}], ...
        'Value', values{k}, 'SampleTime', '0', ...
        'Position', [40 y 160 y+40]);
    add_block('simulink/Ports & Subsystems/Out1', ...
        [systemName '/out_' names{k}], ...
        'Port', num2str(k), 'Position', [320 y 360 y+40]);
    addNamedLine(systemName, [names{k} '/1'], ...
        ['out_' names{k} '/1'], names{k});
end

note = Simulink.Annotation(systemName, ...
    'Continuous command and disturbance sources');
note.Position = [40 460 360 500];
end

function addHierarchicalPlant(plant)
Simulink.SubSystem.deleteContents(plant);

inputs = {'dB', 'dA', 'iLoad', 'VBus', 'i48Load'};
for k = 1:numel(inputs)
    y = 80 + (k-1)*80;
    add_block('simulink/Ports & Subsystems/In1', ...
        [plant '/' inputs{k}], 'Port', num2str(k), ...
        'Position', [40 y 80 y+40]);
end

add_block('simulink/Ports & Subsystems/Subsystem', ...
    [plant '/Buck Dynamics'], 'Position', [240 80 480 360]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [plant '/SAC and Floating DC Link'], ...
    'Position', [600 80 840 320]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [plant '/AFB and Injection Dynamics'], ...
    'Position', [960 80 1200 400]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [plant '/Output Composition'], ...
    'Position', [1320 120 1520 240]);

addBuckDynamics([plant '/Buck Dynamics']);
addSacDcLink([plant '/SAC and Floating DC Link']);
addAfbInjection([plant '/AFB and Injection Dynamics']);
addOutputComposition([plant '/Output Composition']);

% Forward command and physical-stage connections.
addNamedLine(plant, 'dB/1', 'Buck Dynamics/1', 'dB');
addNamedLine(plant, 'VBus/1', 'Buck Dynamics/2', 'VBus');
addNamedLine(plant, 'i48Load/1', 'Buck Dynamics/4', 'i48Load');
addNamedLine(plant, 'dA/1', 'AFB and Injection Dynamics/1', 'dA');
addNamedLine(plant, 'iLoad/1', 'AFB and Injection Dynamics/3', 'iLoad');
addNamedLine(plant, 'Buck Dynamics/2', ...
    'SAC and Floating DC Link/1', 'vB');
addNamedLine(plant, 'SAC and Floating DC Link/1', ...
    'AFB and Injection Dynamics/2', 'vDC');
addNamedLine(plant, 'AFB and Injection Dynamics/2', ...
    'Output Composition/1', 'vInj');

% Visible stage feedback connections. These remain real signal lines at the
% structural layer so the bidirectional coupling is immediately apparent.
addNamedLine(plant, 'SAC and Floating DC Link/3', ...
    'Buck Dynamics/3', 'iSAC_in');
addNamedLine(plant, 'AFB and Injection Dynamics/4', ...
    'SAC and Floating DC Link/2', 'iAFB_in');

% Named bus output elements keep the eleven-signal public interface compact
% without hiding any physical stage-to-stage connection.
addBusOutput(plant, 'Buck Dynamics/1', 'iB', [520 100 530 110]);
addBusOutput(plant, 'Buck Dynamics/2', 'vB', [520 260 530 270]);
addBusOutput(plant, 'SAC and Floating DC Link/1', ...
    'vDC', [880 100 890 110]);
addBusOutput(plant, 'AFB and Injection Dynamics/1', ...
    'iA', [1240 100 1250 110]);
addBusOutput(plant, 'AFB and Injection Dynamics/2', ...
    'vInj', [1240 180 1250 190]);
addBusOutput(plant, 'Output Composition/1', ...
    'vOut', [1560 180 1570 190]);
addBusOutput(plant, 'AFB and Injection Dynamics/3', ...
    'm', [1240 260 1250 270]);
addBusOutput(plant, 'SAC and Floating DC Link/2', ...
    'iSAC_out', [880 180 890 190]);
addBusOutput(plant, 'SAC and Floating DC Link/3', ...
    'iSAC_in', [880 260 890 270]);
addBusOutput(plant, 'AFB and Injection Dynamics/4', ...
    'iAFB_in', [1240 340 1250 350]);
addBusOutput(plant, 'AFB and Injection Dynamics/5', ...
    'vAFB', [1240 420 1250 430]);

enableStageLogging(plant);

note = Simulink.Annotation(plant, [ ...
    'Explicit structural coupling: Buck -> SAC/DC Link -> AFB/Injection' ...
    ' with visible reflected-current feedback']);
note.Position = [240 820 1520 860];
end

function addBuckDynamics(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'dB', 'VBus', 'iSAC_in', 'i48Load'});

% Row 1: LB*diB/dt = dB*VBus - RB*iB - vB.
add_block('simulink/Math Operations/Product', [systemName '/dB_x_VBus'], ...
    'Position', [160 40 200 80]);
add_block('simulink/Math Operations/Gain', [systemName '/RB_iB'], ...
    'Gain', 'P.RB', 'Position', [300 100 380 140]);
add_block('simulink/Math Operations/Sum', [systemName '/inductor_kvl'], ...
    'Inputs', '+--', 'IconShape', 'rectangular', ...
    'Position', [440 40 480 100]);
add_block('simulink/Math Operations/Gain', [systemName '/inv_LB'], ...
    'Gain', '1/P.LB', 'Position', [540 40 620 80]);
add_block('simulink/Continuous/Integrator', [systemName '/int_iB'], ...
    'InitialCondition', 'x0.iB', 'Position', [700 40 740 80]);

% Row 2: CB*dvB/dt = iB - iSAC_in - i48Load.
add_block('simulink/Math Operations/Sum', [systemName '/capacitor_kcl'], ...
    'Inputs', '+--', 'IconShape', 'rectangular', ...
    'Position', [440 240 480 300]);
add_block('simulink/Math Operations/Gain', [systemName '/inv_CB'], ...
    'Gain', '1/P.CB', 'Position', [540 240 620 280]);
add_block('simulink/Continuous/Integrator', [systemName '/int_vB'], ...
    'InitialCondition', 'x0.vB', 'Position', [700 240 740 280]);

addLocalRoute(systemName, 'int_iB/1', 'iB_local', [800 40 880 80]);
addFrom(systemName, 'from_iB_RB', 'iB_local', [160 100 240 140]);
addFrom(systemName, 'from_iB_CB', 'iB_local', [300 240 380 280]);
addLocalRoute(systemName, 'int_vB/1', 'vB_local', [800 240 880 280]);
addFrom(systemName, 'from_vB_L', 'vB_local', [300 160 380 200]);

addLeafOutputs(systemName, {'iB', 'vB'}, [960 40; 960 240]);

addNamedLine(systemName, 'dB/1', 'dB_x_VBus/1', 'dB');
addNamedLine(systemName, 'VBus/1', 'dB_x_VBus/2', 'VBus');
addNamedLine(systemName, 'dB_x_VBus/1', 'inductor_kvl/1', 'vBuck_avg');
addNamedLine(systemName, 'from_iB_RB/1', 'RB_iB/1', 'iB');
addNamedLine(systemName, 'RB_iB/1', 'inductor_kvl/2', 'vRB');
addNamedLine(systemName, 'from_vB_L/1', 'inductor_kvl/3', 'vB');
addNamedLine(systemName, 'inductor_kvl/1', 'inv_LB/1', 'vLB');
addNamedLine(systemName, 'inv_LB/1', 'int_iB/1', 'diB_dt');
addNamedLine(systemName, 'int_iB/1', 'iB/1', 'iB');

addNamedLine(systemName, 'from_iB_CB/1', 'capacitor_kcl/1', 'iB');
addNamedLine(systemName, 'iSAC_in/1', 'capacitor_kcl/2', 'iSAC_in');
addNamedLine(systemName, 'i48Load/1', 'capacitor_kcl/3', 'i48Load');
addNamedLine(systemName, 'capacitor_kcl/1', 'inv_CB/1', 'iCB');
addNamedLine(systemName, 'inv_CB/1', 'int_vB/1', 'dvB_dt');
addNamedLine(systemName, 'int_vB/1', 'vB/1', 'vB');

addEquationNote(systemName, [ ...
    'Buck Dynamics' newline ...
    'diB/dt = (dB*VBus - RB*iB - vB)/LB' newline ...
    'dvB/dt = (iB - iSAC_in - i48Load)/CB']);
end

function addSacDcLink(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'vB', 'iAFB_in'});

add_block('simulink/Math Operations/Gain', [systemName '/KS_vB'], ...
    'Gain', 'P.KS', 'Position', [180 60 260 100]);
add_block('simulink/Math Operations/Sum', [systemName '/sac_voltage_drop'], ...
    'Inputs', '+-', 'IconShape', 'rectangular', ...
    'Position', [360 60 400 120]);
add_block('simulink/Math Operations/Gain', [systemName '/inv_RSAC'], ...
    'Gain', '1/P.RSAC', 'Position', [460 60 560 100]);
add_block('simulink/Math Operations/Gain', [systemName '/KS_iSAC_out'], ...
    'Gain', 'P.KS', 'Position', [700 140 800 180]);

add_block('simulink/Math Operations/Sum', [systemName '/dc_link_kcl'], ...
    'Inputs', '+-', 'IconShape', 'rectangular', ...
    'Position', [700 260 740 320]);
add_block('simulink/Math Operations/Gain', [systemName '/inv_CDC'], ...
    'Gain', '1/P.CDC', 'Position', [800 260 880 300]);
add_block('simulink/Continuous/Integrator', [systemName '/int_vDC'], ...
    'InitialCondition', 'x0.vDC', 'Position', [960 260 1000 300]);

addLocalRoute(systemName, 'inv_RSAC/1', 'iSAC_out_local', ...
    [600 60 660 100]);
addFrom(systemName, 'from_iSAC_KS', 'iSAC_out_local', [600 140 660 180]);
addFrom(systemName, 'from_iSAC_CDC', 'iSAC_out_local', [600 260 660 300]);
addLocalRoute(systemName, 'int_vDC/1', 'vDC_local', [1060 260 1120 300]);
addFrom(systemName, 'from_vDC_SAC', 'vDC_local', [280 140 340 180]);

addLeafOutputs(systemName, {'vDC', 'iSAC_out', 'iSAC_in'}, ...
    [1200 260; 1200 60; 1200 140]);

addNamedLine(systemName, 'vB/1', 'KS_vB/1', 'vB');
addNamedLine(systemName, 'KS_vB/1', 'sac_voltage_drop/1', 'KS_vB');
addNamedLine(systemName, 'from_vDC_SAC/1', 'sac_voltage_drop/2', 'vDC');
addNamedLine(systemName, 'sac_voltage_drop/1', 'inv_RSAC/1', 'vRSAC');
addNamedLine(systemName, 'inv_RSAC/1', 'iSAC_out/1', 'iSAC_out');
addNamedLine(systemName, 'from_iSAC_KS/1', 'KS_iSAC_out/1', 'iSAC_out');
addNamedLine(systemName, 'KS_iSAC_out/1', 'iSAC_in/1', 'iSAC_in');
addNamedLine(systemName, 'from_iSAC_CDC/1', 'dc_link_kcl/1', 'iSAC_out');
addNamedLine(systemName, 'iAFB_in/1', 'dc_link_kcl/2', 'iAFB_in');
addNamedLine(systemName, 'dc_link_kcl/1', 'inv_CDC/1', 'iCDC');
addNamedLine(systemName, 'inv_CDC/1', 'int_vDC/1', 'dvDC_dt');
addNamedLine(systemName, 'int_vDC/1', 'vDC/1', 'vDC');

addEquationNote(systemName, [ ...
    'SAC and Floating DC Link' newline ...
    'iSAC_out = (KS*vB - vDC)/RSAC,  iSAC_in = KS*iSAC_out' newline ...
    'dvDC/dt = (iSAC_out - iAFB_in)/CDC']);
end

function addAfbInjection(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'dA', 'vDC', 'iLoad'});

add_block('simulink/Ports & Subsystems/Subsystem', ...
    [systemName '/Modulation and Bridge'], ...
    'Position', [240 40 480 240]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [systemName '/AFB Inductor Dynamics'], ...
    'Position', [600 320 840 500]);
add_block('simulink/Ports & Subsystems/Subsystem', ...
    [systemName '/Injection Capacitor Dynamics'], ...
    'Position', [600 600 840 760]);

addAfbModulation([systemName '/Modulation and Bridge']);
addAfbInductor([systemName '/AFB Inductor Dynamics']);
addInjectionCapacitor([systemName '/Injection Capacitor Dynamics']);

addLeafOutputs(systemName, {'iA', 'vInj', 'm', 'iAFB_in', 'vAFB'}, ...
    [1000 380; 1000 660; 1000 80; 1000 240; 1000 160]);

addNamedLine(systemName, 'dA/1', 'Modulation and Bridge/1', 'dA');
addNamedLine(systemName, 'vDC/1', 'Modulation and Bridge/2', 'vDC');
addNamedLine(systemName, 'Modulation and Bridge/2', ...
    'AFB Inductor Dynamics/1', 'vAFB');
addNamedLine(systemName, 'Injection Capacitor Dynamics/1', ...
    'AFB Inductor Dynamics/2', 'vInj');
addLocalRoute(systemName, 'AFB Inductor Dynamics/1', ...
    'iA_stage_local', [880 380 960 420]);
addFrom(systemName, 'from_iA_bridge', 'iA_stage_local', ...
    [120 200 200 240]);
addFrom(systemName, 'from_iA_capacitor', 'iA_stage_local', ...
    [480 640 560 680]);
addNamedLine(systemName, 'from_iA_bridge/1', ...
    'Modulation and Bridge/3', 'iA');
addNamedLine(systemName, 'from_iA_capacitor/1', ...
    'Injection Capacitor Dynamics/1', 'iA');
addNamedLine(systemName, 'iLoad/1', ...
    'Injection Capacitor Dynamics/2', 'iLoad');

addNamedLine(systemName, 'AFB Inductor Dynamics/1', 'iA/1', 'iA');
addNamedLine(systemName, 'Injection Capacitor Dynamics/1', ...
    'vInj/1', 'vInj');
addNamedLine(systemName, 'Modulation and Bridge/1', 'm/1', 'm');
addNamedLine(systemName, 'Modulation and Bridge/3', ...
    'iAFB_in/1', 'iAFB_in');
addNamedLine(systemName, 'Modulation and Bridge/2', 'vAFB/1', 'vAFB');

note = Simulink.Annotation(systemName, [ ...
    'AFB stage hierarchy: modulation/bridge, inductor state, and ' ...
    'injection-capacitor state']);
note.Position = [240 820 1040 860];
end

function addAfbModulation(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'dA', 'vDC', 'iA'});
add_block('simulink/Math Operations/Gain', [systemName '/two_dA'], ...
    'Gain', '2', 'Position', [160 40 220 80]);
add_block('simulink/Sources/Constant', [systemName '/one'], ...
    'Value', '1', 'Position', [160 120 220 160]);
add_block('simulink/Math Operations/Sum', [systemName '/modulation'], ...
    'Inputs', '+-', 'IconShape', 'rectangular', ...
    'Position', [300 40 340 100]);
add_block('simulink/Math Operations/Product', [systemName '/m_x_vDC'], ...
    'Position', [500 160 540 200]);
add_block('simulink/Math Operations/Product', [systemName '/m_x_iA'], ...
    'Position', [500 280 540 320]);
addLocalRoute(systemName, 'modulation/1', 'm_local', [400 40 460 80]);
addFrom(systemName, 'from_m_vAFB', 'm_local', [400 160 460 200]);
addFrom(systemName, 'from_m_iAFB', 'm_local', [400 280 460 320]);
addLeafOutputs(systemName, {'m', 'vAFB', 'iAFB_in'}, ...
    [680 40; 680 160; 680 280]);
addNamedLine(systemName, 'dA/1', 'two_dA/1', 'dA');
addNamedLine(systemName, 'two_dA/1', 'modulation/1', 'two_dA');
addNamedLine(systemName, 'one/1', 'modulation/2', 'one');
addNamedLine(systemName, 'modulation/1', 'm/1', 'm');
addNamedLine(systemName, 'from_m_vAFB/1', 'm_x_vDC/1', 'm');
addNamedLine(systemName, 'vDC/1', 'm_x_vDC/2', 'vDC');
addNamedLine(systemName, 'm_x_vDC/1', 'vAFB/1', 'vAFB');
addNamedLine(systemName, 'from_m_iAFB/1', 'm_x_iA/1', 'm');
addNamedLine(systemName, 'iA/1', 'm_x_iA/2', 'iA');
addNamedLine(systemName, 'm_x_iA/1', 'iAFB_in/1', 'iAFB_in');
addEquationNote(systemName, ...
    'Modulation and Bridge: m = 2*dA - 1; vAFB = m*vDC; iAFB_in = m*iA');
end

function addAfbInductor(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'vAFB', 'vInj'});
add_block('simulink/Math Operations/Gain', [systemName '/RA_iA'], ...
    'Gain', 'P.RA', 'Position', [240 160 320 200]);
add_block('simulink/Math Operations/Sum', [systemName '/inductor_kvl'], ...
    'Inputs', '+--', 'IconShape', 'rectangular', ...
    'Position', [400 40 440 100]);
add_block('simulink/Math Operations/Gain', [systemName '/inv_LA'], ...
    'Gain', '1/P.LA', 'Position', [520 40 600 80]);
add_block('simulink/Continuous/Integrator', [systemName '/int_iA'], ...
    'InitialCondition', 'x0.iA', 'Position', [680 40 720 80]);
addLocalRoute(systemName, 'int_iA/1', 'iA_local', [800 40 860 80]);
addFrom(systemName, 'from_iA_RA', 'iA_local', [120 160 200 200]);
addLeafOutputs(systemName, {'iA'}, [960 40]);
addNamedLine(systemName, 'vAFB/1', 'inductor_kvl/1', 'vAFB');
addNamedLine(systemName, 'from_iA_RA/1', 'RA_iA/1', 'iA');
addNamedLine(systemName, 'RA_iA/1', 'inductor_kvl/2', 'vRA');
addNamedLine(systemName, 'vInj/1', 'inductor_kvl/3', 'vInj');
addNamedLine(systemName, 'inductor_kvl/1', 'inv_LA/1', 'vLA');
addNamedLine(systemName, 'inv_LA/1', 'int_iA/1', 'diA_dt');
addNamedLine(systemName, 'int_iA/1', 'iA/1', 'iA');
addEquationNote(systemName, ...
    'AFB Inductor: diA/dt = (vAFB - RA*iA - vInj)/LA');
end

function addInjectionCapacitor(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'iA', 'iLoad'});
add_block('simulink/Math Operations/Sum', [systemName '/capacitor_kcl'], ...
    'Inputs', '+-', 'IconShape', 'rectangular', ...
    'Position', [240 40 280 100]);
add_block('simulink/Math Operations/Gain', [systemName '/inv_CInj'], ...
    'Gain', '1/P.CInj', 'Position', [360 40 440 80]);
add_block('simulink/Continuous/Integrator', [systemName '/int_vInj'], ...
    'InitialCondition', 'x0.vInj', 'Position', [520 40 560 80]);
addLeafOutputs(systemName, {'vInj'}, [680 40]);
addNamedLine(systemName, 'iA/1', 'capacitor_kcl/1', 'iA');
addNamedLine(systemName, 'iLoad/1', 'capacitor_kcl/2', 'iLoad');
addNamedLine(systemName, 'capacitor_kcl/1', 'inv_CInj/1', 'iCInj');
addNamedLine(systemName, 'inv_CInj/1', 'int_vInj/1', 'dvInj_dt');
addNamedLine(systemName, 'int_vInj/1', 'vInj/1', 'vInj');
addEquationNote(systemName, ...
    'Injection Capacitor: dvInj/dt = (iA - iLoad)/CInj');
end

function addOutputComposition(systemName)
Simulink.SubSystem.deleteContents(systemName);
addLeafInputs(systemName, {'vInj'});
add_block('simulink/Sources/Constant', [systemName '/VSeriesBus'], ...
    'Value', 'P.VSeriesBus', 'Position', [160 120 280 160]);
add_block('simulink/Math Operations/Sum', [systemName '/series_sum'], ...
    'Inputs', '++', 'IconShape', 'rectangular', ...
    'Position', [360 40 400 100]);
addLeafOutputs(systemName, {'vOut'}, [520 40]);
addNamedLine(systemName, 'vInj/1', 'series_sum/1', 'vInj');
addNamedLine(systemName, 'VSeriesBus/1', 'series_sum/2', 'VSeriesBus');
addNamedLine(systemName, 'series_sum/1', 'vOut/1', 'vOut');
addEquationNote(systemName, 'Output Composition: vOut = VSeriesBus + vInj');
end

function addResultsInterface(systemName)
Simulink.SubSystem.deleteContents(systemName);
allSignals = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut', ...
    'm', 'iSAC_out', 'iSAC_in', 'iAFB_in', 'vAFB'};
primaryCount = 6;

for k = 1:numel(allSignals)
    y = 40 + (k-1)*60;
    blockPath = [systemName '/in_' allSignals{k}];
    if k == 1
        add_block('simulink/Ports & Subsystems/In Bus Element', ...
            blockPath, 'PortName', 'plantOut', ...
            'Element', allSignals{k}, 'Position', [40 y 180 y+40]);
    else
        add_block([systemName '/in_' allSignals{1}], blockPath, ...
            'Element', allSignals{k}, 'Position', [40 y 180 y+40]);
    end
    set_param(blockPath, 'Position', [40 y 180 y+40]);
    if k <= primaryCount
        add_block('simulink/Ports & Subsystems/Out1', ...
            [systemName '/' allSignals{k}], 'Port', num2str(k), ...
            'Position', [400 y 440 y+40]);
        addNamedLine(systemName, ['in_' allSignals{k} '/1'], ...
            [allSignals{k} '/1'], allSignals{k});
    else
        add_block('simulink/Sinks/Terminator', ...
            [systemName '/term_' allSignals{k}], ...
            'Position', [400 y 440 y+40]);
        addNamedLine(systemName, ['in_' allSignals{k} '/1'], ...
            ['term_' allSignals{k} '/1'], allSignals{k});
    end
end

note = Simulink.Annotation(systemName, [ ...
    'Public output interface. All eleven signals are logged at their stage ' ...
    'sources and displayed through Simulation Data Inspector.']);
note.Position = [40 740 440 800];
end

function connectRoot(modelName)
inputNames = {'dB', 'dA', 'iLoad', 'VBus', 'i48Load'};
for k = 1:numel(inputNames)
    addNamedLine(modelName, ['Scenario Inputs/' num2str(k)], ...
        ['Averaged Plant/' num2str(k)], inputNames{k});
end
addNamedLine(modelName, 'Averaged Plant/1', ...
    'Results and Logging/1', 'plantOut');

primary = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'vOut'};
for k = 1:numel(primary)
    addNamedLine(modelName, ['Results and Logging/' num2str(k)], ...
        [primary{k} '/1'], primary{k});
end
end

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

function addLocalRoute(systemName, source, tag, position)
blockName = ['goto_' tag];
add_block('simulink/Signal Routing/Goto', [systemName '/' blockName], ...
    'GotoTag', tag, 'TagVisibility', 'local', 'Position', position);
addNamedLine(systemName, source, [blockName '/1'], erase(tag, '_local'));
end

function addFrom(systemName, blockName, tag, position)
add_block('simulink/Signal Routing/From', [systemName '/' blockName], ...
    'GotoTag', tag, 'Position', position);
end

function addBusOutput(systemName, source, elementName, position)
blockName = ['out_' elementName];
blockPath = [systemName '/' blockName];
if strcmp(elementName, 'iB')
    add_block('simulink/Ports & Subsystems/Out Bus Element', ...
        blockPath, 'PortName', 'plantOut', 'Element', elementName, ...
        'Position', position);
else
    add_block([systemName '/out_iB'], blockPath, ...
        'Element', elementName, 'Position', position);
end
set_param(blockPath, 'Position', position);
addNamedLine(systemName, source, [blockName '/1'], elementName);
end

function enableStageLogging(plant)
stages = { ...
    'Buck Dynamics', {'iB', 'vB'}; ...
    'SAC and Floating DC Link', {'vDC', 'iSAC_out', 'iSAC_in'}; ...
    'AFB and Injection Dynamics', {'iA', 'vInj', 'm', 'iAFB_in', 'vAFB'}; ...
    'Output Composition', {'vOut'}};

for row = 1:size(stages, 1)
    handles = get_param([plant '/' stages{row,1}], 'PortHandles');
    names = stages{row,2};
    for k = 1:numel(names)
        set_param(handles.Outport(k), 'DataLogging', 'on', ...
            'DataLoggingNameMode', 'Custom', ...
            'DataLoggingName', names{k});
    end
end
end

function addEquationNote(systemName, textValue)
note = Simulink.Annotation(systemName, textValue);
note.Position = [40 620 1080 700];
end

function lineHandle = addNamedLine(systemName, source, destination, name)
sourcePort = resolvePortHandle(systemName, source, 'Outport');
destinationPort = resolvePortHandle(systemName, destination, 'Inport');
sourcePoint = get_param(sourcePort, 'Position');
destinationPoint = get_param(destinationPort, 'Position');
routePoints = makeDirectRoute(sourcePoint, destinationPoint, 20);
lineHandle = add_line(systemName, routePoints);
set_param(lineHandle, 'Name', name);
end

function portHandle = resolvePortHandle(systemName, endpoint, portKind)
separator = find(endpoint == '/', 1, 'last');
if isempty(separator)
    error('HyalaModel:InvalidEndpoint', ...
        'Endpoint must use Block/port notation: %s', endpoint);
end
blockName = endpoint(1:separator-1);
portNumber = str2double(endpoint(separator+1:end));
if isnan(portNumber) || portNumber < 1 || portNumber ~= fix(portNumber)
    error('HyalaModel:InvalidEndpoint', ...
        'Endpoint has an invalid port number: %s', endpoint);
end
portHandles = get_param([systemName '/' blockName], 'PortHandles');
availablePorts = portHandles.(portKind);
if portNumber > numel(availablePorts)
    error('HyalaModel:InvalidEndpoint', ...
        'Endpoint port does not exist: %s', endpoint);
end
portHandle = availablePorts(portNumber);
end

function points = makeDirectRoute(sourcePoint, destinationPoint, grid)
sourcePoint = double(sourcePoint(:).');
destinationPoint = double(destinationPoint(:).');
if sourcePoint(2) == destinationPoint(2)
    points = [sourcePoint; destinationPoint];
    return;
end

minimumX = min(sourcePoint(1), destinationPoint(1)) + 1;
maximumX = max(sourcePoint(1), destinationPoint(1)) - 1;
if minimumX > maximumX
    error('HyalaModel:RoutingClearance', ...
        ['Ports are too close for a one-jog route: source [%g %g], ' ...
         'destination [%g %g]. Reposition the blocks.'], ...
        sourcePoint(1), sourcePoint(2), ...
        destinationPoint(1), destinationPoint(2));
end

jogX = grid * round(mean([sourcePoint(1), destinationPoint(1)]) / grid);
jogX = min(max(jogX, minimumX), maximumX);
points = [sourcePoint; jogX sourcePoint(2); ...
    jogX destinationPoint(2); destinationPoint];
end
