function ok=agent_send_frame(frame,c)
% Unica salida de actuacion. S retiene la posicion actual.
if strcmp(c.target,'simulator')
    reply=webwrite([c.endpoint '/api/command'],struct('command',frame),...
        weboptions('MediaType','application/json','Timeout',1));
    ok=reply.accepted;
else
    assert(c.enabled_hardware,'Hardware no habilitado.');
    if strcmp(c.hardware_mode,'serial')
        agent_usb_transport('send',frame,c); ok=true; return
    end
    assert(strcmp(c.hardware_mode,'http'),'Transporte hardware no implementado.');
    reply=webread([c.hardware_url '/cmd'],'c',frame,weboptions('Timeout',1));
    ok=startsWith(string(reply),'OK');
end
assert(ok,'La orden fue rechazada por el destino.');
end
