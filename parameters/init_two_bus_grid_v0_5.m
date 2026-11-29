%INIT_TWO_BUS_GRID_V0_5 Provisional parameters for the two-bus grid.
%
% This file loads the validated v0.4 converter parameters, then adds the
% two-source and finite-intertie network parameters. All new network values
% are provisional pending PSIM or hardware confirmation.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));

GRID = struct();
GRID.E1 = 800;                 % V, source 1 EMF (provisional)
GRID.E2 = 800;                 % V, source 2 EMF (provisional)
GRID.PSourceMax1 = 100e3;      % W, source 1 rating (user specified)
GRID.PSourceMax2 = 100e3;      % W, source 2 rating (user specified)
GRID.RS1 = 0.08;               % ohm, source 1 ESR (provisional)
GRID.RS2 = 0.08;               % ohm, source 2 ESR (provisional)
GRID.CB1 = 8e-3;               % F, source 1 bus capacitance (provisional)
GRID.CB2 = 8e-3;               % F, source 2 bus capacitance (provisional)
GRID.ISourceMax1 = 125;        % A, 100 kW / 800 V
GRID.ISourceMax2 = 125;        % A, 100 kW / 800 V
GRID.ISinkMax1 = 125;          % A, user specified bidirectional limit
GRID.ISinkMax2 = 125;          % A, user specified bidirectional limit
GRID.RT = 10e-3;               % ohm, user specified busbar resistance
GRID.LT = 1e-3;                % H, intertie inductance (provisional)
GRID.vBRef = BUCK_CTRL.vBRef;  % V, retained local buck reference
GRID.iLoad1 = 40.36;           % A, commanded local load 1
GRID.iLoad2 = 40.36;           % A, commanded local load 2
GRID.vInjRef12 = 0;            % V, balanced manual reference
GRID.vInjRef21 = 0;            % V, balanced manual reference
GRID.injMin = -5;              % V, supervisory command envelope
GRID.injMax = 5;               % V, supervisory command envelope
GRID.testInjection = 0.25;     % V, small signed reference used by checks
GRID.stopTime = 0.75;          % s, retained converter settling horizon

GRID.solver = solver;
GRID.solver.maxStep = 1e-5;

% Symmetric initial source-bus operating point. The network generator replaces
% these values with a consistent equilibrium when it builds the model.
GRID.x0 = struct('v1', GRID.E1, 'v2', GRID.E2, 'iT', 0);
