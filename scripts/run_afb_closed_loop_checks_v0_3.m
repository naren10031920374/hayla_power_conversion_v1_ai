function results = run_afb_closed_loop_checks_v0_3()
%RUN_AFB_CLOSED_LOOP_CHECKS_V0_3 Verify nominal regulation and zero startup.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelName = 'hyala_averaged_plant_v0_3';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));

nominalInitial = calculateTargetEquilibrium(P, scenario, AFB_CTRL);
nominalInput = Simulink.SimulationInput(modelName);
nominalInput = nominalInput.setModelParameter('StopTime', '0.1');
nominalInput = applyInitialConditions(nominalInput, modelName, nominalInitial);
nominalOut = sim(nominalInput);
nominal = analyzeRun(nominalOut, scenario, AFB_CTRL, 0.005);

assert(nominal.dutyMin >= AFB_CTRL.inner.Dmin-1e-12, ...
    'Nominal duty fell below its lower limit.');
assert(nominal.dutyMax <= AFB_CTRL.inner.Dmax+1e-12, ...
    'Nominal duty exceeded its upper limit.');
assert(abs(nominal.vInjTailMean-AFB_CTRL.vInjRef) <= 0.25, ...
    'Nominal vInj tail mean %.6g V does not track %.6g V.', ...
    nominal.vInjTailMean, AFB_CTRL.vInjRef);
assert(abs(nominal.iATailMean-scenario.iLoad) <= 0.5, ...
    'Nominal iA tail mean %.6g A does not track %.6g A.', ...
    nominal.iATailMean, scenario.iLoad);
assert(nominal.dutyTailMean > AFB_CTRL.inner.Dmin+0.01 && ...
    nominal.dutyTailMean < AFB_CTRL.inner.Dmax-0.01, ...
    'Nominal duty remains pinned near a saturation limit.');

zeroInput = Simulink.SimulationInput(modelName);
zeroInput = zeroInput.setModelParameter('StopTime', ...
    num2str(scenario.stopTime, 17));
zeroOut = sim(zeroInput);
zeroStartup = analyzeRun(zeroOut, scenario, AFB_CTRL, 0.005);
assert(zeroStartup.dutyMin >= AFB_CTRL.inner.Dmin-1e-12);
assert(zeroStartup.dutyMax <= AFB_CTRL.inner.Dmax+1e-12);

results = struct();
results.nominalInitial = nominalInitial;
results.nominal = nominal;
results.zeroStartup = zeroStartup;

resultsDir = fullfile(projectRoot, 'results');
if ~isfolder(resultsDir)
    mkdir(resultsDir);
end
save(fullfile(resultsDir, 'afb_closed_loop_v0_3.mat'), 'results');

fprintf('AFB_CLOSED_LOOP_CHECKS_OK\n');
fprintf('NOMINAL_vInj_TAIL_MEAN_V=%.9g\n', nominal.vInjTailMean);
fprintf('NOMINAL_iA_TAIL_MEAN_A=%.9g\n', nominal.iATailMean);
fprintf('NOMINAL_dA_TAIL_MEAN=%.9g\n', nominal.dutyTailMean);
fprintf('NOMINAL_dA_RANGE=[%.9g, %.9g]\n', nominal.dutyMin, nominal.dutyMax);
fprintf('ZERO_STARTUP_FINAL_vInj_V=%.9g\n', zeroStartup.vInjFinal);
fprintf('ZERO_STARTUP_FINAL_iA_A=%.9g\n', zeroStartup.iAFinal);
fprintf('ZERO_STARTUP_dA_RANGE=[%.9g, %.9g]\n', ...
    zeroStartup.dutyMin, zeroStartup.dutyMax);

clear cleanup;
closeIfLoaded(modelName);
end

function equilibrium = calculateTargetEquilibrium(P, scenario, controller)
loadCurrent = scenario.iLoad;
target = @(m) m*(P.KS*(scenario.dB*scenario.VBus ...
    - P.RB*(P.KS*m*loadCurrent)) ...
    - P.RSAC*(m*loadCurrent)) ...
    - P.RA*loadCurrent - controller.vInjRef;
m0 = fzero(target, [0.01 0.9]);
iSACout0 = m0*loadCurrent;
equilibrium = struct();
equilibrium.iA = loadCurrent;
equilibrium.iB = P.KS*iSACout0;
equilibrium.vB = scenario.dB*scenario.VBus-P.RB*equilibrium.iB;
equilibrium.vDC = P.KS*equilibrium.vB-P.RSAC*iSACout0;
equilibrium.vInj = controller.vInjRef;
equilibrium.m = m0;
equilibrium.dA = 0.5*(m0+1);
end

function simInput = applyInitialConditions(simInput, modelName, x0)
paths = { ...
    [modelName '/Averaged Plant/Buck Dynamics/int_iB'], x0.iB; ...
    [modelName '/Averaged Plant/Buck Dynamics/int_vB'], x0.vB; ...
    [modelName '/Averaged Plant/SAC and Floating DC Link/int_vDC'], x0.vDC; ...
    [modelName '/Averaged Plant/AFB and Injection Dynamics/' ...
        'AFB Inductor Dynamics/int_iA'], x0.iA; ...
    [modelName '/Averaged Plant/AFB and Injection Dynamics/' ...
        'Injection Capacitor Dynamics/int_vInj'], x0.vInj};
for k = 1:size(paths,1)
    simInput = simInput.setBlockParameter(paths{k,1}, ...
        'InitialCondition', num2str(paths{k,2}, 17));
end
end

function metrics = analyzeRun(simOut, scenario, controller, tailDuration)
required = {'iA', 'vInj', 'dA', 'vError', 'iARef', 'iTrim', ...
    'outerIntegral', 'iError', 'integralRaw', 'slidingSurface', ...
    'dARaw', 'innerIntegral'};
for k = 1:numel(required)
    element = simOut.logsout.getElement(required{k});
    assert(~isempty(element), 'Missing logged signal: %s', required{k});
    values = double(element.Values.Data(:));
    assert(all(isfinite(values)), ...
        'Signal %s contains NaN or Inf.', required{k});
end

iA = simOut.logsout.getElement('iA').Values;
vInj = simOut.logsout.getElement('vInj').Values;
duty = simOut.logsout.getElement('dA').Values;

iATime = double(iA.Time(:));
iAData = double(iA.Data(:));
vTime = double(vInj.Time(:));
vData = double(vInj.Data(:));
dTime = double(duty.Time(:));
dData = double(duty.Data(:));
stopTime = double(simOut.tout(end));

metrics = struct();
metrics.stopTime = stopTime;
metrics.vInjTailMean = mean(vData(vTime >= stopTime-tailDuration));
metrics.iATailMean = mean(iAData(iATime >= stopTime-tailDuration));
metrics.dutyTailMean = mean(dData(dTime >= stopTime-tailDuration));
metrics.dutyMin = min(dData);
metrics.dutyMax = max(dData);
metrics.vInjFinal = vData(end);
metrics.iAFinal = iAData(end);
metrics.vInjError = metrics.vInjTailMean-controller.vInjRef;
metrics.iAError = metrics.iATailMean-scenario.iLoad;
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
