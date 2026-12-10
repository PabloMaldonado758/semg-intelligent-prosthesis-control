function s=agent_session_summary(T,c)
% Resumen de una sesion del agente y veredicto "funciona / no funciona".
% T: tabla del registro (o struct con una columna por campo). c: configuracion.
% Lo escribe agent_control_session junto al CSV como *_resumen.json.
if istable(T), T=table2struct(T,'ToScalar',true); end
n=numel(column(T,'cycle',NaN));
period_ms=1000*c.period_s;
s=struct();
s.fecha=char(datetime('now','Format','yyyy-MM-dd HH:mm:ss'));
s.registro=char(c.output_csv);
s.fuente=char(c.source);
if strcmp(c.source,'csv'), s.archivo_fuente=char(c.csv_file); end
s.planificador=char(c.planner_mode);
s.destino=char(c.target);
if strcmp(c.planner_mode,'llm')
    s.modelo_llm=char(c.llm_model);
    if isfield(c,'llm_provider'), s.proveedor_llm=char(c.llm_provider); end
    if isfield(c,'llm_provider') && strcmp(c.llm_provider,'remote')
        s.servidor_llm=regexprep(char(c.llm_url),'^(\w+://[^/]+).*$','$1');
    end
    s.niveles=char(c.context_prompt);
end
s.cierre_maximo_pct=c.max_closure_percent;
s.velocidad_pct_s=100*c.speed_fraction_per_second;
s.confianza_minima=c.min_confidence;
s.votos=c.required_votes;
s.ciclos=n;
if n==0
    s.veredicto='NO FUNCIONA: la sesion no registro ciclos';
    s.comprobaciones=struct(); return
end
time=column(T,'time_s',NaN);
s.duracion_s=round(max(time),1);

% Intencion y decisiones
prediction=column(T,'prediction',0); applied=column(T,'applied_direction',0);
tool=text_column(T,'tool'); reason=text_column(T,'reason');
s.intencion=struct('abrir',sum(prediction==-1),'reposo',sum(prediction==0),...
    'cerrar',sum(prediction==1),'autorizada',sum(applied~=0));
moving=strcmp(tool,'move_hand') | strcmp(tool,'set_flexion');
s.movimientos=sum(moving); s.retenciones=sum(~moving);
nonzero=applied(applied~=0);
s.cambios_de_direccion=sum(diff(nonzero)~=0);
calls=text_column(T,'tool_call');
if ~isempty(calls)
    s.herramientas=struct('cierre',sum(startsWith(calls,'cierre')),...
        'apertura',sum(startsWith(calls,'apertura')),...
        'flexion',sum(startsWith(calls,'flexion')),...
        'mantener_posicion',sum(startsWith(calls,'mantener')));
end

% Consultas al LLM
llm=column(T,'llm_ms',0); llm(~isfinite(llm))=0;
queried=llm>0;
valid=startsWith(reason,'LLM selecciono') | startsWith(reason,'LLM solicito mantener');
invalid=startsWith(reason,'LLM propuso') | startsWith(reason,'LLM devolvio') | ...
    startsWith(reason,'LLM omitio') | startsWith(reason,'LLM pidio') | startsWith(reason,'LLM agoto');
timeouts=has_text(reason,'excedio plazo') | has_text(reason,'Decision obsoleta');
unavailable=has_text(reason,'no disponible');
s.llm=struct('consultas',sum(queried),'validas',sum(valid),'invalidas',sum(invalid),...
    'tiempo_agotado',sum(timeouts),'no_disponible',sum(unavailable),...
    'descartadas_por_cambio_de_intencion',sum(has_text(reason,'Intencion cambio'))+...
    sum(startsWith(reason,'LLM respondio, pero')),...
    'objetivos_reutilizados',sum(startsWith(reason,'Objetivo del gesto')),...
    'tasa_validas',ratio(sum(valid),sum(valid)+sum(invalid)+sum(timeouts)+sum(unavailable)));

% Latencias (el primer ciclo incluye el arranque y se excluye)
cycle=column(T,'cycle_ms',NaN);
rest=2:n; if n==1, rest=1; end
plainCycles=cycle(rest); plainCycles=plainCycles(~queried(rest));
s.latencia_ms=struct(...
    'ciclo_mediana',round_value(median_finite(cycle(rest))),...
    'ciclo_p95',round_value(percentile(cycle(rest),95)),...
    'ciclo_sin_llm_mediana',round_value(median_finite(plainCycles)),...
    'inferencia_mediana',round_value(median_finite(column(T,'inference_ms',NaN))),...
    'llm_mediana',round_value(median_finite(llm(queried))),...
    'llm_p95',round_value(percentile(llm(queried),95)),...
    'carga_modelo',round_value(max(column(T,'model_load_ms',0))),...
    'periodo_control',period_ms);

