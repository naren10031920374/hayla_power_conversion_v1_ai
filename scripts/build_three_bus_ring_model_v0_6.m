function modelFile = build_three_bus_ring_model_v0_6()
%BUILD_THREE_BUS_RING_MODEL_V0_6 Assemble three validated converter units.
root = fileparts(fileparts(mfilename('fullpath')));
run(fullfile(root,'parameters','init_three_bus_ring_v0_6.m'));
template = 'hyala_two_bus_grid_v0_5';
load_system(fullfile(root,'models',[template '.slx']));
name = 'hyala_three_bus_ring_v0_6';
modelFile = fullfile(root,'models',[name '.slx']);
if bdIsLoaded(name), close_system(name,0); end
new_system(name);
set_param(name,'Solver',RING.solver.name,'RelTol',RING.solver.relTol, ...
    'AbsTol',RING.solver.absTol,'MaxStep',num2str(RING.solver.maxStep), ...
    'StopTime','RING.stopTime','SignalLogging','on', ...
    'SignalLoggingName','logsout','SaveOutput','off', ...
    'InitFcn',sprintf('run(''%s'');',fullfile(root,'parameters','init_three_bus_ring_v0_6.m')), ...
    'PostLoadFcn',sprintf('run(''%s'');',fullfile(root,'parameters','init_three_bus_ring_v0_6.m')), ...
    'StopFcn',['if usejava(''desktop''), open_system(''' name '/Main Results''); end']);
input = [name '/User Inputs'];
system = [name '/Three-Bus Ring'];
results = [name '/Main Results'];
add_block('simulink/Ports & Subsystems/Subsystem',input,'Position',[40 150 260 440]);
addInputs(input,RING);
add_block('simulink/Ports & Subsystems/Subsystem',system,'Position',[410 110 780 490]);
addRing(system,template,RING);
add_block('simulink/Ports & Subsystems/Subsystem',results,'Position',[970 150 1260 440]);
addResults(results);
commands = {'iLoad_A','iLoad_B','iLoad_C','vInjRef_AB','vInjRef_BC','vInjRef_CA'};
for k=1:6, link(name,sprintf('User Inputs/%d',k),sprintf('Three-Bus Ring/%d',k),commands{k}); end
link(name,'Three-Bus Ring/1','Main Results/1','ringMeasurements');
note = Simulink.Annotation(name,['Edit six constants in User Inputs, then press Run.' newline ...
    'Main Results contains grouped scopes and full-interval logs.' newline ...
    'A->B, B->C, C->A are converter directions; ties AB, BC, AC use alphabetical positive flow.']);
note.Position=[30 520 970 590];
set_param(name,'SimulationCommand','update');
arrange(name,{[system '/Bus A Unit/Buck SAC AFB Converter'], ...
    [system '/Bus B Unit/Buck SAC AFB Converter'], ...
    [system '/Bus C Unit/Buck SAC AFB Converter'], ...
    [system '/Bus A Unit'],[system '/Bus B Unit'],[system '/Bus C Unit']});
set_param(name,'SimulationCommand','update');
save_system(name,modelFile);
close_system(name,0);
close_system(template,0);
fprintf('THREE_BUS_MODEL_GENERATED=%s\n',modelFile);
end

function addInputs(path,r)
Simulink.SubSystem.deleteContents(path);
labels={'A','B','C'}; converters={'AB','BC','CA'};
for k=1:6
    if k<=3
        label=labels{k}; signal=['iLoad_' label];
        title=['Bus ' label ' Load Current [A]']; value=r.iLoad.(label);
    else
        label=converters{k-3}; signal=['vInjRef_' label];
        title=['Converter ' label ' Injection Ref [V]']; value=r.vInjRef.(label);
    end
    y=60+(k-1)*80;
    add_block('simulink/Sources/Constant',[path '/' title], ...
        'Value',num2str(value,17),'Position',[40 y 240 y+35]);
    add_block('simulink/Ports & Subsystems/Out1',[path '/' signal], ...
        'Port',num2str(k),'Position',[360 y 390 y+25]);
    link(path,[title '/1'],[signal '/1'],signal);
