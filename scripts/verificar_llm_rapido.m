function verificar_llm_rapido()
% Peticiones/respuestas simuladas. Sin red ni comandos de actuacion.
root=fileparts(fileparts(mfilename('fullpath'))); addpath(fullfile(root,'agent-matlab'));
c=time_llm_config(); c.planner_mode='llm'; c.llm_request_fcn=@fake;
state=struct();
for key='ABCDEF'
    bound=c.hardware_limits.(key);
    state.actuator_positions.(key)=0;
    state.limits.(key)=struct('min',bound(1),'max',bound(2));
end
calls=0; mode='valid'; payload=[];
[call,~,metrics]=agent_select_tool(1,0.9,state,c);
assert(strcmp(call.name,'move_hand')&&calls==1&&metrics.payload_bytes<2200);
assert(metrics.http_ms>=0&&metrics.prompt_tokens==200&&metrics.completion_tokens==30);
assert(numel(payload.messages)==2 && numel(payload.tools)==2);
text=jsonencode(payload);
assert(contains(text,'"additionalProperties":false') && ~contains(text,'"positions"'));
assert(~contains(text,'"soft_limits"'));
[call,~]=agent_select_tool(0,1,state,c); assert(strcmp(call.name,'hold_position')&&calls==1);
[call,~]=agent_select_tool(1,0.1,state,c); assert(strcmp(call.name,'hold_position')&&calls==1);
blocked=state;
for key='ABCDEF', blocked.actuator_positions.(key)=blocked.limits.(key).max; end
[call,~]=agent_select_tool(1,1,blocked,c); assert(strcmp(call.name,'hold_position')&&calls==1);
mode='wrong_direction'; call=agent_select_tool(1,1,state,c); assert(strcmp(call.name,'hold_position'));
mode='wrong_speed'; call=agent_select_tool(1,1,state,c); assert(strcmp(call.name,'hold_position'));
mode='multiple'; call=agent_select_tool(1,1,state,c); assert(strcmp(call.name,'hold_position'));
mode='empty'; call=agent_select_tool(1,1,state,c);
assert(strcmp(call.name,'move_hand')&&call.arguments.direction==1&&...
    call.arguments.speed_fraction_per_second==c.speed_fraction_per_second);
mode='timeout'; [call,reason,metrics]=agent_select_tool(1,1,state,c);
assert(strcmp(call.name,'hold_position')&&contains(reason,'simulated timeout')&&metrics.total_ms>0);
mode='valid'; c.llm_provider='ollama'; agent_select_tool(1,1,state,c);
assert(~isfield(payload,'tool_choice'));
report=agent_llm_probe(c); assert(report.ok);
files={'agent_llm_request.m','agent_select_tool.m','agent_control_session.m','start_integrated_gui.m'};
for i=1:numel(files)
    issues=checkcode(fullfile(root,'agent-matlab',files{i}),'-id');
    assert(~any(strcmp({issues.id},'SYNER')),'Error de sintaxis: %s',files{i});
end
fprintf('LLM_FAST_TESTS_OK: payload compacto, herramientas, limites, fallos y metricas.\n');
    function reply=fake(body)
        calls=calls+1; payload=body;
        if strcmp(mode,'timeout'), error('simulated timeout'); end
        args=struct('direction',1,'speed_fraction_per_second',c.speed_fraction_per_second);
        if strcmp(mode,'wrong_direction'), args.direction=-1; end
        if strcmp(mode,'wrong_speed'), args.speed_fraction_per_second=100; end
        if strcmp(mode,'empty'), args=struct(); end
        tool=struct('function',struct('name','move_hand','arguments',jsonencode(args)));
        tools=tool;
        if strcmp(mode,'multiple'), tools=[tool tool]; end
        reply=struct('choices',struct('message',struct('tool_calls',tools)),...
            'usage',struct('prompt_tokens',200,'completion_tokens',30));
    end
end
