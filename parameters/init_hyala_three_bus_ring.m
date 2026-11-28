%INIT_HYALA_THREE_BUS_RING Parameters and consistent initial conditions for v0.3.
%
% Step 1 and Step 2 of the AGENTS.md workflow for the three-bus ring:
%   1. confirm / record nominal values (all SI units, status noted per line);
%   2. reconcile the equilibrium equations and compute consistent initial
%      conditions and duty ratios for each of the three buses.
%
% This script runs the unchanged single-bus parameter file first, so P, x0,
% scenario and psimRef keep exactly their v0.2 meaning. It then adds the ring
% data in a new struct called ring and replaces only the solver choice.
%
% Governing equations: docs/modeling/PLANT_ODE_SPEC.md (each bus) and
% docs/modeling/THREE_BUS_RING_SPEC.md (ring network and design procedure).

thisDir = fileparts(mfilename('fullpath'));
run(fullfile(thisDir, 'init_hyala_averaged_plant.m'));

ring = struct();

% ---- Ring data. Values marked PROVISIONAL are working assumptions. -------
ring.N = 3;                          % buses (and ring lines)
ring.R_line = 0.01;                  % ohm per ring line. PROVISIONAL: Apoorv's 3-bus example value; the real tie is about 1-2 mOhm
% Load scenario. Chosen with the environment variable RING_SCENARIO so one built
% model runs every case without being rebuilt (the model only reads ring.* from
% this file). Variable unset = the example scenario, exactly as before.
%   Linux:    RING_SCENARIO=routing_55_17_26 matlab -batch "check_three_bus_ring_v0_3"
%   MATLAB:   setenv('RING_SCENARIO', 'routing_55_17_26')
scenarioName = getenv('RING_SCENARIO');
if isempty(scenarioName)
    scenarioName = 'example_10_50_90';
end
switch scenarioName
    case 'example_10_50_90'
        scenarioLoads = [10e3 50e3 90e3];   % W. PROVISIONAL: Apoorv's example (10, 50, 90 kW)
    case 'routing_55_17_26'
        scenarioLoads = [55e3 17e3 26e3];   % W. Unequal-load routing case at the repo operating point (about 40.4 A per bus)
    case 'routing_130_40_60'
        scenarioLoads = [130e3 40e3 60e3];  % W. Unequal-load routing case at a higher level
    otherwise
        error('Unknown RING_SCENARIO "%s". Use example_10_50_90, routing_55_17_26 or routing_130_40_60.', scenarioName);
end
ring.scenario = scenarioName;
ring.PLoad = scenarioLoads;          % W, nominal bus load power (PROVISIONAL, see scenario above)
ring.vInj_base = 7.209;              % V, mean injection level; PSIM reference value already used by v0.1/v0.2
ring.vB_ref = 48;                    % V, buck output reference (confirmed)
ring.VBus = P.VBus_nom*ones(1, 3);   % V, buck input voltage per bus (kept as the v0.2 constant disturbance)
ring.i48Load = zeros(1, 3);          % A, optional local 48 V load per bus. OFF by default; still an open decision
ring.loadLaw = 'constant_current';   % bus load law; see THREE_BUS_RING_SPEC.md (constant power is unstable open loop)
ring.stopTime = 0.75;                % s

% Nominal bus voltage and constant load current of each bus.
ring.Vnom = P.VSeriesBus + ring.vInj_base;          % V
ring.iBusLoad = ring.PLoad/ring.Vnom;                % A, constant-current law: I_k = P_k/Vnom

% ---- Step 2a: injection voltages that make every bus node deliver the same
% power S = V_i*iSrc_i (the working goal, NOT a confirmed control goal). -------
Lring = (1/ring.R_line)*[2 -1 -1; -1 2 -1; -1 -1 2];  % siemens, three-line ring Laplacian
dv = pinv(Lring)*((mean(ring.PLoad) - ring.PLoad(:))/ring.Vnom);
dv = dv - mean(dv);
xs = [dv; mean(ring.PLoad)];
for iteration = 1:50
    f = ringNodeResidual(xs, Lring, ring.Vnom, ring.iBusLoad);
    J = zeros(4, 4);
    for col = 1:4
        h = 1e-6*max(1, abs(xs(col)));
        xp = xs;
        xp(col) = xp(col) + h;
        J(:, col) = (ringNodeResidual(xp, Lring, ring.Vnom, ring.iBusLoad) - f)/h;
    end
    stepVector = J\(-f);
    xs = xs + stepVector;
    if max(abs(stepVector)) < 1e-13
        break;
    end
