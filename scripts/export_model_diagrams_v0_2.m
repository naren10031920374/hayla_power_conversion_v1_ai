function outputDir = export_model_diagrams_v0_2()
%EXPORT_MODEL_DIAGRAMS_V0_2 Export architecture and leaf diagrams for review.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
modelName = 'hyala_averaged_plant_v0_2';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
outputDir = fullfile(projectRoot, 'results', 'diagrams_v0_2');
if ~isfolder(outputDir)
    mkdir(outputDir);
end

plant = [modelName '/Averaged Plant'];
systems = { ...
    modelName, '00_root'; ...
    [modelName '/Scenario Inputs'], '01_scenario_inputs'; ...
    plant, '02_averaged_plant'; ...
    [plant '/Buck Dynamics'], '03_buck_dynamics'; ...
    [plant '/SAC and Floating DC Link'], '04_sac_dc_link'; ...
    [plant '/AFB and Injection Dynamics'], '05_afb_injection'; ...
    [plant '/AFB and Injection Dynamics/Modulation and Bridge'], ...
        '06_modulation_bridge'; ...
    [plant '/AFB and Injection Dynamics/AFB Inductor Dynamics'], ...
        '07_afb_inductor'; ...
    [plant '/AFB and Injection Dynamics/Injection Capacitor Dynamics'], ...
        '08_injection_capacitor'; ...
    [plant '/Output Composition'], '09_output_composition'; ...
    [modelName '/Results and Logging'], '10_results_logging'};

for k = 1:size(systems, 1)
    file = fullfile(outputDir, [systems{k,2} '.png']);
    print(['-s' systems{k,1}], '-dpng', '-r150', file);
    fprintf('DIAGRAM_EXPORTED=%s\n', file);
end

clear cleanup;
closeIfLoaded(modelName);
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