end
end

function addRing(path,template,r)
Simulink.SubSystem.deleteContents(path);
names={'iLoad_A','iLoad_B','iLoad_C','vInjRef_AB','vInjRef_BC','vInjRef_CA'};
for k=1:6
    y=60+(k-1)*70;
    add_block('simulink/Ports & Subsystems/In1',[path '/' names{k}], ...
        'Port',num2str(k),'Position',[30 y 60 y+20]);
end
labels={'A','B','C'}; converters={'AB','BC','CA'};
for k=1:3
    unit=['Bus ' labels{k} ' Unit'];
    add_block([template '/Two-Bus Electrical System/Bus 1 Unit'], ...
        [path '/' unit],'Position',[230 60+(k-1)*290 580 280+(k-1)*290]);
    customizeUnit([path '/' unit],labels{k},converters{k},k,r);
end
network=[path '/Post-Injection Ring'];
add_block('simulink/Ports & Subsystems/Subsystem',network, ...
    'Position',[760 240 1060 650]);
addNetwork(network,r);
measure=[path '/Measurements'];
add_block('simulink/Ports & Subsystems/Subsystem',measure, ...
    'Position',[1210 260 1490 650]);
addMeasurements(measure);
for k=1:3
    unit=['Bus ' labels{k} ' Unit'];
    link(path,[unit '/1'],sprintf('Post-Injection Ring/%d',k+3),['unitData_' labels{k}]);
    link(path,[unit '/1'],sprintf('Measurements/%d',k+1),['unitData_' labels{k}]);
    link(path,sprintf('iLoad_%s/1',labels{k}),sprintf('Post-Injection Ring/%d',k), ...
        ['iLoad_' labels{k}]);
    link(path,sprintf('vInjRef_%s/1',converters{k}),[unit '/1'], ...
        ['vInjRef_' converters{k}]);
end
destinations={'Bus A Unit/2','Bus B Unit/2','Bus C Unit/2','Measurements/1'};
fanout(path,'Post-Injection Ring/1',destinations,'networkData');
add_block('simulink/Ports & Subsystems/Out1',[path '/ringMeasurements'], ...
    'Port','1','Position',[1650 430 1680 450]);
link(path,'Measurements/1','ringMeasurements/1','ringMeasurements');
end

function customizeUnit(path,label,converter,index,r)
selector=[path '/Feeder Current Selection'];
% Replace the old two-feeder interface with the three named ring feeders.
ports=get_param(selector,'PortHandles');
for h=ports.Outport(:)'
    line=get_param(h,'Line');
    if line~=-1, delete_line(line); end
end
set_param(selector,'OutputSignals','iF_A,iF_B,iF_C');
destination=mod(index,3)+1;
link(path,sprintf('Feeder Current Selection/%d',index),'Source Dynamics/2',['iF_' label]);
link(path,sprintf('Feeder Current Selection/%d',destination), ...
    'Buck SAC AFB Converter/3',['iF_' char('A'+destination-1)]);
set_param([path '/Source Dynamics/Bus Voltage'], ...
    'InitialCondition',sprintf('RING.x0.vBus.%s',label));
state=r.x0.converter.(converter);
plant=[path '/Buck SAC AFB Converter/Averaged Plant'];
for field={'iB','vB','vDC','iA','vInj'}
    key=field{1};
    candidates=find_system(plant,'LookUnderMasks','all', ...
        'BlockType','Integrator','Name',['int_' key]);
    assert(numel(candidates)==1,'Missing converter %s state %s.',converter,key);
    set_param(candidates{1},'InitialCondition', ...
        sprintf('RING.x0.converter.%s.%s',converter,key));
end
set_param([path '/Source Dynamics/1 over Rs'],'Gain', ...
    sprintf('1/RING.bus.%s.RS',label));
