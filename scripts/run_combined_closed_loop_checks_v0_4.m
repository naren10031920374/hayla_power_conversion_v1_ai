function results = run_combined_closed_loop_checks_v0_4()
%RUN_COMBINED_CLOSED_LOOP_CHECKS_V0_4 Verify exact supplied controllers.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

modelName = 'hyala_averaged_plant_v0_4';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~isfile(modelFile)
    error('Model does not exist: %s', modelFile);
end

load_system(modelFile);
cleanup = onCleanup(@() closeIfLoaded(modelName));

nominalInitial = calculateTargetEquilibrium(P, scenario, AFB_CTRL, BUCK_CTRL);
nominalInput = Simulink.SimulationInput(modelName);
nominalInput = nominalInput.setModelParameter('StopTime', ...
    num2str(scenario.stopTime, 17));
nominalInput = applyInitialConditions(nominalInput, modelName, nominalInitial);
nominalOut = sim(nominalInput);
nominal = analyzeRun(nominalOut, AFB_CTRL, BUCK_CTRL, 0.02);

assert(nominal.dBMin >= BUCK_CTRL.dMin-1e-12);
assert(nominal.dBMax <= BUCK_CTRL.dMax+1e-12);
assert(nominal.dAMin >= AFB_CTRL.inner.Dmin-1e-12);
assert(nominal.dAMax <= AFB_CTRL.inner.Dmax+1e-12);
assert(abs(nominal.vBTailMean-BUCK_CTRL.vBRef) <= 1.0, ...
    'Nominal vB tail mean %.6g V does not track %.6g V.', ...
    nominal.vBTailMean, BUCK_CTRL.vBRef);
assert(abs(nominal.vInjTailMean-AFB_CTRL.vInjRef) <= 0.25, ...
    'Nominal vInj tail mean %.6g V does not track %.6g V.', ...
    nominal.vInjTailMean, AFB_CTRL.vInjRef);

zeroInput = Simulink.SimulationInput(modelName);
zeroInput = zeroInput.setModelParameter('StopTime', ...
    num2str(scenario.stopTime, 17));
zeroOut = sim(zeroInput);
zeroStartup = analyzeRun(zeroOut, AFB_CTRL, BUCK_CTRL, 0.02);
assert(zeroStartup.dBMin >= BUCK_CTRL.dMin-1e-12);
assert(zeroStartup.dBMax <= BUCK_CTRL.dMax+1e-12);
assert(zeroStartup.dAMin >= AFB_CTRL.inner.Dmin-1e-12);
assert(zeroStartup.dAMax <= AFB_CTRL.inner.Dmax+1e-12);

results = struct();
results.nominalInitial = nominalInitial;
results.nominal = nominal;
results.zeroStartup = zeroStartup;

resultsDir = fullfile(projectRoot, 'results');
if ~isfolder(resultsDir)
    mkdir(resultsDir);
end
save(fullfile(resultsDir, 'combined_closed_loop_v0_4.mat'), 'results');

fprintf('COMBINED_CLOSED_LOOP_CHECKS_OK\n');
fprintf('NOMINAL_vB_TAIL_MEAN_V=%.9g\n', nominal.vBTailMean);
fprintf('NOMINAL_vInj_TAIL_MEAN_V=%.9g\n', nominal.vInjTailMean);
fprintf('NOMINAL_dB_RANGE=[%.9g, %.9g]\n', nominal.dBMin, nominal.dBMax);
fprintf('NOMINAL_dA_RANGE=[%.9g, %.9g]\n', nominal.dAMin, nominal.dAMax);
fprintf('ZERO_FINAL_vB_V=%.9g\n', zeroStartup.vBFinal);
fprintf('ZERO_FINAL_vInj_V=%.9g\n', zeroStartup.vInjFinal);
fprintf('ZERO_dB_RANGE=[%.9g, %.9g]\n', ...
    zeroStartup.dBMin, zeroStartup.dBMax);
fprintf('ZERO_dA_RANGE=[%.9g, %.9g]\n', ...
    zeroStartup.dAMin, zeroStartup.dAMax);

clear cleanup;
closeIfLoaded(modelName);
end

function equilibrium = calculateTargetEquilibrium(P, scenario, afb, buck)
loadCurrent = scenario.iLoad;
target = @(m) m*(P.KS*buck.vBRef-P.RSAC*m*loadCurrent) ...
    - P.RA*loadCurrent-afb.vInjRef;
m0 = fzero(target, [0.01 0.9]);
iSACout0 = m0*loadCurrent;
equilibrium = struct();
equilibrium.iA = loadCurrent;
equilibrium.iB = P.KS*iSACout0;
equilibrium.vB = buck.vBRef;
equilibrium.vDC = P.KS*equilibrium.vB-P.RSAC*iSACout0;
equilibrium.vInj = afb.vInjRef;
equilibrium.m = m0;
equilibrium.dA = 0.5*(m0+1);
equilibrium.dB = (P.RB*equilibrium.iB+equilibrium.vB)/scenario.VBus;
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

function metrics = analyzeRun(simOut, afb, buck, tailDuration)
required = {'iB', 'vB', 'vDC', 'iA', 'vInj', 'dA', 'dB', ...
    'dBRaw', 'vBError', 'uBuckPI', 'piBuckIntegral', ...
    'iBuckCap', 'uBuckDamping'};
for k = 1:numel(required)
    element = simOut.logsout.getElement(required{k});
    assert(~isempty(element), 'Missing logged signal: %s', required{k});
    values = double(element.Values.Data(:));
    assert(all(isfinite(values)), ...
        'Signal %s contains NaN or Inf.', required{k});
end

vB = simOut.logsout.getElement('vB').Values;
vInj = simOut.logsout.getElement('vInj').Values;
dB = simOut.logsout.getElement('dB').Values;
dA = simOut.logsout.getElement('dA').Values;
stopTime = double(simOut.tout(end));

metrics = struct();
metrics.vBTailMean = tailMean(vB, stopTime, tailDuration);
metrics.vInjTailMean = tailMean(vInj, stopTime, tailDuration);
metrics.dBMin = min(double(dB.Data(:)));
metrics.dBMax = max(double(dB.Data(:)));
metrics.dAMin = min(double(dA.Data(:)));
metrics.dAMax = max(double(dA.Data(:)));
metrics.vBFinal = double(vB.Data(end));
metrics.vInjFinal = double(vInj.Data(end));
metrics.vBError = metrics.vBTailMean-buck.vBRef;
metrics.vInjError = metrics.vInjTailMean-afb.vInjRef;
end

function value = tailMean(signal, stopTime, duration)
time = double(signal.Time(:));
data = double(signal.Data(:));
value = mean(data(time >= stopTime-duration));
end

function closeIfLoaded(modelName)
if bdIsLoaded(modelName)
    close_system(modelName, 0);
end
end
