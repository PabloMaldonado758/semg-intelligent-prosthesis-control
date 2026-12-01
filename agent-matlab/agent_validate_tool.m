function [frame,args]=agent_validate_tool(call,state,c)
% Valida la llamada antes de traducirla a una trama A..F o S.
frame='S'; args=struct();
assert(isstruct(call) && isfield(call,'name') && isfield(call,'arguments'),...
    'Llamada de herramienta invalida.');
if strcmp(call.name,'hold_position'), return; end
assert(strcmp(call.name,'move_hand'),'Herramienta no permitida.');
args=call.arguments;
if strcmp(c.target,'hardware')&&isfield(c,'enabled_actuators')
    args.enabled_actuators=c.enabled_actuators;
    args.enabled_actuators.E=false;
end
assert(isfield(args,'direction') && isfield(args,'speed_fraction_per_second'),...
    'Faltan argumentos de move_hand.');
direction=double(args.direction); speed=double(args.speed_fraction_per_second);
assert(isscalar(direction) && ismember(direction,[-1 1]),'Direccion invalida.');
assert(isscalar(speed) && isfinite(speed) && speed>0 && ...
    speed<=c.speed_fraction_per_second,'Velocidad fuera de limite.');
closure=100;
if isfield(c,'max_closure_percent'), closure=double(c.max_closure_percent); end
assert(isscalar(closure) && isfinite(closure) && closure>=0 && closure<=100,...
    'Cierre maximo debe estar entre 0 y 100 por ciento.');
letters='ABCDEF'; tokens=cell(1,6); changed=false;
for j=1:6
    key=letters(j); lim=state.limits.(key);
    current=double(state.actuator_positions.(key));
    if ~agent_actuator_enabled(c,key)
        assert(isfinite(current),'Feedback invalido de %s.',key);
        % El transporte USB omite este objetivo. No es una deshabilitacion
        % electrica y no se altera el feedback original.
        tokens{j}=sprintf('%c%d',key,round(min(lim.max,max(lim.min,current))));
        continue
    end
    assert(isfinite(current) && current>=lim.min && current<=lim.max,...
        'Posicion actual de %s fuera de limites.',key);
    span=double(lim.max-lim.min);
    delta=floor(speed*c.period_s*span+1e-9); % tolerancia numerica, sin exceder cuentas enteras
    target=round(min(lim.max,max(lim.min,current+direction*delta)));
    softMax=floor(double(lim.min)+closure/100*span);
    if direction>0
        if current>=softMax
            target=round(current); % nunca invierte la direccion para corregir el tope
        else
            target=min(target,softMax);
        end
    end
    if strcmp(c.target,'hardware') && key=='E'
        target=round(current); % servo E sin encoder: no se mueve automaticamente
    end
    changed=changed || target~=round(current);
    tokens{j}=sprintf('%c%d',key,target);
end
if changed, frame=strjoin(tokens,','); end
end