set_param([path '/Source Dynamics/1 over C'],'Gain', ...
    sprintf('1/RING.bus.%s.C',label));
set_param([path '/Source Dynamics/Current Limit'], ...
    'UpperLimit',sprintf('RING.bus.%s.ISourceMax',label), ...
    'LowerLimit',sprintf('-RING.bus.%s.ISinkMax',label));
set_param([path '/800 V Source EMF'],'Value',sprintf('RING.bus.%s.E',label));
set_param([path '/48 V Buck Reference'],'Value','RING.vBRef');
set_param([path '/Feeder Current Selection'],'Position',[140 80 220 240]);
end

function addNetwork(path,r)
Simulink.SubSystem.deleteContents(path);
labels={'A','B','C'}; ties={'AB','BC','AC'};
for k=1:3
    addPort(path,['iLoad_' labels{k}],k,40,40+k*80);
    addPort(path,['unitData_' labels{k}],k+3,40,380+k*80);
    add_block('simulink/Signal Routing/Bus Selector',[path '/Select ' labels{k}], ...
        'OutputSignals','vBus,vInj','Position',[180 370+k*90 250 430+k*90]);
    link(path,sprintf('unitData_%s/1',labels{k}), ...
        ['Select ' labels{k} '/1'],['unitData_' labels{k}]);
    add_block('simulink/Math Operations/Sum',[path '/Post Voltage ' labels{k}], ...
        'Inputs','++','Position',[440 80+k*140 480 120+k*140]);
    link(path,['Select ' labels{k} '/1'],['Post Voltage ' labels{k} '/1'],['vBus_' labels{k}]);
end
% Injection at A comes from converter CA, at B from AB, at C from BC.
link(path,'Select C/2','Post Voltage A/2','vInj_CA');
link(path,'Select A/2','Post Voltage B/2','vInj_AB');
link(path,'Select B/2','Post Voltage C/2','vInj_BC');
for k=1:3
    edge=ties{k};
    block=['Tie ' edge];
    add_block('simulink/Ports & Subsystems/Subsystem',[path '/' block], ...
        'Position',[680 120+k*160 930 240+k*160]);
    addTie([path '/' block],edge);
    link(path,['Post Voltage ' edge(1) '/1'],[block '/1'],['VT_' edge(1)]);
    link(path,['Post Voltage ' edge(2) '/1'],[block '/2'],['VT_' edge(2)]);
end
for k=1:3
    label=labels{k};
    block=['Feeder ' label];
    add_block('simulink/Math Operations/Sum',[path '/' block], ...
        'Inputs',feederSigns(label),'Position',[1050 80+k*130 1090 130+k*130]);
    link(path,['iLoad_' label '/1'],[block '/1'],['iLoad_' label]);
end
link(path,'Tie AB/1','Feeder A/2','iTie_AB');
link(path,'Tie AC/1','Feeder A/3','iTie_AC');
link(path,'Tie AB/1','Feeder B/2','iTie_AB');
link(path,'Tie BC/1','Feeder B/3','iTie_BC');
link(path,'Tie BC/1','Feeder C/2','iTie_BC');
link(path,'Tie AC/1','Feeder C/3','iTie_AC');
names={'iF_A','iF_B','iF_C','VT_A','VT_B','VT_C', ...
    'iTie_AB','iTie_BC','iTie_AC','iLoad_A','iLoad_B','iLoad_C'};
sources={'Feeder A/1','Feeder B/1','Feeder C/1', ...
    'Post Voltage A/1','Post Voltage B/1','Post Voltage C/1', ...
    'Tie AB/1','Tie BC/1','Tie AC/1', ...
    'iLoad_A/1','iLoad_B/1','iLoad_C/1'};
add_block('simulink/Signal Routing/Bus Creator',[path '/Network Measurements'], ...
    'Inputs','12','Position',[1260 140 1300 800]);
