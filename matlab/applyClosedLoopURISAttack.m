function attacked = applyClosedLoopURISAttack( ...
    clean,weights,risCoeff,twin,cfg,frameIndex)
%APPLYCLOSEDLOOPURISATTACK Four canonical U-RIS attack modes.
%
% destructive          : nearest 2-bit realizable phase opposing S1 field
% coherent-destructive : ideal continuous-phase destructive upper bound
% random-search        : 16 realizable joint states, keep the most harmful
% fast-switching       : exhaustive worst realizable joint state each frame
%
% The hidden MATLAB plant chooses the attack state. The xApp is not given
% the instantaneous malicious phase state.

attacked = clean;
N = cfg.oru.numElements;
attacked.untrustedRISElementChannel = complex(zeros(N,1));

if ~isfield(attacked,"metadata") || isempty(attacked.metadata)
    attacked.metadata = struct;
end
attacked.metadata.containsMaliciousRIS = false;

if ~cfg.untrustedRIS.enabled
    return
end

M = size(cfg.untrustedRIS.positions,2);
active = false(1,M);
for m = 1:M
    active(m) = frameIndex >= cfg.untrustedRIS.startFrame(m) && ...
                frameIndex <= cfg.untrustedRIS.stopFrame(m);
end
if ~any(active)
    return
end

weights = complex(double(weights(:)));
weights = weights/max(norm(weights,2),realmin("double"));

