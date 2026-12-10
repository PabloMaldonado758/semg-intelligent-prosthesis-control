function [frame,args]=agent_validate_tool(call,state,c)
% Valida la llamada antes de traducirla a una trama A..F o S.
%   hold_position -> S
%   move_hand     -> un paso hacia abierto (-1) o hacia el tope de cierre (+1)
%   set_flexion   -> un paso hacia el grado de cierre pedido (0-100 %), solo
%                    en la direccion autorizada por la intencion sEMG.
% Cada paso mide como maximo speed*horizonte*recorrido y nunca supera los limites.
% Horizonte: el periodo de control; con la protesis real, al menos
% c.hardware_lookahead_s, porque su feedback llega cada ~0.5 s y un paso de un
% solo periodo dejaba el motor frenando junto al objetivo (mano lenta).
frame='S'; args=struct();
assert(isstruct(call) && isfield(call,'name') && isfield(call,'arguments'),...
    'Llamada de herramienta invalida.');
if strcmp(call.name,'hold_position'), return; end
assert(any(strcmp(call.name,{'move_hand','set_flexion'})),'Herramienta no permitida.');
args=call.arguments;
if strcmp(c.target,'hardware')&&isfield(c,'enabled_actuators')
    args.enabled_actuators=c.enabled_actuators;
    args.enabled_actuators.E=false;
end
assert(isfield(args,'direction') && isfield(args,'speed_fraction_per_second'),...
    'Faltan argumentos de %s.',call.name);
direction=double(args.direction); speed=double(args.speed_fraction_per_second);
assert(isscalar(direction) && ismember(direction,[-1 1]),'Direccion invalida.');
assert(isscalar(speed) && isfinite(speed) && speed>0 && ...
    speed<=c.speed_fraction_per_second,'Velocidad fuera de limite.');
closure=100;
if isfield(c,'max_closure_percent'), closure=double(c.max_closure_percent); end
assert(isscalar(closure) && isfinite(closure) && closure>=0 && closure<=100,...
    'Cierre maximo debe estar entre 0 y 100 por ciento.');
grado=NaN;
if strcmp(call.name,'set_flexion')
    assert(isfield(args,'grado'),'Falta el grado de flexion.');
    grado=double(args.grado);
    assert(isscalar(grado) && isfinite(grado) && grado>=0 && grado<=100,...
        'Grado de flexion fuera de 0-100.');
end
horizon=c.period_s;
if strcmp(c.target,'hardware') && isfield(c,'hardware_lookahead_s')
    horizon=max(horizon,double(c.hardware_lookahead_s));
end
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
    % Un motor rapido puede pasarse unas cuentas del limite (p. ej. C=-18 al
    % abrir del todo). Dentro de la tolerancia se toma el limite como posicion;
    % antes se rechazaban TODAS las llamadas y la mano dejaba de responder.
    tolerance=40; if isfield(c,'position_tolerance_counts'), tolerance=c.position_tolerance_counts; end
    assert(isfinite(current) && current>=lim.min-tolerance && current<=lim.max+tolerance,...
        'Posicion actual de %s fuera de limites (%g).',key,current);
    current=min(double(lim.max),max(double(lim.min),current));
    span=double(lim.max-lim.min);
    delta=floor(speed*horizon*span+1e-9); % tolerancia numerica, sin exceder cuentas enteras
    softMax=floor(double(lim.min)+closure/100*span);
    % Meta del eje: extremo del recorrido (move_hand) o grado pedido (set_flexion).
    if direction>0
        goal=softMax;
        if ~isnan(grado), goal=min(softMax,round(double(lim.min)+grado/100*span)); end
        if current>=goal
            target=round(current); % nunca invierte la direccion para corregir
        else
            target=min(goal,round(current+delta));
        end
    else
        goal=double(lim.min);
        if ~isnan(grado), goal=max(double(lim.min),round(double(lim.min)+grado/100*span)); end
        if current<=goal
            target=round(current);
        else
            target=max(goal,round(current-delta));
        end
    end
    target=round(min(lim.max,max(lim.min,target)));
    if strcmp(c.target,'hardware') && key=='E'
        target=round(current); % servo E sin encoder: no se mueve automaticamente
    end
    changed=changed || target~=round(current);
    tokens{j}=sprintf('%c%d',key,target);
end
if changed, frame=strjoin(tokens,','); end
end
