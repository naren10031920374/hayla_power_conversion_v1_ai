function x0 = solve_three_bus_ring_equilibrium(ring,p,buck,afb)
%SOLVE_THREE_BUS_RING_EQUILIBRIUM Solve coupled source, tie and plant DC balance.
% Uses base MATLAB only: a damped finite-difference Newton solve in three
% pre-injection bus voltages. It does not change plant or controller gains.
v = [800;800;800];
for iteration = 1:40
    [f, state] = residual(v,ring,p);
    if norm(f,inf) < 1e-9
        break
    end
    J = zeros(3);
    for col = 1:3
        vv = v;
        vv(col) = vv(col)+1e-4;
        J(:,col) = (residual(vv,ring,p)-f)/1e-4;
    end
    delta = -J\f;
    step = 1;
    while step > 1/1024
        candidate = v+step*delta;
        if norm(residual(candidate,ring,p),inf) < norm(f,inf)
            break
        end
        step = step/2;
    end
    v = candidate;
end
[f,state] = residual(v,ring,p);
assert(norm(f,inf) < 1e-7,'Ring equilibrium did not converge.');
x0 = struct();
for idx = 1:3
    label = ring.labels{idx};
    x0.vBus.(label) = v(idx);
    current = state.iSource(idx);
    assert(current <= ring.bus.(label).ISourceMax && ...
        current >= -ring.bus.(label).ISinkMax, ...
        'Source %s exceeds its +/-125 A rating at equilibrium.',label);
    converter = ring.converters{idx};
    z = state.converter(idx);
    assert(z.dB >= buck.dMin && z.dB <= buck.dMax, ...
        'Converter %s buck duty is outside limits.',converter);
    assert(z.dA >= afb.inner.Dmin && z.dA <= afb.inner.Dmax, ...
        'Converter %s AFB duty is outside limits.',converter);
    x0.converter.(converter) = z;
end
for idx = 1:3
    x0.iTie.(ring.ties{idx}) = state.iTie(idx);
end
x0.feeder = struct('A',state.iF(1),'B',state.iF(2),'C',state.iF(3));
x0.residualV = norm(f,inf);
end

function [f,s] = residual(v,ring,p)
q = [ring.vInjRef.CA;ring.vInjRef.AB;ring.vInjRef.BC];
vt = v+q;
r = [ring.tie.AB.R;ring.tie.BC.R;ring.tie.AC.R];
iTie = [(vt(1)-vt(2))/r(1); (vt(2)-vt(3))/r(2); ...
    (vt(1)-vt(3))/r(3)];
iLoad = [ring.iLoad.A;ring.iLoad.B;ring.iLoad.C];
iF = iLoad+[iTie(1)+iTie(3);-iTie(1)+iTie(2); ...
    -iTie(2)-iTie(3)];
vB = ring.vBRef;
iConv = zeros(3,1);
z = repmat(struct('iB',0,'vB',0,'vDC',0,'iA',0, ...
    'vInj',0,'dB',0,'dA',0),1,3);
for source = 1:3
    destination = mod(source,3)+1;
    current = iF(destination);
    injection = q(destination);
    % Solve vDC^2 - KS*vB*vDC + RSAC*(vInj+RA*iA)*iA = 0.
    disc = (p.KS*vB)^2-4*p.RSAC*(injection+p.RA*current)*current;
    assert(disc > 0,'Converter floating-link equilibrium has no real root.');
    vDC = (p.KS*vB+sqrt(disc))/2;
    m = (injection+p.RA*current)/vDC;
    iB = p.KS*m*current;
    dB = (p.RB*iB+vB)/v(source);
    iConv(source) = dB*iB;
    z(source) = struct('iB',iB,'vB',vB,'vDC',vDC,'iA',current, ...
        'vInj',injection,'dB',dB,'dA',(1+m)/2);
end
e = [ring.bus.A.E;ring.bus.B.E;ring.bus.C.E];
rs = [ring.bus.A.RS;ring.bus.B.RS;ring.bus.C.RS];
iSource = iF+iConv;
f = v-(e-rs.*iSource);
s = struct('iTie',iTie,'iF',iF,'iSource',iSource,'converter',z);
end
