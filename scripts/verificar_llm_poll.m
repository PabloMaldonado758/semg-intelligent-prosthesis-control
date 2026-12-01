function verificar_llm_poll(endpoint)
% Solo contra servidor HTTP falso local; nunca usar el simulador real/USB.
assert(~isempty(regexp(endpoint,'^http://127\.0\.0\.1:\d+$','once')));
root=fileparts(fileparts(mfilename('fullpath'))); addpath(fullfile(root,'agent-matlab'));
c=time_llm_config(); c.source='csv'; c.target='simulator'; c.endpoint=endpoint;
c.model_mode='baseline'; c.planner_mode='llm'; c.required_votes=1; c.min_confidence=0;
c.max_cycles=3; c.llm_request_fcn=@fake;
% Separar el arranque del pool de la politica de tiempo que se comprueba.
warm=parfeval(backgroundPool,@fake,1,struct()); fetchOutputs(warm);
% Fixture de clasificacion: intencion constante sin depender del gesto del CSV.
b=load(c.baseline_file); b.classes(:)=1;
fixture=[tempname '.mat']; save(fixture,'-struct','b');
cleanup=onCleanup(@() delete(fixture)); %#ok<NASGU>
c.baseline_file=fixture;
c.output_csv=fullfile(root,'resultados','validacion','llm_poll_mock.csv');
s=agent_control_session(c); finish=onCleanup(@() s.finish()); %#ok<NASGU>
assert(s.poll_period_s<=0.02 && c.period_s==0.2);
clock=tic; times=[]; done=false;
while ~done
    assert(toc(clock)<30,'La sesion simulada no termino.');
    [snapshot,done]=s.step();
    if ~isempty(snapshot)
        times(end+1)=toc(clock); %#ok<AGROW>
        assert(strcmp(snapshot.tool,'move_hand'),'No se proceso la respuesta simulada.');
        if ~done
            [extra,~]=s.step();
            assert(isempty(extra),'El sondeo rapido inicio otro ciclo sin esperar.');
        end
    end
    if ~done, pause(s.poll_period_s); end
end
assert(numel(times)==3 && all(diff(times)>=c.period_s-0.005));
results=s.finish(); assert(height(results)==3);
fprintf('LLM_POLL_OK: 20 ms de sondeo, intervalo de control preservado, sin ciclos extra.\n');
end

function reply=fake(~)
pause(0.06);
reply=struct('choices',struct('message',struct('tool_calls',...
    struct('function',struct('name','move_hand','arguments','{}')))));
end
