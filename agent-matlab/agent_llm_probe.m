function report=agent_llm_probe(c)
% Inferencia de prueba con datos sinteticos; NUNCA envia ordenes a un destino.
c.target='simulator'; c.planner_mode='llm'; c.max_closure_percent=100;
state=struct();
for key='ABCDEF'
    bound=c.hardware_limits.(key);
    state.limits.(key)=struct('min',bound(1),'max',bound(2));
    state.actuator_positions.(key)=0;
end
% La primera consulta calienta el trabajador/servidor. Medir tambien dos
% consultas posteriores con confianza variable; nunca reutilizar su decision.
samples=cell(1,3);
for k=1:3
    [call,reason,metrics]=agent_select_tool(1,1-0.025*(k-1),state,c);
    samples{k}=metrics;
    if ~strcmp(call.name,'move_hand'), break; end
end
samples=samples(1:k);
report=struct('ok',strcmp(call.name,'move_hand'),'tool',call.name,...
    'reason',reason,'metrics',metrics,'model',c.llm_model,...
    'samples',{samples},'first_ms',samples{1}.total_ms);
end
