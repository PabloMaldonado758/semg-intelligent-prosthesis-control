function c = time_llm_config()
% Configuracion del experimento. La salida fisica requiere habilitacion explicita.
c.fs = 200;
c.window_samples = 40;
c.history_windows = 16;
c.band_hz = [20 90];
c.notch_hz = 60;
c.zc_threshold = 2;
c.ssc_threshold = 2;
c.source = 'csv';                 % csv | myo_mex
base = fileparts(mfilename('fullpath'));
c.csv_file = fullfile(base,'dataset','P001','20261028_125439',...
    'trial_021_open_then_close.csv');
c.model_mode = 'time_llm';       % clasificador Time-LLM de intencion
c.model_file = fullfile(fileparts(base),'resultados','time_llm_usuarios',...
    '20261206_194640','time_llm_direction.pt');
c.planner_mode = 'validated';    % validated | llm (LM Studio compatible)
c.llm_url = 'http://127.0.0.1:1234/v1/chat/completions';
c.llm_provider = 'lmstudio';
c.llm_model = 'mistralai/ministral-3-3b'; % modelo ligero probado; cargar antes de iniciar
c.llm_timeout_s = 4; % peticion HTTP durante el control
c.llm_warmup_timeout_s = 60; % primera consulta: LM Studio puede estar cargando el modelo
% LM Studio (API REST v1, version 0.4+): al iniciar, MATLAB carga el modelo con
% contexto corto, Flash Attention y cache KV en GPU, y descarga los demas LLM.
c.llm_auto_prepare = true;
c.llm_context_length = 2048;   % el agente usa < 500 tokens
c.llm_unload_other_models = true;
c.llm_api_token = '';          % solo si LM Studio exige token (o variable LM_API_TOKEN)
% Herramientas del LLM: apertura(), cierre(), flexion(grado), mantener_posicion()
% y leer_codificadores(). El LLM elige el nivel; MATLAB valida cada llamada.
c.llm_max_tokens = 40; % flexion({"grado":50}) ocupa ~15-22 tokens segun el modelo
c.llm_state_in_prompt = true; % false: el LLM debe llamar leer_codificadores()
c.llm_max_tool_rounds = 2; % 1 consulta + 1 tras leer_codificadores()
c.llm_decision_timeout_s = 2; % plazo total, incluida cola del trabajador
c.llm_retry_cooldown_s = 4; % evitar acumular solicitudes tras un timeout
c.llm_latch_per_gesture = true; % un nivel objetivo por gesto; libera al relajar o invertir
c.level_dwell_cycles = 5;       % con el nivel alcanzado y la contraccion sostenida 5 ciclos (~1 s), pide el siguiente
c.level_tolerance_percent = 5;  % un nivel a +/-5 puntos se considera alcanzado
% Contexto de la tarea (texto libre). En modo contextual define los niveles
% de apertura/cierre que el LLM puede elegir; MATLAB valida siempre los limites.
% Con 0 y 100 la mano avanza mientras dure la contraccion (como el planificador
% validado). Con niveles intermedios se detiene en cada uno.
c.context_prompt = ['Niveles de la mano: abierta 0 %, cerrada 100 %. ' ...
    'La mano avanza mientras dure la contraccion y se detiene al relajar.'];
c.endpoint = 'http://127.0.0.1:8000';
c.target = 'simulator';          % simulator | hardware
c.hardware_url = '';
c.hardware_limits = struct('A',[0 600],'B',[0 550],'C',[0 600],...
    'D',[0 550],'E',[0 130],'F',[0 400]); % Tabla 5; verificar recorrido fisico
c.enabled_actuators = struct('A',false,'B',false,'C',false,...
    'D',false,'E',false,'F',false); % solo hardware; simulador no cambia
c.hardware_mode = 'http';       % http | serial (firmware original, texto USB)
c.serial_max_feedback_age_s = 1.25; % telemetria original ~2 Hz
c.serial_feedback_wait_s = 0.8;
c.serial_emg_timeout_s = 0.75;
c.serial_deadband_counts = struct('A',20,'B',20,'C',20,'D',20,'F',30);
c.hardware_host = '';
c.serial_port = '';
c.bt_name = 'HANDI_EPN';
c.enabled_hardware = false;
c.max_cycles = 25;
c.period_s = 0.2;
c.max_decision_age_s = 0.5;  % una orden tardia se convierte en retencion
c.speed_fraction_per_second = 0.35;
c.max_closure_percent = 100; % tope blando del recorrido A-F (0 abierto, 100 cerrado)
c.min_confidence = 0.5;
c.required_votes = 3;
c.max_state_age_s = 0.5;
c.output_csv = fullfile(fileparts(mfilename('fullpath')), 'logs', 'time_llm_run.csv');
end
