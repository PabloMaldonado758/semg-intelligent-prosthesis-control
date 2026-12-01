function state=agent_read_state(c)
% Telemetria del simulador o del firmware Handi EPN V3.
opts=weboptions('Timeout',1);
if strcmp(c.target,'simulator')
    state=webread([c.endpoint '/api/state'],opts);
    state.source='simulator';
else
    if strcmp(c.hardware_mode,'serial')
        reply=agent_usb_transport('state',[],c);
        state=struct('source','hardware','actuator_positions',reply.positions,...
            'encoder_available',...
            struct('A',true,'B',true,'C',true,'D',true,'E',false,'F',true),...
            'feedback_age_s',reply.feedback_age_s,...
            'host_authorized',reply.host_authorized,'command_acknowledged',false);
        for key='ABCDEF'
            bound=c.hardware_limits.(key);
            state.limits.(key)=struct('min',bound(1),'max',bound(2));
        end
        return
    end
    raw=webread([c.hardware_url '/status'],opts);
    state=struct(); state.source='hardware';
    state.actuator_positions=struct('A',raw.enc1,'B',raw.enc2,...
        'C',raw.enc3,'D',raw.enc4,'E',raw.servo,'F',raw.enc5);
    letters='ABCDEF';
    for j=1:6
        key=letters(j); bound=c.hardware_limits.(key);
        state.limits.(key)=struct('min',bound(1),'max',bound(2));
    end
    state.encoder_available=struct('A',true,'B',true,'C',true,...
        'D',true,'E',false,'F',true);
end
end