for k=1:12, link(path,sources{k},sprintf('Network Measurements/%d',k),names{k}); end
add_block('simulink/Ports & Subsystems/Out1',[path '/networkData'], ...
    'Port','1','Position',[1430 420 1460 440]);
link(path,'Network Measurements/1','networkData/1','networkData');
end

function signs=feederSigns(label)
switch label
    case 'A', signs='+++';
    case 'B', signs='+-+';
    otherwise, signs='+--';
end
end

function addTie(path,edge)
Simulink.SubSystem.deleteContents(path);
addPort(path,['VT_' edge(1)],1,40,80);
addPort(path,['VT_' edge(2)],2,40,180);
add_block('simulink/Math Operations/Sum',[path '/KVL'], ...
    'Inputs','+--','Position',[230 90 270 210]);
add_block('simulink/Math Operations/Gain',[path '/R times i'], ...
    'Gain',['RING.tie.' edge '.R'],'Position',[300 280 380 320]);
add_block('simulink/Math Operations/Gain',[path '/1 over L'], ...
    'Gain',['1/RING.tie.' edge '.L'],'Position',[410 120 480 180]);
add_block('simulink/Continuous/Integrator',[path '/Tie Current'], ...
    'InitialCondition',['RING.x0.iTie.' edge], ...
    'Position',[570 120 620 180]);
add_block('simulink/Ports & Subsystems/Out1',[path '/iTie_' edge], ...
    'Port','1','Position',[750 140 780 160]);
link(path,['VT_' edge(1) '/1'],'KVL/1',['VT_' edge(1)]);
link(path,['VT_' edge(2) '/1'],'KVL/2',['VT_' edge(2)]);
link(path,'Tie Current/1','R times i/1',['iTie_' edge]);
link(path,'R times i/1','KVL/3',['vR_' edge]);
link(path,'KVL/1','1 over L/1',['vL_' edge]);
link(path,'1 over L/1','Tie Current/1',['diTie_' edge]);
link(path,'Tie Current/1',['iTie_' edge '/1'],['iTie_' edge]);
end

function addMeasurements(path)
Simulink.SubSystem.deleteContents(path);
for k=1:4
    if k==1, label='networkData'; else, label=['unitData_' char('A'+k-2)]; end
    addPort(path,label,k,40,70+k*110);
end
labels={'A','B','C'};
converters={'CA','AB','BC'};
for k=1:3
    label=labels{k};
    add_block('simulink/Signal Routing/Bus Selector',[path '/Select Unit ' label], ...
        'OutputSignals','vBus,iSource,vInj,iConv,iB,vB,vDC,iA,dB', ...
        'Position',[190 150+k*200 270 280+k*200]);
    link(path,['unitData_' label '/1'],['Select Unit ' label '/1'],['unitData_' label]);
end
net={'VT_A','VT_B','VT_C','iTie_AB','iTie_BC','iTie_AC', ...
    'iLoad_A','iLoad_B','iLoad_C','iF_A','iF_B','iF_C'};
add_block('simulink/Signal Routing/Bus Selector',[path '/Select Network'], ...
    'OutputSignals',strjoin(net,','),'Position',[190 60 270 270]);
link(path,'networkData/1','Select Network/1','networkData');
metricNames={}; metricSources={};
outgoing={'AB','BC','CA'};
for k=1:3
    L=labels{k};
    metricNames=[metricNames,{['vBus_' L],['VT_' L],['iSource_' L], ...
        ['iLoad_' L],['iF_' L],['vInj_' converters{k}], ...
        ['iConv_' outgoing{k}],['iB_' outgoing{k}], ...
        ['vB_' outgoing{k}],['vDC_' outgoing{k}],['iA_' outgoing{k}]}]; %#ok<AGROW>
    metricSources=[metricSources,{sprintf('Select Unit %s/1',L), ...
        sprintf('Select Network/%d',k),sprintf('Select Unit %s/2',L), ...
        sprintf('Select Network/%d',k+6),sprintf('Select Network/%d',k+9), ...
        sprintf('Select Unit %s/3',L),sprintf('Select Unit %s/4',L), ...
        sprintf('Select Unit %s/5',L),sprintf('Select Unit %s/6',L), ...
        sprintf('Select Unit %s/7',L),sprintf('Select Unit %s/8',L)}]; %#ok<AGROW>
