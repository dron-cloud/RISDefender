function runRayTracingORANKPMSource(cfg)
%RUNRAYTRACINGORANKPMSOURCE
%
% OSM ray-tracing PHY -> CSI + KPM -> mock O-RAN stack
%
% Measurement paths:
%
%   OSM ray tracing
%          |
%          +--> CSI ----------------------------> xApp :39003
%          |
%          +--> KPM1 -> O-DU :39000
%                         |
%                         v
%                      O-CU :39005
%                         |
%                         v
%                 near-RT RIC/xApp :39001
%
% KPM and CSI come from the SAME ray-traced channel realization.

%% ========================================================================
% Configuration
% ========================================================================

if nargin < 1 || isempty(cfg)
    cfg = defaultConfig;
end

projectRoot = ...
    "/Users/dron/Downloads/oran_ris_twin_gptoss_testbed";

matlabRoot = ...
    fullfile(projectRoot,"matlab");

assert(isfolder(projectRoot), ...
    "Project root not found: %s",projectRoot);

assert(isfolder(matlabRoot), ...
    "MATLAB root not found: %s",matlabRoot);

%% ========================================================================
% Force OSM ray tracing
% ========================================================================

cfg.channel.backend = ...
    "raytracing-osm";

if ~isfield(cfg,"osm")
    cfg.osm = struct();
end

if ~isfield(cfg.osm,"file") || ...
        strlength(string(cfg.osm.file)) == 0

    cfg.osm.file = ...
        fullfile( ...
            matlabRoot, ...
            "map.osm");

end

assert(isfile(cfg.osm.file), ...
    "OSM file not found: %s", ...
    string(cfg.osm.file));

%% ========================================================================
% Network deployment
% ========================================================================

if ~isfield(cfg,"network")
    cfg.network = struct();
end

% PHY -> O-DU KPM
cfg.network.oduHost = ...
    "127.0.0.1";

cfg.network.oduKPMPort = ...
    39000;

% O-DU -> O-CU
cfg.network.oduToOcuPort = ...
    39005;

% O-CU -> near-RT RIC
cfg.network.ocuToRicPort = ...
    39001;

% PHY measured CSI -> xApp
cfg.network.csiHost = ...
    "127.0.0.1";

cfg.network.csiPort = ...
    39003;

cfg.network.sendCSIPackets = ...
    true;

% xApp -> O-DU control
cfg.network.ricToOduPort = ...
    39004;

% xApp -> authorized RIS
cfg.network.risHost = ...
    "127.0.0.1";

cfg.network.risPort = ...
    39002;

% xApp -> O-RU weights
cfg.network.oruWeightHost = ...
    "127.0.0.1";

cfg.network.oruWeightPort = ...
    39006;

% Serving synchronization
cfg.network.servingSyncHost = ...
    "127.0.0.1";

cfg.network.servingSyncPort = ...
    39008;

%% ========================================================================
% Number of frames
% ========================================================================

if ~isfield(cfg,"numFrames") || isempty(cfg.numFrames)
    cfg.numFrames = 100;
end

%% ========================================================================
% Verify required project functions
% ========================================================================

requiredFunctions = [ ...
    "createDigitalTwin"
    "getTrueChannels"
    "evaluateAction"
    "deriveLinkKPMs"
    "encodeMeasuredCSI"];

for k = 1:numel(requiredFunctions)

    functionPath = ...
        which(requiredFunctions(k));

    assert(~isempty(functionPath), ...
        "Required function not found: %s", ...
        requiredFunctions(k));

end

%% ========================================================================
% Verify CSI encoder interface
% ========================================================================

encoderPath = ...
    which("encodeMeasuredCSI");

encoderNargin = ...
    nargin("encodeMeasuredCSI");

assert(encoderNargin == 4, ...
    ['This source expects encodeMeasuredCSI' ...
     '(sequence,ueId,measured,cfg). ' ...
     'Active encoder nargin=%d.'], ...
    encoderNargin);

fprintf(1,'\n');
fprintf(1,'============================================================\n');
fprintf(1,' OSM RAY-TRACING LIVE KPM + CSI SOURCE\n');
fprintf(1,'============================================================\n');

