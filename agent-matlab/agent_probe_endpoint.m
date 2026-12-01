function ok=agent_probe_endpoint(url,kind)
% Comprobacion de conectividad fuera del hilo de la GUI.
ok=false;
try
    if strcmp(kind,'simulator')
        s=webread([char(url) '/api/state'],weboptions('Timeout',2));
        ok=isfield(s,'actuator_positions') && isfield(s,'limits');
    else
        s=webread([char(url) '/status'],weboptions('Timeout',2));
        ok=isstruct(s) && all(isfield(s,{'enc1','enc2','enc3','enc4','enc5'}));
    end
catch
end
end
