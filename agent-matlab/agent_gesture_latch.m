function latch=agent_gesture_latch(action,latch,varargin)
% Objetivo por gesto en modo LLM contextual.
% El LLM elige un nivel al empezar un gesto (abrir o cerrar). Ese objetivo se
% reutiliza mientras dure la misma intencion, sin nueva consulta, para que la
% mano se detenga en niveles intermedios (p. ej. media) aunque la contraccion
% continue. Se libera al confirmar reposo, al invertir la direccion o, si
% la contraccion se mantiene con el nivel ya alcanzado durante
% c.level_dwell_cycles ciclos, para pedir el siguiente nivel (p. ej. 50 -> 100).
%
%   latch=agent_gesture_latch('empty')
%   latch=agent_gesture_latch('update',latch,pending,votes,applied,c)
%   latch=agent_gesture_latch('store',latch,applied,call,reason) % solo decisiones validas
%   latch=agent_gesture_latch('reached',latch)  % ciclo con el nivel ya alcanzado
%   use  =agent_gesture_latch('applies',latch,applied)   -> logico
switch action
    case 'empty'
        latch=struct('active',false,'direction',0,'call',[],'reason','','reached',0);
    case 'update'
        if nargin<2 || ~isstruct(latch) || ~isfield(latch,'active')
            latch=agent_gesture_latch('empty');
        end
        [pending,votes,applied,c]=varargin{:};
        if ~latch.active, return; end
        restConfirmed=pending==0 && votes>=c.required_votes;
        reversed=applied~=0 && applied~=latch.direction;
        dwell=5; if isfield(c,'level_dwell_cycles'), dwell=c.level_dwell_cycles; end
        held=isfield(latch,'reached') && latch.reached>=dwell;
        if restConfirmed || reversed || held, latch=agent_gesture_latch('empty'); end
    case 'store'
        [applied,call,reason]=varargin{:};
        if applied==0 || ~is_decision(reason), return; end
        latch=struct('active',true,'direction',applied,'call',call,'reason',char(reason),'reached',0);
    case 'reached'
        if isstruct(latch) && isfield(latch,'active') && latch.active
            latch.reached=latch.reached+1;
        end
    case 'applies'
        applied=varargin{1};
        latch=isstruct(latch) && isfield(latch,'active') && latch.active && ...
            applied~=0 && applied==latch.direction;
    otherwise
        error('Accion de latch desconocida: %s',action);
end
end

function ok=is_decision(reason)
% Solo se fija una decision valida del LLM (o la retencion por falta de
% recorrido). Una respuesta invalida, contraria a la intencion, tardia o con
% error no se fija: el ciclo siguiente vuelve a consultar.
reason=char(reason);
ok=startsWith(reason,'LLM selecciono') || startsWith(reason,'LLM solicito mantener') || ...
    startsWith(reason,'Sin recorrido');
end