fprintf(1,'Channel backend : %s\n', ...
    char(string(cfg.channel.backend)));

fprintf(1,'OSM file        : %s\n', ...
    char(string(cfg.osm.file)));

fprintf(1,'Frames          : %d\n', ...
    cfg.numFrames);

fprintf(1,'CSI encoder     : %s\n', ...
    encoderPath);

fprintf(1,'CSI signature   : encodeMeasuredCSI(sequence, ueId, measured, cfg)\n');

fprintf(1,'\nNetwork deployment\n');
fprintf(1,'------------------------------------------------------------\n');

fprintf(1,'PHY -> O-DU KPM           : UDP %d\n', ...
    cfg.network.oduKPMPort);

fprintf(1,'O-DU -> O-CU              : UDP %d\n', ...
    cfg.network.oduToOcuPort);

fprintf(1,'O-CU -> near-RT RIC       : UDP %d\n', ...
    cfg.network.ocuToRicPort);

fprintf(1,'PHY -> near-RT RIC CSI     : UDP %d\n', ...
    cfg.network.csiPort);

fprintf(1,'near-RT RIC -> O-DU       : UDP %d\n', ...
    cfg.network.ricToOduPort);

fprintf(1,'near-RT RIC -> RIS        : UDP %d\n', ...
    cfg.network.risPort);

fprintf(1,'near-RT RIC -> O-RU       : UDP %d\n', ...
    cfg.network.oruWeightPort);

fprintf(1,'Serving synchronization   : UDP %d\n', ...
    cfg.network.servingSyncPort);

fprintf(1,'============================================================\n\n');

%% ========================================================================
% Create digital twin
% ========================================================================

twin = ...
    createDigitalTwin(cfg);

numBeams = ...
    size(twin.beamWeights,2);

numRISElements = ...
    double(cfg.ris.numElements);

%% ========================================================================
% UDP transmitters
% ========================================================================

kpmTx = ...
    udpport( ...
        "datagram", ...
        "IPV4");

csiTx = ...
    udpport( ...
        "datagram", ...
        "IPV4");

cleanupKPM = ...
    onCleanup(@() cleanupUDP(kpmTx)); %#ok<NASGU>

cleanupCSI = ...
    onCleanup(@() cleanupUDP(csiTx)); %#ok<NASGU>

%% ========================================================================
% Initial serving state
% ========================================================================

servingBeam = ...
    uint16(1);

risCoeff = ...
    ones( ...
        numRISElements, ...
        1);

ueId = ...
    uint32(1);

if isfield(cfg,"position") && ...
        isfield(cfg.position,"activeUEIndex")

    ueId = ...
        uint32(cfg.position.activeUEIndex);

end

%% ========================================================================
% Start
% ========================================================================

fprintf(1,'Starting live ray-tracing CSI + KPM stream...\n\n');

