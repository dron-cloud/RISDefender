function [phaseIndex,weights,updated,info] = ...
    drainOWGT(socket,phaseIndex,cfg)

updated = false;

info = struct();
info.packetCount = 0;
info.invalidCount = 0;
info.stateChangeCount = 0;
info.sequence = NaN;
info.originKPMSequence = NaN;
info.version = NaN;

while socket.NumDatagramsAvailable > 0

    datagram = ...
        read(socket,1,"uint8");

    packet = ...
        uint8(datagram.Data(:).');

    info.packetCount = ...
        info.packetCount + 1;

    try

        command = ...
            decodeORUWeightCommand(packet,cfg);

    catch ME

        info.invalidCount = ...
            info.invalidCount + 1;

        fprintf(2, ...
            ['Rejected OWGT packet: %s\n' ...
             '  bytes=%d version=%d\n'], ...
            ME.message, ...
            numel(packet), ...
            double(packet(min(5,end))));

        continue

    end

    previousPhase = ...
        phaseIndex;

    phaseIndex = ...
        uint8(command.phaseIndex(:));

    if ~isequal(previousPhase(:),phaseIndex(:))

        info.stateChangeCount = ...
            info.stateChangeCount + 1;

    end

    updated = true;

    info.sequence = ...
        double(command.sequence);

    info.originKPMSequence = ...
        double(command.originKPMSequence);

    info.version = ...
        double(command.version);

    fprintf( ...
        "Plant applied OWGT v%d seq=%u originKPM=%u stateChanged=%d.\n", ...
        command.version, ...
        command.sequence, ...
        command.originKPMSequence, ...
        ~isequal(previousPhase(:),phaseIndex(:)));

end

weights = ...
    phaseIndexToWeights( ...
        phaseIndex, ...
        cfg.oru.phaseBits);

end