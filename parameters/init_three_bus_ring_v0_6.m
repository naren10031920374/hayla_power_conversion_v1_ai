%INIT_THREE_BUS_RING_V0_6 Three-bus ring parameters and initial operating point.
projectRoot = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(projectRoot, 'parameters', 'init_hyala_averaged_plant.m'));
RING = struct();
RING.labels = {'A','B','C'};
RING.converters = {'AB','BC','CA'};
RING.ties = {'AB','BC','AC'};
for busLabel = RING.labels
    k = busLabel{1};
    RING.bus.(k) = struct('E',800,'Pmax',100e3,'RS',0.08, ...
        'C',8e-3,'ISourceMax',125,'ISinkMax',125);
end
for tieLabel = RING.ties
    k = tieLabel{1};
    RING.tie.(k) = struct('R',10e-3,'L',1e-3);
end
RING.vBRef = BUCK_CTRL.vBRef;
RING.injMin = -5;
RING.injMax = 5;
RING.iLoad = struct('A',40.36,'B',20.18,'C',30.27);
RING.vInjRef = struct('AB',0.10,'BC',0,'CA',-0.05);
RING.stopTime = 0.75;
RING.solver = solver;
RING.solver.maxStep = 1e-5;
RING.x0 = solve_three_bus_ring_equilibrium(RING,P,BUCK_CTRL,AFB_CTRL);