for frame = 1:cfg.numFrames

    frameTimer = ...
        tic;

    %% --------------------------------------------------------------------
    % 1. Obtain OSM ray-traced physical channel
    % ---------------------------------------------------------------------

    channels = ...
        getTrueChannels( ...
            twin, ...
            cfg, ...
            frame);

    %% --------------------------------------------------------------------
    % 2. Confirm ray-tracing backend
    % ---------------------------------------------------------------------

    backendName = ...
        string(cfg.channel.backend);

    if isfield(channels,"metadata") && ...
            isfield(channels.metadata,"backend")

        backendName = ...
            string(channels.metadata.backend);

    end

    assert( ...
        contains(lower(backendName),"ray"), ...
        "Expected ray-tracing backend but received %s.", ...
        backendName);

    %% --------------------------------------------------------------------
    % 3. Validate physical CSI
    % ---------------------------------------------------------------------

    assert(isfield(channels,"g"), ...
        "channels.g is missing.");

    assert(isfield(channels,"h"), ...
        "channels.h is missing.");

    assert(isfield(channels,"hd"), ...
        "channels.hd is missing.");

    assert(all(isfinite(real(channels.g(:)))) && ...
           all(isfinite(imag(channels.g(:)))), ...
        "channels.g contains invalid values.");

    assert(all(isfinite(real(channels.h(:)))) && ...
           all(isfinite(imag(channels.h(:)))), ...
        "channels.h contains invalid values.");

    assert(all(isfinite(real(channels.hd(:)))) && ...
           all(isfinite(imag(channels.hd(:)))), ...
        "channels.hd contains invalid values.");

    %% --------------------------------------------------------------------
    % 4. Construct measured CSI structure expected by encodeMeasuredCSI
    % ---------------------------------------------------------------------

    measured = ...
        buildMeasuredCSI( ...
            channels, ...
            uint32(frame), ...
            ueId, ...
            cfg);

    %% --------------------------------------------------------------------
    % 5. Encode measured CSI
    %
    % Exact active interface:
    %
    % encodeMeasuredCSI(sequence, ueId, measured, cfg)
    % ---------------------------------------------------------------------

    csiPacket = ...
        encodeMeasuredCSI( ...
            uint32(frame), ...
            ueId, ...
            measured, ...
            cfg);

    csiPacket = ...
        uint8(csiPacket(:).');

    assert(~isempty(csiPacket), ...
        "encodeMeasuredCSI returned an empty packet.");

    %% --------------------------------------------------------------------
    % 6. Send CSI BEFORE the KPM
    %
    % This allows the xApp to update its CSI state before receiving the
    % corresponding KPM through O-DU and O-CU.
    % ---------------------------------------------------------------------

    if cfg.network.sendCSIPackets

        write( ...
            csiTx, ...
            csiPacket, ...
            "uint8", ...
            cfg.network.csiHost, ...
            cfg.network.csiPort);

    end

    %% --------------------------------------------------------------------
    % Small synchronization delay
    % ---------------------------------------------------------------------

    pause(0.005);

    %% --------------------------------------------------------------------
    % 7. Find current serving beam using ray-traced channel
    % ---------------------------------------------------------------------

    bestPower = ...
        -inf;

    bestBeam = ...
        servingBeam;

    bestRISCoeff = ...
        risCoeff;

    for beam = 1:numBeams

        candidateRISCoeff = ...
            coherentAuthorizedRIS( ...
                channels, ...
                beam, ...
                cfg);

        candidateMetrics = ...
            evaluateAction( ...
                channels, ...
                beam, ...
                candidateRISCoeff, ...
                twin, ...
                cfg);

        if candidateMetrics.receivedPowerW > bestPower

            bestPower = ...
                candidateMetrics.receivedPowerW;

            bestBeam = ...
                uint16(beam);

            bestRISCoeff = ...
                candidateRISCoeff;

        end

    end

    servingBeam = ...
        bestBeam;

    risCoeff = ...
        bestRISCoeff;

    %% --------------------------------------------------------------------
    % 8. Derive radio KPMs from the SAME ray-traced channel
    % ---------------------------------------------------------------------

    metrics = ...
        evaluateAction( ...
            channels, ...
            double(servingBeam), ...
            risCoeff, ...
            twin, ...
            cfg);

    %% --------------------------------------------------------------------
    % 9. PHY processing time
    %
    % This measures MATLAB/ray-tracing computation, not E2 latency.
    % ---------------------------------------------------------------------

    phyProcessingMs = ...
        1000*toc(frameTimer);

    %% --------------------------------------------------------------------
    % 10. Encode KPM1 report
    % ---------------------------------------------------------------------

    timestampUs = ...
        uint64( ...
            posixtime(datetime("now"))*1e6);

    kpmPacket = ...
        encodeKPM1Packet( ...
            uint32(frame), ...
            ueId, ...
            single(metrics.rsrpDbm), ...
            single(metrics.sinrDb), ...
            single(metrics.cqi), ...
            single(metrics.bler), ...
            single(metrics.throughputMbps), ...
            single(phyProcessingMs), ...
            timestampUs);

    assert(numel(kpmPacket)==45, ...
        "KPM1 packet must be exactly 45 bytes.");

    %% --------------------------------------------------------------------
    % 11. Send KPM to mock O-DU
    % ---------------------------------------------------------------------

    write( ...
        kpmTx, ...
        kpmPacket, ...
        "uint8", ...
        cfg.network.oduHost, ...
        cfg.network.oduKPMPort);

    %% --------------------------------------------------------------------
    % 12. Live log
    % ---------------------------------------------------------------------

    fprintf(1, ...
        ['[RAY-TRACE PHY] ' ...
         'frame=%4d ' ...
         'UE=%d ' ...
         'beam=%2d ' ...
         'RSRP=%8.2f dBm ' ...
         'SINR=%7.2f dB ' ...
         'CQI=%5.2f ' ...
         'BLER=%7.4f ' ...
         'TP=%8.2f Mbps ' ...
         'CSIvalid=%d ' ...
         'CSIbytes=%d ' ...
         '-> CSI:%d KPM:%d\n'], ...
        frame, ...
        double(ueId), ...
        double(servingBeam), ...
        metrics.rsrpDbm, ...
        metrics.sinrDb, ...
        metrics.cqi, ...
        metrics.bler, ...
        metrics.throughputMbps, ...
        double(measured.csiValid), ...
        numel(csiPacket), ...
        cfg.network.csiPort, ...
        cfg.network.oduKPMPort);

    pause(0.01);

end

fprintf(1,'\n');
fprintf(1,'============================================================\n');
fprintf(1,'Completed %d ray-tracing CSI + KPM frames.\n', ...
    cfg.numFrames);
fprintf(1,'============================================================\n');

end


%% =========================================================================
% Build measured structure expected by encodeMeasuredCSI
% =========================================================================

function measured = buildMeasuredCSI( ...
        channels, ...
        sequence, ...
        ueId, ...
        cfg)
%BUILDMEASUREDCSI
%
% Construct the structure consumed by:
%
%   encodeMeasuredCSI(sequence,ueId,measured,cfg)
%
% The important field discovered from the active encoder is:
%
%   measured.csiValid
%
% Additional aliases are supplied so the measured structure remains
% compatible with nearby repository revisions.

measured = ...
    struct();

%% -------------------------------------------------------------------------
% Mandatory validity field
% -------------------------------------------------------------------------

measured.csiValid = ...
    true;

%% -------------------------------------------------------------------------
% CSI matrices from ray tracing
% -------------------------------------------------------------------------

measured.g = ...
    complex(channels.g);

measured.h = ...
    complex(channels.h(:));

measured.hd = ...
    complex(channels.hd(:));

%% -------------------------------------------------------------------------
% Common CSI aliases
% -------------------------------------------------------------------------

measured.csi = ...
    struct();

measured.csi.g = ...
    measured.g;

measured.csi.h = ...
    measured.h;

measured.csi.hd = ...
    measured.hd;

measured.channels = ...
    measured.csi;

%% -------------------------------------------------------------------------
% Sequence and UE information
% -------------------------------------------------------------------------

measured.sequence = ...
    uint32(sequence);

measured.seq = ...
    uint32(sequence);

measured.frame = ...
    uint32(sequence);

measured.frameIndex = ...
    uint32(sequence);

measured.ueId = ...
    uint32(ueId);

%% -------------------------------------------------------------------------
% Timestamp
% -------------------------------------------------------------------------

measured.timestampUs = ...
    uint64( ...
        posixtime(datetime("now"))*1e6);

%% -------------------------------------------------------------------------
% Backend/source information
% -------------------------------------------------------------------------

measured.source = ...
    "raytracing-osm";

measured.backend = ...
    "raytracing-osm";

%% -------------------------------------------------------------------------
% Metadata
% -------------------------------------------------------------------------

if isfield(channels,"metadata")

    measured.metadata = ...
        channels.metadata;

else

    measured.metadata = ...
        struct();

end

measured.metadata.source = ...
    "raytracing-osm";

measured.metadata.csiValid = ...
    true;

measured.metadata.sequence = ...
    uint32(sequence);

measured.metadata.ueId = ...
    uint32(ueId);

%% -------------------------------------------------------------------------
% UE position if available
% -------------------------------------------------------------------------

if isfield(channels,"uePosition")

    measured.uePosition = ...
        double(channels.uePosition(:));

elseif isfield(cfg,"position") && ...
        isfield(cfg.position,"ue")

    uePositions = ...
        double(cfg.position.ue);

    selectedUE = ...
        min( ...
            max(double(ueId),1), ...
            size(uePositions,2));

    measured.uePosition = ...
        uePositions(:,selectedUE);

else

    measured.uePosition = ...
        zeros(3,1);

end

%% -------------------------------------------------------------------------
% Dimensions
% -------------------------------------------------------------------------

measured.numRISElements = ...
    uint32(size(measured.g,1));

measured.numBeams = ...
    uint32(size(measured.g,2));

%% -------------------------------------------------------------------------
% Optional validity aliases
% -------------------------------------------------------------------------

measured.valid = ...
    true;

measured.isValid = ...
    true;

end


%% =========================================================================
% Authorized RIS coherent phase configuration
% =========================================================================

function risCoeff = coherentAuthorizedRIS( ...
        channels, ...
        beamIndex, ...
        cfg)

beamIndex = ...
    double(beamIndex);

cascaded = ...
    channels.h(:) .* ...
    channels.g(:,beamIndex);

directChannel = ...
    channels.hd(beamIndex);

if abs(directChannel)>0

    referencePhase = ...
        angle(directChannel);

else

    referencePhase = ...
        0;

end

desiredPhase = ...
    referencePhase - ...
    angle(cascaded);

phaseBits = ...
    2;

if isfield(cfg,"ris") && ...
        isfield(cfg.ris,"phaseBits") && ...
        ~isempty(cfg.ris.phaseBits)

    phaseBits = ...
        double(cfg.ris.phaseBits);

end

numberStates = ...
    2^phaseBits;

phaseStep = ...
    2*pi/numberStates;

phaseIndex = ...
    mod( ...
        round(desiredPhase/phaseStep), ...
        numberStates);

risCoeff = ...
    exp( ...
        1j*phaseStep.*phaseIndex);

end


%% =========================================================================
% KPM1 packet
% =========================================================================

function packet = encodeKPM1Packet( ...
        sequence, ...
        ueId, ...
        rsrpDbm, ...
        sinrDb, ...
        cqi, ...
        bler, ...
        throughputMbps, ...
        latencyMs, ...
        timestampUs)

packet = ...
    zeros(1,45,"uint8");

packet(1:4) = ...
    uint8('KPM1');

packet(5) = ...
    uint8(1);

packet(6:9) = ...
    encodeUint32BE(sequence);

packet(10:13) = ...
    encodeUint32BE(ueId);

packet(14:17) = ...
    encodeSingleBE(rsrpDbm);

packet(18:21) = ...
    encodeSingleBE(sinrDb);

packet(22:25) = ...
    encodeSingleBE(cqi);

packet(26:29) = ...
    encodeSingleBE(bler);

packet(30:33) = ...
    encodeSingleBE(throughputMbps);

packet(34:37) = ...
    encodeSingleBE(latencyMs);

packet(38:45) = ...
    encodeUint64BE(timestampUs);

end


%% =========================================================================
% uint32 big endian
% =========================================================================

function bytes = encodeUint32BE(value)

bytes = ...
    typecast( ...
        uint32(value), ...
        "uint8");

[~,~,endian] = ...
    computer;

if endian == 'L'
    bytes = fliplr(bytes);
end

end


%% =========================================================================
% uint64 big endian
% =========================================================================

function bytes = encodeUint64BE(value)

bytes = ...
    typecast( ...
        uint64(value), ...
        "uint8");

[~,~,endian] = ...
    computer;

if endian == 'L'
    bytes = fliplr(bytes);
end

end


%% =========================================================================
% float32 big endian
% =========================================================================

function bytes = encodeSingleBE(value)

bytes = ...
    typecast( ...
        single(value), ...
        "uint8");

[~,~,endian] = ...
    computer;

if endian == 'L'
    bytes = fliplr(bytes);
end

end


%% =========================================================================
% UDP cleanup
% =========================================================================

function cleanupUDP(~)
% udpport objects are released automatically on function exit.
end