function result = run_three_bus_ring_checks_v0_6()
%RUN_THREE_BUS_RING_CHECKS_V0_6 Numerical and accounting checks, no UI setup.
root=fileparts(fileparts(mfilename('fullpath')));
run(fullfile(root,'parameters','init_three_bus_ring_v0_6.m'));
name='hyala_three_bus_ring_v0_6';
load_system(fullfile(root,'models',[name '.slx']));
set_param(name,'SimulationCommand','update');
integrators=find_system(name,'LookUnderMasks','all','BlockType','Integrator');
filters=find_system(name,'LookUnderMasks','all','BlockType','TransferFcn');
assert(numel(integrators)+numel(filters)==24,'Expected 24 continuous states.');
defaults=struct('loads',[RING.iLoad.A RING.iLoad.B RING.iLoad.C], ...
    'refs',[RING.vInjRef.AB RING.vInjRef.BC RING.vInjRef.CA]);
out=runCase(name,defaults,0.2);
tie=finals(out,{'iTie_AB','iTie_BC','iTie_AC'});
transfer=finals(out,{'pTieTransfer_AB','pTieTransfer_BC','pTieTransfer_AC'});
assert(all(isfinite([tie transfer])) && all(abs(tie)>0.1), ...
    'Default case must show finite, nonzero flow in every tie.');
assert(all(sign(tie)==sign(transfer)), ...
    'Signed tie transfer power differs from tie current sign.');
for k=1:3
    label=char('A'+k-1);
    s=values(out,['iSource_' label]);
    assert(max(s)<=125+1e-7 && min(s)>=-125-1e-7, ...
        'Source %s current limit violated.',label);
end
f=finals(out,{'iF_A','iF_B','iF_C'});
iLoad=defaults.loads;
expected=iLoad+[tie(1)+tie(3),-tie(1)+tie(2),-tie(2)-tie(3)];
assert(max(abs(f-expected))<1e-6,'Feeder KCL or tie polarity mismatch.');
energyResidual=checkEnergy(out,RING,P);
assert(energyResidual<0.01,'Combined energy residual exceeds 1 percent.');

balanced=struct('loads',[40.36 40.36 40.36],'refs',[0 0 0]);
base=runCase(name,balanced,0.2);
assert(max(abs(finals(base,{'iTie_AB','iTie_BC','iTie_AC'})))<0.1, ...
    'Symmetric command did not settle near zero tie flow.');
positive=balanced; positive.refs=[0.1 0 0];
negative=balanced; negative.refs=[-0.1 0 0];
plus=runCase(name,positive,0.2); minus=runCase(name,negative,0.2);
ip=finals(plus,{'iTie_AB','iTie_BC','iTie_AC'});
im=finals(minus,{'iTie_AB','iTie_BC','iTie_AC'});
assert(ip(1)*im(1)<0,'Reversing AB injection did not reverse AB tie flow.');

stress=struct('loads',[300 20 20],'refs',[0 0 0]);
stressed=runCase(name,stress,0.01);
for k=1:3
    label=char('A'+k-1);
    s=values(stressed,['iSource_' label]);
    assert(all(isfinite(s)) && max(s)<=125+1e-7 && ...
        min(s)>=-125-1e-7,'Source %s stress limit violated.',label);
end
result=struct('states',24,'defaultTieA',tie,'defaultTiePowerW',transfer, ...
    'defaultSourceUtil',finals(out,{'sourceUtil_A','sourceUtil_B','sourceUtil_C'}), ...
    'energyResidual',energyResidual,'balancedTieA', ...
    finals(base,{'iTie_AB','iTie_BC','iTie_AC'}), ...
    'reversedABTieA',[ip(1) im(1)]);
fprintf('THREE_BUS_RING_CHECKS_OK\n');
disp(result);
end

function out=runCase(name,scenario,stopTime)
in=Simulink.SimulationInput(name);
in=in.setModelParameter('StopTime',num2str(stopTime,17));
labels={'A','B','C'}; converters={'AB','BC','CA'};
for k=1:3
    in=in.setBlockParameter([name '/User Inputs/Bus ' labels{k} ...
        ' Load Current [A]'],'Value',num2str(scenario.loads(k),17));
    in=in.setBlockParameter([name '/User Inputs/Converter ' converters{k} ...
        ' Injection Ref [V]'],'Value',num2str(scenario.refs(k),17));
end
out=sim(in);
end

function v=values(out,name)
s=out.get(name);
v=double(s.signals.values(:));
end

function v=finals(out,names)
v=zeros(1,numel(names));
for k=1:numel(names), x=values(out,names{k}); v(k)=x(end); end
end

function normalized=checkEnergy(out,ring,p)
names={'vBus_A','vBus_B','vBus_C','iTie_AB','iTie_BC','iTie_AC'};
reference=out.get(names{1});
t=double(reference.time(:));
sample=@(name) interp1(double(out.get(name).time(:)), ...
    values(out,name),t,'linear','extrap');
stored=zeros(size(t));
source=zeros(size(t)); loadPower=zeros(size(t));
tieLoss=zeros(size(t)); converterLoss=zeros(size(t));
labels={'A','B','C'}; converters={'AB','BC','CA'}; ties={'AB','BC','AC'};
for k=1:3
    label=labels{k}; conv=converters{k}; edge=ties{k};
    busV=sample(['vBus_' label]);
    stored=stored+0.5*ring.bus.(label).C*busV.^2;
    current=sample(['iTie_' edge]);
    stored=stored+0.5*ring.tie.(edge).L*current.^2;
    tieLoss=tieLoss+ring.tie.(edge).R*current.^2;
    source=source+sample(['pSourceTerminal_' label]);
    loadPower=loadPower+sample(['pLoad_' label]);
    iB=sample(['iB_' conv]); vB=sample(['vB_' conv]);
    vDC=sample(['vDC_' conv]); iA=sample(['iA_' conv]);
    vInj=sample(['vInj_' conv]);
    stored=stored+0.5*p.LB*iB.^2+0.5*p.CB*vB.^2+ ...
        0.5*p.CDC*vDC.^2+0.5*p.LA*iA.^2+0.5*p.CInj*vInj.^2;
    iSAC=(p.KS*vB-vDC)/p.RSAC;
    converterLoss=converterLoss+p.RB*iB.^2+p.RSAC*iSAC.^2+p.RA*iA.^2;
end
integrated=trapz(t,source-loadPower-tieLoss-converterLoss);
delta=stored(end)-stored(1);
normalized=abs(integrated-delta)/max(1,trapz(t,abs(source)));
end
