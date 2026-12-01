function state = read_encoder_state(c)
% Instantanea de estado. El simulador es telemetria simulada, no fisica.
state = struct('available',false,'timestamp_utc',char(datetime('now','TimeZone','UTC')),...
    'positions',struct(),'source',c.state_source,'error','');
if strcmp(c.state_source,'none'), return; end
try
    opts = weboptions('Timeout',c.state_timeout_s);
    if strcmp(c.state_source,'simulator')
        s = webread([c.state_url '/api/state'],opts);
        state.positions = s.actuator_positions;
        state.profile = s.profile;
        state.is_simulated = true;
    elseif strcmp(c.state_source,'hardware_http')
        s = webread([c.state_url '/status'],opts);
        state.positions = struct('A',s.enc1,'B',s.enc2,'C',s.enc3,...
            'D',s.enc4,'F',s.enc5); % E es servo sin encoder fisico
        state.is_simulated = false;
    else
        error('state_source desconocido.');
    end
    state.available = true;
catch err
    state.error = err.message;
end
end
