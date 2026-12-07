function verificar_llm_rapido()
% Prueba rapida de la ruta LLM con respuestas simuladas. Sin red ni actuacion.
% Cubre peticion, metricas, retenciones sin consulta, fallos y Ollama.
root=fileparts(fileparts(mfilename('fullpath'))); addpath(fullfile(root,'agent-matlab'));
c=time_llm_config(); c.planner_mode='llm'; c.llm_request_fcn=@fake;
state=struct();
for key='ABCDEF'
    bound=c.hardware_limits.(key);
    state.actuator_positions.(key)=bound(1);
    state.limits.(key)=struct('min',bound(1),'max',bound(2));
end
calls=0; mode='valid'; payload=[];
[call,~,metrics]=agent_select_tool(1,0.9,state,c);
assert(strcmp(call.name,'set_flexion') && call.arguments.grado==50 && calls==1,...
    'Una consulta valida debe producir set_flexion(50).');
assert(metrics.payload_bytes<4000 && metrics.http_ms>=0 && ...
    metrics.prompt_tokens==200 && metrics.completion_tokens==20,'Metricas de la consulta.');
assert(numel(payload.messages)==2 && numel(payload.tools)==3 && ...
    payload.max_tokens==c.llm_max_tokens && payload.temperature==0,'Forma de la peticion.');
% Reposo, baja confianza y mano en el tope: se retiene sin consultar.
[call,~]=agent_select_tool(0,1,state,c); assert(strcmp(call.name,'hold_position')&&calls==1);
[call,~]=agent_select_tool(1,0.1,state,c); assert(strcmp(call.name,'hold_position')&&calls==1);
blocked=state;
for key='ABCDEF', blocked.actuator_positions.(key)=blocked.limits.(key).max; end
[call,~]=agent_select_tool(1,1,blocked,c); assert(strcmp(call.name,'hold_position')&&calls==1);
% Fallos: tiempo agotado, respuesta vacia y respuesta cortada por max_tokens.
mode='timeout'; [call,reason,metrics]=agent_select_tool(1,1,state,c);
assert(strcmp(call.name,'hold_position')&&contains(reason,'simulated timeout')&&metrics.total_ms>0);
mode='empty'; [call,reason]=agent_select_tool(1,1,state,c);
assert(strcmp(call.name,'hold_position')&&contains(reason,'sin llamar a una herramienta'));
mode='length'; [call,reason]=agent_select_tool(1,1,state,c);
assert(strcmp(call.name,'hold_position')&&contains(reason,'max_tokens'));
% Ollama no acepta tool_choice.
mode='valid'; c.llm_provider='ollama'; agent_select_tool(1,1,state,c);
assert(~isfield(payload,'tool_choice'));
report=agent_llm_probe(c); assert(report.ok,'La sonda debe aceptar flexion/cierre.');
files={'agent_llm_request.m','agent_select_tool.m','agent_control_session.m',...
    'agent_session_summary.m','start_integrated_gui.m'};
for i=1:numel(files)
    issues=checkcode(fullfile(root,'agent-matlab',files{i}),'-id');
    assert(~any(strcmp({issues.id},'SYNER')),'Error de sintaxis: %s',files{i});
end
fprintf('LLM_FAST_TESTS_OK: peticion, metricas, retenciones, fallos, Ollama y sintaxis.\n');
    function reply=fake(body)
        calls=calls+1; payload=body;
        if strcmp(mode,'timeout'), error('simulated timeout'); end
        if any(strcmp(mode,{'empty','length'}))
            finish='stop'; if strcmp(mode,'length'), finish='length'; end
            reply=struct('choices',struct('message',struct('role','assistant','content',''),...
                'finish_reason',finish));
            return
        end
        tool=struct('id','call_1','type','function','function',...
            struct('name','flexion','arguments','{"grado":50}'));
        reply=struct('choices',struct('message',struct('tool_calls',tool)),...
            'usage',struct('prompt_tokens',200,'completion_tokens',20));
    end
end
