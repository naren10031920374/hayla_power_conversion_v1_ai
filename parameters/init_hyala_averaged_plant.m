%INIT_HYALA_AVERAGED_PLANT Parameters for the nonlinear five-state plant.
%
% All physical values use SI units. Values marked provisional below must be
% replaced after the retained PSIM circuit/component list is confirmed.

P = struct();

% Confirmed and derived buck parameters.
P.VBus_nom = 800;             % V
P.VSeriesBus = 800;           % V
P.Nphase = 3;                 % -
P.Lphase = 200e-6;            % H per phase
P.LB = P.Lphase/P.Nphase;     % H, common-mode equivalent
P.CB = 3000e-6;               % F

% Provisional loss and downstream-stage parameters.
P.RB = 9.4e-3;                % ohm, inferred common-mode resistance
P.KS = 0.25;                  % -
P.RSAC = 1.16e-3;             % ohm, output-side equivalent
P.CDC = 10e-3;                % F
P.LA = 400e-6;                % H
P.RA = 12.5e-3;               % ohm
P.CInj = 100e-6;              % F

% Latest retained PSIM operating-case stimuli. These are applied as
% constant inputs; they are not calculated from a linearized model.
scenario = struct();
scenario.VBus = 800;          % V
scenario.dB = 0.060006;       % -
scenario.dA = 0.82207;        % -
scenario.iLoad = 40.36;       % A, prescribed downstream current
scenario.stopTime = 0.75;     % s, permits the lightly damped AFB LC mode to settle

% Configurable nonlinear plant initial conditions. Version 0.1 intentionally
% starts from zero stored energy and observes the resulting startup transient.
x0 = struct();
x0.iB = 0;                    % A
x0.vB = 0;                    % V
x0.vDC = 0;                   % V
x0.iA = 0;                    % A
x0.vInj = 0;                  % V

% Solver configuration for the first continuous-time averaged-model run.
solver = struct();
solver.name = 'ode45';
solver.relTol = '1e-6';
solver.absTol = '1e-8';
solver.maxStep = '1e-5';      % s

% AFB controller translated from Buck_AFB_SAC_v4_0_1.psimsch.
% These values reproduce the retained PSIM control implementation and are
% intentionally separate from the provisional physical-plant parameters.
AFB_CTRL = struct();
AFB_CTRL.Ts = 50e-6;          % s, 20 kHz controller update
AFB_CTRL.vInjRef = 5;         % V, retained PSIM reference
AFB_CTRL.L = 400e-6;          % H, controller model value
AFB_CTRL.VdcNom = 12;         % V, fixed duty-normalization voltage
AFB_CTRL.initialIRef = 40;     % A
AFB_CTRL.initialDuty = 0.5;    % -

AFB_CTRL.outer = struct();
AFB_CTRL.outer.Kp = 0.653;     % A/V
AFB_CTRL.outer.Ki = 6.3165;    % A/(V*s)
AFB_CTRL.outer.ItrimMin = -10; % A
AFB_CTRL.outer.ItrimMax = 10;  % A

AFB_CTRL.inner = struct();
AFB_CTRL.inner.Kr = 1.44;      % controller coefficient
AFB_CTRL.inner.Ksm = 2.5;      % V, switching-control magnitude
AFB_CTRL.inner.phi = 1;        % A, sliding boundary layer
AFB_CTRL.inner.lambda = 100;   % 1/s
AFB_CTRL.inner.Dmin = 0.05;    % -
AFB_CTRL.inner.Dmax = 0.95;    % -
AFB_CTRL.inner.Zmax = 0.002;   % A*s

scenario.vInjRef = AFB_CTRL.vInjRef; % V

% Interleaved-buck controller translated from the retained PSIM schematic.
% The Digital PI dialog defines proportional gain K and integral time Ti;
% therefore Ki = K/Ti for the parallel PI realization used in Simulink.
BUCK_CTRL = struct();
BUCK_CTRL.Ts = 100e-6;             % s, 10 kHz digital PI update
BUCK_CTRL.vBRef = 48;              % V
BUCK_CTRL.dFeedforward = 0.064;     % -
BUCK_CTRL.dMin = 0;                % -
BUCK_CTRL.dMax = 0.12;             % -

BUCK_CTRL.pi = struct();
BUCK_CTRL.pi.gain = 1e-4;          % 1/V, PSIM Digital PI Gain
BUCK_CTRL.pi.timeConstant = 0.025; % s, PSIM Digital PI Time Constant
BUCK_CTRL.pi.Kp = BUCK_CTRL.pi.gain;
BUCK_CTRL.pi.Ki = BUCK_CTRL.pi.gain/BUCK_CTRL.pi.timeConstant;
BUCK_CTRL.pi.outputMin = -0.05;    % -
BUCK_CTRL.pi.outputMax = 0.05;     % -

BUCK_CTRL.damping = struct();
BUCK_CTRL.damping.factor = 2.5e-4; % duty/A, supplied damping factor
BUCK_CTRL.damping.filterGain = 1;  % -
BUCK_CTRL.damping.cutoffHz = 1000; % Hz
BUCK_CTRL.damping.omegaC = 2*pi*BUCK_CTRL.damping.cutoffHz; % rad/s

scenario.vBRef = BUCK_CTRL.vBRef; % V