end
for k=1:3
    ties={'AB','BC','AC'};
    metricNames{end+1}=['iTie_' ties{k}]; %#ok<AGROW>
    metricSources{end+1}=sprintf('Select Network/%d',k+3); %#ok<AGROW>
end
add_block('simulink/Signal Routing/Bus Creator',[path '/Ring Measurements'], ...
    'Inputs',num2str(numel(metricNames)),'Position',[710 100 750 850]);
for k=1:numel(metricNames)
    rename=['Rename ' metricNames{k}];
    add_block('simulink/Signal Attributes/Signal Conversion', ...
        [path '/' rename],'Position',[500 40+k*35 550 60+k*35]);
    link(path,metricSources{k},[rename '/1'],metricNames{k});
    link(path,[rename '/1'],sprintf('Ring Measurements/%d',k),metricNames{k});
end
add_block('simulink/Ports & Subsystems/Out1',[path '/ringMeasurements'], ...
    'Port','1','Position',[900 430 930 450]);
link(path,'Ring Measurements/1','ringMeasurements/1','ringMeasurements');
end

function addResults(path)
Simulink.SubSystem.deleteContents(path);
addPort(path,'ringMeasurements',1,40,250);
groups={'Bus Voltages','Tie Currents','Source Loading', ...
    'Power Results','Advanced Diagnostics'};
for g=1:numel(groups)
    block=[path '/' groups{g}];
    add_block('simulink/Ports & Subsystems/Subsystem',block, ...
        'Position',[300 60+150*(g-1) 550 170+150*(g-1)]);
    if g==4
        addPowerResults(block);
    elseif g==5
        addResultGroup(block,7);
    else
        addResultGroup(block,g);
    end
end
destinations=cellfun(@(s)[s '/1'],groups,'UniformOutput',false);
fanout(path,'ringMeasurements/1',destinations,'ringMeasurements');
end

function addPowerResults(path)
Simulink.SubSystem.deleteContents(path);
addPort(path,'ringMeasurements',1,40,160);
groups={'Tie Transfer Power','Source Power','Load Power'};
for k=1:3
    block=[path '/' groups{k}];
    add_block('simulink/Ports & Subsystems/Subsystem',block, ...
        'Position',[290 80+170*(k-1) 540 190+170*(k-1)]);
    addResultGroup(block,k+3);
end
destinations=cellfun(@(s)[s '/1'],groups,'UniformOutput',false);
fanout(path,'ringMeasurements/1',destinations,'powerMeasurements');
end

function fanout(path,source,destinations,name)
% Keep one direct structural connection, with a single local route for the
% remaining geographically separated consumers.
tag=[name '_local'];
add_block('simulink/Signal Routing/Goto',[path '/Route ' name], ...
    'GotoTag',tag,'TagVisibility','local', ...
    'Position',[230 40 310 60]);
link(path,source,destinations{1},name);
link(path,source,['Route ' name '/1'],name);
for k=2:numel(destinations)
    from=sprintf('Receive %s %d',name,k);
    add_block('simulink/Signal Routing/From',[path '/' from], ...
        'GotoTag',tag,'Position',[80 70+80*k 170 90+80*k]);
    link(path,[from '/1'],destinations{k},name);
end
end