% Objetivos de nivel: cada cambio de objetivo cuenta como una peticion;
% se considera alcanzado si el cierre llega a +-3 puntos antes del siguiente.
target=column(T,'target_pct',NaN); closure=column(T,'closure_after_pct',NaN);
requested=0; reached=0; detail=struct('objetivo',{},'alcanzado',{},'cierre_final',{});
k=1;
while k<=n
    if ~isfinite(target(k)), k=k+1; continue; end
    last=k;
    while last<n && isequal(target(last+1),target(k)), last=last+1; end
    goal=min(target(k),c.max_closure_percent);
    hit=any(abs(closure(k:last)-goal)<=3);
    requested=requested+1; reached=reached+hit;
    detail(end+1)=struct('objetivo',goal,'alcanzado',hit,...
        'cierre_final',round_value(closure(last))); %#ok<AGROW>
    k=last+1;
end
s.objetivos=struct('solicitados',requested,'alcanzados',reached,...
    'tasa',ratio(reached,requested),'detalle',detail);

% Clasificador frente a la consigna (solo en reproduccion de CSV)
expected=column(T,'expected_direction',NaN);
movement=isfinite(expected) & expected~=0;
if any(movement)
    s.clasificador=struct('ventanas_movimiento',sum(movement),...
        'aciertos',sum(prediction(movement)==expected(movement)),...
        'acierto',ratio(sum(prediction(movement)==expected(movement)),sum(movement)));
end

% Comprobaciones y veredicto
checks=struct(); critical={}; notes={};
checks.hubo_intencion_autorizada=sum(applied~=0)>0;
if ~checks.hubo_intencion_autorizada, critical{end+1}='el clasificador nunca autorizo un movimiento'; end
checks.la_mano_se_movio=s.movimientos>0;
if checks.hubo_intencion_autorizada && ~checks.la_mano_se_movio
    critical{end+1}='hubo intenciones autorizadas pero ningun movimiento';
end
if strcmp(c.planner_mode,'llm')
    answered=sum(valid)+sum(invalid);
    checks.llm_responde_a_tiempo=sum(unavailable)==0 && ...
        ratio(sum(timeouts),sum(timeouts)+answered)<=0.1;
    if ~checks.llm_responde_a_tiempo
        critical{end+1}=sprintf('el LLM no respondio a tiempo (%d tiempos agotados, %d no disponible)',...
            sum(timeouts),sum(unavailable));
    end
    checks.llm_elige_herramientas_validas=answered==0 || ratio(sum(valid),answered)>=0.9;
    if ~checks.llm_elige_herramientas_validas
        critical{end+1}=sprintf('el LLM eligio herramientas invalidas en %d de %d respuestas',...
            sum(invalid),answered);
    end
end
if requested>0
    checks.alcanza_objetivos=ratio(reached,requested)>=0.8;
    if ~checks.alcanza_objetivos
        notes{end+1}=sprintf(['solo %d de %d objetivos alcanzados (gestos mas cortos que ' ...
            'el recorrido: suba la velocidad o mantenga el gesto)'],reached,requested);
    end
end
discarded=s.llm.descartadas_por_cambio_de_intencion;
if sum(queried)>0 && discarded/sum(queried)>0.25
    notes{end+1}=sprintf(['%d de %d respuestas del LLM se descartaron porque la intencion ' ...
        'cambio mientras respondia (gestos cortos o confianza baja del clasificador)'],...
        discarded,sum(queried));
end
checks.ciclo_dentro_del_periodo=~isfinite(s.latencia_ms.ciclo_sin_llm_mediana) || ...
    s.latencia_ms.ciclo_sin_llm_mediana<=1.5*period_ms;
if ~checks.ciclo_dentro_del_periodo
    notes{end+1}=sprintf('el ciclo sin LLM tarda %.0f ms (periodo %.0f ms)',...
        s.latencia_ms.ciclo_sin_llm_mediana,period_ms);
end
s.comprobaciones=checks;
if ~isempty(critical)
    s.veredicto=['NO FUNCIONA: ' strjoin(critical,'; ')];
elseif ~isempty(notes)
    s.veredicto=['FUNCIONA CON OBSERVACIONES: ' strjoin(notes,'; ')];
else
    s.veredicto='FUNCIONA: el clasificador autoriza, el agente decide a tiempo y la mano alcanza los objetivos';
end
end

function values=column(T,name,default)
if isfield(T,name), values=double(T.(name)(:));
else, values=repmat(default,numel(first_field(T)),1); end
end

function values=text_column(T,name)
% Lista de textos (cellstr) para que funcione igual con string o char.
values={};
if ~isfield(T,name), return; end
raw=T.(name);
if iscell(raw), values=cellfun(@char,raw(:),'UniformOutput',false);
else, values=cellstr(raw(:)); end
end

function mask=has_text(values,pattern)
mask=~cellfun(@isempty,strfind(values,pattern));
end

function values=first_field(T)
names=fieldnames(T); values=T.(names{1});
end

function value=ratio(a,b)
if b==0, value=NaN; else, value=round(a/b,3); end
end

function value=median_finite(x)
x=x(isfinite(x)); if isempty(x), value=NaN; else, value=median(x); end
end

function value=round_value(x)
if isempty(x) || ~isfinite(x), value=NaN; else, value=round(x,1); end
end

function value=percentile(x,p)
x=sort(x(isfinite(x))); value=NaN;
if isempty(x), return; end
position=1+(numel(x)-1)*p/100; low=floor(position); high=ceil(position);
value=x(low)+(position-low)*(x(high)-x(low));
end
