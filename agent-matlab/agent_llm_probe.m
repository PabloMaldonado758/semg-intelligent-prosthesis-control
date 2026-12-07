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
warmTimeout=c.llm_timeout_s;
if isfield(c,'llm_warmup_timeout_s'), warmTimeout=max(warmTimeout,c.llm_warmup_timeout_s); end
for k=1:3
    query=c;
    if k==1, query.llm_timeout_s=warmTimeout; end % puede incluir la carga del modelo
    [call,reason,metrics]=agent_select_tool(1,1-0.025*(k-1),state,query);
    samples{k}=metrics;
    if ~any(strcmp(call.name,{'move_hand','set_flexion'})), break; end
end
samples=samples(1:k);
report=struct('ok',any(strcmp(call.name,{'move_hand','set_flexion'})),'tool',call.name,...
    'reason',reason,'metrics',metrics,'model',c.llm_model,...
    'samples',{samples},'first_ms',samples{1}.total_ms);
end