function addResultGroup(path,kind)
Simulink.SubSystem.deleteContents(path);
addPort(path,'ringMeasurements',1,40,160);
switch kind
    case 1
        names={'vBus_A','vBus_B','vBus_C','VT_A','VT_B','VT_C'};
    case 2
        names={'iTie_AB','iTie_BC','iTie_AC'};
    case 3
        names={'iSource_A','iSource_B','iSource_C'};
    case 4
        names={'VT_A','VT_B','VT_C','iTie_AB','iTie_BC','iTie_AC'};
    case 5
        names={'vBus_A','vBus_B','vBus_C','iSource_A','iSource_B','iSource_C'};
    case 6
        names={'VT_A','VT_B','VT_C','iLoad_A','iLoad_B','iLoad_C'};
    otherwise
        names={'iF_A','iF_B','iF_C','iConv_AB','iConv_BC','iConv_CA', ...
            'vInj_AB','vInj_BC','vInj_CA', ...
            'iB_AB','iB_BC','iB_CA','vB_AB','vB_BC','vB_CA', ...
            'vDC_AB','vDC_BC','vDC_CA','iA_AB','iA_BC','iA_CA'};
end
add_block('simulink/Signal Routing/Bus Selector',[path '/Select Signals'], ...
    'OutputSignals',strjoin(names,','),'Position',[200 60 280 60+60*numel(names)]);
link(path,'ringMeasurements/1','Select Signals/1','ringMeasurements');
if kind==4
    % Signed midpoint tie transfer, calculated independently for each edge.
    pairs=[1 2 4;2 3 5;1 3 6]; labels={'AB','BC','AC'};
    for k=1:3
        block=['Tie Power ' labels{k}];
        add_block('simulink/Math Operations/Sum',[path '/Mean ' labels{k}], ...
            'Inputs','++','Position',[400 90+k*110 440 130+k*110]);
        add_block('simulink/Math Operations/Gain',[path '/Half ' labels{k}], ...
            'Gain','0.5','Position',[510 90+k*110 560 130+k*110]);
        add_block('simulink/Math Operations/Product',[path '/' block], ...
            'Position',[630 90+k*110 680 130+k*110]);
        link(path,sprintf('Select Signals/%d',pairs(k,1)),['Mean ' labels{k} '/1'],['VT_' labels{k}(1)]);
        link(path,sprintf('Select Signals/%d',pairs(k,2)),['Mean ' labels{k} '/2'],['VT_' labels{k}(2)]);
        link(path,['Mean ' labels{k} '/1'],['Half ' labels{k} '/1'],['vMean_' labels{k}]);
        link(path,['Half ' labels{k} '/1'],[block '/1'],['vMean_' labels{k}]);
        link(path,sprintf('Select Signals/%d',pairs(k,3)),[block '/2'],['iTie_' labels{k}]);
        square=['Tie Current Squared ' labels{k}];
        loss=['pTieLoss_' labels{k}];
        add_block('simulink/Math Operations/Math Function',[path '/' square], ...
            'Operator','square','Position',[520 480+k*80 570 520+k*80]);
        add_block('simulink/Math Operations/Gain',[path '/' loss], ...
            'Gain',['RING.tie.' labels{k} '.R'], ...
            'Position',[650 480+k*80 700 520+k*80]);
        link(path,sprintf('Select Signals/%d',pairs(k,3)),[square '/1'],['iTie_' labels{k}]);
        link(path,[square '/1'],[loss '/1'],['iTieSquared_' labels{k}]);
        addLog(path,[loss '/1'],loss,k+3);
    end
    names={'pTieTransfer_AB','pTieTransfer_BC','pTieTransfer_AC'};
    sources={'Tie Power AB/1','Tie Power BC/1','Tie Power AC/1'};
elseif kind==3
    for k=1:3
        label=char('A'+k-1);
        add_block('simulink/Math Operations/Gain',[path '/Source Util ' label], ...
            'Gain',['RING.bus.' label '.E/RING.bus.' label '.Pmax'], ...
            'Position',[400 80+k*90 460 120+k*90]);
        link(path,sprintf('Select Signals/%d',k),['Source Util ' label '/1'],['iSource_' label]);
        addLog(path,sprintf('Select Signals/%d',k),['iSource_' label],k);
    end
    names={'sourceUtil_A','sourceUtil_B','sourceUtil_C'};
    sources={'Source Util A/1','Source Util B/1','Source Util C/1'};