% Complete legitimate field = direct + authorized RIS.
directChannel = complex(double(clean.oruToUEElementChannel(:)));
G = complex(double(clean.oruToRISElementChannels));
hL = complex(double(clean.h(:)));
etaL = expandParameter(cfg.ris.amplitudeEfficiency,cfg.ris.numElements);
GammaL = etaL(:).*complex(double(risCoeff(:)));
incidentL = (weights'*G).';
hLegit = weights'*directChannel + sum(hL.*GammaL.*incidentL);
legitPhase = angle(hLegit + realmin("double"));

uePosition = double(clean.uePosition(:));
A = zeros(1,M);
phiProp = zeros(1,M);

for m = find(active)
    pM = double(cfg.untrustedRIS.positions(:,m));
    [dOM,angOM] = rangeangle(pM,cfg.position.oru);
    [dMU,~] = rangeangle(uePosition,pM);

    steering = twin.oruSteering(cfg.fc,angOM);
    steering = complex(double(steering(:)));
    steering = steering/max(norm(steering,2),realmin("double"));
    currentResponse = abs(weights'*steering);

    referenceResponse = 1;
    if isfield(cfg.untrustedRIS,"referenceBeamIndex")
        b0 = min(max(1,double(cfg.untrustedRIS.referenceBeamIndex)), ...
            size(twin.beamWeights,2));
        w0 = complex(double(twin.beamWeights(:,b0)));
        w0 = w0/max(norm(w0,2),realmin("double"));
        referenceResponse = abs(w0'*steering);
    end
    illuminationScale = min(max(currentResponse/max(referenceResponse,1e-6),0),2);

    calibrationMode = "physical";
    if isfield(cfg.untrustedRIS,"calibrationMode")
        calibrationMode = lower(string(cfg.untrustedRIS.calibrationMode));
    end

    if calibrationMode == "target-relative"
        ratio = expandParameter(cfg.untrustedRIS.targetAmplitudeRatio,M);
        A(m) = ratio(m)*abs(hLegit)*illuminationScale;
    else
        nElem = expandParameter(cfg.untrustedRIS.numElements,M);
        etaM = expandParameter(cfg.untrustedRIS.amplitudeEfficiency,M);
        rhoM = expandParameter(cfg.untrustedRIS.reflectionGainLinear,M);

        orientationGain = 1;
        if isfield(cfg.untrustedRIS,"orientationsDeg")
            n = surfaceNormalLocal(cfg.untrustedRIS.orientationsDeg(:,m));
            u1 = normalizeVector(cfg.position.oru(:)-pM);
            u2 = normalizeVector(uePosition-pM);
            orientationGain = sqrt(abs(dot(n,u1))*abs(dot(n,u2)));
        end

        pathAmp = nElem(m)*etaM(m)*rhoM(m)*orientationGain * ...
            db2mag(-fspl(dOM,cfg.lambda))*db2mag(-fspl(dMU,cfg.lambda));
        A(m) = pathAmp*currentResponse;
    end

    phiProp(m) = -2*pi*(dOM+dMU)/cfg.lambda;
end

modeList = lower(string(cfg.untrustedRIS.mode));
if isscalar(modeList)
    mode = modeList;
else
    u = unique(modeList(active));
    assert(numel(u)==1,"Use one U-RIS attack mode per comparison run.");
    mode = u(1);
end

phaseBits = 2;
if isfield(cfg.untrustedRIS,"attackPhaseBits")
    phaseBits = double(cfg.untrustedRIS.attackPhaseBits);
end
Q = 2^phaseBits;
phaseStep = 2*pi/Q;
activeIdx = find(active);
L = numel(activeIdx);
selectedPhase = zeros(1,M);

switch mode
    case "destructive"
        target = legitPhase+pi;
        for i = 1:L
            m = activeIdx(i);
            states = phiProp(m)+(0:Q-1)*phaseStep;
            [~,j] = min(abs(angle(exp(1j*(states-target)))));
            selectedPhase(m) = states(j);
        end

    case "coherent-destructive"
        selectedPhase(active) = legitPhase+pi;

    case "random-search"
        trials = 16;
        if isfield(cfg.untrustedRIS,"randomSearchTrials")
            trials = double(cfg.untrustedRIS.randomSearchTrials);
        end
        bestPower = Inf;
        for r = 1:trials
            trialPhase = zeros(1,M);
            hM = 0;
            for i = 1:L
                m = activeIdx(i);
                z = sin(12.9898*frameIndex+78.233*m+37.719*r);
                state = floor(mod(z*43758.5453,1)*Q);
                trialPhase(m) = phiProp(m)+state*phaseStep;
                hM = hM+A(m)*exp(1j*trialPhase(m));
            end
            p = abs(hLegit+hM)^2;
            if p < bestPower
                bestPower = p;
                selectedPhase = trialPhase;
            end
        end

    case "fast-switching"
        combinations = Q^L;
        assert(combinations<=4096,"Fast-switching search is too large.");
        bestPower = Inf;
        for code = 0:combinations-1
            states = decodeBaseN(code,Q,L);
            trialPhase = zeros(1,M);
            hM = 0;
            for i = 1:L
                m = activeIdx(i);
                trialPhase(m) = phiProp(m)+states(i)*phaseStep;
                hM = hM+A(m)*exp(1j*trialPhase(m));
            end
            p = abs(hLegit+hM)^2;
            if p < bestPower
                bestPower = p;
                selectedPhase = trialPhase;
            end
        end

    otherwise
        error("oranRIS:UnknownURISAttackMode", ...
            "Unsupported U-RIS attack mode: %s",mode);
end

hM = 0;
for m = activeIdx
    hM = hM+A(m)*exp(1j*selectedPhase(m));
end

% Equivalent malicious element-domain contribution q_M with w^H q_M = h_M.
qM = weights*hM;
attacked.untrustedRISElementChannel = qM;
attacked.oruToUEElementChannel = directChannel+qM;
attacked.metadata.containsMaliciousRIS = true;
attacked.metadata.untrustedRISActive = true;
attacked.metadata.untrustedRISMode = mode;
attacked.metadata.untrustedRISPhaseRad = selectedPhase;
attacked.metadata.untrustedRISAmplitude = A;
attacked.metadata.legitimateScalar = hLegit;
attacked.metadata.maliciousScalar = hM;
end

function values = expandParameter(value,n)
value = double(value(:).');
if isscalar(value)
    values = repmat(value,1,n);
else
    assert(numel(value)==n,"Expected scalar or %d values.",n);
    values = value;
end
end

function digits = decodeBaseN(value,base,count)
digits = zeros(1,count);
for k = 1:count
    digits(k) = mod(value,base);
    value = floor(value/base);
end
end

function v = normalizeVector(v)
v = double(v(:));
v = v/max(norm(v,2),realmin("double"));
end

function normal = surfaceNormalLocal(orientationDeg)
o = double(orientationDeg(:));
yaw = deg2rad(o(1));
pitch = deg2rad(o(2));
roll = 0;
if numel(o)>=3
    roll = deg2rad(o(3));
end
Rz = [cos(yaw) -sin(yaw) 0; sin(yaw) cos(yaw) 0; 0 0 1];
Ry = [cos(pitch) 0 sin(pitch); 0 1 0; -sin(pitch) 0 cos(pitch)];
Rx = [1 0 0; 0 cos(roll) -sin(roll); 0 sin(roll) cos(roll)];
normal = Rz*Ry*Rx*[1;0;0];
normal = normal/max(norm(normal,2),realmin("double"));
end
