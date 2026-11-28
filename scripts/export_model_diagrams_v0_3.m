function outputDir = export_model_diagrams_v0_3()
%EXPORT_MODEL_DIAGRAMS_V0_3 Export architecture and leaf diagrams for review.
%
% Exports every layer that is new in v0.3. The three plant copies are the
% unchanged v0.2 Averaged Plant, so only the top layer of plant 1 is exported;
% its internals were reviewed with v0.2 (export_model_diagrams_v0_2.m).

projectRoot = fileparts(fileparts(mfilename('fullpath')));
modelName = 'hyala_three_bus_ring_v0_3';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));
outputDir = fullfile(projectRoot, 'results', 'diagrams_v0_3');
if ~isfolder(outputDir)
    mkdir(outputDir);
end

ring = [modelName '/Ring Network'];
systems = { ...
    modelName, '00_root'; ...
    [modelName '/Scenario Commands'], '01_scenario_commands'; ...
    [modelName '/Scenario Disturbances'], '02_scenario_disturbances'; ...
    [modelName '/Averaged Plant Bus 1'], '03_averaged_plant_bus_1'; ...
    ring, '04_ring_network'; ...
    [ring '/Ring Line Currents'], '05_ring_line_currents'; ...
    [ring '/Bus Loads'], '06_bus_loads'; ...
    [ring '/Source Current Balance'], '07_source_current_balance'; ...
    [modelName '/Results and Logging'], '08_results_logging'};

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