elseif kind==5 || kind==6
    original=names;
    sources=cell(1,3);
    for k=1:3
        label=char('A'+k-1);
        if kind==5
            outName=['pSourceTerminal_' label];
        else
            outName=['pLoad_' label];
        end
        add_block('simulink/Math Operations/Product',[path '/' outName], ...
            'Position',[450 80+k*110 500 120+k*110]);
        link(path,sprintf('Select Signals/%d',k),[outName '/1'],original{k});
        link(path,sprintf('Select Signals/%d',k+3),[outName '/2'],original{k+3});
        if kind==5
            gain=['pSourceInternal_' label];
            add_block('simulink/Math Operations/Gain',[path '/' gain], ...
                'Gain',['RING.bus.' label '.E'], ...
                'Position',[580 80+k*110 630 120+k*110]);
            link(path,sprintf('Select Signals/%d',k+3),[gain '/1'],original{k+3});
            addLog(path,[outName '/1'],outName,k);
            names{k}=gain;
            sources{k}=[gain '/1'];
        else
            names{k}=outName;
            sources{k}=[outName '/1'];
        end
    end
    names=names(1:3); sources=sources(1:3);
elseif kind==7
    for k=1:numel(names)
        addLog(path,sprintf('Select Signals/%d',k),names{k},k);
    end
    return
else
    sources=arrayfun(@(k)sprintf('Select Signals/%d',k),1:numel(names), ...
        'UniformOutput',false);
end
add_block('simulink/Signal Routing/Mux',[path '/Plot Signals'], ...
    'Inputs',num2str(numel(names)),'Position',[850 100 880 100+60*numel(names)]);
add_block('simulink/Sinks/Scope',[path '/View'], ...
    'Position',[1020 190 1080 250]);
for k=1:numel(names)
    link(path,sources{k},sprintf('Plot Signals/%d',k),names{k});
    add_block('simulink/Sinks/To Workspace',[path '/log_' names{k}], ...
        'VariableName',names{k},'SaveFormat','Structure With Time', ...
        'Position',[1120 60+70*k 1240 95+70*k]);
    link(path,sources{k},['log_' names{k} '/1'],names{k});
end
link(path,'Plot Signals/1','View/1','plotSignals');
end

function addLog(path,source,name,index)
add_block('simulink/Sinks/To Workspace',[path '/log_' name], ...
    'VariableName',name,'SaveFormat','Structure With Time', ...
    'Position',[1300 40+50*index 1420 70+50*index]);
link(path,source,['log_' name '/1'],name);
end

function addPort(path,name,number,x,y)
add_block('simulink/Ports & Subsystems/In1',[path '/' name], ...
    'Port',num2str(number),'Position',[x y x+30 y+20]);
end

function link(path,source,destination,name)
a=port(path,source,true); b=port(path,destination,false);
add_line(path,a,b,'autorouting','on');
try
    set_param(get_param(a,'Line'),'Name',name);
catch
    % Bus Selector outputs inherit their named element labels.
end
end

function h=port(path,designator,out)
tokens=regexp(designator,'^(.*)/(\d+)$','tokens','once');
assert(~isempty(tokens),'Invalid port designator: %s',designator);
p=get_param([path '/' tokens{1}],'PortHandles');
if out, h=p.Outport(str2double(tokens{2}));
else, h=p.Inport(str2double(tokens{2})); end
end

function arrange(name,excluded)
systems=[{name};find_system(name,'BlockType','SubSystem')];
skip=false(size(systems));
for k=1:numel(excluded)
    skip=skip|strcmp(systems,excluded{k})|startsWith(systems,[excluded{k} '/']);
end
systems=systems(~skip);
depth=cellfun(@(s)numel(strfind(s,'/')),systems);
[~,order]=sort(depth,'descend');
for k=order(:)', Simulink.BlockDiagram.arrangeSystem(systems{k}); end
end
