%SHOW_LATEST_SIMULATION_RESULTS Display full logged trajectories after Run.
%
% This script is invoked by the model StopFcn callback. It intentionally does
% nothing in MATLAB batch/headless sessions, where opening a graphical tool is
% neither useful nor reliable.

if usejava('desktop')
    runIds = Simulink.sdi.getAllRunIDs;
    if ~isempty(runIds)
        latestRun = Simulink.sdi.getRun(runIds(end));
        for signalIndex = 1:latestRun.signalCount
            signal = latestRun.getSignalByIndex(signalIndex);
            signal.Checked = true;
        end
    end
    Simulink.sdi.view;
end
