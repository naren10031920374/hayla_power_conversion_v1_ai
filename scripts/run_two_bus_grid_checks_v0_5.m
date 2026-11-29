function results = run_two_bus_grid_checks_v0_5()
%RUN_TWO_BUS_GRID_CHECKS_V0_5 Run the v0.5 two-bus numerical scenarios.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_two_bus_grid_v0_5.m'));
modelName = 'hyala_two_bus_grid_v0_5';
modelFile = fullfile(projectRoot, 'models', [modelName '.slx']);
if ~bdIsLoaded(modelName)
    load_system(modelFile);
end
set_param(modelName, 'SimulationCommand', 'update');

nominal = runCase(modelName, GRID);
assert(all(isfinite([nominal.v1Final nominal.v2Final nominal.iTFinal])), ...
    'Nominal case produced non-finite results.');
assert(nominal.iS1Peak <= GRID.ISourceMax1+1e-8 && ...
    nominal.iS1Min >= -GRID.ISinkMax1-1e-8, 'Source 1 limit violated.');
assert(nominal.iS2Peak <= GRID.ISourceMax2+1e-8 && ...
    nominal.iS2Min >= -GRID.ISinkMax2-1e-8, 'Source 2 limit violated.');

positive = GRID;
positive.vInjRef12 = GRID.testInjection;
positive.vInjRef21 = -GRID.testInjection;
positiveCase = runCase(modelName, positive);

negative = GRID;
negative.vInjRef12 = -GRID.testInjection;
negative.vInjRef21 = GRID.testInjection;
negativeCase = runCase(modelName, negative);
assert(signWithTolerance(positiveCase.iTFinal) == ...
    -signWithTolerance(negativeCase.iTFinal), ...
    'Signed-injection tie-current direction did not reverse.');
assert(signWithTolerance(positiveCase.pTieTransferFinal) == ...
    -signWithTolerance(negativeCase.pTieTransferFinal), ...
    'Signed tie-transfer power did not reverse.');
assert(signWithTolerance(positiveCase.pTieTransferFinal) == ...
    signWithTolerance(positiveCase.iTFinal), ...
    'Tie-transfer power sign is inconsistent with tie current.');

imbalanced = GRID;
imbalanced.iLoad1 = GRID.iLoad1 + 10;
imbalanced.iLoad2 = GRID.iLoad2 - 10;
imbalancedCase = runCase(modelName, imbalanced);
assert(all(isfinite([imbalancedCase.v1Final imbalancedCase.v2Final])), ...
    'Load-imbalance case produced non-finite bus voltages.');

results = struct('nominal', nominal, 'positive', positiveCase, ...
    'negative', negativeCase, 'imbalanced', imbalancedCase);
fprintf('TWO_BUS_GRID_CHECKS_OK\n');
fprintf('NOMINAL_FINAL_iT_A=%.9g\n', nominal.iTFinal);
fprintf('SIGNED_iT_FINAL_A=[%.9g %.9g]\n', positiveCase.iTFinal, negativeCase.iTFinal);
fprintf('SIGNED_PTIE_FINAL_W=[%.9g %.9g]\n', ...
    positiveCase.pTieTransferFinal, negativeCase.pTieTransferFinal);
fprintf('IMBALANCED_FINAL_BUS_V=[%.9g %.9g]\n', ...
    imbalancedCase.v1Final, imbalancedCase.v2Final);
fprintf('IMBALANCED_SOURCE_LOADING_DIFF_PCT=%.9g\n', ...
    imbalancedCase.loadingDifferencePctFinal);
end

function metrics = runCase(modelName, grid)
simIn = Simulink.SimulationInput(modelName);
simIn = simIn.setVariable('GRID', grid);
inputRoot = [modelName '/User Inputs/'];
simIn = simIn.setBlockParameter( ...
    [inputRoot 'Bus 1 Load Current [A]'], 'Value', num2str(grid.iLoad1,17));
simIn = simIn.setBlockParameter( ...
    [inputRoot 'Bus 2 Load Current [A]'], 'Value', num2str(grid.iLoad2,17));
simIn = simIn.setBlockParameter( ...
    [inputRoot 'Converter 12 Injection Ref [V]'], ...
    'Value', num2str(grid.vInjRef12,17));
simIn = simIn.setBlockParameter( ...
    [inputRoot 'Converter 21 Injection Ref [V]'], ...
    'Value', num2str(grid.vInjRef21,17));
simOut = sim(simIn);
metrics = struct();
metrics.v1Final = finalValue(simOut.get('v1'));
metrics.v2Final = finalValue(simOut.get('v2'));
metrics.iTFinal = finalValue(simOut.get('iT'));
metrics.iS1Peak = maxValue(simOut.get('iS1'));
metrics.iS1Min = minValue(simOut.get('iS1'));
metrics.iS2Peak = maxValue(simOut.get('iS2'));
metrics.iS2Min = minValue(simOut.get('iS2'));
metrics.pTieTransferFinal = finalValue(simOut.get('pTieTransfer'));
metrics.loadingDifferencePctFinal = ...
    finalValue(simOut.get('loadingDifferencePct'));
end

function value = finalValue(s)
value = double(s.signals.values(end));
end

function value = maxValue(s)
value = max(double(s.signals.values));
end

function value = minValue(s)
value = min(double(s.signals.values));
end

function value = signWithTolerance(x)
if abs(x) < 1e-6
    value = 0;
else
    value = sign(x);
end
end
