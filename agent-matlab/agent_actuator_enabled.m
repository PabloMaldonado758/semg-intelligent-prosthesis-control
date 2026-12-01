function enabled=agent_actuator_enabled(c,key)
% El selector solo afecta al hardware; conserva el comportamiento del simulador.
if strcmp(c.target,'simulator'), enabled=true; return; end
enabled=false;
if isfield(c,'enabled_actuators') && isfield(c.enabled_actuators,key)
    value=c.enabled_actuators.(key);
    assert(islogical(value) && isscalar(value),'Selector de %s invalido.',key);
    enabled=value;
end
if key=='E', enabled=false; end % servo sin feedback independiente
end