end
ring.dv = xs(1:3).';                           % V, offsets around the mean injection level
ring.nodePowerTarget = xs(4);                  % W, common node power
ring.vInj = ring.vInj_base + ring.dv;          % V, designed injection voltages

busVoltage = ring.Vnom + ring.dv(:);           % V, designed bus voltages
ring.vOut = busVoltage.';
ring.iLine = ([busVoltage(1) - busVoltage(2), ...
    busVoltage(2) - busVoltage(3), ...
    busVoltage(3) - busVoltage(1)])/ring.R_line;      % A, lines 1->2, 2->3, 3->1
ring.iSrc = [ring.iBusLoad(1) + ring.iLine(1) - ring.iLine(3), ...
    ring.iBusLoad(2) + ring.iLine(2) - ring.iLine(1), ...
    ring.iBusLoad(3) + ring.iLine(3) - ring.iLine(2)]; % A, current through each series injector

% ---- Step 2b: per-bus equilibrium of the five-state plant (PLANT_ODE_SPEC.md
% "Steady-state equations"). For each bus: iA0 = iSrc, vB0 = vB_ref and
%   RSAC*iA0*m0^2 - KS*vB0*m0 + (vInj0 + RA*iA0) = 0   (smaller root, |m0| < 1).
ring.m0 = zeros(1, 3);
ring.dB = zeros(1, 3);
ring.dA = zeros(1, 3);
x0b = repmat(struct('iB', 0, 'vB', 0, 'vDC', 0, 'iA', 0, 'vInj', 0), 1, 3);
for k = 1:3
    iA0 = ring.iSrc(k);
    qa = P.RSAC*iA0;
    qb = -P.KS*ring.vB_ref;
    qc = ring.vInj(k) + P.RA*iA0;
    m0 = (-qb - sqrt(qb^2 - 4*qa*qc))/(2*qa);
    assert(abs(m0) < 1, 'Bus %d: modulation factor %.6g is outside (-1, 1).', k, m0);
    vB0 = ring.vB_ref;
    iSACout0 = m0*iA0;
    vDC0 = P.KS*vB0 - P.RSAC*iSACout0;
    iB0 = P.KS*iSACout0 + ring.i48Load(k);
    ring.m0(k) = m0;
    ring.dB(k) = (P.RB*iB0 + vB0)/ring.VBus(k);
    ring.dA(k) = (m0 + 1)/2;
    x0b(k).iB = iB0;
    x0b(k).vB = vB0;
    x0b(k).vDC = vDC0;
    x0b(k).iA = iA0;
    x0b(k).vInj = ring.vInj(k);
end

% ---- Solver. The 10 mOhm ring lines create a very fast mode (about -3e6 1/s),
% so the non-stiff ode45 of v0.1/v0.2 needs about nine times more steps. The
% stiff solver ode15s is used for v0.3 only. Documented in THREE_BUS_RING_SPEC.md.
solver.name = 'ode15s';
solver.relTol = '1e-6';
solver.absTol = '1e-8';
solver.maxStep = '1e-4';              % s

clear thisDir Lring dv xs f J col h xp stepVector iteration busVoltage scenarioName scenarioLoads
clear iA0 qa qb qc m0 vB0 iSACout0 vDC0 iB0 k

function f = ringNodeResidual(x, Lring, V0, iLoad)
% Residual for equal node power. Unknowns: three injection offsets and the common
% node power S (W). The last equation fixes the common voltage level (mean offset 0).
V = V0 + x(1:3);
S = V.*(iLoad(:) + Lring*V);
f = [(S - x(4))/1e3; mean(x(1:3))];
end
