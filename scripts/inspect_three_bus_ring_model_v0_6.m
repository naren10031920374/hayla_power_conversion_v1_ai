function report = inspect_three_bus_ring_model_v0_6()
%INSPECT_THREE_BUS_RING_MODEL_V0_6 Compile, count states and check style.
root=fileparts(fileparts(mfilename('fullpath')));
name='hyala_three_bus_ring_v0_6';
load_system(fullfile(root,'models',[name '.slx']));
set_param(name,'SimulationCommand','update');
nIntegrator=numel(find_system(name,'LookUnderMasks','all','BlockType','Integrator'));
nFilter=numel(find_system(name,'LookUnderMasks','all','BlockType','TransferFcn'));
assert(nIntegrator+nFilter==24,'Expected 24 continuous states.');
system=[name '/Three-Bus Ring'];
excluded=cellfun(@(x)[system '/Bus ' x ' Unit/Buck SAC AFB Converter'], ...
    {'A','B','C'},'UniformOutput',false);
style=check_simulink_style(name,{name,system,[name '/Main Results'], ...
    [name '/Main Results/Power Results']},excluded);
report=struct('continuousStates',nIntegrator+nFilter, ...
    'integrators',nIntegrator,'filters',nFilter, ...
    'styleErrors',style.errorCount,'styleWarnings',style.warningCount);
fprintf('THREE_BUS_RING_INSPECTION_OK\n');
disp(report);
end
